package orchestrator

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"regexp"
	"strings"
	"sync"
	"time"

	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/config"
	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/config/netcatalog"
	commonv1 "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/cusf/common/v1"
	enforcerpb "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/cusf/mainchain/v1"
	enforcerrpc "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/cusf/mainchain/v1/mainchainv1connect"
	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/sidechain"
	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/wallet"
	"github.com/samber/lo"
	"google.golang.org/protobuf/types/known/wrapperspb"
)

// walletStampFile names the wallet whose wallet.mdb a sidechain datadir holds.
const walletStampFile = ".wallet"

const sidechainWalletFile = "wallet.mdb"

// externalWalletID parks a wallet.mdb whose seed no wallet here made.
const externalWalletID = "external"

// walletSwapExitTimeout bounds the wait for a stopped sidechain to exit.
const walletSwapExitTimeout = 30 * time.Second

// seedRefusal is what a node prints when wallet.mdb holds another seed than
// the one it starts with.
const seedRefusal = "seed has already been set"

// lostTipRefusal is what zSide prints when wallet.mdb synced to a block that
// data.mdb does not hold.
var lostTipRefusal = regexp.MustCompile(`Wallet task error: .*archive error: no (header with hash|height info for block hash) `)

// lostTipParkKey parks a wallet.mdb whose chain is gone. The node builds a new
// one from the starter seed and scans the chain it has.
const lostTipParkKey = "lost-chain"

// addressGapFile marks a wallet rebuilt from its seed whose address scan is not done.
// It holds the batch the scan derived and has not checked.
const addressGapFile = ".address-gap"

// addressGap is the BIP44 gap: the scan stops after this many unused
// addresses. The wallet finds coins only at the addresses it derived.
const addressGap = 20

// walletParkKey scopes a parked wallet.mdb to its wallet and, on eCash, to the
// eCash network, because eCash and mainnet share one datadir layout.
func walletParkKey(walletID, ecashID string) string {
	if ecashID == "" {
		return "wallet-" + walletID
	}
	return "wallet-" + walletID + "-ecash-" + ecashID
}

// walletAlignMu serializes the moves, because two starts of one stopped
// sidechain both run before either registers a process.
var walletAlignMu sync.Mutex

func (o *Orchestrator) waitForWallet(ctx context.Context) error {
	if o.WalletSvc == nil || o.WalletSvc.State() == wallet.StateUnlocked {
		return nil
	}
	subCtx, cancel := context.WithCancel(ctx)
	defer cancel()
	sub := o.WalletSvc.Subscribe(subCtx)
	for o.WalletSvc.State() != wallet.StateUnlocked {
		select {
		case <-ctx.Done():
			return ctx.Err()
		case <-sub:
		}
	}
	return nil
}

func (o *Orchestrator) prepareSidechainWallet(ctx context.Context, cfg BinaryConfig, opts *StartOpts) (string, error) {
	if o.opensSidechainWindow(cfg, *opts) {
		return "", nil
	}
	if cfg.ChainLayer == 2 && cfg.Slot > 0 {
		if err := o.waitForWallet(ctx); err != nil {
			return "", err
		}
	}
	walletID, err := o.alignSidechainState(cfg)
	if err != nil {
		return "", err
	}
	if err := o.injectSidechainStarter(cfg, opts, walletID); err != nil {
		return "", err
	}
	return walletID, nil
}

// alignSidechainState gives a sidechain the chain and the wallet it starts
// with, and returns the key of that wallet. The start must write the words of
// that same key, or the node refuses the wallet.mdb. Empty for a sidechain that
// keeps no wallet file.
func (o *Orchestrator) alignSidechainState(cfg BinaryConfig) (string, error) {
	// The refused wallet.mdb is the live one only until a swap moves it.
	if err := o.parkRefusedWallet(cfg); err != nil {
		return "", err
	}
	dir, ecashID, ok := o.sidechainWalletDir(cfg)
	// A running daemon holds its database open.
	if !ok || o.process.IsRunning(cfg.Name) {
		return "", nil
	}
	key := o.WalletSvc.SidechainWalletKey(cfg.Slot)
	if key == "" {
		return "", nil
	}
	walletAlignMu.Lock()
	defer walletAlignMu.Unlock()
	before, err := readWalletStamp(dir)
	if err != nil {
		return "", err
	}
	// The node finds only the coins of addresses it derived, so restored words
	// need a scan. It is marked first, so a start that stops halfway keeps it.
	if wallet.HoldsRestoredWords(key) && before != key {
		if err := os.MkdirAll(dir, 0o755); err != nil {
			return "", fmt.Errorf("create %s: %w", dir, err)
		}
		if err := writeAddressScan(filepath.Join(dir, addressGapFile), addressScan{}); err != nil {
			return "", err
		}
	}
	if err := alignWalletState(dir, ecashID, key, o.WalletSvc.StarterWalletID()); err != nil {
		return "", err
	}
	return key, nil
}

// sidechainWalletDir is the directory a sidechain keeps wallet.mdb in. ok is
// false for a binary with no such file.
func (o *Orchestrator) sidechainWalletDir(cfg BinaryConfig) (dir, ecashID string, ok bool) {
	if cfg.ChainLayer != 2 || cfg.IsBitcoinCore || o.WalletSvc == nil {
		return "", "", false
	}
	dc, found := config.DirConfigByName(cfg.Name)
	if !found {
		return "", "", false
	}
	network := config.Network(o.CurrentNetwork())
	if network == config.NetworkECash {
		ecashID = netcatalog.ECashID
	}
	bitcoinOverride := ""
	if o.BitcoinConf != nil {
		bitcoinOverride = o.BitcoinConf.DetectedDataDir
	}
	return dc.DatadirNetwork(network, bitcoinOverride), ecashID, true
}

// alignWalletState puts the wallet.mdb of walletID in dir and stamps dir with
// it. The wallet.mdb of another wallet is parked under that wallet, never
// deleted. One with no stamp is from before the stamp existed, when every
// sidechain loaded legacyOwner.
func alignWalletState(dir, ecashID, walletID, legacyOwner string) error {
	stampPath := filepath.Join(dir, walletStampFile)
	raw, err := os.ReadFile(stampPath)
	if err != nil && !errors.Is(err, os.ErrNotExist) {
		return fmt.Errorf("read %s: %w", stampPath, err)
	}
	stamped := strings.TrimSpace(string(raw))

	live := filepath.Join(dir, sidechainWalletFile)
	exists, err := pathExists(live)
	if err != nil {
		return fmt.Errorf("read %s before parking it: %w", live, err)
	}
	if stamped == "" && exists {
		stamped = legacyOwner
		if stamped == "" {
			stamped = externalWalletID
		}
	}

	if stamped != walletID && exists {
		if err := parkWallet(live, walletParkKey(stamped, ecashID)); err != nil {
			return err
		}
		exists = false
	}
	// The stamp goes before the restore, so a start after a restore that
	// stopped halfway finishes it.
	if strings.TrimSpace(string(raw)) != walletID {
		if err := os.MkdirAll(dir, 0o755); err != nil {
			return fmt.Errorf("create %s: %w", dir, err)
		}
		if err := os.WriteFile(stampPath, []byte(walletID+"\n"), 0o644); err != nil {
			return fmt.Errorf("stamp %s with wallet %s: %w", dir, walletID, err)
		}
	}
	if exists {
		return nil
	}
	incoming, ok := latestParkedPath(live, walletParkKey(walletID, ecashID))
	if !ok {
		return nil
	}
	if err := os.Rename(incoming, live); err != nil {
		return fmt.Errorf("restore %s from %s: %w", live, incoming, err)
	}
	return nil
}

// readWalletStamp returns the key of the wallet.mdb in dir, empty with no stamp.
func readWalletStamp(dir string) (string, error) {
	raw, err := os.ReadFile(filepath.Join(dir, walletStampFile))
	if err != nil && !errors.Is(err, os.ErrNotExist) {
		return "", fmt.Errorf("read the wallet stamp in %s: %w", dir, err)
	}
	return strings.TrimSpace(string(raw)), nil
}

func parkWallet(live, key string) error {
	inUse, err := lmdbInUse(live)
	if err != nil {
		return fmt.Errorf("read the lock of %s: %w", live, err)
	}
	if inUse {
		return fmt.Errorf("a running node holds %s open; stop it before the wallet changes", live)
	}
	parked, err := freeParkedPath(live, key)
	if err != nil {
		return err
	}
	if err := os.Rename(live, parked); err != nil {
		return fmt.Errorf("park %s under %s: %w", live, key, err)
	}
	return nil
}

// lmdbInUse reports whether a process holds the LMDB environment in envDir open.
func lmdbInUse(envDir string) (bool, error) {
	info, err := os.Stat(envDir)
	if errors.Is(err, os.ErrNotExist) {
		return false, nil
	}
	if err != nil {
		return false, err
	}
	if !info.IsDir() {
		return false, nil
	}
	return lmdbLockHeld(filepath.Join(envDir, "lock.mdb"))
}

func pathExists(path string) (bool, error) {
	switch _, err := os.Stat(path); {
	case err == nil:
		return true, nil
	case errors.Is(err, os.ErrNotExist):
		return false, nil
	default:
		return false, err
	}
}

func (o *Orchestrator) beforeStart(_ context.Context, cfg BinaryConfig) error {
	if cfg.Name == "enforcer" {
		return o.wipeRefusedEnforcerDB()
	}
	return o.parkRefusedWallet(cfg)
}

// parkRefusedWallet moves aside the wallet.mdb the last run refused, so the
// next start makes one for the wallet the sidechain loads. It keeps the file,
// and acts one time for each refused run.
func (o *Orchestrator) parkRefusedWallet(cfg BinaryConfig) error {
	dir, ecashID, ok := o.sidechainWalletDir(cfg)
	if !ok || o.process.IsRunning(cfg.Name) {
		return nil
	}
	last := o.process.LatestRun(cfg.Name)
	if last == nil {
		return nil
	}
	var key, msg string
	switch {
	case refusedSeed(last):
		key, msg = walletParkKey(externalWalletID, ecashID), "parked a wallet.mdb that holds a seed no wallet here made"
	case lostWalletTip(last):
		key, msg = lostTipParkKey, "parked a wallet.mdb synced to a chain the node does not hold"
	default:
		return nil
	}
	if handled, _ := o.refusedRuns.Load(cfg.Name); handled == last {
		return nil
	}
	live := filepath.Join(dir, sidechainWalletFile)
	exists, err := pathExists(live)
	if err != nil {
		return fmt.Errorf("read %s before parking it: %w", live, err)
	}
	if exists {
		if key == lostTipParkKey {
			if err := writeAddressScan(filepath.Join(dir, addressGapFile), addressScan{}); err != nil {
				return err
			}
		}
		walletAlignMu.Lock()
		err := parkWallet(live, key)
		walletAlignMu.Unlock()
		if err != nil {
			return err
		}
		o.log.Warn().Str("binary", cfg.Name).Str("dir", dir).Msg(msg)
	}
	o.refusedRuns.Store(cfg.Name, last)
	return nil
}

func refusedSeed(run *ManagedProcess) bool {
	return lo.ContainsBy(run.RecentLogs(maxLogEntries), func(entry LogEntry) bool {
		return strings.Contains(entry.Line, seedRefusal)
	})
}

// readySidechainWallet readies the wallet of a sidechain that answers. The
// address scan of a rebuilt wallet waits for the chain, so it runs apart.
func (o *Orchestrator) readySidechainWallet(ctx context.Context, cfg BinaryConfig, mon *ConnectionMonitor) error {
	if err := o.ensureCoreSidechainWallet(ctx, cfg); err != nil {
		return err
	}
	return o.startAddressScan(ctx, cfg, mon)
}

// startAddressScan runs the address scan of a rebuilt wallet in the
// background, one at a time for each sidechain. A failure goes to the log and
// to the startup log of the sidechain, and the next start scans again.
func (o *Orchestrator) startAddressScan(ctx context.Context, cfg BinaryConfig, mon *ConnectionMonitor) error {
	dir, _, ok := o.sidechainWalletDir(cfg)
	if !ok {
		return nil
	}
	pending, err := pathExists(filepath.Join(dir, addressGapFile))
	if err != nil || !pending {
		return err
	}
	scanCtx, cancel := context.WithCancel(context.WithoutCancel(ctx))
	scan := &runningScan{cancel: cancel, done: make(chan struct{})}
	if _, running := o.addressScans.LoadOrStore(cfg.Name, scan); running {
		cancel()
		return nil
	}
	mon.AddStartupLog(time.Now(), "scanning the addresses of the rebuilt wallet")
	go func() {
		defer close(scan.done)
		defer o.addressScans.Delete(cfg.Name)
		defer cancel()
		found, err := o.scanAddressGap(scanCtx, cfg)
		if err != nil {
			o.log.Error().Err(err).Str("binary", cfg.Name).Msg("address scan of the rebuilt wallet failed")
			mon.AddStartupLog(time.Now(), "address scan failed: "+err.Error())
			return
		}
		mon.AddStartupLog(time.Now(), "scanned the addresses of the rebuilt wallet")
		if found && cfg.Name != "zside" {
			go o.restartAfterScan(cfg)
		}
	}()
	return nil
}

// restartAfterScan restarts a sidechain whose scan found used addresses: the
// node reads the coins of new addresses only at a start or a new block.
func (o *Orchestrator) restartAfterScan(cfg BinaryConfig) {
	o.swapNetworkMu.Lock()
	defer o.swapNetworkMu.Unlock()
	if !o.process.IsRunning(cfg.Name) {
		return
	}
	if err := o.restartSidechains(context.Background(), []BinaryConfig{cfg}); err != nil {
		o.log.Error().Err(err).Str("binary", cfg.Name).Msg("could not restart after the address scan")
	}
}

// addressScan is the state of the address scan of a rebuilt wallet.
type addressScan struct {
	// Batch holds the addresses derived since the last check, in order.
	Batch []string `json:"batch"`
}

func readAddressScan(path string) (addressScan, error) {
	var scan addressScan
	raw, err := os.ReadFile(path)
	if err != nil {
		return scan, fmt.Errorf("read the address scan %s: %w", path, err)
	}
	if err := json.Unmarshal(raw, &scan); err != nil {
		return scan, fmt.Errorf("read the address scan %s: %w", path, err)
	}
	return scan, nil
}

func writeAddressScan(path string, scan addressScan) error {
	raw, err := json.Marshal(scan)
	if err != nil {
		return fmt.Errorf("encode the address scan: %w", err)
	}
	tmp := path + ".tmp"
	if err := os.WriteFile(tmp, raw, 0o644); err != nil {
		return fmt.Errorf("write the address scan %s: %w", path, err)
	}
	if err := os.Rename(tmp, path); err != nil {
		return fmt.Errorf("write the address scan %s: %w", path, err)
	}
	return nil
}

// scanAddressGap derives the addresses of a wallet rebuilt from its seed, in
// batches of addressGap, until a batch holds no used address. The marker keeps
// the batch, so an interrupted scan goes on at the next start.
// It reports whether it found a used address.
func (o *Orchestrator) scanAddressGap(ctx context.Context, cfg BinaryConfig) (bool, error) {
	dir, _, ok := o.sidechainWalletDir(cfg)
	if !ok {
		return false, nil
	}
	marker := filepath.Join(dir, addressGapFile)
	pending, err := pathExists(marker)
	if err != nil || !pending {
		return false, err
	}
	node, err := o.SidechainNode(cfg, config.Network(o.CurrentNetwork()))
	if err != nil {
		return false, err
	}
	scan, err := readAddressScan(marker)
	if err != nil {
		return false, err
	}
	// An empty batch ends the scan, so the node must hold the chain first.
	if err := o.waitForSidechainSync(ctx, cfg, node); err != nil {
		return false, err
	}
	derived, found := 0, false
	for {
		for len(scan.Batch) < addressGap {
			raw, err := node.CallRaw(ctx, newAddressMethod(cfg), nil)
			if err != nil {
				return false, fmt.Errorf("derive an address of %s: %w", cfg.Name, err)
			}
			var address string
			if err := json.Unmarshal(raw, &address); err != nil {
				return false, fmt.Errorf("read an address of %s: %w", cfg.Name, err)
			}
			scan.Batch = append(scan.Batch, address)
			derived++
			if err := writeAddressScan(marker, scan); err != nil {
				return false, err
			}
		}
		used, err := addressesUsed(ctx, node, scan.Batch)
		if err != nil {
			return false, fmt.Errorf("read the coins of %s: %w", cfg.Name, err)
		}
		if !used {
			break
		}
		found = true
		scan = addressScan{}
		if err := writeAddressScan(marker, scan); err != nil {
			return false, err
		}
	}
	if err := os.Remove(marker); err != nil {
		return false, fmt.Errorf("record the address scan of %s: %w", cfg.Name, err)
	}
	o.log.Info().Str("binary", cfg.Name).Int("addresses", derived).Msg("scanned the addresses of a rebuilt wallet")
	return found, nil
}

// newAddressMethod is the RPC that derives the next address of cfg.
func newAddressMethod(cfg BinaryConfig) string {
	if cfg.Name == "zside" {
		return "get_new_transparent_address"
	}
	return "get_new_address"
}

// runningScan is an address scan in the background.
type runningScan struct {
	cancel context.CancelFunc
	done   chan struct{}
}

// stopAddressScans stops every address scan and waits for it. A scan keeps its
// marker, so the next start of the sidechain goes on with it.
func (o *Orchestrator) stopAddressScans() {
	o.addressScans.Range(func(_, value any) bool {
		scan := value.(*runningScan)
		scan.cancel()
		<-scan.done
		return true
	})
}

// stopAddressScan stops the address scan of one sidechain and waits for it.
func (o *Orchestrator) stopAddressScan(name string) {
	if value, ok := o.addressScans.Load(name); ok {
		scan := value.(*runningScan)
		scan.cancel()
		<-scan.done
	}
}

// sidechainSyncPoll is how often a scan asks whether the node caught up.
var sidechainSyncPoll = 5 * time.Second

// waitForSidechainSync waits until the node holds the newest block the
// mainchain commits to for its slot.
func (o *Orchestrator) waitForSidechainSync(ctx context.Context, cfg BinaryConfig, node sidechain.Node) error {
	for {
		newest, err := o.newestSidechainBlock(ctx, cfg.Slot)
		if err != nil {
			return fmt.Errorf("read the newest %s block on the mainchain: %w", cfg.Name, err)
		}
		if newest == "" {
			return nil
		}
		raw, err := node.CallRaw(ctx, "get_block", []any{newest})
		if err != nil {
			return fmt.Errorf("read %s block %s: %w", cfg.Name, newest, err)
		}
		if string(raw) != "null" {
			return nil
		}
		select {
		case <-ctx.Done():
			return ctx.Err()
		case <-time.After(sidechainSyncPoll):
		}
	}
}

// newestCommittedSidechainBlock reads the newest BMM commitment of slot on the
// mainchain the enforcer validated.
func (o *Orchestrator) newestCommittedSidechainBlock(ctx context.Context, slot int) (string, error) {
	validator, err := o.EnforcerValidator()
	if err != nil {
		return "", err
	}
	tip, err := validator.GetChainTip(ctx, &enforcerpb.GetChainTipRequest{})
	if err != nil {
		return "", err
	}
	return newestCommitment(ctx, validator, tip.GetBlockHeaderInfo().GetBlockHash(), slot)
}

const commitmentPage = 1000

// newestCommitment walks back from block, one page at a time, to the newest
// BMM commitment of slot. It returns "" if no block holds one.
func newestCommitment(
	ctx context.Context, validator enforcerrpc.ValidatorServiceClient, block *commonv1.ReverseHex, slot int,
) (string, error) {
	for {
		pageAncestors := uint32(commitmentPage - 1)
		headers, err := validator.GetBlockHeaderInfo(ctx, &enforcerpb.GetBlockHeaderInfoRequest{
			BlockHash: block, MaxAncestors: &pageAncestors,
		})
		if err != nil {
			return "", err
		}
		infos := headers.GetHeaderInfos()
		if len(infos) == 0 {
			return "", fmt.Errorf("the enforcer has no header %s", block.GetHex().GetValue())
		}
		ancestors := uint32(len(infos) - 1)
		resp, err := validator.GetBmmHStarCommitment(ctx, &enforcerpb.GetBmmHStarCommitmentRequest{
			BlockHash: block, SidechainId: wrapperspb.UInt32(uint32(slot)), MaxAncestors: &ancestors,
		})
		if err != nil {
			return "", err
		}
		if missing := resp.GetBlockNotFound(); missing != nil {
			return "", fmt.Errorf("the enforcer has no block %s", missing.GetBlockHash().GetHex().GetValue())
		}
		found := resp.GetCommitment()
		if c := found.GetCommitment(); c != nil {
			return c.GetHex().GetValue(), nil
		}
		for _, ancestor := range found.GetAncestorCommitments() {
			if c := ancestor.GetCommitment(); c != nil {
				return c.GetHex().GetValue(), nil
			}
		}
		oldest := infos[len(found.GetAncestorCommitments())]
		if oldest.GetHeight() == 0 {
			return "", nil
		}
		block = oldest.GetPrevBlockHash()
	}
}

// addressesUsed reports whether the chain holds a coin, spent or unspent, at
// one of addresses.
func addressesUsed(ctx context.Context, node sidechain.Node, addresses []string) (bool, error) {
	for _, method := range []string{"get_utxos", "get_stxos"} {
		raw, err := node.CallRaw(ctx, method, []any{addresses})
		if err != nil {
			return false, err
		}
		var outputs []json.RawMessage
		if err := json.Unmarshal(raw, &outputs); err != nil {
			return false, fmt.Errorf("read %s: %w", method, err)
		}
		if len(outputs) > 0 {
			return true, nil
		}
	}
	return false, nil
}

// lostTipOnLastRun reports whether the last run of cfg exited on a wallet.mdb
// synced to a chain the node does not hold.
func (o *Orchestrator) lostTipOnLastRun(cfg BinaryConfig) bool {
	run := o.process.LatestRun(cfg.Name)
	return run != nil && run.Exited() && lostWalletTip(run)
}

func lostWalletTip(run *ManagedProcess) bool {
	return lo.ContainsBy(run.RecentLogs(maxLogEntries), func(entry LogEntry) bool {
		return lostTipRefusal.MatchString(entry.Line)
	})
}

// LoadedSidechainWallet names the wallet whose wallet.mdb or Core wallet a
// sidechain holds. Empty for a sidechain that never started with a wallet.
func (o *Orchestrator) LoadedSidechainWallet(cfg BinaryConfig) (string, error) {
	key, err := o.loadedSidechainKey(cfg)
	return wallet.WalletIDOfKey(key), err
}

// loadedSidechainKey is LoadedSidechainWallet with the key of restored words.
func (o *Orchestrator) loadedSidechainKey(cfg BinaryConfig) (string, error) {
	if isCoreSidechain(cfg) {
		loaded, ok := o.loadedCoreSidechainWallet(cfg)
		if !ok {
			return "", nil
		}
		return loaded.walletID, nil
	}
	dir, _, ok := o.sidechainWalletDir(cfg)
	if !ok {
		return "", nil
	}
	stamped, err := readWalletStamp(dir)
	if err != nil || stamped != "" {
		return stamped, err
	}
	// A wallet.mdb from before the stamp is the starter wallet's.
	exists, err := pathExists(filepath.Join(dir, sidechainWalletFile))
	if err != nil || !exists {
		return "", err
	}
	return o.WalletSvc.StarterWalletID(), nil
}

// HasExternalWallet reports whether a sidechain keeps a refused wallet.mdb aside
// on the current network.
func (o *Orchestrator) HasExternalWallet(cfg BinaryConfig) bool {
	dir, ecashID, ok := o.sidechainWalletDir(cfg)
	if !ok {
		return false
	}
	_, found := latestParkedPath(filepath.Join(dir, sidechainWalletFile), walletParkKey(externalWalletID, ecashID))
	return found
}

// ReloadSidechainWallets gives each running sidechain that holds another
// wallet the one the sidechains load: a restart for a wallet file, a load for
// a Core wallet.
func (o *Orchestrator) ReloadSidechainWallets(ctx context.Context) error {
	if o.WalletSvc == nil {
		return nil
	}
	o.swapNetworkMu.Lock()
	defer o.swapNetworkMu.Unlock()

	walletID := o.WalletSvc.SidechainWalletID()
	if walletID == "" {
		return nil
	}
	return errors.Join(o.restartSidechainsWithAnotherWallet(ctx), o.reloadCoreSidechainWallets(ctx, walletID))
}

func (o *Orchestrator) restartSidechainsWithAnotherWallet(ctx context.Context) error {
	stale, err := o.sidechainsWithAnotherWallet()
	if err != nil {
		return err
	}
	return o.restartSidechains(ctx, stale)
}

// restartSidechains restarts running sidechains with the arguments they have.
func (o *Orchestrator) restartSidechains(ctx context.Context, cfgs []BinaryConfig) error {
	restarts := make(map[string]StartOpts, len(cfgs))
	for _, cfg := range cfgs {
		if o.process.IsAdopted(cfg.Name) && !o.mayStopAdopted(cfg.Name) {
			return fmt.Errorf("stop %s in its own launcher before you change the wallet", cfg.Name)
		}
		opts := StartOpts{ForceBackend: true}
		if proc := o.process.Get(cfg.Name); proc != nil && proc.Cmd != nil {
			opts.TargetArgs = replaceCLIFlag(append([]string(nil), proc.Cmd.Args[1:]...), "--mnemonic-seed-phrase-path", "")
			opts.TargetEnv = make(map[string]string)
			for _, entry := range proc.Cmd.Env {
				if key, value, ok := strings.Cut(entry, "="); ok {
					opts.TargetEnv[key] = value
				}
			}
		}
		restarts[cfg.Name] = opts
	}
	// A failed stop still starts the sidechains already stopped: a later
	// reload sees a stopped sidechain as nothing to restart.
	var stopped []string
	var errs []error
	for name := range restarts {
		if err := o.stopForNetworkSwap(ctx, name, StopOptions{ForceBackend: true}); err != nil {
			errs = append(errs, err)
			break
		}
		// A forced stop returns before the process is gone, and the swap skips
		// a process that still runs.
		if !o.process.WaitForExit(name, walletSwapExitTimeout) {
			errs = append(errs, fmt.Errorf("%s did not stop for the wallet change", name))
			break
		}
		o.stopAddressScan(name)
		stopped = append(stopped, name)
	}
	for _, name := range stopped {
		ch, err := o.StartWithL1(context.Background(), name, restarts[name])
		if err != nil {
			errs = append(errs, fmt.Errorf("restart %s: %w", name, err))
			continue
		}
		go func() {
			for progress := range ch {
				if progress.Error != nil {
					o.log.Error().Err(progress.Error).Str("binary", name).Msg("sidechain restart failed after the wallet change")
					return
				}
			}
		}()
	}
	return errors.Join(errs...)
}

// sidechainKey is the key of the wallet that cfg loads at its next start.
func (o *Orchestrator) sidechainKey(cfg BinaryConfig) string {
	if isCoreSidechain(cfg) {
		return o.WalletSvc.SidechainWalletID()
	}
	return o.WalletSvc.SidechainWalletKey(cfg.Slot)
}

// realignSidechainWallet swaps in the wallet.mdb of the active wallet and
// writes its starter into opts, for a daemon the swap skipped while it ran.
func (o *Orchestrator) realignSidechainWallet(cfg BinaryConfig, opts *StartOpts) error {
	walletID, err := o.alignSidechainState(cfg)
	if err != nil || walletID == "" {
		return err
	}
	opts.TargetArgs = replaceCLIFlag(opts.TargetArgs, "--mnemonic-seed-phrase-path", "")
	return o.injectSidechainStarter(cfg, opts, walletID)
}

// reloadIfWalletChanged restarts a sidechain that booted with the wallet of key
// after it moved to another wallet. A wallet change during the boot found
// the sidechain stopped, so it did not restart it.
func (o *Orchestrator) reloadIfWalletChanged(cfg BinaryConfig, key string) {
	if key == "" || o.WalletSvc == nil || o.sidechainKey(cfg) == key {
		return
	}
	go func() {
		if err := o.ReloadSidechainWallets(context.Background()); err != nil {
			o.log.Error().Err(err).Msg("could not reload the sidechain wallets after a boot")
		}
	}()
}

// sidechainsWithAnotherWallet lists each running sidechain whose wallet.mdb is
// not the one it loads now.
func (o *Orchestrator) sidechainsWithAnotherWallet() ([]BinaryConfig, error) {
	var stale []BinaryConfig
	for _, cfg := range o.Configs() {
		if _, _, ok := o.sidechainWalletDir(cfg); !ok || !o.process.IsRunning(cfg.Name) {
			continue
		}
		loaded, err := o.loadedSidechainKey(cfg)
		if err != nil {
			return nil, err
		}
		if loaded != o.sidechainKey(cfg) {
			stale = append(stale, cfg)
		}
	}
	return stale, nil
}

// WatchSidechainWallets reloads the sidechain wallets one time, then on each
// wallet change, until ctx ends. Call it after the adoption of running daemons:
// a wallet change before a crash found them with the old wallet.
func (o *Orchestrator) WatchSidechainWallets(ctx context.Context) {
	if o.WalletSvc == nil {
		return
	}
	changed := o.WalletSvc.Subscribe(ctx)
	go func() {
		if err := o.ReloadSidechainWallets(ctx); err != nil {
			o.log.Error().Err(err).Msg("could not reload the sidechain wallets at startup")
		}
		for range changed {
			if _, err := o.reloadAfterWalletChange(ctx); err != nil {
				o.log.Error().Err(err).Msg("could not reload the sidechain wallets after a wallet change")
			}
		}
	}()
}

// reloadAfterWalletChange reloads the sidechain wallets, except after a lock:
// a locked wallet names no wallet to load. Reports whether it reloaded.
func (o *Orchestrator) reloadAfterWalletChange(ctx context.Context) (bool, error) {
	if o.WalletSvc.State() == wallet.StateLocked {
		return false, nil
	}
	return true, o.ReloadSidechainWallets(ctx)
}
