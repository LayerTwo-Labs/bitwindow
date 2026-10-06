package orchestrator

import (
	"context"
	"net/http"
	"testing"

	"connectrpc.com/connect"
	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/config"
	enforcerpb "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/cusf/mainchain/v1"
	enforcerrpc "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/cusf/mainchain/v1/mainchainv1connect"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

func TestPrepareBip360pArgs(t *testing.T) {
	o := newTestOrchestrator(t)
	dir := t.TempDir()
	bc, err := config.NewBitcoinConfManager(dir, config.NetworkSignet, testLogger(t))
	require.NoError(t, err)
	ec, err := config.NewEnforcerConfManager(bc, dir, testLogger(t))
	require.NoError(t, err)
	o.BitcoinConf = bc
	o.EnforcerConf = ec

	opts := StartOpts{TargetArgs: []string{"--serve-rpc-addr=127.0.0.1:9999"}}
	o.prepareBip360pArgs(BinaryConfig{Name: bip360pName, Port: 50061}, &opts)

	assert.Contains(t, opts.TargetArgs, "--serve-grpc-addr=127.0.0.1:50061")
	// A caller's flag wins over the derived one.
	assert.Contains(t, opts.TargetArgs, "--serve-rpc-addr=127.0.0.1:9999")
	assert.NotContains(t, opts.TargetArgs, "--serve-rpc-addr=127.0.0.1:8123")
	assert.NotContains(t, opts.TargetArgs, "--enable-wallet")
	assert.Contains(t, opts.TargetArgs, "--enable-mempool")
	assert.Contains(t, opts.TargetArgs, "--enable-block-template-server")
	assert.True(t, hasCLIFlag(opts.TargetArgs, "--node-rpc-addr="))
	assert.True(t, hasCLIFlag(opts.TargetArgs, "--node-zmq-addr-sequence="))
	assert.Equal(t, "1", opts.TargetEnv["RUST_BACKTRACE"])

	other := StartOpts{}
	o.prepareBip360pArgs(BinaryConfig{Name: "thunder"}, &other)
	assert.Empty(t, other.TargetArgs)
}

func TestOrderForShutdownStopsBip360pBeforeBitcoind(t *testing.T) {
	got := orderForShutdown([]string{"bitcoind", bip360pName, "thunder", "enforcer"})
	assert.Equal(t, []string{"thunder", bip360pName, "enforcer", "bitcoind"}, got)
}

func TestBip360pEnabledDefaultsToTheActiveNetworks(t *testing.T) {
	assert.True(t, bip360pDefaultEnabled("signet"))
	assert.True(t, bip360pDefaultEnabled("regtest"))
	assert.False(t, bip360pDefaultEnabled("mainnet"))
	assert.False(t, bip360pDefaultEnabled("ecash"))

	o := newTestOrchestrator(t)
	assert.True(t, o.Bip360pEnabled(), "signet defaults on")
	assert.Nil(t, o.Settings.Bip360pEnabled())

	require.NoError(t, o.SetBip360pEnabled(context.Background(), false))
	assert.False(t, o.Bip360pEnabled())
	saved, err := LoadSettings(o.BitwindowDir)
	require.NoError(t, err)
	require.NotNil(t, saved.Bip360pEnabled)
	assert.False(t, *saved.Bip360pEnabled)

	require.NoError(t, o.SetBip360pEnabled(context.Background(), true))
	assert.True(t, o.Bip360pEnabled())
}

// fakeValidator answers GetChainTip with a fixed height.
type fakeValidator struct {
	enforcerrpc.UnimplementedValidatorServiceHandler
	height uint32
}

func (f *fakeValidator) GetChainTip(context.Context, *connect.Request[enforcerpb.GetChainTipRequest]) (*connect.Response[enforcerpb.GetChainTipResponse], error) {
	return connect.NewResponse(&enforcerpb.GetChainTipResponse{
		BlockHeaderInfo: &enforcerpb.BlockHeaderInfo{Height: f.height},
	}), nil
}

func TestGetSyncStatus_Bip360pSlot(t *testing.T) {
	o := newTestOrchestrator(t)
	o.explorerHTTPClient = &http.Client{
		Transport: roundTripperFunc(func(*http.Request) (*http.Response, error) {
			return statusResponse(http.StatusServiceUnavailable), nil
		}),
	}

	require.NoError(t, o.SetBip360pEnabled(context.Background(), false))
	out, err := o.GetSyncStatus(context.Background())
	require.NoError(t, err)
	assert.Equal(t, "disabled", out.Bip360p.Error)

	require.NoError(t, o.SetBip360pEnabled(context.Background(), true))
	out, err = o.GetSyncStatus(context.Background())
	require.NoError(t, err)
	assert.Equal(t, "not running", out.Bip360p.Error)

	path, handler := enforcerrpc.NewValidatorServiceHandler(&fakeValidator{height: 42})
	port := serveH2c(t, path, handler)
	o.configs[bip360pName] = BinaryConfig{Name: bip360pName, Port: port}
	o.monitors[bip360pName] = &ConnectionMonitor{Name: bip360pName, connected: true}
	out, err = o.GetSyncStatus(context.Background())
	require.NoError(t, err)
	assert.Equal(t, "", out.Bip360p.Error)
	assert.Equal(t, int64(42), out.Bip360p.Blocks)
}
