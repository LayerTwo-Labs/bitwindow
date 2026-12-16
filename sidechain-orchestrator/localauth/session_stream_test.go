package localauth_test

import (
	"bufio"
	"context"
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
	id, ok := sessions.Use(token)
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
	streamEnds(t, sessions, sessions.End)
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
	require.NoError(t, os.Mkdir(filepath.Join(dir, ".auth.cookie"), 0o700))
	for name, guard := range map[string]localauth.Guard{
		"cookie unreadable": {Dir: dir, Sessions: localauth.NewSessions(nil), Gate: openGate},
		"wrong token":       {Dir: t.TempDir(), Sessions: localauth.NewSessions(nil), Gate: openGate},
	} {
		t.Run(name, func(t *testing.T) {
			if name == "wrong token" {
				_, err := localauth.WriteCookie(guard.Dir)
				require.NoError(t, err)
			}
			rec := httptest.NewRecorder()
			req := httptest.NewRequest(http.MethodPost, "/cusf.mainchain.v1.ValidatorService/GetChainTip", nil)
			req.Header.Set("Authorization", "Bearer wrong")
			guard.Middleware(http.NotFoundHandler()).ServeHTTP(rec, req)
			require.Equal(t, http.StatusUnauthorized, rec.Code)
			require.Equal(t, "unauthenticated", strings.TrimSpace(rec.Body.String()))
			require.NotContains(t, rec.Body.String(), dir)
		})
	}
}
