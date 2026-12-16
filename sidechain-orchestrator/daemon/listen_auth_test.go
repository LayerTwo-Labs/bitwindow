package daemon

import (
	"testing"

	"github.com/stretchr/testify/require"
)

func TestCheckListenAuth(t *testing.T) {
	for _, tc := range []struct {
		addr      string
		localAuth bool
		ok        bool
	}{
		{"localhost:30400", false, true},
		{"127.0.0.1:30400", false, true},
		{"[::1]:30400", false, true},
		{"0.0.0.0:30400", false, false},
		{":30400", false, false},
		{"[::]:30400", false, false},
		{"100.64.0.7:30400", false, false},
		{"myhost:30400", false, false},
		{"0.0.0.0:30400", true, true},
		{"100.64.0.7:30400", true, true},
	} {
		err := checkListenAuth(tc.addr, tc.localAuth)
		if tc.ok {
			require.NoError(t, err, tc.addr)
		} else {
			require.ErrorContains(t, err, "not a loopback address", tc.addr)
		}
	}
}

func TestRunRefusesAnOpenListenerWithoutLocalAuth(t *testing.T) {
	cfg := testConfig(t)
	cfg.LocalAuth = false
	cfg.ListenAddr = "0.0.0.0:0"
	require.ErrorContains(t, Run(t.Context(), cfg), "not a loopback address")
}

func TestCheckWebListen(t *testing.T) {
	for _, tc := range []struct {
		addr      string
		webDir    string
		localAuth bool
		plaintext bool
		want      string
	}{
		{"0.0.0.0:30400", "", false, false, ""},
		{"localhost:30400", "out", true, false, ""},
		{"127.0.0.1:30400", "out", true, false, ""},
		{"[::1]:30400", "out", true, false, ""},
		{"127.0.0.1:30400", "out", false, false, "--local-auth"},
		{"0.0.0.0:30400", "out", false, true, "--local-auth"},
		{"100.64.0.7:30400", "out", true, false, "--web-plaintext"},
		{"[fd7a:115c:a1e0::1]:30400", "out", true, false, "--web-plaintext"},
		{"0.0.0.0:30400", "out", true, false, "--web-plaintext"},
		{":30400", "out", true, false, "--web-plaintext"},
		{"[::]:30400", "out", true, false, "--web-plaintext"},
		{"192.168.1.5:30400", "out", true, false, "--allowed-host"},
		{"myhost:30400", "out", true, false, "tailscale serve"},
		{"0.0.0.0:30400", "out", true, true, ""},
		{"192.168.1.5:30400", "out", true, true, ""},
	} {
		err := checkWebListen(tc.addr, tc.webDir, tc.localAuth, tc.plaintext)
		if tc.want == "" {
			require.NoError(t, err, tc.addr)
		} else {
			require.ErrorContains(t, err, tc.want, tc.addr)
		}
	}
}

func TestRunRefusesThePlainWebUIOffLoopback(t *testing.T) {
	cfg := webConfig(t)
	cfg.ListenAddr = "0.0.0.0:0"
	require.ErrorContains(t, Run(t.Context(), cfg), "--web-plaintext")
}

func TestRunRefusesTheWebUIWithoutLocalAuth(t *testing.T) {
	cfg := webConfig(t)
	cfg.LocalAuth = false
	require.ErrorContains(t, Run(t.Context(), cfg), "--web-dir needs --local-auth")
}
