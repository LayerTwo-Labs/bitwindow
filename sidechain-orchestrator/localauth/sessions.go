package localauth

import (
	"context"
	"crypto/rand"
	"crypto/sha256"
	"encoding/hex"
	"fmt"
	"sync"
	"time"
)

const (
	// SessionIdleTimeout ends a web session with no call for this long.
	SessionIdleTimeout = 30 * time.Minute
	// SessionMaxAge ends a web session this long after its login.
	SessionMaxAge = 12 * time.Hour
)

// Sessions holds the web sessions in memory. A restart ends them all.
type Sessions struct {
	mu       sync.Mutex
	now      func() time.Time
	sessions map[[sha256.Size]byte]*session
}

type session struct {
	id       string
	created  time.Time
	lastUsed time.Time
	strikes  int
}

// NewSessions returns an empty store. A nil now uses time.Now.
func NewSessions(now func() time.Time) *Sessions {
	if now == nil {
		now = time.Now
	}
	return &Sessions{now: now, sessions: map[[sha256.Size]byte]*session{}}
}

// Login starts a session and returns its token.
func (s *Sessions) Login() (string, error) {
	buf := make([]byte, 32)
	if _, err := rand.Read(buf); err != nil {
		return "", fmt.Errorf("generate session token: %w", err)
	}
	token := hex.EncodeToString(buf)
	idBuf := make([]byte, 8)
	if _, err := rand.Read(idBuf); err != nil {
		return "", fmt.Errorf("generate session id: %w", err)
	}
	s.mu.Lock()
	defer s.mu.Unlock()
	now := s.now()
	for key, sess := range s.sessions {
		if s.endedLocked(sess, now) {
			delete(s.sessions, key)
		}
	}
	s.sessions[sha256.Sum256([]byte(token))] = &session{id: hex.EncodeToString(idBuf), created: now, lastUsed: now}
	return token, nil
}

// Use returns the session id of a live token and marks the session used.
func (s *Sessions) Use(token string) (string, bool) {
	key := sha256.Sum256([]byte(token))
	s.mu.Lock()
	defer s.mu.Unlock()
	sess, ok := s.sessions[key]
	if !ok {
		return "", false
	}
	now := s.now()
	if s.endedLocked(sess, now) {
		delete(s.sessions, key)
		return "", false
	}
	sess.lastUsed = now
	return sess.id, true
}

// End ends the session with this id.
func (s *Sessions) End(id string) {
	s.mu.Lock()
	defer s.mu.Unlock()
	for key, sess := range s.sessions {
		if sess.id == id {
			delete(s.sessions, key)
		}
	}
}

// Strike counts a wrong password on a session. At limit strikes the session
// ends and Strike returns true.
func (s *Sessions) Strike(id string, limit int) bool {
	s.mu.Lock()
	defer s.mu.Unlock()
	for key, sess := range s.sessions {
		if sess.id != id {
			continue
		}
		sess.strikes++
		if sess.strikes >= limit {
			delete(s.sessions, key)
			return true
		}
		return false
	}
	return true
}

func (s *Sessions) endedLocked(sess *session, now time.Time) bool {
	return now.Sub(sess.lastUsed) >= SessionIdleTimeout || now.Sub(sess.created) >= SessionMaxAge
}

type sessionKey struct{}

// WithSession marks ctx as a call of the web session id.
func WithSession(ctx context.Context, id string) context.Context {
	return context.WithValue(ctx, sessionKey{}, id)
}

// SessionFromContext returns the web session id of the call, if any.
func SessionFromContext(ctx context.Context) (string, bool) {
	id, ok := ctx.Value(sessionKey{}).(string)
	return id, ok
}
