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
