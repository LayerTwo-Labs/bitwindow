package btcguest

import (
	"context"
	"net"
	"os"
	"testing"
	"time"

	"github.com/stretchr/testify/require"
)

func freePort(t *testing.T) int {
	t.Helper()
	l, err := net.Listen("tcp", "127.0.0.1:0")
	require.NoError(t, err)
	port := l.Addr().(*net.TCPAddr).Port
	require.NoError(t, l.Close())
	return port
}

// Runs a real guest when BTC_GUEST_TEST_BIN names a bitcoind.
func TestGuestIntegration(t *testing.T) {
	bin := os.Getenv("BTC_GUEST_TEST_BIN")
	if bin == "" {
		t.Skip("set BTC_GUEST_TEST_BIN to a bitcoind")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Minute)
	defer cancel()

	g := New(bin, t.TempDir(), t.TempDir())
	g.rpcPort, g.p2pPort = freePort(t), freePort(t)
	t.Cleanup(func() { _ = g.Stop(context.Background()) })

	require.NoError(t, g.Start(ctx))
	height, genesis, err := g.Info(ctx)
	require.NoError(t, err)
	require.Zero(t, height)
	require.Equal(t, "0f9188f13cb7b2c71f2a335e3a4fc328bf5beb436012afca590b1a11466e2206", genesis)

	hashes, err := g.Mine(ctx, 3)
	require.NoError(t, err)
	require.Len(t, hashes, 3)
	var header struct {
		Version int `json:"version"`
	}
	require.NoError(t, g.call(ctx, "", "getblockheader", []any{hashes[2]}, &header))
	require.Equal(t, BlockVersion, header.Version)

	old, err := g.Reorg(ctx, 1, 2)
	require.NoError(t, err)
	require.Equal(t, hashes[2], old)
	height, tip, err := g.Info(ctx)
	require.NoError(t, err)
	require.EqualValues(t, 4, height)
	require.NotEqual(t, old, tip)

	require.Error(t, g.Wipe(ctx), "a running guest is not wiped")
	require.NoError(t, g.Stop(ctx))
	require.False(t, g.Running(ctx))

	require.NoError(t, g.Start(ctx))
	height, again, err := g.Info(ctx)
	require.NoError(t, err)
	require.EqualValues(t, 4, height)
	require.Equal(t, tip, again)

	require.NoError(t, g.Stop(ctx))
	require.NoError(t, g.Wipe(ctx))
	_, err = os.Stat(g.Datadir())
	require.True(t, os.IsNotExist(err))
}
