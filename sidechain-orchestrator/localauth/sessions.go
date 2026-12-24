package localauth

import (
	"context"
	"crypto/rand"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"sync"
	"time"
)

const (
	// SessionIdleTimeout ends a web session with no call for this long.
	SessionIdleTimeout = 30 * time.Minute
	// SessionMaxAge ends a web session this long after its login.
	SessionMaxAge = 12 * time.Hour

	// lastUsedSaveInterval limits the file writes that only move a last-use time.
	lastUsedSaveInterval = time.Minute
)

// Sessions holds the web sessions. A store with a file keeps them across restarts.
type Sessions struct {
	mu       sync.Mutex
	now      func() time.Time
	idle     time.Duration
	maxAge   time.Duration
	path     string
	lastSave time.Time
	sessions map[[sha256.Size]byte]*session
}

type session struct {
	id       string
	created  time.Time
	lastUsed time.Time
	ctx      context.Context
	cancel   context.CancelFunc
	timer    *time.Timer
}

// storedSession is one line of the sessions file. Hash is the SHA-256 of the token.
type storedSession struct {
	Hash     string    `json:"hash"`
	ID       string    `json:"id"`
	Created  time.Time `json:"created"`
	LastUsed time.Time `json:"last_used"`
}

// NewSessions returns an empty store with the default limits and no file. A nil now uses time.Now.
func NewSessions(now func() time.Time) *Sessions {
	return NewSessionsWithLimits(now, SessionIdleTimeout, SessionMaxAge)
}

// NewSessionsWithLimits returns an empty store with no file that ends a
// session after idle with no call, or maxAge after its login.
func NewSessionsWithLimits(now func() time.Time, idle, maxAge time.Duration) *Sessions {
	if now == nil {
		now = time.Now
	}
	return &Sessions{now: now, idle: idle, maxAge: maxAge, sessions: map[[sha256.Size]byte]*session{}}
}

// LoadSessions returns a store with the default limits that keeps its
// sessions in the 0600 file at path. It loads the live sessions of the file.
// A file that is not a private file of this user gives an empty store.
func LoadSessions(path string, now func() time.Time) (*Sessions, error) {
	s := NewSessions(now)
	s.path = path
	info, err := os.Lstat(path)
	if os.IsNotExist(err) {
		return s, nil
	}
	if err != nil {
		return nil, fmt.Errorf("stat web sessions: %w", err)
	}
	if !privateFile(info) {
		return s, nil
	}
	b, err := os.ReadFile(path)
	if err != nil {
		return nil, fmt.Errorf("read web sessions: %w", err)
	}
	var stored []storedSession
	if err := json.Unmarshal(b, &stored); err != nil {
		return nil, fmt.Errorf("parse web sessions %s: %w", path, err)
	}
	s.mu.Lock()
	defer s.mu.Unlock()
	for _, st := range stored {
		var key [sha256.Size]byte
		if n, err := hex.Decode(key[:], []byte(st.Hash)); err != nil || n != sha256.Size {
			return nil, fmt.Errorf("parse web sessions %s: bad hash", path)
		}
		sess := &session{id: st.ID, created: st.Created, lastUsed: st.LastUsed}
		if s.endedLocked(sess, s.now()) {
			continue
		}
		s.addLocked(key, sess)
	}
	return s, nil
}

// SessionsPath returns the sessions file of the named daemon in the bitwindow data directory.
func SessionsPath(dir, daemon string) string {
	return filepath.Join(dir, "."+daemon+"-web-sessions.json")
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
	s.mu.Lock()
	defer s.mu.Unlock()
	now := s.now()
	for k, sess := range s.sessions {
		if s.endedLocked(sess, now) {
			s.endLocked(k, sess)
		}
	}
	s.addLocked(key, &session{id: hex.EncodeToString(idBuf), created: now, lastUsed: now})
	if err := s.saveLocked(); err != nil {
		s.endLocked(key, s.sessions[key])
		return "", err
	}
	return token, nil
}

// Use returns the session id of a live token and marks the session used.
func (s *Sessions) Use(token string) (string, bool, error) {
	id, _, ok, err := s.UseContext(token)
	return id, ok, err
}

// UseContext is Use, plus a context that ends with the session.
func (s *Sessions) UseContext(token string) (string, context.Context, bool, error) {
	key := sha256.Sum256([]byte(token))
	s.mu.Lock()
	defer s.mu.Unlock()
	sess, ok := s.sessions[key]
	if !ok {
		return "", nil, false, nil
	}
	now := s.now()
	if s.endedLocked(sess, now) {
		s.endLocked(key, sess)
		return "", nil, false, nil
	}
	sess.lastUsed = now
	if now.Sub(s.lastSave) >= lastUsedSaveInterval {
		if err := s.saveLocked(); err != nil {
			return "", nil, false, err
		}
	}
	return sess.id, sess.ctx, true, nil
}

// End ends the session with this id.
func (s *Sessions) End(id string) error {
	s.mu.Lock()
	defer s.mu.Unlock()
	key, sess := s.findLocked(id)
	if sess == nil {
		return nil
	}
	delete(s.sessions, key)
	if err := s.saveLocked(); err != nil {
		s.sessions[key] = sess
		return err
	}
	s.endLocked(key, sess)
	return nil
}

func (s *Sessions) addLocked(key [sha256.Size]byte, sess *session) {
	sess.ctx, sess.cancel = context.WithCancel(context.Background())
	sess.timer = time.AfterFunc(s.endTime(sess).Sub(s.now()), func() { s.expire(key) })
	s.sessions[key] = sess
}

// saveLocked writes the live sessions to the file. An ended session that is
// still in the file is dropped at load.
func (s *Sessions) saveLocked() error {
	if s.path == "" {
		return nil
	}
	now := s.now()
	stored := []storedSession{}
	for key, sess := range s.sessions {
		if s.endedLocked(sess, now) {
			continue
		}
		stored = append(stored, storedSession{Hash: hex.EncodeToString(key[:]), ID: sess.id, Created: sess.created, LastUsed: sess.lastUsed})
	}
	b, err := json.Marshal(stored)
	if err != nil {
		return fmt.Errorf("encode web sessions: %w", err)
	}
	tmp := s.path + ".tmp"
	if err := os.WriteFile(tmp, b, 0600); err != nil {
		return fmt.Errorf("write web sessions: %w", err)
	}
	if err := os.Rename(tmp, s.path); err != nil {
		return fmt.Errorf("install web sessions: %w", err)
	}
	s.lastSave = now
	return nil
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
	sess.timer.Reset(s.endTime(sess).Sub(now))
}

func (s *Sessions) endTime(sess *session) time.Time {
	end := sess.lastUsed.Add(s.idle)
	if last := sess.created.Add(s.maxAge); last.Before(end) {
		end = last
	}
	return end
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
