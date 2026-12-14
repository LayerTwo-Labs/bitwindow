package webgateway

import (
	"fmt"
	"net/http"
	"time"
)

// Options configures the web gateway.
type Options struct {
	// Token is the login token from LoadOrCreateToken.
	Token string
	// WebDir is the directory of the static web build. Empty serves no pages.
	WebDir string
	API    APIOptions
	// Now is the clock for sessions and login limits. Nil uses time.Now.
	Now func() time.Time
}

// New returns the handler for the web listener: /auth/login, /auth/logout,
// the session-protected /api routes, and the static web build.
func New(opts Options) (http.Handler, error) {
	if opts.Token == "" {
		return nil, fmt.Errorf("web gateway: empty token")
	}
	now := opts.Now
	if now == nil {
		now = time.Now
	}
	a := newAuth(opts.Token, now)

	api, err := newAPI(opts.API)
	if err != nil {
		return nil, err
	}
	pages, err := newStatic(opts.WebDir)
	if err != nil {
		return nil, fmt.Errorf("web dir: %w", err)
	}

	mux := http.NewServeMux()
	mux.Handle("/auth/login", sameOrigin(http.HandlerFunc(a.login)))
	mux.Handle("/auth/logout", sameOrigin(http.HandlerFunc(a.logout)))
	mux.Handle("/api/", a.requireSession(sameOrigin(http.StripPrefix("/api", api))))
	mux.Handle("/", pages)

	return securityHeaders(mux), nil
}

// LoginURL returns the URL that the owner opens to log in.
func LoginURL(addr, token string) string {
	return fmt.Sprintf("http://%s/login?token=%s", addr, token)
}

func securityHeaders(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		h := w.Header()
		h.Set("X-Content-Type-Options", "nosniff")
		h.Set("Referrer-Policy", "no-referrer")
		h.Set("X-Frame-Options", "DENY")
		next.ServeHTTP(w, r)
	})
}
