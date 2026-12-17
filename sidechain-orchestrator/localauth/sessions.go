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
	idle     time.Duration
	maxAge   time.Duration
	sessions map[[sha256.Size]byte]*session
}

type session struct {
	id       string
	created  time.Time
	lastUsed time.Time
	strikes  int
	checking int
	setup    bool
	ctx      context.Context
	cancel   context.CancelFunc
	timer    *time.Timer
}

// NewSessions returns an empty store with the default limits. A nil now uses time.Now.
func NewSessions(now func() time.Time) *Sessions {
	return NewSessionsWithLimits(now, SessionIdleTimeout, SessionMaxAge)
}

// NewSessionsWithLimits returns an empty store that ends a session after idle
// with no call, or maxAge after its login.
func NewSessionsWithLimits(now func() time.Time, idle, maxAge time.Duration) *Sessions {
	if now == nil {
		now = time.Now
	}
	return &Sessions{now: now, idle: idle, maxAge: maxAge, sessions: map[[sha256.Size]byte]*session{}}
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
	key := sha256.Sum256([]byte(token))
	ctx, cancel := context.WithCancel(context.Background())
	s.mu.Lock()
	defer s.mu.Unlock()
	now := s.now()
	for k, sess := range s.sessions {
		if s.endedLocked(sess, now) {
			s.endLocked(k, sess)
		}
	}
	s.sessions[key] = &session{
		id:       hex.EncodeToString(idBuf),
		created:  now,
		lastUsed: now,
		ctx:      ctx,
		cancel:   cancel,
		timer:    time.AfterFunc(min(s.idle, s.maxAge), func() { s.expire(key) }),
	}
	return token, nil
}

// Use returns the session id of a live token and marks the session used.
func (s *Sessions) Use(token string) (string, bool) {
	id, _, ok := s.UseContext(token)
	return id, ok
}

// UseContext is Use, plus a context that ends with the session.
func (s *Sessions) UseContext(token string) (string, context.Context, bool) {
	key := sha256.Sum256([]byte(token))
	s.mu.Lock()
	defer s.mu.Unlock()
	sess, ok := s.sessions[key]
	if !ok {
		return "", nil, false
	}
	now := s.now()
	if s.endedLocked(sess, now) {
		s.endLocked(key, sess)
		return "", nil, false
	}
	sess.lastUsed = now
	return sess.id, sess.ctx, true
}

// Alive reports whether the session with this id is live.
func (s *Sessions) Alive(id string) bool {
	s.mu.Lock()
	defer s.mu.Unlock()
	key, sess := s.findLocked(id)
	if sess == nil {
		return false
	}
	if s.endedLocked(sess, s.now()) {
		s.endLocked(key, sess)
		return false
	}
	return true
}

// End ends the session with this id.
func (s *Sessions) End(id string) {
	s.mu.Lock()
	defer s.mu.Unlock()
	if key, sess := s.findLocked(id); sess != nil {
		s.endLocked(key, sess)
	}
}

// ReservePasswordCheck starts a password check. It refuses when the session
// ended, or when its strikes plus the checks in progress reach limit.
func (s *Sessions) ReservePasswordCheck(id string, limit int) bool {
	s.mu.Lock()
	defer s.mu.Unlock()
	_, sess := s.findLocked(id)
	if sess == nil || sess.strikes+sess.checking >= limit {
		return false
	}
	sess.checking++
	return true
}

// PasswordCheckDone ends a reserved check. A wrong password is a strike, and
// the session ends at limit strikes.
func (s *Sessions) PasswordCheckDone(id string, correct bool, limit int) {
	s.mu.Lock()
	defer s.mu.Unlock()
	key, sess := s.findLocked(id)
	if sess == nil {
		return
	}
	sess.checking--
	if correct {
		return
	}
	sess.strikes++
	if sess.strikes >= limit {
		s.endLocked(key, sess)
	}
}

// MarkSetup notes that the session created the first wallet.
func (s *Sessions) MarkSetup(id string) {
	s.mu.Lock()
	defer s.mu.Unlock()
	if _, sess := s.findLocked(id); sess != nil {
		sess.setup = true
	}
}

// TakeSetup reports whether the session holds a setup mark, and removes it.
func (s *Sessions) TakeSetup(id string) bool {
	s.mu.Lock()
	defer s.mu.Unlock()
	_, sess := s.findLocked(id)
	if sess == nil || !sess.setup {
		return false
	}
	sess.setup = false
	return true
}

func (s *Sessions) expire(key [sha256.Size]byte) {
	s.mu.Lock()
	defer s.mu.Unlock()
	sess, ok := s.sessions[key]
	if !ok {
		return
	}
	now := s.now()
	if s.endedLocked(sess, now) {
		s.endLocked(key, sess)
		return
	}
	end := sess.lastUsed.Add(s.idle)
	if last := sess.created.Add(s.maxAge); last.Before(end) {
		end = last
	}
	sess.timer.Reset(end.Sub(now))
}

func (s *Sessions) findLocked(id string) ([sha256.Size]byte, *session) {
	for key, sess := range s.sessions {
		if sess.id == id {
			return key, sess
		}
	}
	return [sha256.Size]byte{}, nil
}

func (s *Sessions) endLocked(key [sha256.Size]byte, sess *session) {
	delete(s.sessions, key)
	sess.timer.Stop()
	sess.cancel()
}

func (s *Sessions) endedLocked(sess *session, now time.Time) bool {
	return now.Sub(sess.lastUsed) >= s.idle || now.Sub(sess.created) >= s.maxAge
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
