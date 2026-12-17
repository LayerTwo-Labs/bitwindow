package localauth

import (
	"context"
	"net/http"
	"testing"
	"time"

	"connectrpc.com/connect"
	connectv2 "connectrpc.com/connect/v2"

	pb "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/localauth/v1"
)

type clock struct{ t time.Time }

func (c *clock) now() time.Time { return c.t }

func newTestSessions() (*Sessions, *clock) {
	c := &clock{t: time.Unix(1_700_000_000, 0)}
	return NewSessions(c.now), c
}

func TestSessionLogin(t *testing.T) {
	s, _ := newTestSessions()
	a, err := s.Login()
	if err != nil {
		t.Fatal(err)
	}
	b, err := s.Login()
	if err != nil {
		t.Fatal(err)
	}
	if len(a) != 64 || a == b {
		t.Fatalf("tokens %q %q: want two different 32-byte hex tokens", a, b)
	}
	idA, ok := s.Use(a)
	if !ok {
		t.Fatal("a new token is not live")
	}
	if idB, _ := s.Use(b); idA == idB {
		t.Fatal("two sessions share an id")
	}
	if _, ok := s.Use("not-a-token"); ok {
		t.Fatal("an unknown token is live")
	}
}

func TestSessionEndsWhenIdle(t *testing.T) {
	s, c := newTestSessions()
	token, _ := s.Login()
	c.t = c.t.Add(SessionIdleTimeout - time.Second)
	if _, ok := s.Use(token); !ok {
		t.Fatal("session ended before the idle timeout")
	}
	c.t = c.t.Add(SessionIdleTimeout)
	if _, ok := s.Use(token); ok {
		t.Fatal("session is live after the idle timeout")
	}
}

func TestSessionEndsAtMaxAge(t *testing.T) {
	s, c := newTestSessions()
	token, _ := s.Login()
	for c.t.Add(SessionIdleTimeout/2).Sub(time.Unix(1_700_000_000, 0)) < SessionMaxAge {
		c.t = c.t.Add(SessionIdleTimeout / 2)
		if _, ok := s.Use(token); !ok {
			t.Fatalf("session ended at %s", c.t.Sub(time.Unix(1_700_000_000, 0)))
		}
	}
	c.t = time.Unix(1_700_000_000, 0).Add(SessionMaxAge)
	if _, ok := s.Use(token); ok {
		t.Fatal("session is live at the max age")
	}
}

func TestSessionEndsAfterFiveStrikes(t *testing.T) {
	s, _ := newTestSessions()
	token, _ := s.Login()
	id, _ := s.Use(token)
	for i := 1; i < 5; i++ {
		if !s.ReservePasswordCheck(id, 5) {
			t.Fatalf("check %d refused", i)
		}
		s.PasswordCheckDone(id, false, 5)
		if !s.Alive(id) {
			t.Fatalf("session ended after %d strikes", i)
		}
	}
	if !s.ReservePasswordCheck(id, 5) {
		t.Fatal("check 5 refused")
	}
	s.PasswordCheckDone(id, false, 5)
	if _, ok := s.Use(token); ok {
		t.Fatal("token is live after 5 strikes")
	}
	if s.ReservePasswordCheck(id, 5) {
		t.Fatal("an ended session got a check")
	}
}

func TestPasswordChecksInProgressCountAsStrikes(t *testing.T) {
	s, _ := newTestSessions()
	token, _ := s.Login()
	id, _ := s.Use(token)
	for i := range 5 {
		if !s.ReservePasswordCheck(id, 5) {
			t.Fatalf("check %d refused", i+1)
		}
	}
	if s.ReservePasswordCheck(id, 5) {
		t.Fatal("a 6th check started while 5 are in progress")
	}
	s.PasswordCheckDone(id, true, 5)
	if !s.ReservePasswordCheck(id, 5) {
		t.Fatal("a correct password left a strike")
	}
}

func TestLogoutEndsTheSession(t *testing.T) {
	s, _ := newTestSessions()
	svc := AuthService{Sessions: s}
	login, err := svc.Login(context.Background(), &pb.LoginRequest{})
	if err != nil {
		t.Fatal(err)
	}
	id, _ := s.Use(login.SessionToken)
	if _, err := svc.Logout(context.Background(), &pb.LogoutRequest{}); connectv2.CodeOf(err) != connectv2.CodeFailedPrecondition {
		t.Fatalf("logout with no session: got %v", err)
	}
	if _, err := svc.Logout(WithSession(context.Background(), id), &pb.LogoutRequest{}); err != nil {
		t.Fatal(err)
	}
	if _, ok := s.Use(login.SessionToken); ok {
		t.Fatal("token is live after logout")
	}
}

func TestLoginRefusedFromASession(t *testing.T) {
	s, _ := newTestSessions()
	_, err := AuthService{Sessions: s}.Login(WithSession(context.Background(), "id"), &pb.LoginRequest{})
	if connectv2.CodeOf(err) != connectv2.CodePermissionDenied {
		t.Fatalf("got %v, want PermissionDenied", err)
	}
}

func TestGuardChecksSessionCalls(t *testing.T) {
	dir := t.TempDir()
	cookie, err := WriteCookie(dir)
	if err != nil {
		t.Fatal(err)
	}
	s, _ := newTestSessions()
	token, _ := s.Login()
	var gated []string
	g := Guard{Dir: dir, Sessions: s, Gate: func(ctx context.Context, procedure string, _ func(string) string) *connect.Error {
		if _, ok := SessionFromContext(ctx); !ok {
			t.Fatal("gate got a call with no session")
		}
		gated = append(gated, procedure)
		if procedure == "/x.v1.S/Denied" {
			return connect.NewError(connect.CodePermissionDenied, nil)
		}
		return nil
	}}
	bearer := func(tok string) func(string) string {
		return http.Header{authHeader: {scheme + tok}}.Get
	}

	ctx, _, cerr := g.check(context.Background(), "/x.v1.S/Denied", bearer(cookie))
	if cerr != nil {
		t.Fatalf("cookie call: %v", cerr)
	}
	if _, ok := SessionFromContext(ctx); ok {
		t.Fatal("a cookie call is marked as a web session")
	}
	if _, _, cerr := g.check(context.Background(), "/x.v1.S/Open", bearer(token)); cerr != nil {
		t.Fatalf("session call: %v", cerr)
	}
	if _, _, cerr := g.check(context.Background(), "/x.v1.S/Denied", bearer(token)); cerr.Code() != connect.CodePermissionDenied {
		t.Fatalf("gated session call: %v", cerr)
	}
	if _, _, cerr := g.check(context.Background(), "/x.v1.S/Open", bearer("wrong")); cerr.Code() != connect.CodeUnauthenticated {
		t.Fatalf("unknown token: %v", cerr)
	}
	if len(gated) != 2 {
		t.Fatalf("gate saw %v, want only the two session calls", gated)
	}
	if _, _, cerr := (Guard{Dir: dir, Sessions: s}).check(context.Background(), "/x.v1.S/Open", bearer(token)); cerr.Code() != connect.CodePermissionDenied {
		t.Fatalf("no gate: %v", cerr)
	}
}

func TestSetupMarkIsTakenOneTime(t *testing.T) {
	s := NewSessions(nil)
	token, err := s.Login()
	if err != nil {
		t.Fatal(err)
	}
	id, _ := s.Use(token)
	if s.TakeSetup(id) {
		t.Fatal("a new session holds a setup mark")
	}
	s.MarkSetup(id)
	if !s.TakeSetup(id) {
		t.Fatal("the mark is gone before the first take")
	}
	if s.TakeSetup(id) {
		t.Fatal("the mark is there after the take")
	}
	s.MarkSetup(id)
	s.End(id)
	if s.TakeSetup(id) {
		t.Fatal("an ended session holds a mark")
	}
}
