package orchestrator

import (
	"testing"

	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/config"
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
