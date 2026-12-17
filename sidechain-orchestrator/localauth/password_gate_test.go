package localauth

import (
	"context"
	"encoding/base64"
	"errors"
	"slices"
	"testing"

	"connectrpc.com/connect"
	connectv2 "connectrpc.com/connect/v2"
)

type fakeLock struct {
	encrypted bool
	stateErr  error
	password  string
	checkErr  error
	checks    int
}

func (f *fakeLock) Encrypted(context.Context) (bool, error) { return f.encrypted, f.stateErr }

func (f *fakeLock) CheckPassword(_ context.Context, password string) error {
	f.checks++
	switch {
	case f.checkErr != nil:
		return f.checkErr
	case !f.encrypted:
		return ErrNoWalletPassword
	case password != f.password:
		return ErrWrongWalletPassword
	default:
		return nil
	}
}

func passwordHeader(password string) func(string) string {
	return func(name string) string {
		if name == WalletPasswordHeader && password != "" {
			return base64.StdEncoding.EncodeToString([]byte(password))
		}
		return ""
	}
}

func sessionContext(t *testing.T, s *Sessions) (context.Context, string) {
	t.Helper()
	token, err := s.Login()
	if err != nil {
		t.Fatal(err)
	}
	id, ok := s.Use(token)
	if !ok {
		t.Fatal("a new session is not live")
	}
	return WithSession(context.Background(), id), id
}

func code(err *connect.Error) connect.Code {
	if err == nil {
		return 0
	}
	return err.Code()
}

func TestCheckWalletPasswordTakesTheRightPassword(t *testing.T) {
	s, _ := newTestSessions()
	ctx, _ := sessionContext(t, s)
	lock := &fakeLock{encrypted: true, password: "hunter2"}
	if err := s.CheckWalletPassword(ctx, lock, passwordHeader("hunter2")); err != nil {
		t.Fatalf("right password: %v", err)
	}
}

func TestCheckWalletPasswordRefusals(t *testing.T) {
	for name, tc := range map[string]struct {
		lock   *fakeLock
		header func(string) string
		want   connect.Code
		checks int
	}{
		"no wallet password": {&fakeLock{}, passwordHeader("x"), connect.CodeFailedPrecondition, 0},
		"no header":          {&fakeLock{encrypted: true, password: "p"}, passwordHeader(""), connect.CodePermissionDenied, 0},
		"bad base64":         {&fakeLock{encrypted: true, password: "p"}, func(string) string { return "%%%" }, connect.CodeInvalidArgument, 0},
		"wrong password":     {&fakeLock{encrypted: true, password: "p"}, passwordHeader("q"), connect.CodePermissionDenied, 1},
		"state unreadable":   {&fakeLock{stateErr: errors.New("down")}, passwordHeader("p"), connect.CodeUnavailable, 0},
		"check fails":        {&fakeLock{encrypted: true, checkErr: errors.New("down")}, passwordHeader("p"), connect.CodeInternal, 1},
		"password removed":   {&fakeLock{encrypted: true, checkErr: ErrNoWalletPassword}, passwordHeader("p"), connect.CodeFailedPrecondition, 1},
	} {
		t.Run(name, func(t *testing.T) {
			s, _ := newTestSessions()
			ctx, _ := sessionContext(t, s)
			if got := code(s.CheckWalletPassword(ctx, tc.lock, tc.header)); got != tc.want {
				t.Fatalf("code %v, want %v", got, tc.want)
			}
			if tc.lock.checks != tc.checks {
				t.Fatalf("%d password checks, want %d", tc.lock.checks, tc.checks)
			}
		})
	}
}

func TestWrongPasswordsEndTheSession(t *testing.T) {
	s, _ := newTestSessions()
	ctx, id := sessionContext(t, s)
	lock := &fakeLock{encrypted: true, password: "p"}
	for range PasswordStrikes - 1 {
		if got := code(s.CheckWalletPassword(ctx, lock, passwordHeader("q"))); got != connect.CodePermissionDenied {
			t.Fatalf("wrong password: code %v", got)
		}
	}
	if !s.Alive(id) {
		t.Fatal("the session ended before the last strike")
	}
	if got := code(s.CheckWalletPassword(ctx, lock, passwordHeader("q"))); got != connect.CodePermissionDenied {
		t.Fatalf("last wrong password: code %v", got)
	}
	if s.Alive(id) {
		t.Fatal("the session is live after the last strike")
	}
	checks := lock.checks
	if got := code(s.CheckWalletPassword(ctx, lock, passwordHeader("p"))); got != connect.CodePermissionDenied {
		t.Fatalf("right password after the end: code %v", got)
	}
	if lock.checks != checks {
		t.Fatal("an ended session checked a password")
	}
}

func TestAFailedCheckIsNoStrike(t *testing.T) {
	s, _ := newTestSessions()
	ctx, id := sessionContext(t, s)
	lock := &fakeLock{encrypted: true, password: "p", checkErr: errors.New("drivechaind is down")}
	for range PasswordStrikes + 1 {
		if got := code(s.CheckWalletPassword(ctx, lock, passwordHeader("p"))); got != connect.CodeInternal {
			t.Fatalf("code %v, want Internal", got)
		}
	}
	if !s.Alive(id) {
		t.Fatal("failed checks ended the session")
	}
	lock.checkErr = nil
	if err := s.CheckWalletPassword(ctx, lock, passwordHeader("p")); err != nil {
		t.Fatalf("right password: %v", err)
	}
}

func TestCheckClasses(t *testing.T) {
	specs := slices.Values([]connectv2.Spec{{Procedure: "/a.v1.A/Open"}, {Procedure: "/a.v1.A/New"}})
	known := func(p string) bool { return p == "/a.v1.A/Open" }
	if err := CheckClasses(known, specs); err == nil || err.Error() != "/a.v1.A/New has no web session class" {
		t.Fatalf("error %v", err)
	}
	all := func(string) bool { return true }
	if err := CheckClasses(all, specs); err != nil {
		t.Fatal(err)
	}
}
