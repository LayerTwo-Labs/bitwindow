package localauth

import (
	"net/http"
	"net/http/httptest"
	"testing"
)

func TestMiddleware(t *testing.T) {
	dir := t.TempDir()
	token, err := WriteCookie(dir)
	if err != nil {
		t.Fatalf("write cookie: %v", err)
	}

	handler := Middleware(dir, http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.WriteHeader(http.StatusOK)
	}))

	// No token → fails closed.
	rec := httptest.NewRecorder()
	handler.ServeHTTP(rec, httptest.NewRequest(http.MethodPost, "/enforcer/jsonrpc", nil))
	if rec.Code != http.StatusUnauthorized {
		t.Errorf("no token: status = %d, want 401", rec.Code)
	}

	// Wrong token → fails closed.
	rec = httptest.NewRecorder()
	req := httptest.NewRequest(http.MethodPost, "/enforcer/jsonrpc", nil)
	req.Header.Set("Authorization", "Bearer wrong")
	handler.ServeHTTP(rec, req)
	if rec.Code != http.StatusUnauthorized {
		t.Errorf("wrong token: status = %d, want 401", rec.Code)
	}

	// Cookie token → passes.
	rec = httptest.NewRecorder()
	req = httptest.NewRequest(http.MethodPost, "/enforcer/jsonrpc", nil)
	req.Header.Set("Authorization", "Bearer "+token)
	handler.ServeHTTP(rec, req)
	if rec.Code != http.StatusOK {
		t.Errorf("valid token: status = %d, want 200", rec.Code)
	}

	// Empty dir is the explicit insecure mode — everything passes.
	open := Middleware("", http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.WriteHeader(http.StatusOK)
	}))
	rec = httptest.NewRecorder()
	open.ServeHTTP(rec, httptest.NewRequest(http.MethodPost, "/x", nil))
	if rec.Code != http.StatusOK {
		t.Errorf("empty dir: status = %d, want 200", rec.Code)
	}
}

func TestLoopbackHost(t *testing.T) {
	serve := func(t *testing.T, listenAddr string, allowed []string, host string) (int, bool) {
		t.Helper()
		called := false
		next := http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
			called = true
			w.WriteHeader(http.StatusOK)
		})
		req := httptest.NewRequest(http.MethodPost, "/", nil)
		req.Host = host
		rec := httptest.NewRecorder()
		LoopbackHost(listenAddr, allowed, next).ServeHTTP(rec, req)
		return rec.Code, called
	}

	cases := []struct {
		name    string
		listen  string
		allowed []string
		host    string
		allow   bool
	}{
		{"localhost", "localhost:30400", nil, "localhost:30400", true},
		{"localhost upper case", "localhost:30400", nil, "LOCALHOST:30400", true},
		{"ipv4 loopback", "localhost:30400", nil, "127.0.0.1:30400", true},
		{"ipv6 loopback", "localhost:30400", nil, "[::1]:30400", true},
		{"localhost without port", "localhost:30400", nil, "localhost", true},
		{"foreign name", "localhost:30400", nil, "evil.com:30400", false},
		{"localhost prefix", "localhost:30400", nil, "localhost.evil.com:30400", false},
		{"loopback ip prefix", "localhost:30400", nil, "127.0.0.1.evil.com", false},
		{"lan ip", "localhost:30400", nil, "192.168.1.5:30400", false},
		{"empty host", "localhost:30400", nil, "", false},
		{"all interfaces ipv4", "0.0.0.0:30400", nil, "evil.com:30400", true},
		{"all interfaces empty host", ":30400", nil, "evil.com:30400", true},
		{"listen ip", "192.168.1.5:30400", nil, "192.168.1.5:30400", true},
		{"listen ip foreign name", "192.168.1.5:30400", nil, "evil.com:30400", false},
		{"allowed name on all interfaces", "0.0.0.0:30400", []string{"box.tail1234.ts.net"}, "box.tail1234.ts.net:30400", true},
		{"allowed name with a dot", "0.0.0.0:30400", []string{"box.tail1234.ts.net"}, "BOX.tail1234.ts.net.", true},
		{"loopback with allowed names", "[::]:30400", []string{"box.tail1234.ts.net"}, "127.0.0.1:30400", true},
		{"foreign name with allowed names", "0.0.0.0:30400", []string{"box.tail1234.ts.net"}, "evil.com:30400", false},
		{"lan ip with allowed names", "0.0.0.0:30400", []string{"box.tail1234.ts.net"}, "192.168.1.5:30400", false},
		{"allowed name on a listen ip", "100.64.0.7:30400", []string{"proxy.example"}, "proxy.example", true},
		{"listen ip with allowed names", "100.64.0.7:30400", []string{"proxy.example"}, "100.64.0.7:30400", true},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			code, called := serve(t, tc.listen, tc.allowed, tc.host)
			if tc.allow {
				if code != http.StatusOK || !called {
					t.Fatalf("host %q: code %d called %v, want 200 and called", tc.host, code, called)
				}
				return
			}
			if code != http.StatusForbidden || called {
				t.Fatalf("host %q: code %d called %v, want 403 and not called", tc.host, code, called)
			}
		})
	}
}

func TestLoopbackPeer(t *testing.T) {
	for _, tc := range []struct {
		remote string
		allow  bool
	}{
		{"127.0.0.1:5000", true},
		{"[::1]:5000", true},
		{"100.64.0.7:5000", false},
		{"192.168.1.5:5000", false},
		{"", false},
	} {
		called := false
		next := http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) { called = true })
		req := httptest.NewRequest(http.MethodGet, "/", nil)
		req.RemoteAddr = tc.remote
		rec := httptest.NewRecorder()
		LoopbackPeer(next).ServeHTTP(rec, req)
		if tc.allow != called || (!tc.allow && rec.Code != http.StatusForbidden) {
			t.Fatalf("remote %q: code %d called %v, want called %v", tc.remote, rec.Code, called, tc.allow)
		}
	}
}
