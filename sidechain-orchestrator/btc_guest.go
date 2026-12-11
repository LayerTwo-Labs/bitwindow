package orchestrator

import (
	"context"
	"time"

	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/btcguest"
)

// btcGuestCtl is what a regtest reset does to the BTC guest.
type btcGuestCtl interface {
	Start(ctx context.Context) error
	Stop(ctx context.Context) error
	Info(ctx context.Context) (int64, string, error)
	Datadir() string
}

// RefuseWhileRegtestReset returns FAILED_PRECONDITION while a regtest reset runs.
func (o *Orchestrator) RefuseWhileRegtestReset() error { return o.refuseWhileRegtestReset() }

// BtcGuest returns the BTC guest of the current network, or nil when it has none.
func (o *Orchestrator) BtcGuest() *btcguest.Guest {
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

// appendBtcGuestArgs points CoinShift at the guest, unless the command line already does.
func (o *Orchestrator) appendBtcGuestArgs(cfg BinaryConfig, opts *StartOpts) {
	if cfg.Name != "coinshift" || o.opensSidechainWindow(cfg, *opts) {
		return
	}
	g := o.BtcGuest()
	if g == nil {
		return
	}
	for _, arg := range []string{"--btc-rpc-url=" + g.RPCURL(), "--btc-rpc-cookie=" + g.CookieFile()} {
		if !hasCLIFlag(opts.TargetArgs, arg) {
			opts.TargetArgs = append(opts.TargetArgs, arg)
		}
	}
}
