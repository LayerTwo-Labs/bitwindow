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
		plaintext bool
		ok        bool
	}{
		{"0.0.0.0:30400", "", false, true},
		{"localhost:30400", "out", false, true},
		{"127.0.0.1:30400", "out", false, true},
		{"[::1]:30400", "out", false, true},
		{"100.64.0.7:30400", "out", false, true},
		{"100.127.255.254:30400", "out", false, true},
		{"[fd7a:115c:a1e0::1]:30400", "out", false, true},
		{"0.0.0.0:30400", "out", false, false},
		{":30400", "out", false, false},
		{"[::]:30400", "out", false, false},
		{"192.168.1.5:30400", "out", false, false},
		{"100.128.0.1:30400", "out", false, false},
		{"[fd7a:115c:a1e1::1]:30400", "out", false, false},
		{"myhost:30400", "out", false, false},
		{"0.0.0.0:30400", "out", true, true},
		{"192.168.1.5:30400", "out", true, true},
	} {
		err := checkWebListen(tc.addr, tc.webDir, tc.plaintext)
		if tc.ok {
			require.NoError(t, err, tc.addr)
		} else {
			require.ErrorContains(t, err, "--web-plaintext", tc.addr)
			require.ErrorContains(t, err, "Tailscale", tc.addr)
		}
	}
}

func TestRunRefusesThePlainWebUIOnTheLAN(t *testing.T) {
	cfg := webConfig(t)
	cfg.ListenAddr = "0.0.0.0:0"
	require.ErrorContains(t, Run(t.Context(), cfg), "--web-plaintext")
}
