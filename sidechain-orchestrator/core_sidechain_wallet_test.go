package orchestrator

import (
	"encoding/json"
	"net"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"slices"
	"strconv"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/config"
	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/wallet"
	"github.com/btcsuite/btcd/chaincfg"
	"github.com/stretchr/testify/require"
)

// fakeCoreNode keeps descriptor wallets the way Core does: a wallet stays on
// disk after an unload, and only a loaded wallet answers.
type fakeCoreNode struct {
	mu      sync.Mutex
	descs   map[string][]string
	loaded  map[string]bool
	imports map[string]int
}

func newFakeCoreNode(t *testing.T) (*fakeCoreNode, int) {
	t.Helper()
	f := &fakeCoreNode{descs: map[string][]string{}, loaded: map[string]bool{}, imports: map[string]int{}}
	srv := httptest.NewServer(http.HandlerFunc(f.serve))
	t.Cleanup(srv.Close)
	_, portText, err := net.SplitHostPort(strings.TrimPrefix(srv.URL, "http://"))
	require.NoError(t, err)
	port, err := strconv.Atoi(portText)
	require.NoError(t, err)
	return f, port
}

func (f *fakeCoreNode) serve(w http.ResponseWriter, r *http.Request) {
	var req struct {
		Method string            `json:"method"`
		Params []json.RawMessage `json:"params"`
	}
	if err := json.NewDecoder(r.Body).Decode(&req); err != nil {
		http.Error(w, err.Error(), http.StatusBadRequest)
		return
	}
	walletName := strings.TrimPrefix(r.URL.Path, "/wallet/")
	param := func(i int) string {
		var s string
		_ = json.Unmarshal(req.Params[i], &s)
		return s
	}
	f.mu.Lock()
	result, code, msg := f.answer(req.Method, walletName, param, req.Params)
	f.mu.Unlock()
	if msg != "" {
		_ = json.NewEncoder(w).Encode(map[string]any{"error": map[string]any{"code": code, "message": msg}})
		return
	}
	_ = json.NewEncoder(w).Encode(map[string]any{"result": result})
}

func (f *fakeCoreNode) answer(method, walletName string, param func(int) string, params []json.RawMessage) (any, int, string) {
	switch method {
	case "listwallets":
		names := []string{}
		for name := range f.loaded {
			names = append(names, name)
		}
		slices.Sort(names)
		return names, 0, ""
	case "createwallet":
		name := param(0)
		if _, ok := f.descs[name]; ok {
			return nil, -4, "Wallet file verification failed. Database already exists."
		}
		f.descs[name] = nil
		f.loaded[name] = true
		return map[string]any{"name": name}, 0, ""
	case "loadwallet":
		name := param(0)
		if _, ok := f.descs[name]; !ok {
			return nil, -18, "Wallet file not found."
		}
		if f.loaded[name] {
			return nil, -35, "Wallet is already loaded."
		}
		f.loaded[name] = true
		return map[string]any{"name": name}, 0, ""
	case "unloadwallet":
		name := param(0)
		if !f.loaded[name] {
			return nil, -18, "Requested wallet does not exist or is not loaded"
		}
		delete(f.loaded, name)
		return map[string]any{}, 0, ""
	}
	if !f.loaded[walletName] {
		return nil, -18, "Requested wallet does not exist or is not loaded"
	}
	switch method {
	case "importdescriptors":
		var imports []wallet.ImportDescriptor
		_ = json.Unmarshal(params[0], &imports)
		results := make([]map[string]any, len(imports))
		for i, imp := range imports {
			f.descs[walletName] = append(f.descs[walletName], imp.Desc)
			results[i] = map[string]any{"success": true}
		}
		f.imports[walletName]++
		return results, 0, ""
	case "listdescriptors":
		listed := []any{}
		for _, desc := range f.descs[walletName] {
			listed = append(listed, map[string]any{"desc": desc, "active": true, "internal": strings.Contains(desc, "/1/*)"), "timestamp": 1})
		}
		return map[string]any{"descriptors": listed}, 0, ""
	}
	return nil, -32601, "Method not found"
}

func (f *fakeCoreNode) loadedWallets() []string {
	f.mu.Lock()
	defer f.mu.Unlock()
	names := []string{}
	for name := range f.loaded {
		names = append(names, name)
	}
	slices.Sort(names)
	return names
}

func (f *fakeCoreNode) walletsOnDisk() []string {
	f.mu.Lock()
	defer f.mu.Unlock()
	names := []string{}
	for name := range f.descs {
		names = append(names, name)
	}
	slices.Sort(names)
	return names
}

// runningBBC gives a test orchestrator a running, connected bbc node served by
// a fake Core.
func runningBBC(t *testing.T, o *Orchestrator) (*fakeCoreNode, BinaryConfig) {
	t.Helper()
	node, port := newFakeCoreNode(t)
	cfg, err := o.getConfig("bbc")
	require.NoError(t, err)
	require.True(t, isCoreSidechain(cfg))
	cfg.Port = port
	o.mu.Lock()
	o.configs[cfg.Name] = cfg
	o.mu.Unlock()

	dirs, ok := config.DirConfigByName(cfg.Name)
	require.True(t, ok)
	datadir := dirs.DatadirNetwork(config.Network(o.CurrentNetwork()), "")
	require.NoError(t, os.MkdirAll(datadir, 0o755))
	require.NoError(t, os.WriteFile(filepath.Join(datadir, ".cookie"), []byte("__cookie__:secret"), 0o600))

	o.process.AdoptProcess(cfg, os.Getpid())
	t.Cleanup(func() { o.process.Remove(cfg.Name) })
	mon := o.getOrCreateMonitor(cfg.Name, NewHealthChecker(cfg), nil)
	mon.mu.Lock()
	mon.connected = true
	mon.mu.Unlock()
	return node, cfg
}

func newBBCOrchestrator(t *testing.T) (*Orchestrator, *wallet.Service) {
	t.Helper()
	useTempHome(t)
	o := newTestOrchestrator(t)
	o.NetParams = wallet.StaticParams(&chaincfg.SigNetParams)
	svc := newSeededWalletService(t)
	o.WalletSvc = svc
	return o, svc
}

func TestCoreSidechainServesTheWalletOfTheActiveWallet(t *testing.T) {
	o, svc := newBBCOrchestrator(t)
	node, cfg := runningBBC(t, o)
	starter := svc.StarterWalletID()

	require.NoError(t, o.ensureCoreSidechainWallet(t.Context(), cfg))
	require.Equal(t, []string{"orchestrator"}, node.loadedWallets())
	require.Equal(t, "orchestrator", o.CoreSidechainWallet(cfg))
	loaded, err := o.LoadedSidechainWallet(cfg)
	require.NoError(t, err)
	require.Equal(t, starter, loaded)

	second, err := svc.GenerateWallet("B", "", "", nil)
	require.NoError(t, err)
	require.Equal(t, second.ID, svc.SidechainWalletID())
	require.Equal(t, "orchestrator-"+second.ID, o.CoreSidechainWallet(cfg), "the RPCs follow the active wallet before the load ends")
	loaded, err = o.LoadedSidechainWallet(cfg)
	require.NoError(t, err)
	require.Equal(t, starter, loaded)

	require.NoError(t, o.ReloadSidechainWallets(t.Context()))
	require.Equal(t, []string{"orchestrator-" + second.ID}, node.loadedWallets())
	loaded, err = o.LoadedSidechainWallet(cfg)
	require.NoError(t, err)
	require.Equal(t, second.ID, loaded)

	require.NoError(t, svc.SwitchWallet(starter))
	require.NoError(t, o.ReloadSidechainWallets(t.Context()))
	require.Equal(t, []string{"orchestrator"}, node.loadedWallets())
	require.Equal(t, []string{"orchestrator", "orchestrator-" + second.ID}, node.walletsOnDisk())
	node.mu.Lock()
	defer node.mu.Unlock()
	require.Equal(t, 1, node.imports["orchestrator"], "a load must not import the keys again")
	require.Equal(t, 1, node.imports["orchestrator-"+second.ID])
}

func TestCoreSidechainKeepsTheStarterWalletForAWatchOnlyWallet(t *testing.T) {
	o, svc := newBBCOrchestrator(t)
	node, cfg := runningBBC(t, o)
	require.NoError(t, o.ensureCoreSidechainWallet(t.Context(), cfg))

	require.NoError(t, svc.CreateWatchOnlyWallet("watch", "wpkh(tpubD6NzVbkrYhZ4XgiXtGrdW5XDAPFCL9h7we1vwNCpn8tGbBcgfVYjXyhWo4E1xkh56hjod1RhGjxbaTLV3X4FyWuejifB9jusQ46QzG87VKp/0/*)", ""))
	var watchID string
	for _, w := range svc.GetAllWallets() {
		if w.Name == "watch" {
			watchID = w.ID
		}
	}
	require.NotEmpty(t, watchID)
	require.NoError(t, svc.SwitchWallet(watchID))
	require.Equal(t, svc.StarterWalletID(), svc.SidechainWalletID())

	require.NoError(t, o.ReloadSidechainWallets(t.Context()))
	require.Equal(t, []string{"orchestrator"}, node.loadedWallets())
	require.Equal(t, []string{"orchestrator"}, node.walletsOnDisk())
}

// A deleted wallet leaves its Core wallet on disk. It is unloaded, and a reset
// finds it in the wallets directory of the node.
func TestDeletedWalletKeepsItsCoreSidechainWallet(t *testing.T) {
	o, svc := newBBCOrchestrator(t)
	node, cfg := runningBBC(t, o)
	second, err := svc.GenerateWallet("B", "", "", nil)
	require.NoError(t, err)
	require.NoError(t, o.ensureCoreSidechainWallet(t.Context(), cfg))
	require.Equal(t, []string{"orchestrator-" + second.ID}, node.loadedWallets())

	require.NoError(t, svc.DeleteWallet(second.ID))
	require.NoError(t, o.ReloadSidechainWallets(t.Context()))

	require.Equal(t, []string{"orchestrator"}, node.loadedWallets())
	require.Equal(t, []string{"orchestrator", "orchestrator-" + second.ID}, node.walletsOnDisk())

	dirs, ok := config.DirConfigByName(cfg.Name)
	require.True(t, ok)
	network := config.Network(o.CurrentNetwork())
	networkDir := dirs.DatadirNetwork(network, "")
	require.NoError(t, os.MkdirAll(filepath.Join(networkDir, "wallets", "orchestrator-"+second.ID), 0o755))
	require.Contains(t, dirs.GetWalletPaths(networkDir, network, o.log), filepath.Join(networkDir, "wallets"))
}

// After a delete of the last wallet, the Core wallet "orchestrator" holds the
// keys of the old seed. The new starter wallet must never use it, and the old
// wallet stays on disk.
func TestNewStarterWalletNeverUsesTheCoreWalletOfADeletedSeed(t *testing.T) {
	o, svc := newBBCOrchestrator(t)
	node, cfg := runningBBC(t, o)
	old := svc.StarterWalletID()
	require.NoError(t, o.ensureCoreSidechainWallet(t.Context(), cfg))
	node.mu.Lock()
	oldDescs := slices.Clone(node.descs["orchestrator"])
	node.mu.Unlock()

	require.NoError(t, svc.DeleteWallet(old))
	fresh, err := svc.GenerateWallet("C", "", "", nil)
	require.NoError(t, err)
	require.Equal(t, fresh.ID, svc.StarterWalletID())

	require.NoError(t, o.ReloadSidechainWallets(t.Context()))

	require.Equal(t, []string{"orchestrator-" + fresh.ID}, node.loadedWallets())
	require.Equal(t, "orchestrator-"+fresh.ID, o.CoreSidechainWallet(cfg))
	node.mu.Lock()
	defer node.mu.Unlock()
	require.Equal(t, oldDescs, node.descs["orchestrator"], "the old seed's wallet got other keys")
}

// A switch while the node boots finds no connected node. The boot loads the
// wallet that is active when the node answers.
func TestReloadLeavesABootingCoreSidechainToItsBoot(t *testing.T) {
	o, svc := newBBCOrchestrator(t)
	node, cfg := runningBBC(t, o)
	mon := o.monitor(cfg.Name)
	mon.mu.Lock()
	mon.connected = false
	mon.mu.Unlock()

	second, err := svc.GenerateWallet("B", "", "", nil)
	require.NoError(t, err)
	require.NoError(t, o.ReloadSidechainWallets(t.Context()))
	require.Empty(t, node.loadedWallets())

	require.NoError(t, o.ensureCoreSidechainWallet(t.Context(), cfg))
	require.Equal(t, []string{"orchestrator-" + second.ID}, node.loadedWallets())
}

// Two fast switches race the boot load against the reload. Each load reads
// the active wallet when it starts, so the node ends with the last one only.
func TestFastSwitchesEndWithTheLastWallet(t *testing.T) {
	o, svc := newBBCOrchestrator(t)
	node, cfg := runningBBC(t, o)
	starter := svc.StarterWalletID()
	second, err := svc.GenerateWallet("B", "", "", nil)
	require.NoError(t, err)

	var wg sync.WaitGroup
	errs := make([]error, 4)
	for i := range errs {
		wg.Go(func() {
			if i%2 == 0 {
				errs[i] = o.ensureCoreSidechainWallet(t.Context(), cfg)
				return
			}
			errs[i] = o.ReloadSidechainWallets(t.Context())
		})
		if i == 1 {
			require.NoError(t, svc.SwitchWallet(starter))
		}
	}
	wg.Wait()
	for _, err := range errs {
		require.NoError(t, err)
	}
	require.NoError(t, svc.SwitchWallet(second.ID))
	require.NoError(t, o.ReloadSidechainWallets(t.Context()))

	require.Equal(t, []string{"orchestrator-" + second.ID}, node.loadedWallets())
	loaded, err := o.LoadedSidechainWallet(cfg)
	require.NoError(t, err)
	require.Equal(t, second.ID, loaded)
}

// A wallet change while the node was down finds no node. The automatic
// restart loads the wallet once the node answers.
func TestRestartedCoreSidechainLoadsTheActiveWallet(t *testing.T) {
	o, svc := newBBCOrchestrator(t)
	node, cfg := runningBBC(t, o)
	require.NoError(t, o.ensureCoreSidechainWallet(t.Context(), cfg))
	mon := o.monitor(cfg.Name)
	mon.mu.Lock()
	mon.connected = false
	mon.mu.Unlock()

	second, err := svc.GenerateWallet("B", "", "", nil)
	require.NoError(t, err)
	require.NoError(t, o.ReloadSidechainWallets(t.Context()))
	require.Equal(t, []string{"orchestrator"}, node.loadedWallets())

	o.loadCoreSidechainWalletWhenUp(cfg, mon)
	mon.mu.Lock()
	mon.connected = true
	mon.mu.Unlock()
	o.binariesChanged.notify()

	require.Eventually(t, func() bool {
		return slices.Equal([]string{"orchestrator-" + second.ID}, node.loadedWallets())
	}, 5*time.Second, 10*time.Millisecond)
}

// A new run of the node, after a crash, names no loaded wallet until a load.
func TestLoadedCoreSidechainWalletBelongsToOneRun(t *testing.T) {
	o, _ := newBBCOrchestrator(t)
	_, cfg := runningBBC(t, o)
	require.NoError(t, o.ensureCoreSidechainWallet(t.Context(), cfg))

	o.process.Remove(cfg.Name)
	o.process.AdoptProcess(cfg, os.Getpid())

	loaded, err := o.LoadedSidechainWallet(cfg)
	require.NoError(t, err)
	require.Empty(t, loaded)
}
