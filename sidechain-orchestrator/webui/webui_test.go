package webui

import (
	"crypto/sha256"
	"encoding/base64"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"github.com/stretchr/testify/require"
)

const (
	inline     = `self.__next_f.push([1,"a"])`
	bitwindowd = "http://localhost:30301"
)

func writeFile(t *testing.T, path, body string) {
	t.Helper()
	require.NoError(t, os.MkdirAll(filepath.Dir(path), 0o755))
	require.NoError(t, os.WriteFile(path, []byte(body), 0o644))
}

func testDir(t *testing.T) string {
	t.Helper()
	base := t.TempDir()
	dir := filepath.Join(base, "out")
	writeFile(t, filepath.Join(dir, "index.html"),
		`<html><script src="/_next/static/a.js"></script><script>`+inline+`</script></html>`)
	writeFile(t, filepath.Join(dir, "404.html"), "not found page")
	writeFile(t, filepath.Join(dir, "login.html"), "login page")
	writeFile(t, filepath.Join(dir, "send", "index.html"), "send page")
	writeFile(t, filepath.Join(dir, "index.txt"), "rsc payload")
	writeFile(t, filepath.Join(dir, "_next", "static", "a.js"), "console.log(1)")
	writeFile(t, filepath.Join(dir, "fonts", "f.woff2"), "font")
	writeFile(t, filepath.Join(base, "secret.txt"), "secret")
	require.NoError(t, os.Symlink(filepath.Join(base, "secret.txt"), filepath.Join(dir, "link.txt")))
	return dir
}

func serve(t *testing.T, h http.Handler, method, target string) *httptest.ResponseRecorder {
	t.Helper()
	rec := httptest.NewRecorder()
	req := httptest.NewRequest(method, "http://localhost"+"/", nil)
	req.URL.Path = target
	h.ServeHTTP(rec, req)
	return rec
}

func newHandler(t *testing.T) *Handler {
	t.Helper()
	h, err := New(testDir(t), bitwindowd)
	require.NoError(t, err)
	return h
}

func TestServesPagesByPath(t *testing.T) {
	h := newHandler(t)
	for target, want := range map[string]string{
		"/":                  "<html>",
		"/login":             "login page",
		"/login/":            "not found page",
		"/send":              "send page",
		"/send/":             "send page",
		"/index.txt":         "rsc payload",
		"/_next/static/a.js": "console.log(1)",
	} {
		rec := serve(t, h, http.MethodGet, target)
		require.Contains(t, rec.Body.String(), want, target)
	}
}

func TestServesThe404PageForAnUnknownPath(t *testing.T) {
	rec := serve(t, newHandler(t), http.MethodGet, "/nope")
	require.Equal(t, http.StatusNotFound, rec.Code)
	require.Equal(t, "not found page", rec.Body.String())
	require.Equal(t, "text/html; charset=utf-8", rec.Header().Get("Content-Type"))
	require.Equal(t, "no-store", rec.Header().Get("Cache-Control"))
	require.NotEmpty(t, rec.Header().Get("Content-Security-Policy"))
}

func TestServesARebuiltDir(t *testing.T) {
	dir := testDir(t)
	h, err := New(dir, bitwindowd)
	require.NoError(t, err)
	require.NoError(t, os.RemoveAll(dir))
	writeFile(t, filepath.Join(dir, "index.html"), "new index")
	writeFile(t, filepath.Join(dir, "404.html"), "new 404")

	rec := serve(t, h, http.MethodGet, "/")
	require.Equal(t, http.StatusOK, rec.Code)
	require.Equal(t, "new index", rec.Body.String())
}

func TestReadsNoFileOutsideTheDir(t *testing.T) {
	h := newHandler(t)
	for _, target := range []string{"/../secret.txt", "/../../secret.txt", "/link.txt", "/login.html/x", "/fonts"} {
		rec := serve(t, h, http.MethodGet, target)
		require.Equal(t, http.StatusNotFound, rec.Code, target)
		require.NotContains(t, rec.Body.String(), "secret", target)
	}
}

func TestRefusesAWriteMethod(t *testing.T) {
	h := newHandler(t)
	for _, method := range []string{http.MethodPost, http.MethodPut, http.MethodDelete, http.MethodOptions} {
		rec := serve(t, h, method, "/")
		require.Equal(t, http.StatusMethodNotAllowed, rec.Code, method)
		require.Equal(t, "GET, HEAD", rec.Header().Get("Allow"))
	}
	require.Equal(t, http.StatusOK, serve(t, h, http.MethodHead, "/").Code)
}

func TestPageHeaders(t *testing.T) {
	rec := serve(t, newHandler(t), http.MethodGet, "/")
	require.Equal(t, http.StatusOK, rec.Code)
	h := rec.Header()
	sum := sha256.Sum256([]byte(inline))
	hash := "'sha256-" + base64.StdEncoding.EncodeToString(sum[:]) + "'"
	csp := h.Get("Content-Security-Policy")
	require.Contains(t, csp, "script-src 'self' "+hash+" 'wasm-unsafe-eval';")
	require.NotContains(t, csp, "unsafe-inline")
	require.NotContains(t, csp, " 'unsafe-eval'")
	for _, part := range []string{"default-src 'none'", "connect-src 'self' " + bitwindowd + ";", "frame-ancestors 'none'", "style-src 'self'", "font-src 'self'"} {
		require.Contains(t, csp, part)
	}
	require.Equal(t, "nosniff", h.Get("X-Content-Type-Options"))
	require.Equal(t, "no-referrer", h.Get("Referrer-Policy"))
	require.Equal(t, "no-store", h.Get("Cache-Control"))
	require.Equal(t, "text/html; charset=utf-8", h.Get("Content-Type"))
	for name := range h {
		require.False(t, strings.HasPrefix(name, "Access-Control-"), name)
	}
}

func TestAssetHeaders(t *testing.T) {
	h := newHandler(t)
	rec := serve(t, h, http.MethodGet, "/_next/static/a.js")
	require.Equal(t, "text/javascript; charset=utf-8", rec.Header().Get("Content-Type"))
	require.Equal(t, "public, max-age=31536000, immutable", rec.Header().Get("Cache-Control"))
	require.Equal(t, "nosniff", rec.Header().Get("X-Content-Type-Options"))
	require.Equal(t, ContentSecurityPolicy(nil, bitwindowd), rec.Header().Get("Content-Security-Policy"))

	rec = serve(t, h, http.MethodGet, "/fonts/f.woff2")
	require.Equal(t, "font/woff2", rec.Header().Get("Content-Type"))
	require.Equal(t, "no-cache", rec.Header().Get("Cache-Control"))
}

func TestInlineScriptHashesSkipAnExternalScript(t *testing.T) {
	page := []byte(`<script src="/a.js"></script><SCRIPT type="x">b</SCRIPT><script>b</script>`)
	sum := sha256.Sum256([]byte("b"))
	require.Equal(t, []string{"'sha256-" + base64.StdEncoding.EncodeToString(sum[:]) + "'"}, inlineScriptHashes(page))
}

func TestNewRefusesADirWithoutTheIndex(t *testing.T) {
	dir := t.TempDir()
	_, err := New(dir, bitwindowd)
	require.ErrorContains(t, err, "index.html")
	writeFile(t, filepath.Join(dir, "index.html"), "x")
	_, err = New(dir, bitwindowd)
	require.ErrorContains(t, err, "404.html")
	_, err = New(filepath.Join(dir, "missing"), bitwindowd)
	require.Error(t, err)
}

func TestServesThePageConfig(t *testing.T) {
	rec := serve(t, newHandler(t), http.MethodGet, ConfigPath)
	require.Equal(t, http.StatusOK, rec.Code)
	require.JSONEq(t, `{"bitwindowdUrl":"http://localhost:30301"}`, rec.Body.String())
	require.Equal(t, "application/json", rec.Header().Get("Content-Type"))
	require.Equal(t, "no-store", rec.Header().Get("Cache-Control"))
	require.Equal(t, ContentSecurityPolicy(nil, bitwindowd), rec.Header().Get("Content-Security-Policy"))
}

func TestNewTakesOnlyAnOrigin(t *testing.T) {
	dir := testDir(t)
	h, err := New(dir, "https://box.example.ts.net:8443/")
	require.NoError(t, err)
	require.JSONEq(t, `{"bitwindowdUrl":"https://box.example.ts.net:8443"}`, serve(t, h, http.MethodGet, ConfigPath).Body.String())
	for _, bad := range []string{"", "localhost:30301", "ftp://localhost:30301", "http://", "http://localhost:30301/api", "http://u:p@localhost:30301", "http://localhost:30301?a=b"} {
		_, err := New(dir, bad)
		require.Error(t, err, bad)
	}
}
