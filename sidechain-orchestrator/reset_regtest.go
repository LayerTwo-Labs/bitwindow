package orchestrator

import (
	"context"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"strings"
	"time"

	"connectrpc.com/connect/v2"

	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/config"
	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/instance"
)

// RegtestResetEvent is one step of ResetRegtest. Error is empty on success.
type RegtestResetEvent struct {
	Message string
	Error   string
}

// regtestStateFiles are drivechaind's per-network files that describe the chain.
var regtestStateFiles = []string{
	"bmm_rounds.json", "bmm_targets.json",
	"bip47_send_state.json", "bip47_inbound_state.json",
	"hashrate_history.json",
}

// regtestReset is what ResetRegtest deletes. stateDir holds drivechaind's own
// regtest files; sidechains is true when the sidechain datadirs are in paths;
// guestDir is the datadir of the BTC guest, or empty.
type regtestReset struct {
	paths      []string
	stateDir   string
	sidechains bool
	guestDir   string
}

// statePaths lists drivechaind's regtest state files that exist now.
func (r regtestReset) statePaths() []string {
	return existing(r.stateDir, regtestStateFiles)
}

// keptSidechainData is the log line of a reset that left the sidechain datadirs alone.
const keptSidechainData = "Kept the sidechain data: this home may be shared with another install. " +
	"A restarted sidechain sees the old chain; run with BITWINDOW_HOME set to wipe it too"

// isolatedHome reports whether BITWINDOW_HOME gives this install a home of its
// own, and not another path to the user's.
func isolatedHome() bool {
	home := config.AppHome()
	if home == "" {
		return false
	}
	app, err := os.Stat(home)
	if err != nil {
		return false
	}
	user, err := os.Stat(config.UserHomeDir())
	return err == nil && !os.SameFile(app, user)
}

// refuseSymlink fails when dir is a symlink, which would point a reset at data elsewhere.
func refuseSymlink(dir string) error {
	fi, err := os.Lstat(dir)
	if err != nil || fi.Mode()&os.ModeSymlink == 0 {
		return nil
	}
	return fmt.Errorf("%s is a symlink: reset it by hand", dir)
}

// dirEntries lists the entries of dir, wallet backups left out. A missing dir
// has none; a symlinked one is refused.
func dirEntries(dir string) ([]string, error) {
	if err := refuseSymlink(dir); err != nil {
		return nil, err
	}
	entries, err := os.ReadDir(dir)
	if errors.Is(err, os.ErrNotExist) {
		return nil, nil
	}
	if err != nil {
		return nil, fmt.Errorf("list %s: %w", dir, err)
	}
	var paths []string
	for _, e := range entries {
		if e.Name() != "wallet_backups" {
			paths = append(paths, filepath.Join(dir, e.Name()))
		}
	}
	return paths, nil
}

func existing(dir string, names []string) []string {
	var paths []string
	for _, name := range names {
		p := filepath.Join(dir, name)
		if _, err := os.Lstat(p); err == nil {
			paths = append(paths, p)
		}
	}
	return paths
}

// gatherRegtestReset lists the regtest chain state of Core, the enforcer and
// drivechaind. Only an isolated home lists the sidechain datadirs.
func (o *Orchestrator) gatherRegtestReset() (regtestReset, error) {
	regtest := config.NetworkRegtest
	if network := config.Network(o.CurrentNetwork()); network != regtest {
		return regtestReset{}, fmt.Errorf("a regtest reset runs only on regtest, not on %s", network)
	}
	out := regtestReset{stateDir: o.withBitwindowDir(config.BitWindowDirs).DatadirNetwork(regtest, "")}

	coreDir := o.bitcoindDatadir()
	if filepath.Base(coreDir) != regtest.CoreChainDir() {
		return regtestReset{}, fmt.Errorf("the Bitcoin Core datadir %s is not a regtest one", coreDir)
	}
	core, err := dirEntries(coreDir)
	if err != nil {
		return regtestReset{}, err
	}
	out.paths = append(out.paths, core...)

	if guest := regtestBtcGuest(o); guest != nil {
		inside, err := instance.ResolvesInside(o.BitwindowDir, guest.Datadir())
		if err != nil {
			return regtestReset{}, err
		}
		if inside {
			out.guestDir = guest.Datadir()
		}
	}

	// <root>/<fork>/regtest holds validator, wallet and logs; <root>/{validator,wallet}/regtest is the legacy layout.
	enforcerRoot := config.EnforcerDirs.RootDir()
	children, err := os.ReadDir(enforcerRoot)
	if err != nil && !errors.Is(err, os.ErrNotExist) {
		return regtestReset{}, fmt.Errorf("list %s: %w", enforcerRoot, err)
	}
	for _, child := range children {
		dir := filepath.Join(enforcerRoot, child.Name())
		chain := filepath.Join(dir, regtest.ReadableName())
		switch {
		case child.Name() == regtest.ReadableName():
			chain = dir
		case !child.IsDir():
			continue
		}
		if err := refuseSymlink(chain); err != nil {
			return regtestReset{}, err
		}
		if fi, err := os.Stat(chain); err != nil || !fi.IsDir() {
			continue
		}
		if child.Name() == "validator" || child.Name() == "wallet" {
			out.paths = append(out.paths, chain)
			continue
		}
		entries, err := dirEntries(chain)
		if err != nil {
			return regtestReset{}, err
		}
		out.paths = append(out.paths, entries...)
	}

	// This datadir holds regtest data only, so a shared home loses nothing else.
	out.paths = append(out.paths, existing(bitNamesIIDirs().RootDir(), sidechainStateNames)...)

	if !isolatedHome() {
		return out, nil
	}
	out.sidechains = true
	home := config.AppHome()
	for _, cfg := range o.Configs() {
		if cfg.ChainLayer != 2 {
			continue
		}
		dc, ok := config.DirConfigByName(cfg.Name)
		if !ok {
			continue
		}
		dir := dc.DatadirNetwork(regtest, "")
		inside, err := instance.ResolvesInside(home, dir)
		if err != nil {
			return regtestReset{}, err
		}
		if inside {
			out.paths = append(out.paths, existing(dir, sidechainStateNames)...)
		}
	}
	return out, nil
}

// regtestResetStops lists the running binaries a reset stops, sidechains first.
func (o *Orchestrator) regtestResetStops() []string {
	var names []string
	for _, cfg := range o.Configs() {
		if cfg.ChainLayer == 2 && o.process.IsRunning(cfg.Name) {
			names = append(names, cfg.Name)
		}
	}
	for _, name := range []string{"enforcer", "bitcoind"} {
		if o.process.IsRunning(name) {
			names = append(names, name)
		}
	}
	return names
}

// restartRegtestPlan starts what a regtest reset stopped. Tests replace it.
var restartRegtestPlan = (*Orchestrator).restartResetPlan

// refuseWhileRegtestReset fails a start or a network change while ResetRegtest runs.
func (o *Orchestrator) refuseWhileRegtestReset() error {
	if o.regtestResetting.Load() {
		return connect.Errorf(connect.CodeFailedPrecondition, "a regtest reset runs: retry once it completes")
	}
	return nil
}

// ResetRegtest stops the sidechains, the enforcer and Core, deletes the regtest
// chain, and starts Core and the enforcer again at block 0. Wallets move to
// wallet_backups/. It refuses on any network but regtest, and holds off network
// changes and starts until it is done.
func (o *Orchestrator) ResetRegtest(ctx context.Context) (<-chan RegtestResetEvent, error) {
	if !o.swapNetworkMu.TryLock() {
		return nil, connect.Errorf(connect.CodeFailedPrecondition, "a network change or regtest reset runs: retry once it completes")
	}
	locked := true
	defer func() {
		if locked {
			o.swapNetworkMu.Unlock()
		}
	}()
	refuse := func(err error) error {
		return connect.NewError(connect.CodeFailedPrecondition, err.Error()).WithCause(err)
	}

	if _, err := o.gatherRegtestReset(); err != nil {
		return nil, refuse(err)
	}
	if !o.OwnsInstall() {
		return nil, refuse(errors.New("another BitWindow still owns this install's data: close it first"))
	}
	if o.drainsActive.Load() > 0 {
		return nil, refuse(errors.New("shutdown in progress: retry the reset once it completes"))
	}
	if !o.process.IsRunning("bitcoind") && o.coreRPCReachable() {
		return nil, refuse(errors.New("a Bitcoin Core this install did not start answers on its RPC port: stop it first"))
	}
	o.regtestResetting.Store(true)
	stops := o.regtestResetStops()
	for _, name := range stops {
		if o.process.IsAdopted(name) && !o.mayStopAdopted(name) {
			o.regtestResetting.Store(false)
			return nil, refuse(fmt.Errorf("stop %s before the reset: this install did not start it", name))
		}
	}

	gen := o.shutdownGen.Load()
	plan := resetPlan{restart: []resetRestart{
		{binary: ResetBinaryBitcoind, forceBackend: o.process.ForceBackendFor("bitcoind")},
		{binary: ResetBinaryEnforcer, forceBackend: o.process.ForceBackendFor("enforcer")},
	}}
	ctx = context.WithoutCancel(ctx)

	events := make(chan RegtestResetEvent, 16)
	locked = false
	go func() {
		defer close(events)
		defer o.swapNetworkMu.Unlock()
		defer o.regtestResetting.Store(false)
		say := func(msg string, err error) {
			evt := RegtestResetEvent{Message: msg}
			if err != nil {
				evt.Error = err.Error()
			}
			events <- evt
		}

		guest := regtestBtcGuest(o)
		if o.stopForRegtestReset(ctx, guest, stops, say) {
			// Gathered after the stops: Core writes files as it shuts down.
			if reset, err := o.gatherRegtestReset(); err != nil {
				say("Could not list the regtest data", err)
			} else {
				o.deleteRegtestState(reset, say)
			}
		}

		say("Starting Bitcoin Core and the enforcer", nil)
		for _, name := range restartRegtestPlan(o, ctx, plan, gen) {
			say("Could not start "+name, errors.New("start failed, see its log"))
		}
		if o.chainData != nil {
			o.chainData.Restart()
		}
		o.clearChainCaches()
		if guest != nil {
			startGuestAfterReset(ctx, guest, say)
		}
	}()
	return events, nil
}

// startGuestAfterReset starts the BTC guest on its new, empty chain.
func startGuestAfterReset(ctx context.Context, guest btcGuestCtl, say func(string, error)) {
	if err := guest.Start(ctx); err != nil {
		say("Could not start the BTC guest", err)
		return
	}
	height, _, err := guest.Info(ctx)
	if err != nil {
		say("Could not read the BTC guest", err)
		return
	}
	say(fmt.Sprintf("Started the BTC guest at block %d", height), nil)
}

// stopForRegtestReset stops the BTC guest and each of stops, and reports whether nothing holds the regtest data now.
func (o *Orchestrator) stopForRegtestReset(ctx context.Context, guest btcGuestCtl, stops []string, say func(string, error)) bool {
	ctx, cancel := context.WithTimeout(ctx, gracefulKillTimeout*time.Duration(len(stops)+2))
	defer cancel()
	if guest != nil {
		if err := guest.Stop(ctx); err != nil {
			say("Could not stop the BTC guest, so nothing was deleted", err)
			return false
		}
		say("Stopped the BTC guest", nil)
	}
	for _, name := range stops {
		if err := o.stopResetProcess(ctx, name); err != nil {
			say("Could not stop "+name+", so nothing was deleted", err)
			return false
		}
		say("Stopped "+name, nil)
	}
	if len(stops) > 0 {
		time.Sleep(postKillFileLockGrace)
	}
	if running := o.regtestResetStops(); len(running) > 0 {
		say("Nothing was deleted", fmt.Errorf("%s still runs", strings.Join(running, ", ")))
		return false
	}
	if o.coreRPCReachable() {
		say("Nothing was deleted", errors.New("a Bitcoin Core still answers on the RPC port"))
		return false
	}
	return true
}

// deleteRegtestState deletes the gathered paths and drops what drivechaind derived from them.
func (o *Orchestrator) deleteRegtestState(reset regtestReset, say func(string, error)) {
	walletSet := o.allWalletPaths()
	for _, p := range reset.paths {
		verb := "Deleted "
		if isWalletPath(p, walletSet) {
			if o.WalletSvc == nil {
				say("Could not move "+p+" to wallet_backups", errors.New("no wallet service"))
				continue
			}
			verb = "Moved to wallet_backups: "
		}
		if err := o.deleteResetPath(p, walletSet); err != nil {
			say("Could not delete "+p, err)
			continue
		}
		say(verb+p, nil)
	}
	if reset.guestDir != "" {
		if err := os.RemoveAll(reset.guestDir); err != nil {
			say("Could not delete "+reset.guestDir, err)
		} else {
			say("Deleted "+reset.guestDir, nil)
		}
	}
	if !reset.sidechains {
		say(keptSidechainData, nil)
	}

	o.clearChainCaches()
	regtest := string(config.NetworkRegtest)
	if o.WalletSvc != nil {
		o.WalletSvc.ClearNetworkScans(regtest)
		if err := o.WalletSvc.ClearRegtestSidechainDeposits(context.Background()); err != nil {
			say("Could not clear the sidechain deposits", err)
		}
	}
	// Last, right before the engines reload it, so no flush in between brings it back.
	for _, p := range reset.statePaths() {
		if err := removeOrTruncate(p); err != nil {
			say("Could not delete "+p, err)
			continue
		}
		say("Deleted "+p, nil)
	}
	if o.walletEngine != nil {
		if err := o.walletEngine.ResetForNetwork(regtest); err != nil {
			say("Could not reset the wallet state", err)
		}
	}
}

// sidechainStateNames are the entries a sidechain datadir holds for one chain.
var sidechainStateNames = append(append([]string{}, config.SidechainChainDataNames...), sidechainWalletFile, walletStampFile)
