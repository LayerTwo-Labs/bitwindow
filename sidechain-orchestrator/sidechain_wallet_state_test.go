package orchestrator

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	neturl "net/url"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/config"
	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/config/netcatalog"
	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/wallet"
	"github.com/rs/zerolog"
	"github.com/stretchr/testify/require"
)

func newSeededWalletService(t *testing.T) *wallet.Service {
	t.Helper()
	svc := wallet.NewService(t.TempDir(), zerolog.Nop())
	require.NoError(t, svc.Init())
	t.Cleanup(svc.Close)
	_, err := svc.GenerateWallet("A", "", "", []wallet.SidechainSlot{{Slot: 9, Name: "Thunder"}})
	require.NoError(t, err)
	return svc
}

func readState(t *testing.T, path string) string {
	t.Helper()
	raw, err := os.ReadFile(path)
	require.NoError(t, err)
	return string(raw)
}

func writeWallet(t *testing.T, dir, content string) {
	t.Helper()
	require.NoError(t, os.MkdirAll(dir, 0o755))
	require.NoError(t, os.WriteFile(filepath.Join(dir, sidechainWalletFile), []byte(content), 0o644))
}

// A sidechain that starts with another wallet finds no wallet.mdb, and the
// file of the first wallet waits under that wallet.
func TestWalletSwitchParksTheWalletOfTheOtherWallet(t *testing.T) {
	dir := t.TempDir()
	require.NoError(t, alignWalletState(dir, "", "A", "A"))
	writeWallet(t, dir, "wallet A")

	require.NoError(t, alignWalletState(dir, "", "B", "A"))

	require.NoFileExists(t, filepath.Join(dir, sidechainWalletFile))
	require.Equal(t, "wallet A", readState(t, filepath.Join(dir, "wallet.mdb.network-wallet-A")))
	require.Equal(t, "B\n", readState(t, filepath.Join(dir, walletStampFile)))
}

func TestWalletSwitchBackRestoresTheParkedWallet(t *testing.T) {
	dir := t.TempDir()
	require.NoError(t, alignWalletState(dir, "", "A", "A"))
	writeWallet(t, dir, "wallet A")
	require.NoError(t, alignWalletState(dir, "", "B", "A"))
	writeWallet(t, dir, "wallet B")

	require.NoError(t, alignWalletState(dir, "", "A", "A"))

	require.Equal(t, "wallet A", readState(t, filepath.Join(dir, sidechainWalletFile)))
	require.Equal(t, "wallet B", readState(t, filepath.Join(dir, "wallet.mdb.network-wallet-B")))
	require.NoFileExists(t, filepath.Join(dir, "wallet.mdb.network-wallet-A"))
}

func TestSameWalletKeepsTheWallet(t *testing.T) {
	dir := t.TempDir()
	require.NoError(t, alignWalletState(dir, "", "A", "A"))
	writeWallet(t, dir, "wallet A")

	require.NoError(t, alignWalletState(dir, "", "A", "A"))

	require.Equal(t, "wallet A", readState(t, filepath.Join(dir, sidechainWalletFile)))
}

// The on-disk shape from before the stamp: every sidechain loaded the starter
// wallet, so its wallet.mdb stays in place for that wallet.
func TestUnstampedWalletStaysWithTheStarterWallet(t *testing.T) {
	dir := t.TempDir()
	writeWallet(t, dir, "starter wallet")

	require.NoError(t, alignWalletState(dir, "", "A", "A"))

	require.Equal(t, "starter wallet", readState(t, filepath.Join(dir, sidechainWalletFile)))
	require.Equal(t, "A\n", readState(t, filepath.Join(dir, walletStampFile)))
}

// The same shape, when the first start is for another wallet: the file goes to
// the starter wallet, and comes back when that wallet starts the sidechain.
func TestUnstampedWalletIsParkedUnderTheStarterWallet(t *testing.T) {
	dir := t.TempDir()
	writeWallet(t, dir, "starter wallet")

	require.NoError(t, alignWalletState(dir, "", "B", "A"))
	require.NoFileExists(t, filepath.Join(dir, sidechainWalletFile))

	require.NoError(t, alignWalletState(dir, "", "A", "A"))
	require.Equal(t, "starter wallet", readState(t, filepath.Join(dir, sidechainWalletFile)))
}

func TestAlignFinishesAnInterruptedWalletRestore(t *testing.T) {
	dir := t.TempDir()
	require.NoError(t, os.WriteFile(filepath.Join(dir, walletStampFile), []byte("A\n"), 0o644))
	require.NoError(t, os.WriteFile(filepath.Join(dir, "wallet.mdb.network-wallet-A"), []byte("wallet A"), 0o644))

	require.NoError(t, alignWalletState(dir, "", "A", "A"))

	require.Equal(t, "wallet A", readState(t, filepath.Join(dir, sidechainWalletFile)))
}

func refusedRun(lines ...string) *ManagedProcess {
	run := &ManagedProcess{}
	for _, line := range lines {
		run.addLog(LogEntry{Stream: "stderr", Line: line})
	}
	return run
}

// A wallet.mdb the node refused holds a seed that is not from the wallet the
// sidechain loads. It moves aside under no wallet, and stays on disk.
func TestStartParksAWalletTheNodeRefused(t *testing.T) {
	useTempHome(t)
	o := newTestOrchestrator(t)
	o.WalletSvc = newSeededWalletService(t)
	cfg := thunderConfig(t, o)
	dir, _, ok := o.sidechainWalletDir(cfg)
	require.True(t, ok)
	writeWallet(t, dir, "made by hand")

	run := refusedRun("Error: " + seedRefusal)
	o.process.mu.Lock()
	o.process.lastExited[cfg.Name] = run
	o.process.mu.Unlock()

	require.NoError(t, o.parkRefusedWallet(cfg))
	require.NoFileExists(t, filepath.Join(dir, sidechainWalletFile))
	require.Equal(t, "made by hand", readState(t, filepath.Join(dir, "wallet.mdb.network-wallet-external")))

	// The same run must not park the wallet.mdb the next start makes.
	writeWallet(t, dir, "new wallet")
	require.NoError(t, o.parkRefusedWallet(cfg))
	require.Equal(t, "new wallet", readState(t, filepath.Join(dir, sidechainWalletFile)))
}

// zSide stops when wallet.mdb synced to a block data.mdb lacks. The file moves
// aside, and the next start builds a wallet from the starter seed.
func TestStartParksAWalletSyncedToALostChain(t *testing.T) {
	useTempHome(t)
	o := newTestOrchestrator(t)
	o.WalletSvc = newSeededWalletService(t)
	cfg, err := o.getConfig("zside")
	require.NoError(t, err)
	dir, _, ok := o.sidechainWalletDir(cfg)
	require.True(t, ok)
	writeWallet(t, dir, "synced to a lost chain")

	run := refusedRun("ERROR thunder_orchard::node: Wallet task error: node error: archive error: no header with hash 2d43160b96c3581981ee9d58722829b858f214c1c3ee9c12797c3c954973ccd6")
	run.exitCh = make(chan struct{})
	close(run.exitCh)
	o.process.mu.Lock()
	o.process.lastExited[cfg.Name] = run
	o.process.mu.Unlock()
	require.True(t, o.lostTipOnLastRun(cfg), "the boot must start the node again")

	require.NoError(t, o.parkRefusedWallet(cfg))
	require.NoFileExists(t, filepath.Join(dir, sidechainWalletFile))
	require.Equal(t, "synced to a lost chain", readState(t, filepath.Join(dir, "wallet.mdb.network-"+lostTipParkKey)))
	require.False(t, o.HasExternalWallet(cfg), "the seed is the wallet's own")

	writeWallet(t, dir, "new wallet")
	require.NoError(t, o.parkRefusedWallet(cfg))
	require.Equal(t, "new wallet", readState(t, filepath.Join(dir, sidechainWalletFile)))
}

// fakeZSide derives address "a<n>" for index n and reports a coin at each
// index in unspent or spent. failAt stops a derive call at that index.
type fakeZSide struct {
	mu      sync.Mutex
	next    int
	failAt  int
	unspent map[int]bool
	spent   map[int]bool
	// holds names the blocks get_block finds.
	holds      map[string]bool
	blockReads int
}

func (f *fakeZSide) serve(t *testing.T) (host string, port int) {
	t.Helper()
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		var req struct {
			ID     json.RawMessage   `json:"id"`
			Method string            `json:"method"`
			Params []json.RawMessage `json:"params"`
		}
		if err := json.NewDecoder(r.Body).Decode(&req); err != nil {
			http.Error(w, err.Error(), http.StatusBadRequest)
			return
		}
		f.mu.Lock()
		defer f.mu.Unlock()
		reply := func(result any) {
			_ = json.NewEncoder(w).Encode(map[string]any{"jsonrpc": "2.0", "id": req.ID, "result": result})
		}
		switch req.Method {
		case "get_new_transparent_address", "get_new_address":
			if f.next == f.failAt {
				_ = json.NewEncoder(w).Encode(map[string]any{"jsonrpc": "2.0", "id": req.ID, "error": map[string]any{"code": -1, "message": "node went away"}})
				return
			}
			reply(fmt.Sprintf("a%d", f.next))
			f.next++
		case "get_block":
			var hash string
			if err := json.Unmarshal(req.Params[0], &hash); err != nil {
				http.Error(w, err.Error(), http.StatusBadRequest)
				return
			}
			f.blockReads++
			if f.holds[hash] {
				reply(map[string]any{"hash": hash})
				return
			}
			reply(nil)
		case "get_utxos", "get_stxos":
			var addresses []string
			if err := json.Unmarshal(req.Params[0], &addresses); err != nil {
				http.Error(w, err.Error(), http.StatusBadRequest)
				return
			}
			coins := f.unspent
			if req.Method == "get_stxos" {
				coins = f.spent
			}
			outputs := []string{}
			for _, address := range addresses {
				var index int
				if _, err := fmt.Sscanf(address, "a%d", &index); err == nil && coins[index] {
					outputs = append(outputs, address)
				}
			}
			reply(outputs)
		default:
			http.Error(w, "unexpected "+req.Method, http.StatusBadRequest)
		}
	}))
	t.Cleanup(server.Close)
	url, err := neturl.Parse(server.URL)
	require.NoError(t, err)
	port, err = strconv.Atoi(url.Port())
	require.NoError(t, err)
	return url.Hostname(), port
}

// rebuiltZSide is a zSide whose last run lost its wallet tip, so the next
// start parks the wallet and marks the address scan.
func rebuiltZSide(t *testing.T, node *fakeZSide) (*Orchestrator, BinaryConfig, string) {
	t.Helper()
	useTempHome(t)
	o := newTestOrchestrator(t)
	o.WalletSvc = newSeededWalletService(t)
	cfg, err := o.getConfig("zside")
	require.NoError(t, err)
	cfg.Host, cfg.Port = node.serve(t)
	dir, _, ok := o.sidechainWalletDir(cfg)
	require.True(t, ok)
	writeWallet(t, dir, "synced to a lost chain")
	o.process.mu.Lock()
	o.process.lastExited[cfg.Name] = refusedRun("Wallet task error: node error: archive error: no height info for block hash 470405634cdd2822ff4d1e1ab9f6286aca2426306a1fa148779e7938e8d4f622")
	o.process.mu.Unlock()
	require.NoError(t, o.parkRefusedWallet(cfg))
	o.newestSidechainBlock = func(context.Context, int) (string, error) { return "", nil }
	return o, cfg, filepath.Join(dir, addressGapFile)
}

func scanErr(_ bool, err error) error { return err }

func TestAddressScanRunsOnlyForARebuiltWallet(t *testing.T) {
	node := &fakeZSide{failAt: -1}
	useTempHome(t)
	o := newTestOrchestrator(t)
	o.WalletSvc = newSeededWalletService(t)
	cfg, err := o.getConfig("zside")
	require.NoError(t, err)
	cfg.Host, cfg.Port = node.serve(t)
	require.NoError(t, o.startAddressScan(t.Context(), cfg, NewConnectionMonitor("zside", nil, nil, o.log)))
	require.NoError(t, scanErr(o.scanAddressGap(t.Context(), cfg)))
	require.Zero(t, node.next)
}

func TestAddressScanStopsAfterTheGap(t *testing.T) {
	node := &fakeZSide{failAt: -1}
	o, cfg, marker := rebuiltZSide(t, node)
	require.NoError(t, scanErr(o.scanAddressGap(t.Context(), cfg)))
	require.Equal(t, addressGap, node.next)
	require.NoFileExists(t, marker)

	require.NoError(t, scanErr(o.scanAddressGap(t.Context(), cfg)))
	require.Equal(t, addressGap, node.next, "a finished scan never runs again")
}

// A coin past the first batch keeps the scan going, spent or not, until a full
// gap of unused addresses follows it.
func TestAddressScanGoesPastAUsedAddress(t *testing.T) {
	node := &fakeZSide{failAt: -1, unspent: map[int]bool{3: true}, spent: map[int]bool{30: true}}
	o, cfg, marker := rebuiltZSide(t, node)
	require.NoError(t, scanErr(o.scanAddressGap(t.Context(), cfg)))
	require.Equal(t, 3*addressGap, node.next)
	require.NoFileExists(t, marker)
}

// An empty batch ends the scan, so the scan waits until the node holds the
// newest block the mainchain commits to.
func TestAddressScanWaitsForTheChain(t *testing.T) {
	sidechainSyncPoll = time.Millisecond
	t.Cleanup(func() { sidechainSyncPoll = 5 * time.Second })
	node := &fakeZSide{failAt: -1, holds: map[string]bool{}}
	o, cfg, marker := rebuiltZSide(t, node)
	o.newestSidechainBlock = func(context.Context, int) (string, error) { return "b7", nil }

	done := make(chan error, 1)
	go func() { done <- scanErr(o.scanAddressGap(t.Context(), cfg)) }()
	require.Eventually(t, func() bool {
		node.mu.Lock()
		defer node.mu.Unlock()
		return node.blockReads >= 3
	}, 5*time.Second, time.Millisecond)
	node.mu.Lock()
	require.Zero(t, node.next, "no address before the chain is there")
	node.holds["b7"] = true
	node.mu.Unlock()

	require.NoError(t, <-done)
	require.Equal(t, addressGap, node.next)
	require.NoFileExists(t, marker)
}

// A network swap stops a waiting scan, and the marker stays for the next start.
func TestNetworkSwapStopsTheAddressScan(t *testing.T) {
	sidechainSyncPoll = time.Millisecond
	t.Cleanup(func() { sidechainSyncPoll = 5 * time.Second })
	node := &fakeZSide{failAt: -1, holds: map[string]bool{}}
	o, cfg, marker := rebuiltZSide(t, node)
	o.newestSidechainBlock = func(context.Context, int) (string, error) { return "b7", nil }

	require.NoError(t, o.startAddressScan(t.Context(), cfg, NewConnectionMonitor("zside", nil, nil, o.log)))
	require.Eventually(t, func() bool {
		node.mu.Lock()
		defer node.mu.Unlock()
		return node.blockReads > 0
	}, 5*time.Second, time.Millisecond)
	o.stopAddressScans()

	_, running := o.addressScans.Load(cfg.Name)
	require.False(t, running)
	require.FileExists(t, marker)
	node.mu.Lock()
	require.Zero(t, node.next)
	node.mu.Unlock()
}

func TestAddressScanResumesFromTheMarker(t *testing.T) {
	node := &fakeZSide{failAt: 25, unspent: map[int]bool{3: true, 30: true}}
	o, cfg, marker := rebuiltZSide(t, node)
	require.Error(t, scanErr(o.scanAddressGap(t.Context(), cfg)))
	scan, err := readAddressScan(marker)
	require.NoError(t, err)
	require.Equal(t, []string{"a20", "a21", "a22", "a23", "a24"}, scan.Batch, "the marker keeps the batch it derived")

	node.mu.Lock()
	node.failAt = -1
	node.mu.Unlock()
	require.NoError(t, scanErr(o.scanAddressGap(t.Context(), cfg)))
	require.Equal(t, 3*addressGap, node.next, "the scan goes on where it stopped and checks index 30")
	require.NoFileExists(t, marker)
}

func TestStartKeepsAWalletTheNodeAccepted(t *testing.T) {
	useTempHome(t)
	o := newTestOrchestrator(t)
	o.WalletSvc = newSeededWalletService(t)
	cfg := thunderConfig(t, o)
	dir, _, ok := o.sidechainWalletDir(cfg)
	require.True(t, ok)
	writeWallet(t, dir, "wallet A")

	o.process.mu.Lock()
	o.process.lastExited[cfg.Name] = refusedRun("node stopped")
	o.process.mu.Unlock()

	require.NoError(t, o.parkRefusedWallet(cfg))
	require.Equal(t, "wallet A", readState(t, filepath.Join(dir, sidechainWalletFile)))
}

// A running sidechain restarts only when its wallet.mdb is not the one of the
// wallet the sidechains load.
func TestReloadSelectsTheSidechainsWithAnotherWallet(t *testing.T) {
	useTempHome(t)
	o := newTestOrchestrator(t)
	svc := newSeededWalletService(t)
	o.WalletSvc = svc
	first := svc.SidechainWalletID()
	cfg := thunderConfig(t, o)
	dir, _, ok := o.sidechainWalletDir(cfg)
	require.True(t, ok)

	staleNames := func() []string {
		stale, err := o.sidechainsWithAnotherWallet()
		require.NoError(t, err)
		names := make([]string, len(stale))
		for i, c := range stale {
			names[i] = c.Name
		}
		return names
	}

	t.Run("a stopped sidechain needs no restart", func(t *testing.T) {
		require.Empty(t, staleNames())
	})

	o.process.AdoptProcess(cfg, os.Getpid())
	t.Cleanup(func() { o.process.Remove(cfg.Name) })

	t.Run("a wallet.mdb from before the stamp is the starter wallet's", func(t *testing.T) {
		writeWallet(t, dir, "starter wallet")
		loaded, err := o.LoadedSidechainWallet(cfg)
		require.NoError(t, err)
		require.Equal(t, first, loaded)
		require.Empty(t, staleNames())
	})

	t.Run("the same wallet needs no restart", func(t *testing.T) {
		require.NoError(t, os.WriteFile(filepath.Join(dir, walletStampFile), []byte(first+"\n"), 0o644))
		require.Empty(t, staleNames())
	})

	t.Run("another active wallet needs a restart", func(t *testing.T) {
		_, err := svc.GenerateWallet("B", "", "", []wallet.SidechainSlot{{Slot: 9, Name: "Thunder"}})
		require.NoError(t, err)
		require.NotEqual(t, first, svc.SidechainWalletID())
		require.Equal(t, []string{cfg.Name}, staleNames())
	})
}

func TestStatusNamesTheLoadedSidechainWallet(t *testing.T) {
	useTempHome(t)
	o := newTestOrchestrator(t)
	svc := newSeededWalletService(t)
	o.WalletSvc = svc
	cfg := thunderConfig(t, o)
	dir, _, ok := o.sidechainWalletDir(cfg)
	require.True(t, ok)

	require.Empty(t, o.Status(cfg.Name).LoadedWalletID, "a sidechain that never started holds no wallet")

	require.NoError(t, alignWalletState(dir, "", svc.SidechainWalletID(), svc.StarterWalletID()))
	require.Equal(t, svc.SidechainWalletID(), o.Status(cfg.Name).LoadedWalletID)
	require.Empty(t, o.Status("enforcer").LoadedWalletID)
}

// A wallet change between the swap and the seed file must not give the node a
// seed that does not match the wallet.mdb.
func TestStarterFollowsTheAlignedWallet(t *testing.T) {
	useTempHome(t)
	o := newTestOrchestrator(t)
	svc := newSeededWalletService(t)
	o.WalletSvc = svc
	first := svc.SidechainWalletID()
	cfg := thunderConfig(t, o)

	walletID, err := o.alignSidechainState(cfg)
	require.NoError(t, err)
	require.Equal(t, first, walletID)

	_, err = svc.GenerateWallet("B", "", "", []wallet.SidechainSlot{{Slot: 9, Name: "Thunder"}})
	require.NoError(t, err)
	require.NotEqual(t, first, svc.SidechainWalletID())

	var opts StartOpts
	require.NoError(t, o.injectSidechainStarter(cfg, &opts, walletID))
	starter := ""
	for _, arg := range opts.TargetArgs {
		if path, ok := strings.CutPrefix(arg, "--mnemonic-seed-phrase-path="); ok {
			starter = path
		}
	}
	require.NotEmpty(t, starter, "no starter in %v", opts.TargetArgs)
	want, err := svc.GetOrDeriveSidechainStarterFor(first, 9, "Thunder")
	require.NoError(t, err)
	require.Equal(t, want, readState(t, starter))
}

// A refused wallet.mdb is handled before a wallet change moves another wallet's
// file in, so the refusal never parks a valid wallet.
func TestRefusalIsHandledBeforeTheSwap(t *testing.T) {
	useTempHome(t)
	o := newTestOrchestrator(t)
	svc := newSeededWalletService(t)
	o.WalletSvc = svc
	first := svc.SidechainWalletID()
	cfg := thunderConfig(t, o)
	dir, _, ok := o.sidechainWalletDir(cfg)
	require.True(t, ok)

	_, err := o.alignSidechainState(cfg)
	require.NoError(t, err)
	writeWallet(t, dir, "wallet A")
	second, err := svc.GenerateWallet("B", "", "", []wallet.SidechainSlot{{Slot: 9, Name: "Thunder"}})
	require.NoError(t, err)
	_, err = o.alignSidechainState(cfg)
	require.NoError(t, err)
	writeWallet(t, dir, "refused by the node")

	o.process.mu.Lock()
	o.process.lastExited[cfg.Name] = refusedRun("Error: " + seedRefusal)
	o.process.mu.Unlock()

	require.NoError(t, svc.SwitchWallet(first))
	walletID, err := o.alignSidechainState(cfg)
	require.NoError(t, err)
	require.Equal(t, first, walletID)
	require.Equal(t, "wallet A", readState(t, filepath.Join(dir, sidechainWalletFile)))
	require.Equal(t, "refused by the node", readState(t, filepath.Join(dir, "wallet.mdb.network-wallet-external")))
	require.NoFileExists(t, filepath.Join(dir, "wallet.mdb.network-wallet-"+second.ID))

	// The start hook sees the same run, and must not park the restored wallet.
	require.NoError(t, o.parkRefusedWallet(cfg))
	require.Equal(t, "wallet A", readState(t, filepath.Join(dir, sidechainWalletFile)))
}

func TestEachWalletHasItsOwnStarterFile(t *testing.T) {
	svc := newSeededWalletService(t)
	first := svc.SidechainWalletID()
	second, err := svc.GenerateWallet("B", "", "", []wallet.SidechainSlot{{Slot: 9, Name: "Thunder"}})
	require.NoError(t, err)

	pathA, err := svc.WriteSidechainStarterFor(first, 9)
	require.NoError(t, err)
	pathB, err := svc.WriteSidechainStarterFor(second.ID, 9)
	require.NoError(t, err)

	require.NotEqual(t, pathA, pathB)
	starterA, err := svc.GetOrDeriveSidechainStarterFor(first, 9, "Thunder")
	require.NoError(t, err)
	require.Equal(t, starterA, readState(t, pathA), "a later start for another wallet changed the file")
}

func TestStatusShowsAnExternalWallet(t *testing.T) {
	useTempHome(t)
	o := newTestOrchestrator(t)
	o.WalletSvc = newSeededWalletService(t)
	cfg := thunderConfig(t, o)
	dir, _, ok := o.sidechainWalletDir(cfg)
	require.True(t, ok)

	require.False(t, o.Status(cfg.Name).HasExternalWallet)
	writeWallet(t, dir, "made by hand")
	require.NoError(t, parkWallet(filepath.Join(dir, sidechainWalletFile), walletParkKey(externalWalletID, "")))
	require.True(t, o.Status(cfg.Name).HasExternalWallet)
}

// eCash parks under its own key, so a wallet parked before this release stays
// findable.
func TestRefusalOnECashParksUnderTheECashKey(t *testing.T) {
	useTempHome(t)
	o := newTestOrchestrator(t)
	o.WalletSvc = newSeededWalletService(t)
	o.setNetwork(string(config.NetworkECash))
	cfg := thunderConfig(t, o)
	dir, ecashID, ok := o.sidechainWalletDir(cfg)
	require.True(t, ok)
	require.Equal(t, netcatalog.ECashID, ecashID)
	writeWallet(t, dir, "refused on ecash")
	o.process.mu.Lock()
	o.process.lastExited[cfg.Name] = refusedRun("Error: " + seedRefusal)
	o.process.mu.Unlock()

	require.NoError(t, o.parkRefusedWallet(cfg))

	require.NoFileExists(t, filepath.Join(dir, sidechainWalletFile))
	require.Equal(t, "refused on ecash", readState(t, filepath.Join(dir, "wallet.mdb.network-wallet-external-ecash-ecash")))
}

// A daemon the swap skipped while it ran gets the wallet and the seed of the
// active wallet once it stops, never the old seed against the new file.
func TestRealignGivesAStoppedDaemonTheActiveWallet(t *testing.T) {
	useTempHome(t)
	o := newTestOrchestrator(t)
	svc := newSeededWalletService(t)
	o.WalletSvc = svc
	first := svc.SidechainWalletID()
	cfg := thunderConfig(t, o)
	dir, _, ok := o.sidechainWalletDir(cfg)
	require.True(t, ok)
	_, err := o.alignSidechainState(cfg)
	require.NoError(t, err)
	writeWallet(t, dir, "wallet A")

	second, err := svc.GenerateWallet("B", "", "", []wallet.SidechainSlot{{Slot: 9, Name: "Thunder"}})
	require.NoError(t, err)
	opts := StartOpts{TargetArgs: []string{"--headless", "--mnemonic-seed-phrase-path=/old/starter"}}
	require.NoError(t, o.realignSidechainWallet(cfg, &opts))

	require.Equal(t, second.ID+"\n", readState(t, filepath.Join(dir, walletStampFile)))
	require.Equal(t, "wallet A", readState(t, filepath.Join(dir, "wallet.mdb.network-wallet-"+first)))
	var starters []string
	for _, arg := range opts.TargetArgs {
		if path, ok := strings.CutPrefix(arg, "--mnemonic-seed-phrase-path="); ok {
			starters = append(starters, path)
		}
	}
	require.Len(t, starters, 1)
	want, err := svc.GetOrDeriveSidechainStarterFor(second.ID, 9, "Thunder")
	require.NoError(t, err)
	require.Equal(t, want, readState(t, starters[0]))
}

func TestLockStartsNoSidechainReload(t *testing.T) {
	useTempHome(t)
	o := newTestOrchestrator(t)
	svc := newSeededWalletService(t)
	o.WalletSvc = svc
	require.NoError(t, svc.EncryptWallet("pass"))

	reloaded, err := o.reloadAfterWalletChange(t.Context())
	require.NoError(t, err)
	require.True(t, reloaded, "an unlocked wallet reloads")

	require.NoError(t, svc.LockWallet())
	reloaded, err = o.reloadAfterWalletChange(t.Context())
	require.NoError(t, err)
	require.False(t, reloaded, "a lock reloads nothing")
}

// Restored words get a wallet.mdb of their own. The one of the BitWindow wallet
// is kept aside, and comes back with the reset.
func TestRestoredWordsKeepTheOldWalletAside(t *testing.T) {
	useTempHome(t)
	o := newTestOrchestrator(t)
	svc := newSeededWalletService(t)
	o.WalletSvc = svc
	o.newestSidechainBlock = func(context.Context, int) (string, error) { return "", nil }
	node := &fakeZSide{failAt: -1, unspent: map[int]bool{5: true}}
	cfg, err := o.getConfig("bitnames2")
	require.NoError(t, err)
	cfg.Host, cfg.Port = node.serve(t)
	dir, _, ok := o.sidechainWalletDir(cfg)
	require.True(t, ok)
	live := filepath.Join(dir, sidechainWalletFile)
	marker := filepath.Join(dir, addressGapFile)
	walletID := svc.SidechainWalletID()

	start := func() string {
		t.Helper()
		key, err := o.alignSidechainState(cfg)
		require.NoError(t, err)
		var opts StartOpts
		require.NoError(t, o.injectSidechainStarter(cfg, &opts, key))
		path, ok := strings.CutPrefix(opts.TargetArgs[0], "--mnemonic-seed-phrase-path=")
		require.True(t, ok)
		return readState(t, path)
	}

	own := start()
	require.NoFileExists(t, marker)
	writeWallet(t, dir, "own")

	words := "risk scheme quiz bulk brother vivid agree chimney tattoo uniform mass elbow"
	require.NoError(t, svc.RestoreSidechainWallet(cfg.Slot, cfg.DisplayName, words))
	o.process.AdoptProcess(cfg, os.Getpid())
	stale, err := o.sidechainsWithAnotherWallet()
	require.NoError(t, err)
	require.Len(t, stale, 1, "a running node restarts with the restored words")
	o.process.Remove(cfg.Name)

	require.Equal(t, words, start())
	require.NoFileExists(t, live, "the node makes a wallet.mdb for the restored words")
	loaded, err := o.LoadedSidechainWallet(cfg)
	require.NoError(t, err)
	require.Equal(t, walletID, loaded)

	require.FileExists(t, marker)
	found, err := o.scanAddressGap(context.Background(), cfg)
	require.NoError(t, err)
	require.True(t, found)
	require.Equal(t, 2*addressGap, node.next, "a coin in the first batch needs a second one")
	require.NoFileExists(t, marker)
	writeWallet(t, dir, "restored")
	require.Equal(t, words, start())
	require.NoFileExists(t, marker, "the next start does not scan again")

	require.NoError(t, svc.ResetSidechainWallet(cfg.Slot, cfg.DisplayName))
	require.Equal(t, own, start())
	require.Equal(t, "own", readState(t, live))

	require.NoError(t, svc.RestoreSidechainWallet(cfg.Slot, cfg.DisplayName, words))
	require.Equal(t, words, start())
	require.Equal(t, "restored", readState(t, live))
}
