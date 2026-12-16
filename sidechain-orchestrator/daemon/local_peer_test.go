package daemon

import (
	"net"
	"net/http"
	"testing"

	"github.com/stretchr/testify/require"

	pb "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/orchestrator/v1"
)

func TestRunServesTheLocalProbesOnlyOnAPlainLoopbackListener(t *testing.T) {
	for _, tc := range []struct {
		name    string
		listen  string
		allowed []string
		served  bool
	}{
		{"loopback", "127.0.0.1", nil, true},
		{"loopback with an allowed host", "127.0.0.1", []string{"box.tail1234.ts.net"}, false},
		{"all interfaces", "0.0.0.0", nil, false},
	} {
		t.Run(tc.name, func(t *testing.T) {
			cfg := testConfig(t)
			_, port, err := net.SplitHostPort(cfg.ListenAddr)
			require.NoError(t, err)
			cfg.ListenAddr = net.JoinHostPort(tc.listen, port)
			cfg.AllowedHosts = tc.allowed
			done := startRun(t, t.Context(), cfg)

			base := "http://" + net.JoinHostPort("127.0.0.1", port)
			for _, path := range []string{"/build/runs?path=/nope", "/local-auth/challenge?nonce=n"} {
				resp, _ := do(t, http.MethodGet, base+path, nil)
				if tc.served {
					require.Equal(t, http.StatusOK, resp.StatusCode, path)
				} else {
					require.Equal(t, http.StatusNotFound, resp.StatusCode, path)
				}
			}

			_, err = orchestratorClient(cfg).Shutdown(t.Context(), &pb.ShutdownRequest{})
			require.NoError(t, err)
			awaitRun(t, done)
		})
	}
}
