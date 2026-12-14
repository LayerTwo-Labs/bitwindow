package webgateway

import (
	"errors"
	"io/fs"
	"net/http"
	"os"
	"path"
	"strings"
)

type static struct {
	root *os.Root
}

func newStatic(dir string) (*static, error) {
	if dir == "" {
		return &static{}, nil
	}
	root, err := os.OpenRoot(dir)
	if err != nil {
		return nil, err
	}
	return &static{root: root}, nil
}

// ServeHTTP maps paths in the Next.js static export layout: "/" to index.html,
// "/foo" to foo.html, and an unknown path to 404.html.
func (s *static) ServeHTTP(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodGet && r.Method != http.MethodHead {
		http.Error(w, "method not allowed", http.StatusMethodNotAllowed)
		return
	}
	if s.root == nil {
		http.NotFound(w, r)
		return
	}

	rel := strings.TrimPrefix(path.Clean("/"+r.URL.Path), "/")
	candidates := []string{rel, rel + ".html", path.Join(rel, "index.html")}
	if rel == "" {
		candidates = []string{"index.html"}
	}
	for _, name := range candidates {
		f, info, err := s.open(name)
		if err != nil {
			continue
		}
		s.serve(w, r, f, info, http.StatusOK)
		_ = f.Close()
		return
	}

	f, info, err := s.open("404.html")
	if err != nil {
		http.NotFound(w, r)
		return
	}
	s.serve(w, r, f, info, http.StatusNotFound)
	_ = f.Close()
}

func (s *static) open(name string) (*os.File, fs.FileInfo, error) {
	f, err := s.root.Open(name)
	if err != nil {
		return nil, nil, err
	}
	info, err := f.Stat()
	if err != nil {
		_ = f.Close()
		return nil, nil, err
	}
	if !info.Mode().IsRegular() {
		_ = f.Close()
		return nil, nil, errors.New("not a regular file")
	}
	return f, info, nil
}

func (s *static) serve(w http.ResponseWriter, r *http.Request, f *os.File, info fs.FileInfo, status int) {
	if strings.HasSuffix(info.Name(), ".html") {
		w.Header().Set("Cache-Control", "no-store")
	}
	if status == http.StatusOK {
		http.ServeContent(w, r, info.Name(), info.ModTime(), f)
		return
	}
	w.Header().Set("Content-Type", "text/html; charset=utf-8")
	w.WriteHeader(status)
	if r.Method == http.MethodHead {
		return
	}
	_, _ = f.WriteTo(w)
}
