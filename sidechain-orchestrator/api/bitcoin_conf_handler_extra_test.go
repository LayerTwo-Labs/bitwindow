package api

import (
	"context"
	"io"
	"os"
	"path/filepath"
	"testing"

	"connectrpc.com/connect/v2"
	"github.com/rs/zerolog"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	orchestrator "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator"
	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/config"
	pb "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/orchestrator/v1"
	walletpb "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/walletmanager/v1"
	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/wallet"
)

// TestGetBitcoinConfig_ReturnsRpcCredentials guards a contract bitwindowd
// depends on: after drivechaind becomes the owner of bitcoin.conf, every
// other process (bitwindowd, sidechain frontends) reads the bitcoind RPC
// credentials over gRPC instead of parsing the conf themselves. If
// rpc_user / rpc_password ever stop flowing in the GetBitcoinConfig
// response, every dependent reverts to silent auth failures with no
// obvious sign of why.
func TestGetBitcoinConfig_ReturnsRpcCredentials(t *testing.T) {
	bitwindowDir := t.TempDir()

	// Seed a bitwindow-bitcoin.conf with credentials in the [signet]
	// section the orch loader expects.
	confPath := filepath.Join(bitwindowDir, "bitwindow-bitcoin.conf")
	confContent := `chain=signet
[signet]
rpcuser=trusty
rpcpassword=hunter2
rpcport=18443
`
	require.NoError(t, os.WriteFile(confPath, []byte(confContent), 0o644))

	orch := orchestrator.New(t.TempDir(), "signet", bitwindowDir, []orchestrator.BinaryConfig{}, zerolog.New(io.Discard))
	require.NotNil(t, orch.BitcoinConf, "BitcoinConfManager must be initialised; without it the handler returns FailedPrecondition")

	h := NewBitcoinConfHandler(orch)
	resp, err := h.GetBitcoinConfig(context.Background(), &pb.GetBitcoinConfigRequest{})
	require.NoError(t, err)
	require.NotNil(t, resp)

	assert.Equal(t, "trusty", resp.RpcUser, "rpc_user must propagate from bitwindow-bitcoin.conf — bitwindowd's btc-buf proxy needs it")
	assert.Equal(t, "hunter2", resp.RpcPassword, "rpc_password must propagate")
	assert.Equal(t, "signet", resp.Network)
	assert.NotEmpty(t, resp.ConfigContent, "config_content must be non-empty so the conf editor UI has something to render")
	assert.Equal(t, config.EsploraURLForNetwork(config.NetworkSignet), resp.EsploraUrl)
}

// TestSetBitcoinConfigNetwork_RejectsEmpty closes the trivial-but-easy-to-
// regress contract: an empty Network string must return InvalidArgument
// instead of accidentally triggering a swap to the zero-value network.
func TestSetBitcoinConfigNetwork_RejectsEmpty(t *testing.T) {
	orch := orchestrator.New(t.TempDir(), "signet", t.TempDir(), []orchestrator.BinaryConfig{}, zerolog.New(io.Discard))
	require.NotNil(t, orch.BitcoinConf)
	h := NewBitcoinConfHandler(orch)

	_, err := h.SetBitcoinConfigNetwork(context.Background(), &pb.SetBitcoinConfigNetworkRequest{Network: ""})
	require.Error(t, err)
	assert.Equal(t, connect.CodeInvalidArgument, connect.CodeOf(err), "empty network must be rejected as InvalidArgument; %v", err)
}

// TestSetBitcoinConfigNetwork_NoConfManager — when BitcoinConf isn't
// initialised, the handler must fail loud (FailedPrecondition) instead
// of dereferencing nil. Catches a regression where a future refactor
// might make BitcoinConf optional and forget to nil-check this path.
func TestSetBitcoinConfigNetwork_NoConfManager(t *testing.T) {
	// Build an orch but null out BitcoinConf to simulate the failure mode.
	orch := orchestrator.New(t.TempDir(), "signet", t.TempDir(), []orchestrator.BinaryConfig{}, zerolog.New(io.Discard))
	orch.BitcoinConf = nil
	h := NewBitcoinConfHandler(orch)

	_, err := h.SetBitcoinConfigNetwork(context.Background(), &pb.SetBitcoinConfigNetworkRequest{Network: "regtest"})
	require.Error(t, err)
	assert.Equal(t, connect.CodeFailedPrecondition, connect.CodeOf(err))
}

// On a cookie-authenticated install the conf sets no rpcuser/rpcpassword, but
// consumers (the btc-buf proxy) use these fields to authenticate
// — so they must carry the cookie pair, not be empty.
func TestGetBitcoinConfigReportsCookieCredentials(t *testing.T) {
	bitwindowDir := t.TempDir()
	// Seed a datadir so the cookie resolves under a temp dir; without it
	// GetRPCCookiePath falls back to the real ~/.bitcoin and the test would
	// overwrite a live cookie.
	datadir := t.TempDir()
	confPath := filepath.Join(bitwindowDir, "bitwindow-bitcoin.conf")
	confContent := "chain=signet\n[signet]\ndatadir=" + datadir + "\nrpcport=18443\n"
	require.NoError(t, os.WriteFile(confPath, []byte(confContent), 0o644))

	orch := orchestrator.New(t.TempDir(), "signet", bitwindowDir, []orchestrator.BinaryConfig{}, zerolog.New(io.Discard))
	require.NotNil(t, orch.BitcoinConf)
	require.Equal(t, datadir, orch.BitcoinConf.DetectedDataDir, "datadir must load from the conf, else the cookie hits ~/.bitcoin")

	cookie := orch.BitcoinConf.GetRPCCookiePath()
	require.NoError(t, os.MkdirAll(filepath.Dir(cookie), 0o755))
	require.NoError(t, os.WriteFile(cookie, []byte("__cookie__:s3cret"), 0o600))
	t.Cleanup(func() { _ = os.Remove(cookie) })

	resp, err := NewBitcoinConfHandler(orch).GetBitcoinConfig(context.Background(), &pb.GetBitcoinConfigRequest{})
	require.NoError(t, err)
	assert.Equal(t, "__cookie__", resp.RpcUser)
	assert.Equal(t, "s3cret", resp.RpcPassword)
}

func TestDataDirSettersRefuseAnUncleanPath(t *testing.T) {
	ctx := context.Background()
	orch := orchestrator.New(t.TempDir(), "signet", t.TempDir(), []orchestrator.BinaryConfig{}, zerolog.New(io.Discard))
	bad := t.TempDir() + "\nblocknotify=touch /tmp/x"

	_, err := NewBitcoinConfHandler(orch).SetBitcoinConfigDataDir(ctx, &pb.SetBitcoinConfigDataDirRequest{Network: "signet", DataDir: bad})
	require.Equal(t, connect.CodeInvalidArgument, connect.CodeOf(err))

	svc := wallet.NewService(t.TempDir(), zerolog.Nop())
	require.NoError(t, svc.Init())
	t.Cleanup(svc.Close)
	h := NewWalletHandler(svc)
	h.SetOrchestrator(orch)
	_, err = h.SwitchWallet(ctx, &walletpb.SwitchWalletRequest{DataDir: bad})
	require.Equal(t, connect.CodeInvalidArgument, connect.CodeOf(err))
	_, err = h.SwitchWallet(ctx, &walletpb.SwitchWalletRequest{DataDir: "relative/dir"})
	require.Equal(t, connect.CodeInvalidArgument, connect.CodeOf(err))

	conf, err := os.ReadFile(filepath.Join(orch.BitcoinConf.BitwindowDir, "bitwindow-bitcoin.conf"))
	if err == nil {
		require.NotContains(t, string(conf), "blocknotify")
	}
}

func TestSetBitcoinConfigNetworkRefusesAnUncleanDataDir(t *testing.T) {
	orch := orchestrator.New(t.TempDir(), "signet", t.TempDir(), []orchestrator.BinaryConfig{}, zerolog.New(io.Discard))
	h := NewBitcoinConfHandler(orch)
	for _, dir := range []string{t.TempDir() + "\nblocknotify=touch /tmp/x", "relative/dir", t.TempDir() + "/../x"} {
		_, err := h.SetBitcoinConfigNetwork(context.Background(), &pb.SetBitcoinConfigNetworkRequest{Network: "regtest", DataDir: dir})
		require.Equal(t, connect.CodeInvalidArgument, connect.CodeOf(err), dir)
	}
}
