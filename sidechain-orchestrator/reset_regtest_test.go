package orchestrator

import (
	"context"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"testing"

	"connectrpc.com/connect/v2"
	"github.com/rs/zerolog"
	"github.com/stretchr/testify/require"

	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/config"
	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/wallet"
)

// regtestInstall is a home with chain data of every network.
type regtestInstall struct {
	o *Orchestrator
	// regtest is what a reset deletes, sidechains aside.
	regtest []string
	// sidechain is the regtest state of a sidechain datadir.
	sidechain []string
	// kept is what a reset must never touch.
	kept []string
}

func newRegtestInstall(t *testing.T, network string, isolated bool) regtestInstall {
	t.Helper()
	user := t.TempDir()
	t.Setenv("HOME", user)
	t.Setenv("USERPROFILE", user)
	home := user
	if isolated {
		home = t.TempDir()
	}
	config.SetHomeDir(home)
	t.Cleanup(func() { config.SetHomeDir("") })

	dir := t.TempDir()
	in := regtestInstall{o: New(dir, network, dir, AllDefaults(), testLogger(t))}
	in.o.coreReachable = func() bool { return false }
	lock, held, err := TakeOwnerLock(dir)
	require.NoError(t, err)
	require.True(t, held)
	in.o.SetOwnerLock(lock)
	t.Cleanup(func() { _ = lock.Release() })

	coreRoot := config.BitcoinCoreDirs.RootDirNetwork(config.NetworkRegtest)
	coreRegtest := filepath.Join(coreRoot, "regtest")
	enforcer := config.EnforcerDirs.RootDir()
	networkDir := filepath.Join(dir, "regtest")
	thunder, ok := config.DirConfigByName("thunder")
	require.True(t, ok)
	thunderDir := thunder.DatadirNetwork(config.NetworkRegtest, "")

	in.regtest = []string{
		filepath.Join(coreRegtest, "blocks"),
		filepath.Join(coreRegtest, "chainstate"),
		filepath.Join(coreRegtest, "mempool.dat"),
		filepath.Join(coreRegtest, "wallets"),
		filepath.Join(enforcer, "bitcoin", "regtest", "validator"),
		filepath.Join(enforcer, "bitcoin", "regtest", "wallet"),
		filepath.Join(enforcer, "bitcoin", "regtest", "logs"),
		filepath.Join(enforcer, "ecash", "regtest", "validator"),
		filepath.Join(enforcer, "validator", "regtest"),
		filepath.Join(enforcer, "wallet", "regtest"),
		filepath.Join(enforcer, "regtest", "validator"),
		filepath.Join(enforcer, "regtest", "wallet"),
		filepath.Join(networkDir, "bmm_rounds.json"),
		filepath.Join(networkDir, "bmm_targets.json"),
		filepath.Join(networkDir, "hashrate_history.json"),
	}
	in.sidechain = []string{
		filepath.Join(thunderDir, "data.mdb"),
		filepath.Join(thunderDir, "logs"),
		filepath.Join(thunderDir, "wallet.mdb"),
	}
	in.kept = []string{
		filepath.Join(coreRoot, "blocks", "blk00000.dat"),
		filepath.Join(coreRoot, "signet", "blocks", "blk00000.dat"),
		filepath.Join(coreRegtest, "wallet_backups", "old", "wallet.dat"),
		filepath.Join(enforcer, "bitcoin", "mainnet", "validator", "data.mdb"),
		filepath.Join(enforcer, "bitcoin", "signet", "wallet", "data.mdb"),
		filepath.Join(enforcer, "ecash", "mainnet", "validator", "data.mdb"),
		filepath.Join(enforcer, "validator", "signet", "data.mdb"),
		filepath.Join(enforcer, "wallet", "signet", "data.mdb"),
		filepath.Join(enforcer, "logs", "bip300301_enforcer.log"),
		filepath.Join(dir, "wallet.json"),
		filepath.Join(networkDir, "bitwindow.db"),
		filepath.Join(dir, "signet", "bmm_rounds.json"),
		filepath.Join(thunderDir, "thunder.conf"),
		filepath.Join(thunderDir, "data.mdb.network-signet"),
	}

	seedFile(t, filepath.Join(coreRegtest, "blocks", "blk00000.dat"))
	seedFile(t, filepath.Join(coreRegtest, "chainstate", "CURRENT"))
	seedFile(t, filepath.Join(coreRegtest, "mempool.dat"))
	seedFile(t, filepath.Join(coreRegtest, "wallets", "w", "wallet.dat"))
	for _, p := range in.regtest[4:12] {
		seedFile(t, filepath.Join(p, "data.mdb"))
	}
	for _, p := range append(append(in.regtest[12:], in.sidechain...), in.kept...) {
		seedFile(t, p)
	}
	return in
}

func stubRegtestRestart(t *testing.T) *[]ResetBinary {
	t.Helper()
	var started []ResetBinary
	prev := restartRegtestPlan
	restartRegtestPlan = func(_ *Orchestrator, _ context.Context, plan resetPlan, _ uint64) []string {
		started = append(started, resetRestartBinaries(plan)...)
		return nil
	}
	t.Cleanup(func() { restartRegtestPlan = prev })
	return &started
}

func drainRegtestReset(t *testing.T, o *Orchestrator) []RegtestResetEvent {
	t.Helper()
	ch, err := o.ResetRegtest(context.Background())
	require.NoError(t, err)
	var events []RegtestResetEvent
	for evt := range ch {
		events = append(events, evt)
	}
	return events
}

func requireAllExist(t *testing.T, paths []string) {
	t.Helper()
	for _, p := range paths {
		_, err := os.Stat(p)
		require.NoError(t, err, "must stay: %s", p)
	}
}

func requireNoneExist(t *testing.T, paths []string) {
	t.Helper()
	for _, p := range paths {
		_, err := os.Stat(p)
		require.True(t, os.IsNotExist(err), "must be gone: %s", p)
	}
}

func TestRegtestResetListsOnlyRegtestDataInAnIsolatedHome(t *testing.T) {
	in := newRegtestInstall(t, "regtest", true)

	reset, err := in.o.gatherRegtestReset()
	require.NoError(t, err)
	require.True(t, reset.sidechains)
	listed := append(reset.paths, reset.statePaths()...)
	require.ElementsMatch(t, append(append([]string{}, in.regtest...), in.sidechain...), listed)
	for _, p := range listed {
		require.NotContains(t, in.kept, p)
		require.NotContains(t, strings.ToLower(p), "signet")
		require.NotContains(t, strings.ToLower(p), "mainnet")
	}
}

func TestRegtestResetLeavesSidechainDataInASharedHome(t *testing.T) {
	in := newRegtestInstall(t, "regtest", false)

	reset, err := in.o.gatherRegtestReset()
	require.NoError(t, err)
	require.False(t, reset.sidechains)
	require.ElementsMatch(t, in.regtest, append(reset.paths, reset.statePaths()...))
}

func TestRegtestResetTreatsAnAliasOfTheUserHomeAsShared(t *testing.T) {
	in := newRegtestInstall(t, "regtest", false)
	alias := filepath.Join(t.TempDir(), "home")
	require.NoError(t, os.Symlink(config.UserHomeDir(), alias))
	config.SetHomeDir(alias)

	reset, err := in.o.gatherRegtestReset()
	require.NoError(t, err)
	require.False(t, reset.sidechains)
}

func TestRegtestResetRefusesSymlinkedChainDirs(t *testing.T) {
	elsewhere := func(t *testing.T, dir string) string {
		t.Helper()
		target := filepath.Join(t.TempDir(), "elsewhere")
		require.NoError(t, os.Rename(dir, target))
		require.NoError(t, os.Symlink(target, dir))
		return target
	}
	for name, dir := range map[string]func(regtestInstall) string{
		"core":      func(in regtestInstall) string { return filepath.Dir(in.regtest[0]) },
		"enforcer":  func(in regtestInstall) string { return filepath.Dir(in.regtest[4]) },
		"sidechain": func(in regtestInstall) string { return filepath.Dir(in.sidechain[0]) },
	} {
		t.Run(name, func(t *testing.T) {
			stubRegtestRestart(t)
			in := newRegtestInstall(t, "regtest", true)
			target := elsewhere(t, dir(in))

			_, err := in.o.gatherRegtestReset()
			require.ErrorContains(t, err, "symlink")
			_, err = in.o.ResetRegtest(context.Background())
			require.Equal(t, connect.CodeFailedPrecondition, connect.CodeOf(err))
			entries, err := os.ReadDir(target)
			require.NoError(t, err)
			require.NotEmpty(t, entries)
		})
	}
}

func TestResetRegtestRefusesWhatItDoesNotOwn(t *testing.T) {
	t.Run("another install owns the data", func(t *testing.T) {
		in := newRegtestInstall(t, "regtest", true)
		in.o.SetOwnerLock(nil)
		_, err := in.o.ResetRegtest(context.Background())
		require.ErrorContains(t, err, "owns")
	})
	t.Run("a Core it did not start answers", func(t *testing.T) {
		in := newRegtestInstall(t, "regtest", true)
		in.o.coreReachable = func() bool { return true }
		_, err := in.o.ResetRegtest(context.Background())
		require.ErrorContains(t, err, "did not start")
	})
	t.Run("a network change runs", func(t *testing.T) {
		in := newRegtestInstall(t, "regtest", true)
		in.o.swapNetworkMu.Lock()
		defer in.o.swapNetworkMu.Unlock()
		_, err := in.o.ResetRegtest(context.Background())
		require.ErrorContains(t, err, "network change")
	})
}

func TestStartsAndNetworkChangesWaitForTheRegtestReset(t *testing.T) {
	in := newRegtestInstall(t, "regtest", true)
	in.o.regtestResetting.Store(true)
	defer in.o.regtestResetting.Store(false)

	_, err := in.o.Start(context.Background(), "thunder", nil, nil)
	require.ErrorContains(t, err, "regtest reset runs")
	_, err = in.o.StartWithL1(context.Background(), "thunder", StartOpts{})
	require.ErrorContains(t, err, "regtest reset runs")
	require.ErrorContains(t, in.o.SwapNetwork(context.Background(), config.NetworkSignet), "regtest reset runs")
	_, err = in.o.DeleteFiles(context.Background(), nil)
	require.ErrorContains(t, err, "regtest reset runs")
}

func TestResetRegtestRefusesOtherNetworks(t *testing.T) {
	for _, network := range []string{"signet", "mainnet", "testnet", "ecash"} {
		t.Run(network, func(t *testing.T) {
			started := stubRegtestRestart(t)
			in := newRegtestInstall(t, network, true)

			_, err := in.o.ResetRegtest(context.Background())
			require.Error(t, err)
			require.Equal(t, connect.CodeFailedPrecondition, connect.CodeOf(err))
			require.Empty(t, *started)
			requireAllExist(t, append(append(append([]string{}, in.regtest...), in.sidechain...), in.kept...))
		})
	}
}

func TestResetRegtestWipesTheChainAndStartsCoreAndTheEnforcer(t *testing.T) {
	started := stubRegtestRestart(t)
	in := newRegtestInstall(t, "regtest", true)
	in.o.WalletSvc = wallet.NewService(t.TempDir(), zerolog.Nop())

	for _, evt := range drainRegtestReset(t, in.o) {
		require.Empty(t, evt.Error, evt.Message)
	}
	require.Equal(t, []ResetBinary{ResetBinaryBitcoind, ResetBinaryEnforcer}, *started)
	requireNoneExist(t, append(append([]string{}, in.regtest...), in.sidechain...))
	requireAllExist(t, in.kept)
	require.True(t, in.o.swapNetworkMu.TryLock(), "the reset lets go of network changes")
	in.o.swapNetworkMu.Unlock()

	// Wallets are moved aside, never removed.
	coreBackups, err := filepath.Glob(filepath.Join(filepath.Dir(in.regtest[0]), "wallet_backups", "*", "wallets", "w", "wallet.dat"))
	require.NoError(t, err)
	require.Len(t, coreBackups, 1)
	sideBackups, err := filepath.Glob(filepath.Join(filepath.Dir(in.sidechain[0]), "wallet_backups", "*", "wallet.mdb"))
	require.NoError(t, err)
	require.Len(t, sideBackups, 1)
	enforcerBackups, err := filepath.Glob(filepath.Join(filepath.Dir(in.regtest[11]), "wallet_backups", "*", "wallet", "data.mdb"))
	require.NoError(t, err)
	require.Len(t, enforcerBackups, 1)

	// A second run on the empty chain succeeds and keeps the backups.
	for _, evt := range drainRegtestReset(t, in.o) {
		require.Empty(t, evt.Error, evt.Message)
	}
	require.Len(t, *started, 4)
	requireAllExist(t, append(append(coreBackups, sideBackups...), enforcerBackups...))
	requireAllExist(t, in.kept)
}

// A deposit of the wiped chain can never confirm, so the reset forgets it and
// keeps every other network's.
func TestResetRegtestForgetsTheWipedChainsDeposits(t *testing.T) {
	stubRegtestRestart(t)
	in := newRegtestInstall(t, "regtest", true)
	svc := wallet.NewService(t.TempDir(), zerolog.Nop())
	svc.SetNetwork("signet")
	require.NoError(t, svc.Init())
	t.Cleanup(svc.Close)
	in.o.WalletSvc = svc

	ctx := context.Background()
	d := wallet.SidechainDeposit{Txid: "aaa", WalletID: "w1", Slot: 9, Destination: "addr", AmountSats: 1}
	require.NoError(t, svc.RecordSidechainDeposit(ctx, d))
	require.NoError(t, svc.RebindNetwork("regtest"))
	require.NoError(t, svc.RecordSidechainDeposit(ctx, d))

	for _, evt := range drainRegtestReset(t, in.o) {
		require.Empty(t, evt.Error, evt.Message)
	}
	got, err := svc.SidechainDeposits(ctx, 9, "")
	require.NoError(t, err)
	require.Empty(t, got)

	require.NoError(t, svc.RebindNetwork("signet"))
	got, err = svc.SidechainDeposits(ctx, 9, "")
	require.NoError(t, err)
	require.Len(t, got, 1)
}

func TestResetRegtestKeepsSidechainDataInASharedHome(t *testing.T) {
	stubRegtestRestart(t)
	in := newRegtestInstall(t, "regtest", false)

	events := drainRegtestReset(t, in.o)
	require.Contains(t, events, RegtestResetEvent{Message: keptSidechainData})
	requireNoneExist(t, in.regtest[:2])
	requireAllExist(t, in.sidechain)
	requireAllExist(t, in.kept)
}

func TestRegtestResetStopsSidechainsBeforeTheEnforcerAndCore(t *testing.T) {
	in := newRegtestInstall(t, "regtest", false)
	fakeRunningForReset(t, in.o, ResetBinaryBitcoind, ResetBinaryEnforcer, ResetBinaryThunder)
	t.Cleanup(func() {
		for _, name := range []string{"bitcoind", "enforcer", "thunder"} {
			in.o.process.Remove(name)
		}
	})

	require.Equal(t, []string{"thunder", "enforcer", "bitcoind"}, in.o.regtestResetStops())
}

// fakeGuest records what a reset does to the BTC guest.
type fakeGuest struct {
	dir   string
	calls []string
}

func (g *fakeGuest) Start(context.Context) error { g.calls = append(g.calls, "start"); return nil }
func (g *fakeGuest) Stop(context.Context) error  { g.calls = append(g.calls, "stop"); return nil }
func (g *fakeGuest) Info(context.Context) (int64, string, error) {
	g.calls = append(g.calls, "info")
	return 0, "0f9188f1", nil
}
func (g *fakeGuest) Datadir() string { return g.dir }

func useFakeGuest(t *testing.T, guest *fakeGuest) {
	t.Helper()
	prev := regtestBtcGuest
	regtestBtcGuest = func(*Orchestrator) btcGuestCtl { return guest }
	t.Cleanup(func() { regtestBtcGuest = prev })
}

func eventMessages(events []RegtestResetEvent) []string {
	var out []string
	for _, evt := range events {
		out = append(out, evt.Message)
	}
	return out
}

func TestResetRegtestStopsWipesAndRestartsTheBtcGuest(t *testing.T) {
	stubRegtestRestart(t)
	in := newRegtestInstall(t, "regtest", true)
	in.o.WalletSvc = wallet.NewService(t.TempDir(), zerolog.Nop())
	guest := &fakeGuest{dir: filepath.Join(in.o.BitwindowDir, "btc-guest")}
	seedFile(t, filepath.Join(guest.dir, "regtest", "blocks", "blk00000.dat"))
	useFakeGuest(t, guest)

	reset, err := in.o.gatherRegtestReset()
	require.NoError(t, err)
	require.Equal(t, guest.dir, reset.guestDir)

	events := drainRegtestReset(t, in.o)
	for _, evt := range events {
		require.Empty(t, evt.Error, evt.Message)
	}
	require.Equal(t, []string{"stop", "start", "info"}, guest.calls)
	require.Subset(t, eventMessages(events), []string{
		"Stopped the BTC guest",
		"Deleted " + guest.dir,
		"Started the BTC guest at block 0",
	})
	msgs := eventMessages(events)
	require.Less(t, slices.Index(msgs, "Stopped the BTC guest"), slices.Index(msgs, "Deleted "+guest.dir))
	requireNoneExist(t, []string{guest.dir})
	requireAllExist(t, in.kept)
}

func TestResetRegtestRefusesABtcGuestOutsideTheDatadir(t *testing.T) {
	stubRegtestRestart(t)
	in := newRegtestInstall(t, "regtest", true)
	guest := &fakeGuest{dir: filepath.Join(t.TempDir(), "btc-guest")}
	seedFile(t, filepath.Join(guest.dir, "regtest", "blocks", "blk00000.dat"))
	useFakeGuest(t, guest)

	_, err := in.o.ResetRegtest(context.Background())
	require.Error(t, err)
	require.Equal(t, connect.CodeFailedPrecondition, connect.CodeOf(err))
	require.Empty(t, guest.calls)
	requireAllExist(t, append([]string{guest.dir}, in.regtest...))
}

func TestResetRegtestRefusesASymlinkedBtcGuest(t *testing.T) {
	stubRegtestRestart(t)
	in := newRegtestInstall(t, "regtest", true)
	target := filepath.Join(t.TempDir(), "elsewhere")
	seedFile(t, filepath.Join(target, "regtest", "blocks", "blk00000.dat"))
	guest := &fakeGuest{dir: filepath.Join(in.o.BitwindowDir, "btc-guest")}
	require.NoError(t, os.Symlink(target, guest.dir))
	useFakeGuest(t, guest)

	_, err := in.o.ResetRegtest(context.Background())
	require.Error(t, err)
	requireAllExist(t, []string{filepath.Join(target, "regtest", "blocks", "blk00000.dat")})
}
