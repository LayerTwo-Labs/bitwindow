package daemon

import (
	"io"
	"net/http"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"github.com/stretchr/testify/require"

	pb "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/orchestrator/v1"
	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/localauth"
)

func webConfig(t *testing.T) Config {
	t.Helper()
	cfg := testConfig(t)
	cfg.WebDir = t.TempDir()
	cfg.BitwindowdURL = "http://localhost:30301"
	require.NoError(t, os.WriteFile(filepath.Join(cfg.WebDir, "index.html"), []byte("web index"), 0o644))
	require.NoError(t, os.WriteFile(filepath.Join(cfg.WebDir, "404.html"), []byte("web 404"), 0o644))
	return cfg
}

func do(t *testing.T, method, url string, header http.Header) (*http.Response, string) {
	t.Helper()
	req, err := http.NewRequestWithContext(t.Context(), method, url, strings.NewReader("{}"))
	require.NoError(t, err)
	for k, v := range header {
		req.Header[k] = v
	}
	resp, err := http.DefaultClient.Do(req)
	require.NoError(t, err)
	body, err := io.ReadAll(resp.Body)
	require.NoError(t, err)
	require.NoError(t, resp.Body.Close())
	return resp, string(body)
}

func requireNoCORS(t *testing.T, resp *http.Response) {
	t.Helper()
	for name := range resp.Header {
		require.False(t, strings.HasPrefix(name, "Access-Control-"), "%s on %s", name, resp.Request.URL)
	}
}

func TestRunServesTheWebUIBesideTheRPCs(t *testing.T) {
	cfg := webConfig(t)
	done := startRun(t, t.Context(), cfg)
	base := "http://" + cfg.ListenAddr

	resp, body := do(t, http.MethodGet, base+"/", nil)
	require.Equal(t, http.StatusOK, resp.StatusCode)
	require.Equal(t, "web index", body)
	require.Contains(t, resp.Header.Get("Content-Security-Policy"), "script-src 'self'")
	require.Contains(t, resp.Header.Get("Content-Security-Policy"), "connect-src 'self' http://localhost:30301;")

	resp, body = do(t, http.MethodGet, base+"/webui-config.json", nil)
	require.Equal(t, http.StatusOK, resp.StatusCode)
	require.JSONEq(t, `{"bitwindowdUrl":"http://localhost:30301"}`, body)

	resp, body = do(t, http.MethodGet, base+"/nope", nil)
	require.Equal(t, http.StatusNotFound, resp.StatusCode)
	require.Equal(t, "web 404", body)

	_, err := orchestratorClient(cfg).ListBinaries(t.Context(), &pb.ListBinariesRequest{})
	require.NoError(t, err, "the web UI must not shadow a Connect route")

	resp, body = do(t, http.MethodGet, base+"/local-auth/challenge?nonce=n", nil)
	require.Equal(t, http.StatusOK, resp.StatusCode)
	token, err := localauth.ReadCookie(cfg.BitwindowDir)
	require.NoError(t, err)
	require.Equal(t, localauth.ChallengeResponse(token, "n"), body)

	rpcURL := base + "/orchestrator.v1.OrchestratorService/ListBinaries"
	json := http.Header{"Content-Type": {"application/json"}}
	resp, _ = do(t, http.MethodPost, rpcURL, json)
	require.Equal(t, http.StatusUnauthorized, resp.StatusCode, "an RPC without the token")

	json.Set("Authorization", "Bearer "+strings.Repeat("0", 64))
	resp, _ = do(t, http.MethodPost, rpcURL, json)
	require.Equal(t, http.StatusUnauthorized, resp.StatusCode, "an RPC with a wrong token")

	json.Set("Authorization", "Bearer "+token)
	resp, _ = do(t, http.MethodPost, rpcURL, json)
	require.Equal(t, http.StatusOK, resp.StatusCode)

	_, err = orchestratorClient(cfg).Shutdown(t.Context(), &pb.ShutdownRequest{})
	require.NoError(t, err)
	awaitRun(t, done)
}

func TestRunSendsNoCORSHeaders(t *testing.T) {
	cfg := webConfig(t)
	done := startRun(t, t.Context(), cfg)
	base := "http://" + cfg.ListenAddr
	token, err := localauth.ReadCookie(cfg.BitwindowDir)
	require.NoError(t, err)
	rpcURL := base + "/orchestrator.v1.OrchestratorService/ListBinaries"

	preflight := http.Header{
		"Origin":                         {"https://evil.example"},
		"Access-Control-Request-Method":  {"POST"},
		"Access-Control-Request-Headers": {"authorization,content-type"},
	}
	resp, _ := do(t, http.MethodOptions, rpcURL, preflight)
	requireNoCORS(t, resp)
	resp, _ = do(t, http.MethodOptions, base+"/", preflight)
	requireNoCORS(t, resp)

	cross := http.Header{
		"Origin":        {"https://evil.example"},
		"Content-Type":  {"application/json"},
		"Authorization": {"Bearer " + token},
	}
	resp, _ = do(t, http.MethodPost, rpcURL, cross)
	requireNoCORS(t, resp)
	resp, _ = do(t, http.MethodGet, base+"/", cross)
	requireNoCORS(t, resp)

	_, err = orchestratorClient(cfg).Shutdown(t.Context(), &pb.ShutdownRequest{})
	require.NoError(t, err)
	awaitRun(t, done)
}

func TestRunRefusesAWebDirWithoutTheIndex(t *testing.T) {
	cfg := testConfig(t)
	cfg.WebDir = t.TempDir()
	cfg.BitwindowdURL = "http://localhost:30301"
	require.ErrorContains(t, Run(t.Context(), cfg), "index.html")
}
