package localauth_test

import (
	"bufio"
	"context"
	"errors"
	"io"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"

	connectv1 "connectrpc.com/connect"
	"connectrpc.com/connect/v2"
	"connectrpc.com/connect/v2/connecthttp"
	"github.com/stretchr/testify/require"
	"google.golang.org/protobuf/types/known/emptypb"
	"google.golang.org/protobuf/types/known/wrapperspb"

	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/localauth"
)

const tickProcedure = "/localauth.test.v2.EchoService/Ticks"

func openGate(context.Context, string, func(string) string) *connectv1.Error { return nil }

func tickServer(t *testing.T, guard localauth.Guard) *httptest.Server {
	t.Helper()
	server := connect.NewServer(guard.ServerInterceptor())
	server.Register(connect.Method{
		Spec: connect.Spec{Procedure: tickProcedure, StreamType: connect.StreamTypeServer},
		Handler: func(ctx context.Context, _ connect.Spec, stream connect.ServerStream) error {
			if err := stream.Receive(new(wrapperspb.StringValue)); err != nil {
				return err
			}
			for {
				if err := stream.Send(wrapperspb.String("tick")); err != nil {
					return err
				}
				select {
				case <-ctx.Done():
					return ctx.Err()
				case <-time.After(20 * time.Millisecond):
				}
			}
		},
	})
	mux := http.NewServeMux()
	connecthttp.Mount(mux, server, connecthttp.WithReadMaxBytes(0))
	mux.Handle("/raw", guard.Middleware(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		for {
			if _, err := io.WriteString(w, "tick\n"); err != nil {
				return
			}
			w.(http.Flusher).Flush()
			select {
			case <-r.Context().Done():
				return
			case <-time.After(20 * time.Millisecond):
			}
		}
	})))
	httpServer := httptest.NewUnstartedServer(mux)
	httpServer.EnableHTTP2 = true
	httpServer.StartTLS()
	t.Cleanup(httpServer.Close)
	return httpServer
}

func newSession(t *testing.T, sessions *localauth.Sessions) (string, string) {
	t.Helper()
	token, err := sessions.Login()
	require.NoError(t, err)
	id, ok, err := sessions.Use(token)
	require.NoError(t, err)
	require.True(t, ok)
	return token, id
}

// streamEnds reads the Connect stream and the raw stream, calls end, and
// makes sure both stop within one second.
func streamEnds(t *testing.T, sessions *localauth.Sessions, end func(id string)) {
	t.Helper()
	server := tickServer(t, localauth.Guard{Dir: t.TempDir(), Sessions: sessions, Gate: openGate})
	token, id := newSession(t, sessions)

	client := connect.NewClient(
		connecthttp.NewTransport(server.Client(), server.URL, connecthttp.WithReadMaxBytes(0)),
		localauth.ClientInterceptor(""),
	)
	ctx, _ := connect.NewClientContext(localauth.WithToken(t.Context(), token))
	stream, err := client.CallServerStream(ctx, connect.Spec{Procedure: tickProcedure, StreamType: connect.StreamTypeServer}, wrapperspb.String("go"))
	require.NoError(t, err)
	t.Cleanup(func() { _ = stream.Close() })
	require.NoError(t, stream.Receive(new(wrapperspb.StringValue)))

	req, err := http.NewRequestWithContext(t.Context(), http.MethodGet, server.URL+"/raw", nil)
	require.NoError(t, err)
	req.Header.Set("Authorization", "Bearer "+token)
	res, err := server.Client().Do(req)
	require.NoError(t, err)
	t.Cleanup(func() { _ = res.Body.Close() })
	require.Equal(t, http.StatusOK, res.StatusCode)
	lines := bufio.NewReader(res.Body)
	_, err = lines.ReadString('\n')
	require.NoError(t, err)

	end(id)
	ended := time.Now()

	for {
		if err := stream.Receive(new(wrapperspb.StringValue)); err != nil {
			require.Equal(t, connect.CodeUnauthenticated, connect.CodeOf(err))
			require.Contains(t, err.Error(), localauth.TokenRejectedMessage)
			break
		}
		require.Less(t, time.Since(ended), time.Second, "the Connect stream still sends")
	}
	for {
		if _, err := lines.ReadString('\n'); err != nil {
			break
		}
		require.Less(t, time.Since(ended), time.Second, "the raw stream still sends")
	}
	require.Less(t, time.Since(ended), time.Second)
}

func TestSessionStreamEndsAtLogout(t *testing.T) {
	sessions := localauth.NewSessions(nil)
	streamEnds(t, sessions, func(id string) { require.NoError(t, sessions.End(id)) })
}

func TestSessionStreamEndsWhenTheSessionExpires(t *testing.T) {
	sessions := localauth.NewSessionsWithLimits(nil, 400*time.Millisecond, time.Hour)
	streamEnds(t, sessions, func(string) {})
}

func TestSessionStreamEndsAtTheMaxAge(t *testing.T) {
	sessions := localauth.NewSessionsWithLimits(nil, time.Hour, 400*time.Millisecond)
	streamEnds(t, sessions, func(string) {})
}

func TestMiddlewareSendsAFixedAuthError(t *testing.T) {
	dir := t.TempDir()
	require.NoError(t, os.Mkdir(filepath.Join(dir, localauth.CookieFile), 0o700))
	cookieDir := t.TempDir()
	_, err := localauth.WriteCookie(cookieDir)
	require.NoError(t, err)
	for _, tc := range []struct {
		name  string
		guard localauth.Guard
		body  string
	}{
		{"cookie unreadable", localauth.Guard{Dir: dir, Sessions: localauth.NewSessions(nil), Gate: openGate}, "local auth is not ready"},
		{"wrong token", localauth.Guard{Dir: cookieDir, Sessions: localauth.NewSessions(nil), Gate: openGate}, localauth.TokenRejectedMessage},
	} {
		t.Run(tc.name, func(t *testing.T) {
			rec := httptest.NewRecorder()
			req := httptest.NewRequest(http.MethodPost, "/cusf.mainchain.v1.ValidatorService/GetChainTip", nil)
			req.Header.Set("Authorization", "Bearer wrong")
			tc.guard.Middleware(http.NotFoundHandler()).ServeHTTP(rec, req)
			require.Equal(t, http.StatusUnauthorized, rec.Code)
			require.Equal(t, tc.body, strings.TrimSpace(rec.Body.String()))
			require.NotContains(t, rec.Body.String(), dir)
		})
	}
}

func TestMiddlewareSendsAConnectErrorToAConnectCall(t *testing.T) {
	dir := t.TempDir()
	_, err := localauth.WriteCookie(dir)
	require.NoError(t, err)
	refuse := func(context.Context, string, func(string) string) *connectv1.Error {
		return connectv1.NewError(connectv1.CodePermissionDenied, errors.New("web sessions cannot make this call"))
	}
	sessions := localauth.NewSessions(nil)
	session, _ := newSession(t, sessions)
	guard := localauth.Guard{Dir: dir, Sessions: sessions, Gate: refuse}

	rec := httptest.NewRecorder()
	req := httptest.NewRequest(http.MethodPost, "/cusf.mainchain.v1.MiningService/GenerateToAddress", strings.NewReader(""))
	req.Header.Set("Authorization", "Bearer "+session)
	req.Header.Set("Content-Type", "application/proto")
	req.Header.Set("Connect-Protocol-Version", "1")
	guard.Middleware(http.NotFoundHandler()).ServeHTTP(rec, req)

	require.Equal(t, http.StatusForbidden, rec.Code)
	require.Equal(t, "application/json", rec.Header().Get("Content-Type"))
	require.JSONEq(t, `{"code":"permission_denied","message":"web sessions cannot make this call"}`, rec.Body.String())
}

func TestStaleTokensGetTokenInvalid(t *testing.T) {
	dir := t.TempDir()
	oldCookie, err := localauth.WriteCookie(dir)
	require.NoError(t, err)
	_, err = localauth.WriteCookie(dir)
	require.NoError(t, err)
	sessions := localauth.NewSessions(nil)
	endedSession, id := newSession(t, sessions)
	require.NoError(t, sessions.End(id))
	guard := localauth.Guard{Dir: dir, Sessions: sessions, Gate: openGate}

	v2Server := tickServer(t, guard)
	v2Client := connect.NewClient(
		connecthttp.NewTransport(v2Server.Client(), v2Server.URL, connecthttp.WithReadMaxBytes(0)),
		localauth.ClientInterceptor(""),
	)

	mux := http.NewServeMux()
	mux.Handle(testProcedure, connectv1.NewUnaryHandler(
		testProcedure,
		func(context.Context, *connectv1.Request[emptypb.Empty]) (*connectv1.Response[emptypb.Empty], error) {
			return connectv1.NewResponse(&emptypb.Empty{}), nil
		},
		connectv1.WithInterceptors(guard.Interceptor()),
	))
	mux.Handle("/raw", guard.Middleware(http.NotFoundHandler()))
	v1Server := httptest.NewServer(mux)
	t.Cleanup(v1Server.Close)

	for name, token := range map[string]string{"rotated cookie": oldCookie, "ended session": endedSession} {
		t.Run(name, func(t *testing.T) {
			ctx, _ := connect.NewClientContext(localauth.WithToken(t.Context(), token))
			stream, err := v2Client.CallServerStream(ctx, connect.Spec{Procedure: tickProcedure, StreamType: connect.StreamTypeServer}, wrapperspb.String("go"))
			require.NoError(t, err)
			err = stream.Receive(new(wrapperspb.StringValue))
			require.Equal(t, connect.CodeUnauthenticated, connect.CodeOf(err))
			var connectErr *connect.Error
			require.ErrorAs(t, err, &connectErr)
			require.Equal(t, localauth.TokenRejectedMessage, connectErr.Message())
			require.NoError(t, stream.Close())

			v1Client := connectv1.NewClient[emptypb.Empty, emptypb.Empty](http.DefaultClient, v1Server.URL+testProcedure)
			req := connectv1.NewRequest(&emptypb.Empty{})
			req.Header().Set("Authorization", "Bearer "+token)
			_, err = v1Client.CallUnary(t.Context(), req)
			require.Equal(t, connectv1.CodeUnauthenticated, connectv1.CodeOf(err))
			var v1Err *connectv1.Error
			require.ErrorAs(t, err, &v1Err)
			require.Equal(t, localauth.TokenRejectedMessage, v1Err.Message())

			raw, err := http.NewRequestWithContext(t.Context(), http.MethodPost, v1Server.URL+"/raw", nil)
			require.NoError(t, err)
			raw.Header.Set("Authorization", "Bearer "+token)
			res, err := http.DefaultClient.Do(raw)
			require.NoError(t, err)
			body, err := io.ReadAll(res.Body)
			require.NoError(t, err)
			require.NoError(t, res.Body.Close())
			require.Equal(t, http.StatusUnauthorized, res.StatusCode)
			require.Equal(t, localauth.TokenRejectedMessage, strings.TrimSpace(string(body)))
		})
	}
}
