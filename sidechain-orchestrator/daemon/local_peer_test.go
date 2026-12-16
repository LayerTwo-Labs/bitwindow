package daemon

import (
	"net"
	"net/http"
	"testing"

	"github.com/stretchr/testify/require"

	pb "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/orchestrator/v1"
)

func lanIPv4(t *testing.T) string {
	t.Helper()
	addrs, err := net.InterfaceAddrs()
	require.NoError(t, err)
	for _, a := range addrs {
		ipnet, ok := a.(*net.IPNet)
		if ok && ipnet.IP.To4() != nil && !ipnet.IP.IsLoopback() && !ipnet.IP.IsLinkLocalUnicast() {
			return ipnet.IP.String()
		}
	}
	t.Skip("no non-loopback IPv4 address")
	return ""
}

func TestRunAnswersTheLocalEndpointsOnlyOnLoopback(t *testing.T) {
	lan := lanIPv4(t)
	cfg := testConfig(t)
	_, port, err := net.SplitHostPort(cfg.ListenAddr)
	require.NoError(t, err)
	cfg.ListenAddr = net.JoinHostPort("0.0.0.0", port)
	done := startRun(t, t.Context(), cfg)

	for _, path := range []string{"/build/runs?path=/nope", "/local-auth/challenge?nonce=n"} {
		resp, _ := do(t, http.MethodGet, "http://"+net.JoinHostPort(lan, port)+path, nil)
		require.Equal(t, http.StatusForbidden, resp.StatusCode, "%s from %s", path, lan)

		resp, _ = do(t, http.MethodGet, "http://"+net.JoinHostPort("127.0.0.1", port)+path, nil)
		require.Equal(t, http.StatusOK, resp.StatusCode, "%s from loopback", path)
	}
	resp, body := do(t, http.MethodGet, "http://"+net.JoinHostPort("127.0.0.1", port)+"/build/runs?path=/nope", nil)
	require.Equal(t, http.StatusOK, resp.StatusCode)
	require.Equal(t, "no", body)

	_, err = orchestratorClient(cfg).Shutdown(t.Context(), &pb.ShutdownRequest{})
	require.NoError(t, err)
	awaitRun(t, done)
}
