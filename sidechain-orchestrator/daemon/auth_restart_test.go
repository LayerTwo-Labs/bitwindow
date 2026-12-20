package daemon

import (
	"encoding/json"
	"net/http"
	"os"
	"strings"
	"testing"

	"github.com/stretchr/testify/require"

	pb "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/orchestrator/v1"
	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/localauth"
)

func TestRestartKeepsTheCookieAndWebSessions(t *testing.T) {
	cfg := testConfig(t)
	base := "http://" + cfg.ListenAddr
	call := func(procedure, bearer string) (int, string) {
		resp, body := do(t, http.MethodPost, base+procedure, http.Header{
			"Content-Type":  {"application/json"},
			"Authorization": {"Bearer " + bearer},
		})
		return resp.StatusCode, body
	}
	login := func(cookie string) string {
		code, body := call("/localauth.v1.AuthService/Login", cookie)
		require.Equal(t, http.StatusOK, code, body)
		var res struct{ SessionToken string }
		require.NoError(t, json.Unmarshal([]byte(body), &res))
		require.Len(t, res.SessionToken, 64)
		return res.SessionToken
	}
	stop := func(done <-chan error) {
		_, err := orchestratorClient(cfg).Shutdown(t.Context(), &pb.ShutdownRequest{})
		require.NoError(t, err)
		awaitRun(t, done)
	}

	done := startRun(t, t.Context(), cfg)
	cookie, err := localauth.ReadCookie(cfg.BitwindowDir)
	require.NoError(t, err)
	kept := login(cookie)
	ended := login(cookie)
	code, body := call("/localauth.v1.AuthService/Logout", ended)
	require.Equal(t, http.StatusOK, code, body)
	stop(done)

	stored, err := os.ReadFile(localauth.SessionsPath(cfg.BitwindowDir, "drivechaind"))
	require.NoError(t, err)
	for _, secret := range []string{cookie, kept, ended} {
		require.False(t, strings.Contains(string(stored), secret), "the sessions file holds a raw secret")
	}

	done = startRun(t, t.Context(), cfg)
	again, err := localauth.ReadCookie(cfg.BitwindowDir)
	require.NoError(t, err)
	require.Equal(t, cookie, again)
	code, body = call("/orchestrator.v1.OrchestratorService/ListBinaries", kept)
	require.Equal(t, http.StatusOK, code, body)
	code, _ = call("/orchestrator.v1.OrchestratorService/ListBinaries", ended)
	require.Equal(t, http.StatusUnauthorized, code)
	stop(done)
}
