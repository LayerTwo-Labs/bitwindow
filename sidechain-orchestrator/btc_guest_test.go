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
	t.Setenv(CoinShiftBTCHeadersEnv, BTCHeadersTest)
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

func coinShiftBTCSettings(t *testing.T, o *Orchestrator, s CoinShiftBTCSettings) {
	t.Helper()
	o.Settings = &SettingsStore{bitwindowDir: o.BitwindowDir, current: defaultOrchestratorSettings()}
	o.Settings.current.CoinShiftBTC = map[string]CoinShiftBTCSettings{string(config.NetworkRegtest): s}
}

func TestCoinShiftDefaultsToRealHeaders(t *testing.T) {
	o := guestOrchestrator(t, config.NetworkRegtest)
	t.Setenv(CoinShiftBTCHeadersEnv, "")
	require.Equal(t, BTCHeadersReal, o.CoinShiftBTCHeaders())
	require.Nil(t, o.BtcGuest())
	var opts StartOpts
	prepareArgs(t, o, BinaryConfig{Name: "coinshift", ChainLayer: 2}, &opts)
	require.Contains(t, opts.TargetArgs, "--btc-headers=real")
	require.Contains(t, opts.TargetArgs, "--ltc-headers=real")
}

func TestCoinShiftRealHeadersNeedNoGuest(t *testing.T) {
	for name, setup := range map[string]func(t *testing.T, o *Orchestrator){
		"setting": func(t *testing.T, o *Orchestrator) {
			t.Setenv(CoinShiftBTCHeadersEnv, "")
			coinShiftBTCSettings(t, o, CoinShiftBTCSettings{Headers: BTCHeadersReal})
		},
		"env": func(t *testing.T, o *Orchestrator) { t.Setenv(CoinShiftBTCHeadersEnv, BTCHeadersReal) },
	} {
		t.Run(name, func(t *testing.T) {
			o := guestOrchestrator(t, config.NetworkRegtest)
			setup(t, o)
			require.Equal(t, BTCHeadersReal, o.CoinShiftBTCHeaders())
			require.Nil(t, o.BtcGuest())
			require.Nil(t, regtestBtcGuest(o))
			var opts StartOpts
			prepareArgs(t, o, BinaryConfig{Name: "coinshift", ChainLayer: 2}, &opts)
			require.Contains(t, opts.TargetArgs, "--btc-headers=real")
			for _, arg := range opts.TargetArgs {
				require.NotContains(t, arg, "btc-rpc")
				require.NotContains(t, arg, "btc-esplora")
			}
		})
	}
}

func TestCoinShiftRealHeadersSources(t *testing.T) {
	o := guestOrchestrator(t, config.NetworkRegtest)
	t.Setenv(CoinShiftBTCHeadersEnv, "")
	coinShiftBTCSettings(t, o, CoinShiftBTCSettings{Headers: BTCHeadersReal, EsploraURL: "https://blockstream.info/api"})
	require.Equal(t, []string{"--btc-headers=real", "--btc-esplora-url=https://blockstream.info/api"}, o.coinShiftBTCArgs())
	coinShiftBTCSettings(t, o, CoinShiftBTCSettings{
		Headers: BTCHeadersReal, EsploraURL: "https://blockstream.info/api",
		RPCURL: "http://127.0.0.1:8332", RPCCookie: "/btc/.cookie",
	})
	require.Equal(t, []string{"--btc-headers=real", "--btc-rpc-url=http://127.0.0.1:8332", "--btc-rpc-cookie=/btc/.cookie"}, o.coinShiftBTCArgs())
	// the env wins over the setting
	t.Setenv(CoinShiftBTCHeadersEnv, BTCHeadersTest)
	require.Equal(t, BTCHeadersTest, o.CoinShiftBTCHeaders())
	require.NotNil(t, o.BtcGuest())
}

func TestCoinShiftBTCSettingsRoundTrip(t *testing.T) {
	dir := t.TempDir()
	s := defaultOrchestratorSettings()
	s.CoinShiftBTC = map[string]CoinShiftBTCSettings{"regtest": {Headers: BTCHeadersReal}}
	require.NoError(t, SaveSettings(dir, s))
	loaded, err := LoadSettings(dir)
	require.NoError(t, err)
	require.Equal(t, BTCHeadersReal, loaded.CoinShiftBTC["regtest"].Headers)
}

func coinShiftLTCSettings(t *testing.T, o *Orchestrator, s CoinShiftLTCSettings) {
	t.Helper()
	if o.Settings == nil {
		o.Settings = &SettingsStore{bitwindowDir: o.BitwindowDir, current: defaultOrchestratorSettings()}
	}
	o.Settings.current.CoinShiftLTC = map[string]CoinShiftLTCSettings{string(config.NetworkRegtest): s}
}

func TestCoinShiftLTCHeadersAreTheirOwnMode(t *testing.T) {
	o := guestOrchestrator(t, config.NetworkRegtest)
	require.Equal(t, BTCHeadersReal, o.CoinShiftLTCHeaders())
	var opts StartOpts
	prepareArgs(t, o, BinaryConfig{Name: "coinshift", ChainLayer: 2}, &opts)
	require.Contains(t, opts.TargetArgs, "--ltc-headers=real")
	require.Contains(t, opts.TargetArgs, "--btc-headers=test")
	coinShiftLTCSettings(t, o, CoinShiftLTCSettings{Headers: BTCHeadersTest})
	require.Equal(t, []string{"--ltc-headers=test"}, o.coinShiftLTCArgs())
}

func TestCoinShiftRealLTCHeadersSources(t *testing.T) {
	o := guestOrchestrator(t, config.NetworkRegtest)
	coinShiftLTCSettings(t, o, CoinShiftLTCSettings{Headers: BTCHeadersReal})
	require.Equal(t, []string{"--ltc-headers=real"}, o.coinShiftLTCArgs())
	// real LTC leaves BTC in test mode, with its guest
	require.Equal(t, BTCHeadersTest, o.CoinShiftBTCHeaders())
	require.NotNil(t, o.BtcGuest())
	coinShiftLTCSettings(t, o, CoinShiftLTCSettings{Headers: BTCHeadersReal, EsploraURL: "https://litecoinspace.org/api"})
	require.Equal(t, []string{"--ltc-headers=real", "--ltc-esplora-url=https://litecoinspace.org/api"}, o.coinShiftLTCArgs())
	coinShiftLTCSettings(t, o, CoinShiftLTCSettings{
		Headers: BTCHeadersReal, RPCURL: "http://127.0.0.1:9332", RPCCookie: "/ltc/.cookie",
	})
	require.Equal(t, []string{"--ltc-headers=real", "--ltc-rpc-url=http://127.0.0.1:9332", "--ltc-rpc-cookie=/ltc/.cookie"}, o.coinShiftLTCArgs())
	// the env wins over the setting
	t.Setenv(CoinShiftLTCHeadersEnv, BTCHeadersTest)
	require.Equal(t, []string{"--ltc-headers=test"}, o.coinShiftLTCArgs())
}

func TestNoLTCFlagsOffRegtestOrWithoutTheLocalBuild(t *testing.T) {
	o := guestOrchestrator(t, config.NetworkSignet)
	require.Empty(t, o.coinShiftLTCArgs())
	o = guestOrchestrator(t, config.NetworkRegtest)
	t.Setenv(btcguest.CoinShiftBinEnv, "")
	require.Empty(t, o.coinShiftLTCArgs())
	var opts StartOpts
	prepareArgs(t, o, BinaryConfig{Name: "thunder", ChainLayer: 2}, &opts)
	for _, arg := range opts.TargetArgs {
		require.NotContains(t, arg, "ltc-")
	}
}

func TestCoinShiftLTCSettingsRoundTrip(t *testing.T) {
	dir := t.TempDir()
	s := defaultOrchestratorSettings()
	s.CoinShiftLTC = map[string]CoinShiftLTCSettings{"regtest": {Headers: BTCHeadersReal}}
	require.NoError(t, SaveSettings(dir, s))
	loaded, err := LoadSettings(dir)
	require.NoError(t, err)
	require.Equal(t, BTCHeadersReal, loaded.CoinShiftLTC["regtest"].Headers)
}

func coinShiftBCHSettings(t *testing.T, o *Orchestrator, s CoinShiftBCHSettings) {
	t.Helper()
	if o.Settings == nil {
		o.Settings = &SettingsStore{bitwindowDir: o.BitwindowDir, current: defaultOrchestratorSettings()}
	}
	o.Settings.current.CoinShiftBCH = map[string]CoinShiftBCHSettings{string(config.NetworkRegtest): s}
}

func TestCoinShiftBCHHeadersAreTheirOwnMode(t *testing.T) {
	o := guestOrchestrator(t, config.NetworkRegtest)
	require.Equal(t, BTCHeadersReal, o.CoinShiftBCHHeaders())
	var opts StartOpts
	prepareArgs(t, o, BinaryConfig{Name: "coinshift", ChainLayer: 2}, &opts)
	require.Contains(t, opts.TargetArgs, "--bch-headers=real")
	require.Contains(t, opts.TargetArgs, "--ltc-headers=real")
	require.Contains(t, opts.TargetArgs, "--btc-headers=test")
	coinShiftBCHSettings(t, o, CoinShiftBCHSettings{Headers: BTCHeadersTest})
	require.Equal(t, []string{"--bch-headers=test"}, o.coinShiftBCHArgs())
}

func TestCoinShiftRealBCHHeadersSources(t *testing.T) {
	o := guestOrchestrator(t, config.NetworkRegtest)
	coinShiftBCHSettings(t, o, CoinShiftBCHSettings{Headers: BTCHeadersReal})
	require.Equal(t, []string{"--bch-headers=real"}, o.coinShiftBCHArgs())
	coinShiftBCHSettings(t, o, CoinShiftBCHSettings{Headers: BTCHeadersReal, ElectrumURL: "ssl://bch.loping.net:50002"})
	require.Equal(t, []string{"--bch-headers=real", "--bch-electrum-url=ssl://bch.loping.net:50002"}, o.coinShiftBCHArgs())
	coinShiftBCHSettings(t, o, CoinShiftBCHSettings{
		Headers: BTCHeadersReal, RPCURL: "http://127.0.0.1:8332", RPCCookie: "/bch/.cookie",
	})
	require.Equal(t, []string{"--bch-headers=real", "--bch-rpc-url=http://127.0.0.1:8332", "--bch-rpc-cookie=/bch/.cookie"}, o.coinShiftBCHArgs())
	// the env wins over the setting
	t.Setenv(CoinShiftBCHHeadersEnv, BTCHeadersTest)
	require.Equal(t, []string{"--bch-headers=test"}, o.coinShiftBCHArgs())
}

func TestNoBCHFlagsOffRegtestOrWithoutTheLocalBuild(t *testing.T) {
	o := guestOrchestrator(t, config.NetworkSignet)
	require.Empty(t, o.coinShiftBCHArgs())
	o = guestOrchestrator(t, config.NetworkRegtest)
	t.Setenv(btcguest.CoinShiftBinEnv, "")
	require.Empty(t, o.coinShiftBCHArgs())
	var opts StartOpts
	prepareArgs(t, o, BinaryConfig{Name: "thunder", ChainLayer: 2}, &opts)
	for _, arg := range opts.TargetArgs {
		require.NotContains(t, arg, "bch-")
	}
}

func TestCoinShiftBCHSettingsRoundTrip(t *testing.T) {
	dir := t.TempDir()
	s := defaultOrchestratorSettings()
	s.CoinShiftBCH = map[string]CoinShiftBCHSettings{"regtest": {Headers: BTCHeadersTest, ElectrumURL: "ssl://x:1"}}
	require.NoError(t, SaveSettings(dir, s))
	loaded, err := LoadSettings(dir)
	require.NoError(t, err)
	require.Equal(t, CoinShiftBCHSettings{Headers: BTCHeadersTest, ElectrumURL: "ssl://x:1"}, loaded.CoinShiftBCH["regtest"])
}
