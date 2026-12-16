// Package webui serves the static export of the BitWindow browser UI.
package webui

import (
	"bytes"
	"crypto/sha256"
	"encoding/base64"
	"errors"
	"fmt"
	"io"
	"io/fs"
	"net/http"
	"os"
	"path"
	"regexp"
	"strings"
	"time"
)

const (
	indexFile    = "index.html"
	notFoundFile = "404.html"
	assetPrefix  = "/_next/static/"
)

var contentTypes = map[string]string{
	".html":        "text/html; charset=utf-8",
	".txt":         "text/plain; charset=utf-8",
	".js":          "text/javascript; charset=utf-8",
	".css":         "text/css; charset=utf-8",
	".json":        "application/json",
	".webmanifest": "application/manifest+json",
	".svg":         "image/svg+xml",
	".png":         "image/png",
	".ico":         "image/x-icon",
	".woff2":       "font/woff2",
	".woff":        "font/woff",
	".ttf":         "font/ttf",
}

// Handler serves the files in dir. It reads no file outside dir and serves
// only GET and HEAD.
type Handler struct {
	dir string
}

// New returns a handler for dir. It returns an error when dir holds no
// index.html or 404.html.
func New(dir string) (*Handler, error) {
	root, err := os.OpenRoot(dir)
	if err != nil {
		return nil, fmt.Errorf("open web dir: %w", err)
	}
	defer root.Close() //nolint:errcheck
	for _, name := range []string{indexFile, notFoundFile} {
		info, err := root.Stat(name)
		if err != nil {
			return nil, fmt.Errorf("web dir %s: %w", dir, err)
		}
		if !info.Mode().IsRegular() {
			return nil, fmt.Errorf("web dir %s: %s is not a file", dir, name)
		}
	}
	return &Handler{dir: dir}, nil
}

func (h *Handler) ServeHTTP(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodGet && r.Method != http.MethodHead {
		w.Header().Set("Allow", "GET, HEAD")
		setSecurityHeaders(w.Header(), nil)
		http.Error(w, "method not allowed", http.StatusMethodNotAllowed)
		return
	}
	status := http.StatusOK
	name, body, modTime, err := h.find(r.URL.Path)
	if errors.Is(err, fs.ErrNotExist) {
		status = http.StatusNotFound
		name = notFoundFile
		body, modTime, err = h.read(notFoundFile)
	}
	if err != nil {
		setSecurityHeaders(w.Header(), nil)
		http.Error(w, "read web file", http.StatusInternalServerError)
		return
	}
	ext := path.Ext(name)
	header := w.Header()
	if ext == ".html" {
		setSecurityHeaders(header, inlineScriptHashes(body))
		header.Set("Cache-Control", "no-store")
	} else {
		setSecurityHeaders(header, nil)
		if strings.HasPrefix("/"+name, assetPrefix) {
			header.Set("Cache-Control", "public, max-age=31536000, immutable")
		} else {
			header.Set("Cache-Control", "no-cache")
		}
	}
	contentType, ok := contentTypes[ext]
	if !ok {
		contentType = "application/octet-stream"
	}
	header.Set("Content-Type", contentType)
	if status != http.StatusOK {
		header.Set("Content-Length", fmt.Sprint(len(body)))
		w.WriteHeader(status)
		if r.Method == http.MethodGet {
			_, _ = w.Write(body)
		}
		return
	}
	http.ServeContent(w, r, name, modTime, bytes.NewReader(body))
}

// find maps a URL path to a file: "/" to index.html, "/a" to a, a.html or
// a/index.html.
func (h *Handler) find(urlPath string) (string, []byte, time.Time, error) {
	clean := strings.TrimPrefix(path.Clean("/"+urlPath), "/")
	var candidates []string
	switch {
	case clean == "":
		candidates = []string{indexFile}
	case strings.HasSuffix(urlPath, "/"):
		candidates = []string{clean + "/" + indexFile}
	default:
		candidates = []string{clean, clean + ".html", clean + "/" + indexFile}
	}
	for _, name := range candidates {
		body, modTime, err := h.read(name)
		if errors.Is(err, fs.ErrNotExist) {
			continue
		}
		return name, body, modTime, err
	}
	return "", nil, time.Time{}, fs.ErrNotExist
}

func (h *Handler) read(name string) ([]byte, time.Time, error) {
	// Open by path on each read: a rebuild replaces the dir.
	f, err := os.OpenInRoot(h.dir, name)
	if err != nil {
		return nil, time.Time{}, notExist(err)
	}
	defer f.Close() //nolint:errcheck
	info, err := f.Stat()
	if err != nil {
		return nil, time.Time{}, err
	}
	if !info.Mode().IsRegular() {
		return nil, time.Time{}, fs.ErrNotExist
	}
	body, err := io.ReadAll(f)
	if err != nil {
		return nil, time.Time{}, err
	}
	return body, info.ModTime(), nil
}

// notExist reports every open error but a permission error as a missing
// file: a symlink out of the root and a path under a file are not found.
func notExist(err error) error {
	if errors.Is(err, fs.ErrPermission) {
		return err
	}
	return fs.ErrNotExist
}

var inlineScript = regexp.MustCompile(`(?is)<script\b([^>]*)>(.*?)</script\s*>`)
var srcAttr = regexp.MustCompile(`(?i)\ssrc\s*=`)

// inlineScriptHashes returns the CSP source of each inline script in page.
func inlineScriptHashes(page []byte) []string {
	var hashes []string
	seen := map[string]bool{}
	for _, m := range inlineScript.FindAllSubmatch(page, -1) {
		if srcAttr.Match(m[1]) {
			continue
		}
		sum := sha256.Sum256(m[2])
		source := "'sha256-" + base64.StdEncoding.EncodeToString(sum[:]) + "'"
		if !seen[source] {
			seen[source] = true
			hashes = append(hashes, source)
		}
	}
	return hashes
}

// ContentSecurityPolicy returns the policy of a page with the given inline
// script hashes.
func ContentSecurityPolicy(scriptHashes []string) string {
	script := "script-src 'self'"
	if len(scriptHashes) > 0 {
		script += " " + strings.Join(scriptHashes, " ")
	}
	return strings.Join([]string{
		"default-src 'none'",
		script,
		"style-src 'self'",
		"img-src 'self' data:",
		"font-src 'self'",
		"connect-src 'self'",
		"manifest-src 'self'",
		"base-uri 'none'",
		"form-action 'self'",
		"frame-ancestors 'none'",
	}, "; ")
}

func setSecurityHeaders(h http.Header, scriptHashes []string) {
	h.Set("Content-Security-Policy", ContentSecurityPolicy(scriptHashes))
	h.Set("X-Content-Type-Options", "nosniff")
	h.Set("Referrer-Policy", "no-referrer")
	h.Set("X-Frame-Options", "DENY")
	h.Set("Cross-Origin-Opener-Policy", "same-origin")
	h.Set("Cross-Origin-Resource-Policy", "same-origin")
}
