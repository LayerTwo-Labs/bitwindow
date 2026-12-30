package orchestrator

import (
	"context"
	"os"
	"time"

	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/btcguest"
	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/config"
)

const (
	// CoinShiftBTCHeadersEnv overrides the headers of the coinshift_btc
	// setting on the current network: "test" or "real".
	CoinShiftBTCHeadersEnv = "ORCHESTRATOR_COINSHIFT_BTC_HEADERS"
	// BTCHeadersTest is CoinShift's BTC header mode with a local regtest BTC guest.
	BTCHeadersTest = "test"
	// BTCHeadersReal is CoinShift's BTC header mode on Bitcoin mainnet headers.
	BTCHeadersReal = "real"
)

// coinShiftBTC is the coinshift_btc setting of the current network.
func (o *Orchestrator) coinShiftBTC() CoinShiftBTCSettings {
	if o.Settings == nil {
		return CoinShiftBTCSettings{}
	}
	return o.Settings.Get().CoinShiftBTC[o.CurrentNetwork()]
}

// CoinShiftBTCHeaders is CoinShift's BTC header mode on the current network:
// BTCHeadersTest or BTCHeadersReal, or "" when CoinShift gets no BTC flags
// (not regtest, or not the local CoinShift build that understands them).
func (o *Orchestrator) CoinShiftBTCHeaders() string {
	if config.Network(o.CurrentNetwork()) != config.NetworkRegtest || os.Getenv(btcguest.CoinShiftBinEnv) == "" {
		return ""
	}
	mode := o.coinShiftBTC().Headers
	if env := os.Getenv(CoinShiftBTCHeadersEnv); env != "" {
		mode = env
	}
	if mode == BTCHeadersTest {
		return BTCHeadersTest
	}
	return BTCHeadersReal
}

// btcGuestCtl is what a regtest reset does to the BTC guest.
type btcGuestCtl interface {
	Start(ctx context.Context) error
	Stop(ctx context.Context) error
	Info(ctx context.Context) (int64, string, error)
	Datadir() string
}

// RefuseWhileRegtestReset returns FAILED_PRECONDITION while a regtest reset runs.
func (o *Orchestrator) RefuseWhileRegtestReset() error { return o.refuseWhileRegtestReset() }

// BtcGuest returns the BTC guest of the current network, or nil when it has
// none. Real BTC headers need no guest.
func (o *Orchestrator) BtcGuest() *btcguest.Guest {
	if o.CoinShiftBTCHeaders() == BTCHeadersReal {
		return nil
	}
	o.btcGuestMu.Lock()
	defer o.btcGuestMu.Unlock()
	if network := o.CurrentNetwork(); !o.btcGuestBuilt || network != o.btcGuestNetwork {
		o.btcGuest, _ = btcguest.FromEnv(network, o.BitwindowDir)
		o.btcGuestNetwork, o.btcGuestBuilt = network, true
	}
	return o.btcGuest
}

// regtestBtcGuest is the guest a regtest reset stops, wipes and starts. Tests replace it.
var regtestBtcGuest = func(o *Orchestrator) btcGuestCtl {
	if g := o.BtcGuest(); g != nil {
		return g
	}
	return nil
}

// startBtcGuest starts the guest in the background when this run owns the install.
func (o *Orchestrator) startBtcGuest() {
	g := o.BtcGuest()
	if g == nil || !o.OwnsInstall() {
		return
	}
	go func() {
		ctx, cancel := context.WithTimeout(context.Background(), 2*time.Minute)
		defer cancel()
		if err := g.Start(ctx); err != nil {
			o.log.Warn().Err(err).Msg("start the BTC guest")
			return
		}
		o.log.Info().Str("rpc", g.RPCURL()).Msg("the BTC guest runs")
	}()
}

// stopBtcGuest stops the guest of the current network when this run owns the install.
func (o *Orchestrator) stopBtcGuest(ctx context.Context) {
	g := o.BtcGuest()
	if g == nil || !o.OwnsInstall() {
		return
	}
	ctx, cancel := context.WithTimeout(ctx, time.Minute)
	defer cancel()
	if err := g.Stop(ctx); err != nil {
		o.log.Warn().Err(err).Msg("stop the BTC guest")
		return
	}
	o.log.Info().Msg("stopped the BTC guest")
}

// coinShiftBTCArgs are CoinShift's BTC flags on the current network.
func (o *Orchestrator) coinShiftBTCArgs() []string {
	switch o.CoinShiftBTCHeaders() {
	case BTCHeadersReal:
		args := []string{"--btc-headers=" + BTCHeadersReal}
		s := o.coinShiftBTC()
		switch {
		case s.RPCURL != "" && s.RPCCookie != "":
			args = append(args, "--btc-rpc-url="+s.RPCURL, "--btc-rpc-cookie="+s.RPCCookie)
		case s.EsploraURL != "":
			args = append(args, "--btc-esplora-url="+s.EsploraURL)
		}
		return args
	case BTCHeadersTest:
		g := o.BtcGuest()
		if g == nil {
			return nil
		}
		return []string{"--btc-headers=" + BTCHeadersTest, "--btc-rpc-url=" + g.RPCURL(), "--btc-rpc-cookie=" + g.CookieFile()}
	}
	return nil
}

// CoinShiftLTCHeadersEnv overrides the headers of the coinshift_ltc setting
// on the current network: "test" or "real".
const CoinShiftLTCHeadersEnv = "ORCHESTRATOR_COINSHIFT_LTC_HEADERS"

// coinShiftLTC is the coinshift_ltc setting of the current network.
func (o *Orchestrator) coinShiftLTC() CoinShiftLTCSettings {
	if o.Settings == nil {
		return CoinShiftLTCSettings{}
	}
	return o.Settings.Get().CoinShiftLTC[o.CurrentNetwork()]
}

// CoinShiftLTCHeaders is CoinShift's LTC header mode on the current network,
// or "" when CoinShift gets no LTC flags.
func (o *Orchestrator) CoinShiftLTCHeaders() string {
	if config.Network(o.CurrentNetwork()) != config.NetworkRegtest || os.Getenv(btcguest.CoinShiftBinEnv) == "" {
		return ""
	}
	mode := o.coinShiftLTC().Headers
	if env := os.Getenv(CoinShiftLTCHeadersEnv); env != "" {
		mode = env
	}
	if mode == BTCHeadersTest {
		return BTCHeadersTest
	}
	return BTCHeadersReal
}

// coinShiftLTCArgs are CoinShift's LTC flags on the current network.
func (o *Orchestrator) coinShiftLTCArgs() []string {
	switch o.CoinShiftLTCHeaders() {
	case BTCHeadersReal:
		args := []string{"--ltc-headers=" + BTCHeadersReal}
		s := o.coinShiftLTC()
		switch {
		case s.RPCURL != "" && s.RPCCookie != "":
			args = append(args, "--ltc-rpc-url="+s.RPCURL, "--ltc-rpc-cookie="+s.RPCCookie)
		case s.EsploraURL != "":
			args = append(args, "--ltc-esplora-url="+s.EsploraURL)
		}
		return args
	case BTCHeadersTest:
		return []string{"--ltc-headers=" + BTCHeadersTest}
	}
	return nil
}

// CoinShiftBCHHeadersEnv overrides the headers of the coinshift_bch setting
// on the current network: "test" or "real".
const CoinShiftBCHHeadersEnv = "ORCHESTRATOR_COINSHIFT_BCH_HEADERS"

// coinShiftBCH is the coinshift_bch setting of the current network.
func (o *Orchestrator) coinShiftBCH() CoinShiftBCHSettings {
	if o.Settings == nil {
		return CoinShiftBCHSettings{}
	}
	return o.Settings.Get().CoinShiftBCH[o.CurrentNetwork()]
}

// CoinShiftBCHHeaders is CoinShift's BCH header mode on the current network,
// or "" when CoinShift gets no BCH flags.
func (o *Orchestrator) CoinShiftBCHHeaders() string {
	if config.Network(o.CurrentNetwork()) != config.NetworkRegtest || os.Getenv(btcguest.CoinShiftBinEnv) == "" {
		return ""
	}
	mode := o.coinShiftBCH().Headers
	if env := os.Getenv(CoinShiftBCHHeadersEnv); env != "" {
		mode = env
	}
	if mode == BTCHeadersTest {
		return BTCHeadersTest
	}
	return BTCHeadersReal
}

// coinShiftBCHArgs are CoinShift's BCH flags on the current network.
func (o *Orchestrator) coinShiftBCHArgs() []string {
	switch o.CoinShiftBCHHeaders() {
	case BTCHeadersReal:
		args := []string{"--bch-headers=" + BTCHeadersReal}
		s := o.coinShiftBCH()
		switch {
		case s.RPCURL != "" && s.RPCCookie != "":
			args = append(args, "--bch-rpc-url="+s.RPCURL, "--bch-rpc-cookie="+s.RPCCookie)
		case s.ElectrumURL != "":
			args = append(args, "--bch-electrum-url="+s.ElectrumURL)
		}
		return args
	case BTCHeadersTest:
		return []string{"--bch-headers=" + BTCHeadersTest}
	}
	return nil
}

// appendBtcGuestArgs points CoinShift at its BTC, LTC and BCH header modes
// and sources (the BTC guest in test mode), unless the command line already
// does.
func (o *Orchestrator) appendBtcGuestArgs(cfg BinaryConfig, opts *StartOpts) {
	if cfg.Name != "coinshift" || o.opensSidechainWindow(cfg, *opts) {
		return
	}
	args := append(o.coinShiftBTCArgs(), o.coinShiftLTCArgs()...)
	for _, arg := range append(args, o.coinShiftBCHArgs()...) {
		if !hasCLIFlag(opts.TargetArgs, arg) {
			opts.TargetArgs = append(opts.TargetArgs, arg)
		}
	}
}
