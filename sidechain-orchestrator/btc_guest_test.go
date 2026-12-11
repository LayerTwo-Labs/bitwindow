package orchestrator

import (
	"path/filepath"
	"testing"

	"connectrpc.com/connect/v2"
	"github.com/rs/zerolog"
	"github.com/stretchr/testify/require"

	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/btcguest"
	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/config"
	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/instance"
)

func guestOrchestrator(t *testing.T, network config.Network) *Orchestrator {
	t.Helper()
	useTempHome(t)
	t.Setenv(instance.PortOffsetEnv, "1000")
	t.Setenv(btcguest.BinEnv, "/opt/bitcoin/bitcoind")
	t.Setenv(btcguest.CoinShiftBinEnv, "/opt/coinshift/coinshift_app")
	confs := map[string]*config.SidechainConfManager{}
	for _, name := range []string{"coinshift", "thunder"} {
		spec, ok := config.KnownSidechainSpecs[name]
		require.True(t, ok, name)
		confs[name] = &config.SidechainConfManager{
			Spec:        spec,
			Config:      &config.GenericAppConfig{Settings: map[string]string{"network": string(network)}},
			BitcoinConf: &config.BitcoinConfManager{Network: network},
		}
	}
	return &Orchestrator{log: zerolog.Nop(), Network: string(network), BitwindowDir: t.TempDir(), SidechainConfs: confs}
}

func TestCoinShiftBinEnvIsTheOverrideOfCoinShift(t *testing.T) {
	require.Equal(t, BinaryOverrideEnv("coinshift"), btcguest.CoinShiftBinEnv)
}

func TestCoinShiftGetsTheBtcGuestFlags(t *testing.T) {
	o := guestOrchestrator(t, config.NetworkRegtest)
	var opts StartOpts
	prepareArgs(t, o, BinaryConfig{Name: "coinshift", ChainLayer: 2}, &opts)
	cookie := filepath.Join(o.BitwindowDir, "btc-guest", "regtest", ".cookie")
	require.Contains(t, opts.TargetArgs, "--btc-rpc-url=http://127.0.0.1:19843")
	require.Contains(t, opts.TargetArgs, "--btc-rpc-cookie="+cookie)
}

func TestThunderGetsNoBtcGuestFlags(t *testing.T) {
	o := guestOrchestrator(t, config.NetworkRegtest)
	var opts StartOpts
	prepareArgs(t, o, BinaryConfig{Name: "thunder", ChainLayer: 2}, &opts)
	for _, arg := range opts.TargetArgs {
		require.NotContains(t, arg, "btc-rpc")
	}
}

func TestBtcGuestFlagsAreNotDuplicated(t *testing.T) {
	o := guestOrchestrator(t, config.NetworkRegtest)
	opts := StartOpts{TargetArgs: []string{"--btc-rpc-url=http://127.0.0.1:1"}}
	prepareArgs(t, o, BinaryConfig{Name: "coinshift", ChainLayer: 2}, &opts)
	urls := 0
	for _, arg := range opts.TargetArgs {
		if hasCLIFlag([]string{arg}, "--btc-rpc-url") {
			urls++
			require.Equal(t, "--btc-rpc-url=http://127.0.0.1:1", arg)
		}
	}
	require.Equal(t, 1, urls)
}

func TestNoBtcGuestFlagsWithoutTheGuest(t *testing.T) {
	for name, setup := range map[string]func(t *testing.T) *Orchestrator{
		"no local coinshift": func(t *testing.T) *Orchestrator {
			o := guestOrchestrator(t, config.NetworkRegtest)
			t.Setenv(btcguest.CoinShiftBinEnv, "")
			return o
		},
		"signet": func(t *testing.T) *Orchestrator { return guestOrchestrator(t, config.NetworkSignet) },
	} {
		t.Run(name, func(t *testing.T) {
			o := setup(t)
			require.Nil(t, o.BtcGuest())
			var opts StartOpts
			o.appendBtcGuestArgs(BinaryConfig{Name: "coinshift", ChainLayer: 2}, &opts)
			require.Empty(t, opts.TargetArgs)
		})
	}
}

func TestBtcGuestFollowsTheNetwork(t *testing.T) {
	o := guestOrchestrator(t, config.NetworkRegtest)
	require.NotNil(t, o.BtcGuest())
	o.setNetwork(string(config.NetworkSignet))
	require.Nil(t, o.BtcGuest())
	o.setNetwork(string(config.NetworkRegtest))
	require.NotNil(t, o.BtcGuest())
}

func TestBtcGuestControlIsRefusedDuringARegtestReset(t *testing.T) {
	o := &Orchestrator{}
	require.NoError(t, o.RefuseWhileRegtestReset())
	o.regtestResetting.Store(true)
	require.Equal(t, connect.CodeFailedPrecondition, connect.CodeOf(o.RefuseWhileRegtestReset()))
}
