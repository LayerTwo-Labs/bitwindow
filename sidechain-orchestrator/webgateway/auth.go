package webgateway

import (
	"crypto/rand"
	"crypto/subtle"
	"encoding/hex"
	"encoding/json"
	"io"
	"net"
	"net/http"
	"net/url"
	"strconv"
	"strings"
	"sync"
	"time"
)

const (
	// SessionCookie is the name of the browser session cookie.
	SessionCookie = "bitwindow_session"
	// SessionTTL is the life of a session after login.
	SessionTTL = 30 * 24 * time.Hour

	loginLimit       = 5
	loginLimitWindow = time.Minute
	maxLoginBody     = 4096
)

type auth struct {
	token string
	now   func() time.Time

	mu       sync.Mutex
	sessions map[string]time.Time
	attempts map[string]*loginWindow
}

type loginWindow struct {
	start time.Time
	count int
}

func newAuth(token string, now func() time.Time) *auth {
	return &auth{
		token:    token,
		now:      now,
		sessions: make(map[string]time.Time),
		attempts: make(map[string]*loginWindow),
	}
}

func (a *auth) login(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodPost {
		http.Error(w, "method not allowed", http.StatusMethodNotAllowed)
		return
	}
	if retry, ok := a.allowLogin(clientIP(r)); !ok {
		w.Header().Set("Retry-After", strconv.Itoa(int(retry.Seconds())+1))
		http.Error(w, "too many login attempts", http.StatusTooManyRequests)
		return
	}

	var body struct {
		Token string `json:"token"`
	}
	if err := json.NewDecoder(io.LimitReader(r.Body, maxLoginBody)).Decode(&body); err != nil {
		http.Error(w, "invalid request body", http.StatusBadRequest)
		return
	}
	if subtle.ConstantTimeCompare([]byte(body.Token), []byte(a.token)) != 1 {
		http.Error(w, "invalid token", http.StatusUnauthorized)
		return
	}

	id, err := randomID()
	if err != nil {
		http.Error(w, "create session", http.StatusInternalServerError)
		return
	}
	expires := a.now().Add(SessionTTL)
	a.mu.Lock()
	a.pruneSessions()
	a.sessions[id] = expires
	a.mu.Unlock()

	http.SetCookie(w, &http.Cookie{
		Name:     SessionCookie,
		Value:    id,
		Path:     "/",
		Expires:  expires,
		MaxAge:   int(SessionTTL.Seconds()),
		HttpOnly: true,
		Secure:   isTLS(r),
		SameSite: http.SameSiteStrictMode,
	})
	w.WriteHeader(http.StatusNoContent)
}

func (a *auth) logout(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodPost {
		http.Error(w, "method not allowed", http.StatusMethodNotAllowed)
		return
	}
	if c, err := r.Cookie(SessionCookie); err == nil {
		a.mu.Lock()
		delete(a.sessions, c.Value)
		a.mu.Unlock()
	}
	http.SetCookie(w, &http.Cookie{
		Name:     SessionCookie,
		Value:    "",
		Path:     "/",
		MaxAge:   -1,
		HttpOnly: true,
		Secure:   isTLS(r),
		SameSite: http.SameSiteStrictMode,
	})
	w.WriteHeader(http.StatusNoContent)
}

func (a *auth) requireSession(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if !a.validSession(r) {
			http.Error(w, "unauthenticated", http.StatusUnauthorized)
			return
		}
		next.ServeHTTP(w, r)
	})
}

func (a *auth) validSession(r *http.Request) bool {
	c, err := r.Cookie(SessionCookie)
	if err != nil || c.Value == "" {
		return false
	}
	a.mu.Lock()
	defer a.mu.Unlock()
	expires, ok := a.sessions[c.Value]
	if !ok {
		return false
	}
	if !a.now().Before(expires) {
		delete(a.sessions, c.Value)
		return false
	}
	return true
}

func (a *auth) allowLogin(ip string) (time.Duration, bool) {
	now := a.now()
	a.mu.Lock()
	defer a.mu.Unlock()
	for k, win := range a.attempts {
		if now.Sub(win.start) >= loginLimitWindow {
			delete(a.attempts, k)
		}
	}
	win, ok := a.attempts[ip]
	if !ok {
		a.attempts[ip] = &loginWindow{start: now, count: 1}
		return 0, true
	}
	if win.count >= loginLimit {
		return loginLimitWindow - now.Sub(win.start), false
	}
	win.count++
	return 0, true
}

func (a *auth) pruneSessions() {
	now := a.now()
	for id, expires := range a.sessions {
		if !now.Before(expires) {
			delete(a.sessions, id)
		}
	}
}

// sameOrigin rejects a state-changing request whose Origin host differs from Host.
func sameOrigin(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		switch r.Method {
		case http.MethodGet, http.MethodHead, http.MethodOptions:
			next.ServeHTTP(w, r)
			return
		}
		if origin := r.Header.Get("Origin"); origin != "" {
			u, err := url.Parse(origin)
			if err != nil || !strings.EqualFold(u.Host, r.Host) {
				http.Error(w, "cross-origin request", http.StatusForbidden)
				return
			}
		}
		next.ServeHTTP(w, r)
	})
}

func clientIP(r *http.Request) string {
	host, _, err := net.SplitHostPort(r.RemoteAddr)
	if err != nil {
		return r.RemoteAddr
	}
	return host
}

func isTLS(r *http.Request) bool {
	return r.TLS != nil || strings.EqualFold(r.Header.Get("X-Forwarded-Proto"), "https")
}

func randomID() (string, error) {
	buf := make([]byte, 32)
	if _, err := rand.Read(buf); err != nil {
		return "", err
	}
	return hex.EncodeToString(buf), nil
}
