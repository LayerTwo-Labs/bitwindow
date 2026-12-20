package localauth

import (
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"testing"
	"time"
)

func TestKeepCookieKeepsAValidCookie(t *testing.T) {
	dir := t.TempDir()
	first, err := KeepCookie(dir)
	if err != nil {
		t.Fatal(err)
	}
	if !validToken(first) {
		t.Fatalf("a missing cookie gave %q", first)
	}
	second, err := KeepCookie(dir)
	if err != nil {
		t.Fatal(err)
	}
	if second != first {
		t.Fatalf("the token changed: %q -> %q", first, second)
	}
}

func TestKeepCookieReplacesABadCookie(t *testing.T) {
	cases := map[string]func(t *testing.T, path string){
		"short":    func(t *testing.T, path string) { write(t, path, "abcd", 0o600) },
		"not hex":  func(t *testing.T, path string) { write(t, path, strings.Repeat("z", 64), 0o600) },
		"upper":    func(t *testing.T, path string) { write(t, path, strings.Repeat("A", 64), 0o600) },
		"empty":    func(t *testing.T, path string) { write(t, path, "", 0o600) },
		"readable": func(t *testing.T, path string) { write(t, path, strings.Repeat("a", 64), 0o644) },
		"symlink": func(t *testing.T, path string) {
			target := filepath.Join(t.TempDir(), "other")
			write(t, target, strings.Repeat("a", 64), 0o600)
			if err := os.Symlink(target, path); err != nil {
				t.Fatal(err)
			}
		},
	}
	for name, setup := range cases {
		t.Run(name, func(t *testing.T) {
			if runtime.GOOS == "windows" && (name == "readable" || name == "symlink") {
				t.Skip("no Unix modes on Windows")
			}
			dir := t.TempDir()
			setup(t, CookiePath(dir))
			token, err := KeepCookie(dir)
			if err != nil {
				t.Fatal(err)
			}
			if !validToken(token) || token == strings.Repeat("a", 64) {
				t.Fatalf("kept a bad cookie: %q", token)
			}
			if got, _ := ReadCookie(dir); got != token {
				t.Fatalf("file holds %q, want %q", got, token)
			}
		})
	}
}

func write(t *testing.T, path, text string, mode os.FileMode) {
	t.Helper()
	if err := os.WriteFile(path, []byte(text), mode); err != nil {
		t.Fatal(err)
	}
	if err := os.Chmod(path, mode); err != nil {
		t.Fatal(err)
	}
}

func loadTestSessions(t *testing.T, path string, c *clock) *Sessions {
	t.Helper()
	s, err := LoadSessions(path, c.now)
	if err != nil {
		t.Fatal(err)
	}
	return s
}

func TestSessionsLiveAcrossARestart(t *testing.T) {
	path := SessionsPath(t.TempDir(), "test")
	c := &clock{t: time.Unix(1_700_000_000, 0)}
	s := loadTestSessions(t, path, c)
	kept, err := s.Login()
	if err != nil {
		t.Fatal(err)
	}
	ended, err := s.Login()
	if err != nil {
		t.Fatal(err)
	}
	id, _ := use(t, s, ended)
	if err := s.End(id); err != nil {
		t.Fatal(err)
	}
	c.t = c.t.Add(SessionIdleTimeout - time.Minute)
	keptID, _ := use(t, s, kept)

	b, err := os.ReadFile(path)
	if err != nil {
		t.Fatal(err)
	}
	if strings.Contains(string(b), kept) || strings.Contains(string(b), ended) {
		t.Fatal("the sessions file holds a raw token")
	}
	if info, err := os.Stat(path); err != nil {
		t.Fatal(err)
	} else if runtime.GOOS != "windows" && info.Mode().Perm() != 0o600 {
		t.Fatalf("sessions file mode %v", info.Mode().Perm())
	}

	c.t = c.t.Add(SessionIdleTimeout - time.Minute)
	s = loadTestSessions(t, path, c)
	if got, ok := use(t, s, kept); !ok || got != keptID {
		t.Fatalf("session after a restart: id %q live %v, want %q", got, ok, keptID)
	}
	if _, ok := use(t, s, ended); ok {
		t.Fatal("a signed-out session is live after a restart")
	}
}

func TestSessionsLimitsHoldAcrossARestart(t *testing.T) {
	path := SessionsPath(t.TempDir(), "test")
	c := &clock{t: time.Unix(1_700_000_000, 0)}
	s := loadTestSessions(t, path, c)
	idle, _ := s.Login()
	old, _ := s.Login()
	for range 2*SessionMaxAge/SessionIdleTimeout - 1 {
		c.t = c.t.Add(SessionIdleTimeout / 2)
		use(t, s, old)
	}

	c.t = c.t.Add(SessionIdleTimeout / 2)
	s = loadTestSessions(t, path, c)
	if _, ok := use(t, s, idle); ok {
		t.Fatal("an idle session is live after a restart")
	}
	if _, ok := use(t, s, old); ok {
		t.Fatal("a session past the max age is live after a restart")
	}
}

func TestLoadSessionsIgnoresAForeignFile(t *testing.T) {
	if runtime.GOOS == "windows" {
		t.Skip("no Unix modes on Windows")
	}
	path := SessionsPath(t.TempDir(), "test")
	c := &clock{t: time.Unix(1_700_000_000, 0)}
	token, err := loadTestSessions(t, path, c).Login()
	if err != nil {
		t.Fatal(err)
	}
	if err := os.Chmod(path, 0o644); err != nil {
		t.Fatal(err)
	}
	if _, ok := use(t, loadTestSessions(t, path, c), token); ok {
		t.Fatal("a session from a 0644 file is live")
	}
}

func TestEndKeepsTheSessionWhenTheSaveFails(t *testing.T) {
	if runtime.GOOS == "windows" {
		t.Skip("no Unix modes on Windows")
	}
	dir := t.TempDir()
	path := SessionsPath(dir, "test")
	c := &clock{t: time.Unix(1_700_000_000, 0)}
	s := loadTestSessions(t, path, c)
	token, err := s.Login()
	if err != nil {
		t.Fatal(err)
	}
	id, _ := use(t, s, token)
	if err := os.Chmod(dir, 0o500); err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { _ = os.Chmod(dir, 0o700) })
	if err := s.End(id); err == nil {
		t.Fatal("End gave no error for a failed save")
	}
	if _, ok := use(t, s, token); !ok {
		t.Fatal("a session that failed to end is not live")
	}
	if err := os.Chmod(dir, 0o700); err != nil {
		t.Fatal(err)
	}
	if err := s.End(id); err != nil {
		t.Fatal(err)
	}
	if _, ok := use(t, loadTestSessions(t, path, c), token); ok {
		t.Fatal("a signed-out session is live after a restart")
	}
}
