package api

import (
	"context"
	"testing"

	"connectrpc.com/connect/v2"
	"github.com/stretchr/testify/require"

	orchestrator "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator"
	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/btcguest"
	pb "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/orchestrator/v1"
)

func guestHandler(t *testing.T, network string, bin string) *Handler {
	t.Helper()
	t.Setenv(btcguest.BinEnv, bin)
	t.Setenv(btcguest.CoinShiftBinEnv, "/opt/coinshift/coinshift_app")
	// the guest exists only in BTC test mode; real headers are the default
	t.Setenv(orchestrator.CoinShiftBTCHeadersEnv, orchestrator.BTCHeadersTest)
	return NewHandler(&orchestrator.Orchestrator{Network: network, BitwindowDir: t.TempDir()})
}

func TestBtcGuestUnconfigured(t *testing.T) {
	ctx := context.Background()
	for name, h := range map[string]func(t *testing.T) *Handler{
		"no guest binary": func(t *testing.T) *Handler { return guestHandler(t, "regtest", "") },
		"signet":          func(t *testing.T) *Handler { return guestHandler(t, "signet", "/opt/bitcoin/bitcoind") },
	} {
		t.Run(name, func(t *testing.T) {
			h := h(t)
			status, err := h.GetBtcGuest(ctx, &pb.BtcGuestRequest{})
			require.NoError(t, err)
			require.False(t, status.Configured)

			_, err = h.StartBtcGuest(ctx, &pb.BtcGuestRequest{})
			require.Equal(t, connect.CodeFailedPrecondition, connect.CodeOf(err))
			_, err = h.MineBtcGuest(ctx, &pb.BtcGuestRequest{Blocks: 1})
			require.Equal(t, connect.CodeFailedPrecondition, connect.CodeOf(err))
			_, err = h.ReorgBtcGuest(ctx, &pb.BtcGuestRequest{Depth: 1, Blocks: 2})
			require.Equal(t, connect.CodeFailedPrecondition, connect.CodeOf(err))
		})
	}
}

func TestBtcGuestConfiguredButStopped(t *testing.T) {
	h := guestHandler(t, "regtest", "/opt/bitcoin/bitcoind")
	status, err := h.GetBtcGuest(context.Background(), &pb.BtcGuestRequest{})
	require.NoError(t, err)
	require.True(t, status.Configured)
	require.False(t, status.Running)
	require.Equal(t, "http://127.0.0.1:18843", status.RpcUrl)

	// The install has no owner lock, so the handler starts nothing.
	_, err = h.StartBtcGuest(context.Background(), &pb.BtcGuestRequest{})
	require.Equal(t, connect.CodeFailedPrecondition, connect.CodeOf(err))
}
