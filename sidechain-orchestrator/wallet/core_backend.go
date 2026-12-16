package wallet

import (
	"bytes"
	"context"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"math"
	"net"
	"slices"
	"sort"
	"strings"
	"sync"
	"time"

	"connectrpc.com/connect/v2"
	"github.com/btcsuite/btcd/blockchain"
	"github.com/btcsuite/btcd/btcutil"
	"github.com/btcsuite/btcd/btcutil/psbt"
	"github.com/btcsuite/btcd/chaincfg"
	"github.com/btcsuite/btcd/chaincfg/chainhash"
	"github.com/btcsuite/btcd/wire"
	"github.com/rs/zerolog"
	"github.com/samber/lo"

	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/config"
	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/wallet/bip47"
)

// walletLoadingBackoff is how long Ensure short-circuits subsequent calls
// after a transient bitcoind error (e.g. -4 Wallet already loading or -28
// Verifying blocks). Frontends poll this path aggressively while the user
// stares at the wallet view; without a gate every poll triggers a fresh
// CreateWallet/LoadWallet RPC and we drown bitcoind in retries that all fail
// the same way until Core is past startup.
const walletLoadingBackoff = 5 * time.Second

// CoreBackend serves wallets from Bitcoin Core descriptor wallets: it
// derives BIP84 descriptors from wallet.json seeds, lazily creates the Core
// wallets, and proxies all wallet operations to Core RPC.
type CoreBackend struct {
	svc    *Service
	rpc    *CoreRPCClient
	log    zerolog.Logger
	params ParamsFunc

	mu          sync.Mutex
	coreWallets map[string]string // walletID -> Core wallet name
	coreTwins   map[string]bool   // walletID -> whether a legacy twin held its legacy chain at Ensure

	// holdMu guards frozenHolds, and it is never held across an RPC.
	holdMu      sync.Mutex
	frozenHolds map[string]*frozenHold // Core wallet name -> the sends that hold its frozen coins

	// staleMu guards staleWallets, and it is never held across an RPC. The
	// error hook runs inside a call that may already hold mu, so the two locks
	// stay apart.
	staleMu      sync.Mutex
	staleWallets map[string]bool // Core wallet name -> Core does not hold it

	// spentMu guards spentTxs, receivedAt, hdPaths and coinbaseTxs, and it is never held across an RPC.
	spentMu sync.Mutex
	// issueMu makes a read of the issued addresses and the mint after it one step.
	issueMu    sync.Mutex
	spentTxs   map[string]coreSpend   // Core wallet name:txid -> what the tx spends
	receivedAt map[string]int64       // Core wallet name:txid -> Core's timereceived
	hdPaths    map[string]coreAddress // Core wallet name:address -> path and chain
	// coinbaseTxs maps Core wallet name:txid to whether the tx is a coinbase.
	coinbaseTxs map[string]bool

	// previewChange holds the change address a send preview reuses, so a
	// preview does not reserve a new change key in Core each time.
	previewMu     sync.Mutex
	previewChange map[string]string
	// previewRunMu runs one preview at a time, so two previews never lock the
	// same excluded coin.
	previewRunMu sync.Mutex // network, Core wallet name and destination kinds -> change address

	// walletID -> earliest retry of a BIP47 notification descriptor import
	// that failed. A failure there doesn't block wallet loading, so the
	// wallet stays cached and later Ensure calls retry the import, gated by
	// walletLoadingBackoff so a persistently failing rescan can't hot-loop.
	bip47NotifRetry map[string]time.Time
	// bip47Importing holds the wallets whose notification import waits on Core.
	bip47Importing map[string]bool
	// bip47Waiting holds the wallets whose import Core refused for a rescan.
	bip47Waiting map[string]bool
	// bip47Generation counts network resets; an import answer from an older one changes nothing.
	bip47Generation uint64
	bip47Imports    sync.WaitGroup

	// Transient backoff: when bitcoind responds with a "still booting" error
	// (-4 Wallet already loading, -28 Verifying blocks, …), Ensure returns
	// the cached error for `walletLoadingBackoff` so the next ~5s of
	// frontend polls don't translate into RPC storms against bitcoind.
	loadingUntil time.Time
	loadingErr   error
}

var (
	_ Backend         = (*CoreBackend)(nil)
	_ Bip47Backend    = (*CoreBackend)(nil)
	_ AddressReceiver = (*CoreBackend)(nil)
)

// NewCoreBackend creates the Bitcoin Core wallet backend.

func NewCoreBackend(svc *Service, rpc *CoreRPCClient, params ParamsFunc, log zerolog.Logger) *CoreBackend {
	backend := &CoreBackend{
		svc:             svc,
		rpc:             rpc,
		log:             log.With().Str("component", "core-backend").Logger(),
		params:          params,
		coreWallets:     make(map[string]string),
		coreTwins:       make(map[string]bool),
		bip47NotifRetry: make(map[string]time.Time),
		bip47Importing:  make(map[string]bool),
		bip47Waiting:    make(map[string]bool),
		staleWallets:    make(map[string]bool),
		spentTxs:        make(map[string]coreSpend),
		receivedAt:      make(map[string]int64),
		hdPaths:         make(map[string]coreAddress),
		coinbaseTxs:     make(map[string]bool),
	}
	rpc.OnWalletError = backend.markWalletStale
	return backend
}

// markWalletStale records that Core no longer holds a wallet. Any wallet call
// reports here, so a wallet that goes away between two calls is caught wherever
// it surfaces rather than only on the paths that check for it.
func (p *CoreBackend) markWalletStale(walletName string, err error) {
	if !isWalletNotLoadedErr(err) {
		return
	}
	p.staleMu.Lock()
	defer p.staleMu.Unlock()
	p.staleWallets[walletName] = true
}

// takeStale reports whether Core stopped holding this wallet, and clears the mark.
func (p *CoreBackend) takeStale(walletName string) bool {
	p.staleMu.Lock()
	defer p.staleMu.Unlock()
	if !p.staleWallets[walletName] {
		return false
	}
	delete(p.staleWallets, walletName)
	return true
}

// CoreUp drops the startup error that Ensure keeps, because Core now answers.
func (p *CoreBackend) CoreUp() {
	p.mu.Lock()
	defer p.mu.Unlock()
	p.loadingUntil = time.Time{}
	p.loadingErr = nil
}

// ResetNetworkState drops the wallet-name cache: a different network means a
// different bitcoind datadir, where those wallets do not exist.
func (p *CoreBackend) ResetNetworkState() {
	p.mu.Lock()
	defer p.mu.Unlock()
	p.coreWallets = make(map[string]string)
	p.coreTwins = make(map[string]bool)
	p.bip47Importing = make(map[string]bool)
	p.bip47Waiting = make(map[string]bool)
	p.bip47Generation++
	p.loadingUntil = time.Time{}
	p.loadingErr = nil

	p.spentMu.Lock()
	p.spentTxs = make(map[string]coreSpend)
	p.receivedAt = make(map[string]int64)
	p.hdPaths = make(map[string]coreAddress)
	p.spentMu.Unlock()
}

// net reports the params of the network in use right now.
func (p *CoreBackend) net() *chaincfg.Params {
	return p.params.Resolve()
}

// Ensure ensures a Bitcoin Core wallet exists for a wallet.json wallet.
// Returns the Core wallet name.
func (p *CoreBackend) Ensure(ctx context.Context, walletID string) (string, error) {
	p.mu.Lock()
	defer p.mu.Unlock()

	if name, ok := p.cachedWalletName(ctx, walletID); ok {
		return name, nil
	}

	// Short-circuit while a recent attempt is still in the bitcoind-warming-up
	// window — return the same error without re-hitting RPC.
	if p.loadingErr != nil && time.Now().Before(p.loadingUntil) {
		return "", p.loadingErr
	}

	// Find wallet data
	all := p.svc.GetAllWallets()
	var targetWallet *WalletData
	for i := range all {
		if all[i].ID == walletID {
			targetWallet = &all[i]
			break
		}
	}
	if targetWallet == nil {
		return "", fmt.Errorf("wallet %s not found", walletID)
	}

	walletName := fmt.Sprintf("wallet_%s", walletID[:8])

	legacyTwin, err := p.svc.LegacyTwin(targetWallet)
	if err != nil {
		return "", err
	}
	// A twin that went gave out the legacy addresses, so coins can wait there.
	legacyUsed := p.coreTwins[walletID] && !legacyTwin
	switch targetWallet.WalletType {
	case WalletTypeBitcoinCore:
		err = p.createCoreWallet(ctx, walletName, targetWallet, legacyTwin, legacyUsed)
	default:
		return "", fmt.Errorf("wallet type %s does not use Bitcoin Core", targetWallet.WalletType)
	}

	if err != nil {
		if isTransientWalletErr(err) {
			p.loadingUntil = time.Now().Add(walletLoadingBackoff)
			p.loadingErr = err
		}
		return "", err
	}

	// A failed notification import does not stop the load; a later call retries it.
	if targetWallet.WalletType == WalletTypeBitcoinCore && targetWallet.Master.SeedHex != "" {
		if perr := p.ensureBip47NotificationDescriptor(ctx, walletID, walletName, targetWallet.Master.SeedHex); perr != nil {
			// This call reaches the wallet itself, so a "not loaded" answer means
			// the load did not take. Caching the name here would point every
			// later call at a wallet Core does not hold. A wallet that is merely
			// busy stays cached and takes the retry path below.
			if isWalletNotLoadedErr(perr) {
				p.loadingUntil = time.Now().Add(walletLoadingBackoff)
				p.loadingErr = perr
				return "", perr
			}
			p.log.Warn().Err(perr).Str("wallet", walletName).Msg("could not ensure bip47 notification descriptor")
			p.bip47NotifRetry[walletID] = time.Now().Add(walletLoadingBackoff)
		}
	}

	// Success — clear any previous transient gate and cache the wallet name.
	p.loadingUntil = time.Time{}
	p.loadingErr = nil
	p.coreWallets[walletID] = walletName
	p.coreTwins[walletID] = legacyTwin
	return walletName, nil
}

// Forget unloads the Core wallets of walletID, and takes them off Core's
// startup list.
func (p *CoreBackend) Forget(ctx context.Context, walletID string) error {
	w := p.svc.GetWalletByID(walletID)
	if w == nil {
		return fmt.Errorf("wallet %s not found", walletID)
	}
	if w.WalletType != WalletTypeBitcoinCore {
		return nil
	}

	p.mu.Lock()
	defer p.mu.Unlock()
	for _, name := range coreWalletNames(walletID) {
		if err := p.rpc.UnloadWallet(ctx, name); err != nil && !isWalletNotLoadedErr(err) {
			return fmt.Errorf("unload core wallet %s: %w", name, err)
		}
	}
	delete(p.coreWallets, walletID)
	delete(p.bip47NotifRetry, walletID)
	return nil
}

// coreWalletNames lists every Core wallet name a wallet ID can own, the
// legacy watch-only name included.
func coreWalletNames(walletID string) []string {
	prefix := walletID[:8]
	return []string{"wallet_" + prefix, "watch_" + prefix}
}

// EnsureAll syncs all bitcoinCore wallets (full and watch-only) to Bitcoin Core.
func (p *CoreBackend) EnsureAll(ctx context.Context) (int, error) {
	wallets := p.svc.GetAllWallets()
	synced := 0
	var errs []error

	for _, w := range wallets {
		if w.WalletType != WalletTypeBitcoinCore {
			continue
		}
		if _, err := p.Ensure(ctx, w.ID); err != nil {
			errs = append(errs, fmt.Errorf("ensure core wallet %s: %w", w.ID, err))
			continue
		}
		synced++
	}

	return synced, errors.Join(errs...)
}

// walletName returns the Core wallet name for a wallet ID, ensuring it exists.
func (p *CoreBackend) walletName(ctx context.Context, walletID string) (string, error) {
	p.mu.Lock()
	name, ok := p.cachedWalletName(ctx, walletID)
	p.mu.Unlock()
	if ok {
		return name, nil
	}

	return p.Ensure(ctx, walletID)
}

func (p *CoreBackend) Balance(ctx context.Context, walletID string) (float64, float64, float64, error) {
	name, err := p.walletName(ctx, walletID)
	if err != nil {
		return 0, 0, 0, err
	}
	b, err := p.rpc.GetBalances(ctx, name)
	if err != nil {
		return 0, 0, 0, err
	}
	left, immature, err := p.leftCoins(ctx, walletID, name)
	if err != nil {
		return 0, 0, 0, err
	}
	b = withoutCoins(b, left, immature)
	return b.Trusted, b.UntrustedPending, b.Immature, nil
}

func (p *CoreBackend) ListUnspent(ctx context.Context, walletID string) ([]UTXO, error) {
	name, err := p.walletName(ctx, walletID)
	if err != nil {
		return nil, err
	}
	// minconf 0: Core's default hides a coin that waits in the mempool, so a
	// send emptied the coin list until it confirmed. The electrum backend
	// lists that coin, and CPFP must find it.
	utxos, err := p.rpc.ListUnspentMinConf(ctx, name, 0)
	if err != nil {
		return nil, err
	}
	if err := p.fillReceivedAt(ctx, name, utxos); err != nil {
		return nil, err
	}
	for i := range utxos {
		info, err := p.cachedAddress(ctx, walletID, name, utxos[i].Address)
		if err != nil {
			return nil, err
		}
		utxos[i].HDPath = info.path
		utxos[i].Change = info.change
	}
	left, err := p.leftAccount(walletID)
	if err != nil {
		return nil, err
	}
	return lo.Reject(utxos, func(u UTXO, _ int) bool { return onAccount(u.HDPath, left) }), nil
}

// receivedAtListMin is the count of coins with an unknown time above which
// one walk of the wallet history costs less than a wallet tx read per coin.
const receivedAtListMin = 16

// fillReceivedAt sets the time Core received each coin's tx, from one walk of
// the history when many are unknown. A coin it leaves at zero gets its time
// from the caller's own wallet tx read.
func (p *CoreBackend) fillReceivedAt(ctx context.Context, name string, utxos []UTXO) error {
	p.spentMu.Lock()
	unknown := 0
	for i := range utxos {
		if at, ok := p.receivedAt[name+":"+utxos[i].TxID]; ok {
			utxos[i].ReceivedAt = at
		} else {
			unknown++
		}
	}
	p.spentMu.Unlock()
	if unknown <= receivedAtListMin {
		return nil
	}

	listed := make(map[string]int64)
	for skip := 0; ; skip += coreHistoryPage {
		page, err := p.rpc.ListTransactionsRange(ctx, name, coreHistoryPage, skip)
		if err != nil {
			return fmt.Errorf("read coin times: %w", err)
		}
		for _, tx := range page {
			if tx.TimeReceived > 0 {
				listed[tx.TxID] = tx.TimeReceived
			}
		}
		if len(page) < coreHistoryPage {
			break
		}
	}

	// A tx the history leaves out, such as a consolidation, keeps a zero time,
	// so the next read does not walk the history again for it.
	p.spentMu.Lock()
	defer p.spentMu.Unlock()
	for i := range utxos {
		key := name + ":" + utxos[i].TxID
		if _, known := p.receivedAt[key]; known {
			continue
		}
		utxos[i].ReceivedAt = listed[utxos[i].TxID]
		p.receivedAt[key] = utxos[i].ReceivedAt
	}
	return nil
}

// ListTransactions returns the newest count rows, oldest first, with the txs
// that pay only change.
func (p *CoreBackend) ListTransactions(ctx context.Context, walletID string, count int) ([]WalletTransaction, error) {
	name, err := p.walletName(ctx, walletID)
	if err != nil {
		return nil, err
	}
	listed, err := p.rpc.ListTransactions(ctx, name, count)
	if err != nil {
		return nil, err
	}
	all, err := p.rpc.ListAllTransactions(ctx, name, true)
	if err != nil {
		return nil, err
	}
	txs := withForeignInputFees(withChangeOnlyTxs(listed, all, count))
	if err := p.markNotInMempool(ctx, txs); err != nil {
		return nil, err
	}
	return p.withoutLeftRows(ctx, walletID, name, txs)
}

// withForeignInputFees gives each tx whose Core fee is positive an unknown
// fee. Core takes the fee as this wallet's inputs minus all outputs, so inputs
// of another wallet make it positive.
func withForeignInputFees(rows []WalletTransaction) []WalletTransaction {
	fees := make(map[string]float64)
	for _, row := range rows {
		if row.Category == "send" && row.Fee > fees[row.TxID] {
			fees[row.TxID] = row.Fee
		}
	}
	if len(fees) == 0 {
		return rows
	}
	out := make([]WalletTransaction, 0, len(rows))
	for _, tx := range lo.PartitionBy(rows, func(row WalletTransaction) string { return row.TxID }) {
		if fee, ok := fees[tx[0].TxID]; ok {
			tx = withUnknownFee(tx, btcToSats(fee))
		}
		out = append(out, tx...)
	}
	return out
}

// markNotInMempool sets NotInMempool on each row of an unconfirmed tx that
// the mempool does not hold.
func (p *CoreBackend) markNotInMempool(ctx context.Context, txs []WalletTransaction) error {
	inMempool := make(map[string]bool)
	for i := range txs {
		tx := &txs[i]
		if tx.Confirmations != 0 || tx.Abandoned || tx.Replaced() {
			continue
		}
		in, checked := inMempool[tx.TxID]
		if !checked {
			var err error
			in, err = p.rpc.InMempool(ctx, tx.TxID)
			if err != nil {
				return fmt.Errorf("check mempool for %s: %w", tx.TxID, err)
			}
			inMempool[tx.TxID] = in
		}
		tx.NotInMempool = !in
	}
	return nil
}

// SendAgain gives an unconfirmed wallet transaction that the mempool does not
// hold to the node one more time.
func (p *CoreBackend) SendAgain(ctx context.Context, walletID, txid string) error {
	name, err := p.walletName(ctx, walletID)
	if err != nil {
		return err
	}
	tx, err := p.rpc.GetDecodedWalletTransaction(ctx, name, txid)
	if err != nil {
		return err
	}
	if tx.Confirmations != 0 {
		return connect.Errorf(connect.CodeFailedPrecondition, "transaction %s is in a block", txid)
	}
	if err := p.sendDroppedParents(ctx, name, txid); err != nil {
		return err
	}
	return p.sendAgain(ctx, tx.Hex)
}

// withChangeOnlyTxs adds the rows of all whose tx listed leaves out, as
// listtransactions does for a tx that pays only change. A full page of count
// rows gets only those no older than its oldest row.
func withChangeOnlyTxs(listed, all []WalletTransaction, count int) []WalletTransaction {
	known := lo.SliceToMap(listed, func(tx WalletTransaction) (string, bool) { return tx.TxID, true })
	var oldest int64
	if len(listed) > 0 && len(listed) >= count {
		oldest = listed[0].Time
	}
	extra := lo.Filter(all, func(tx WalletTransaction, _ int) bool { return !known[tx.TxID] && tx.Time >= oldest })
	if len(extra) == 0 {
		return listed
	}
	sort.SliceStable(extra, func(i, j int) bool { return extra[i].Time < extra[j].Time })
	merged := make([]WalletTransaction, 0, len(listed)+len(extra))
	for _, tx := range listed {
		for len(extra) > 0 && extra[0].Time < tx.Time {
			merged = append(merged, extra[0])
			extra = extra[1:]
		}
		merged = append(merged, tx)
	}
	return append(merged, extra...)
}

func (p *CoreBackend) ListTransactionsRange(ctx context.Context, walletID string, count, skip int) ([]WalletTransaction, error) {
	name, err := p.walletName(ctx, walletID)
	if err != nil {
		return nil, err
	}
	left, err := p.leftAccount(walletID)
	if err != nil {
		return nil, err
	}
	if left == nil {
		return p.rpc.ListTransactionsRange(ctx, name, count, skip)
	}
	if count <= 0 {
		count = 100
	}
	skip = max(skip, 0)
	// count and skip apply to the rows that stay, so a page that drops rows of
	// the twin does not look like the end of the history.
	batch := max(count, coreTwinHistoryBatch)
	var kept []WalletTransaction
	for read := 0; len(kept) < skip+count; {
		page, err := p.rpc.ListTransactionsRange(ctx, name, batch, read)
		if err != nil {
			return nil, err
		}
		rows, err := p.withoutLeftRows(ctx, walletID, name, page)
		if err != nil {
			return nil, err
		}
		kept = append(rows, kept...)
		read += len(page)
		if len(page) < batch {
			break
		}
	}
	end := max(len(kept)-skip, 0)
	return kept[max(end-count, 0):end], nil
}

func (p *CoreBackend) ListReceivedByAddress(ctx context.Context, walletID string) ([]ReceivedByAddress, error) {
	name, err := p.walletName(ctx, walletID)
	if err != nil {
		return nil, err
	}
	received, err := p.rpc.ListReceivedByAddress(ctx, name)
	if err != nil {
		return nil, err
	}
	// minconf 0, so a coin that waits in the mempool counts, the same way the
	// electrum list counts it.
	utxos, err := p.rpc.ListUnspentMinConf(ctx, name, 0)
	if err != nil {
		return nil, err
	}
	// listreceivedbyaddress names only the address book, so a change address
	// comes from the history, also after it spent its coins.
	history, err := p.rpc.ListAllTransactions(ctx, name, true)
	if err != nil {
		return nil, err
	}
	out := coreReceiveList(received, utxos, history)
	if err := p.fillAddressInfo(ctx, walletID, name, out); err != nil {
		return nil, err
	}
	left, err := p.leftAccount(walletID)
	if err != nil {
		return nil, err
	}
	out = lo.Reject(out, func(r ReceivedByAddress, _ int) bool { return onAccount(r.HDPath, left) })
	// A key that the wallet imported alone shows once it received, the same
	// way the electrum list shows it.
	out = lo.Filter(out, func(r ReceivedByAddress, _ int) bool {
		return r.HDPath != "" || r.Amount != 0 || r.BalanceSats != 0 || len(r.TxIDs) != 0
	})
	lastUsed, err := p.lastUsedTimes(ctx, name, out, history)
	if err != nil {
		return nil, err
	}
	for i := range out {
		out[i].LastUsedAt = lastUsed[out[i].Address]
	}
	return out, nil
}

// multisigPath is the path of a multisig address, the same one the electrum
// backend gives. Core gives a multisig address no hdkeypath.
func (p *CoreBackend) multisigPath(walletID string, a coreAddress) (string, error) {
	w := p.svc.GetWalletByID(walletID)
	if w == nil || w.Multisig == nil {
		return "", nil
	}
	d, err := DescriptorFor(w, w.scriptKind(), p.net())
	if err != nil {
		return "", err
	}
	return descriptorHDPath(d, p.net(), a.change, uint32(a.index)), nil
}

// fillAddressInfo sets the BIP32 path and the chain of each row.
// listreceivedbyaddress reports neither.
func (p *CoreBackend) fillAddressInfo(ctx context.Context, walletID, name string, rows []ReceivedByAddress) error {
	for i := range rows {
		info, err := p.cachedAddress(ctx, walletID, name, rows[i].Address)
		if err != nil {
			return err
		}
		rows[i].HDPath = info.path
		rows[i].Change = info.change
	}
	return nil
}

// coreAddress is what getaddressinfo tells about a wallet address.
type coreAddress struct {
	path   string
	change bool
	// index is the place on a ranged descriptor; indexed is false for a single key.
	index   int32
	indexed bool
}

// cachedAddress returns the BIP32 path, the chain and the index of a wallet address. They
// never change, so each address costs one getaddressinfo.
func (p *CoreBackend) cachedAddress(ctx context.Context, walletID, name, address string) (coreAddress, error) {
	key := name + ":" + address
	p.spentMu.Lock()
	cached, ok := p.hdPaths[key]
	p.spentMu.Unlock()
	if ok {
		return cached, nil
	}
	info, err := p.rpc.GetAddressInfo(ctx, name, address)
	if err != nil {
		return coreAddress{}, fmt.Errorf("read path of %s: %w", address, err)
	}
	cached = coreAddress{path: info.SeedPath(), change: info.IsChange}
	cached.index, cached.indexed = info.Index()
	if cached.path == "" && cached.indexed {
		if cached.path, err = p.multisigPath(walletID, cached); err != nil {
			return coreAddress{}, fmt.Errorf("read path of %s: %w", address, err)
		}
	}
	p.spentMu.Lock()
	p.hdPaths[key] = cached
	p.spentMu.Unlock()
	return cached, nil
}

// ReceivedTxIDs implements AddressReceiver.
func (p *CoreBackend) ReceivedTxIDs(ctx context.Context, walletID, address string) ([]string, error) {
	name, err := p.walletName(ctx, walletID)
	if err != nil {
		return nil, err
	}
	received, err := p.rpc.ReceivedByOneAddress(ctx, name, address)
	if err != nil || received == nil {
		return nil, err
	}
	return received.TxIDs, nil
}

// coreTwinHistoryBatch is the fewest rows one history read of a wallet beside a
// legacy twin asks Core for.
const coreTwinHistoryBatch = 100

// coreHistoryPage is large: Core walks every skipped row again for each page.
const coreHistoryPage = 10000

// coreSpend is what one wallet tx tells the receive list: its wallet time and
// the wallet addresses whose coins it spends.
type coreSpend struct {
	at   int64
	from []string
}

// coreTx is a decoded wallet tx. fromMe is set when the wallet funded it.
type coreTx struct {
	msg    *wire.MsgTx
	at     int64
	fromMe bool
}

// lastUsedTimes maps each address to the time of the newest wallet tx that pays
// to it or spends from it. Core names no source address on a send, so the
// inputs of each send resolve through their parent wallet txs. history holds
// the change rows too, so a tx that pays only change still counts.
func (p *CoreBackend) lastUsedTimes(
	ctx context.Context, name string, rows []ReceivedByAddress, history []WalletTransaction,
) (map[string]int64, error) {
	txTimes := make(map[string]int64)
	var spends []string
	queued := make(map[string]bool)
	for _, tx := range history {
		if tx.Category == "send" && tx.TxID != "" && !queued[tx.TxID] {
			queued[tx.TxID] = true
			spends = append(spends, tx.TxID)
		}
		txTimes[tx.TxID] = max(txTimes[tx.TxID], tx.Time)
	}

	last := make(map[string]int64, len(rows))
	decoded := make(map[string]*coreTx)
	for _, txid := range spends {
		spend, err := p.spentFrom(ctx, name, txid, decoded)
		if err != nil {
			return nil, err
		}
		txTimes[txid] = max(txTimes[txid], spend.at)
		for _, address := range spend.from {
			last[address] = max(last[address], spend.at)
		}
	}
	for _, row := range rows {
		for _, txid := range row.TxIDs {
			last[row.Address] = max(last[row.Address], txTimes[txid])
		}
	}
	return last, nil
}

// spentFrom reads which wallet addresses a wallet tx spends from. An input
// whose parent the wallet does not hold belongs to someone else. [decoded]
// holds the txs this pass already read, so a chain of sends reads each tx once.
func (p *CoreBackend) spentFrom(ctx context.Context, name, txid string, decoded map[string]*coreTx) (coreSpend, error) {
	key := name + ":" + txid
	p.spentMu.Lock()
	cached, ok := p.spentTxs[key]
	p.spentMu.Unlock()
	if ok {
		return cached, nil
	}

	tx, err := p.decodedWalletTx(ctx, name, txid, decoded)
	if err != nil {
		return coreSpend{}, err
	}
	if tx == nil {
		return coreSpend{}, fmt.Errorf("wallet tx %s: %w", txid, ErrTxNotFound)
	}
	spend := coreSpend{at: tx.at}
	if tx.fromMe {
		for _, in := range tx.msg.TxIn {
			prev := in.PreviousOutPoint
			parent, err := p.decodedWalletTx(ctx, name, prev.Hash.String(), decoded)
			if err != nil {
				return coreSpend{}, err
			}
			if parent == nil || int(prev.Index) >= len(parent.msg.TxOut) {
				continue
			}
			if address := scriptAddress(parent.msg.TxOut[prev.Index].PkScript, p.net()); address != "" {
				spend.from = append(spend.from, address)
			}
		}
	}

	p.spentMu.Lock()
	p.spentTxs[key] = spend
	p.spentMu.Unlock()
	return spend, nil
}

// decodedWalletTx reads a wallet tx through [decoded]. It returns nil for a tx
// the wallet does not hold.
func (p *CoreBackend) decodedWalletTx(ctx context.Context, name, txid string, decoded map[string]*coreTx) (*coreTx, error) {
	if tx, ok := decoded[txid]; ok {
		return tx, nil
	}
	raw, err := p.rpc.GetTransaction(ctx, name, txid)
	var rpcErr *rpcError
	if errors.As(err, &rpcErr) && rpcErr.Code == coreTxNotFound {
		decoded[txid] = nil
		return nil, nil
	}
	if err != nil {
		return nil, err
	}
	// Core sets fee only on a tx the wallet funded, and a fee can be zero.
	var tx struct {
		Hex  string   `json:"hex"`
		Time int64    `json:"time"`
		Fee  *float64 `json:"fee"`
	}
	if err := json.Unmarshal(raw, &tx); err != nil {
		return nil, fmt.Errorf("decode gettransaction %s: %w", txid, err)
	}
	rawTx, err := hex.DecodeString(tx.Hex)
	if err != nil {
		return nil, fmt.Errorf("decode hex of %s: %w", txid, err)
	}
	var msg wire.MsgTx
	if err := msg.Deserialize(bytes.NewReader(rawTx)); err != nil {
		return nil, fmt.Errorf("deserialize %s: %w", txid, err)
	}
	decoded[txid] = &coreTx{msg: &msg, at: tx.Time, fromMe: tx.Fee != nil}
	return decoded[txid], nil
}

// coreReceiveList gives each address the balance it still holds, and lists the
// wallet addresses Core's receive list leaves out: each one that holds a coin or
// received one in history. Amount keeps every coin the address ever received,
// because the BIP47 import window and the unused-address pick both read it.
func coreReceiveList(received []ReceivedByAddress, utxos []UTXO, history []WalletTransaction) []ReceivedByAddress {
	type use struct {
		receivedSats  int64
		balanceSats   int64
		confirmations int
		label         string
		txids         []string
		seen          map[string]bool
	}
	uses := make(map[string]*use)
	useOf := func(address, txid string) *use {
		u, ok := uses[address]
		if !ok {
			u = &use{seen: map[string]bool{}}
			uses[address] = u
		}
		if txid != "" && !u.seen[txid] {
			u.seen[txid] = true
			u.txids = append(u.txids, txid)
		}
		return u
	}
	for _, utxo := range utxos {
		if utxo.Address == "" {
			continue
		}
		u := useOf(utxo.Address, utxo.TxID)
		u.balanceSats += int64(math.Round(utxo.Amount * 1e8))
		u.confirmations = max(u.confirmations, utxo.Confirmations)
		if u.label == "" {
			u.label = utxo.Label
		}
	}
	// Core's receive list counts no conflicted tx and no orphan coinbase.
	paid := make(map[string]bool)
	for _, tx := range history {
		if tx.Address == "" || tx.Category == "send" || tx.Category == "orphan" || tx.Confirmations < 0 {
			continue
		}
		output := fmt.Sprintf("%s:%d", tx.TxID, tx.Vout)
		if paid[output] {
			continue
		}
		paid[output] = true
		u := useOf(tx.Address, tx.TxID)
		u.receivedSats += int64(math.Round(tx.Amount * 1e8))
		u.confirmations = max(u.confirmations, tx.Confirmations)
	}

	out := make([]ReceivedByAddress, 0, len(received)+len(uses))
	listed := make(map[string]bool, len(received))
	for _, entry := range received {
		listed[entry.Address] = true
		if u, ok := uses[entry.Address]; ok {
			entry.BalanceSats = u.balanceSats
		}
		out = append(out, entry)
	}

	extra := make([]string, 0, len(uses))
	for address := range uses {
		if !listed[address] {
			extra = append(extra, address)
		}
	}
	sort.Strings(extra)
	for _, address := range extra {
		u := uses[address]
		out = append(out, ReceivedByAddress{
			Address:       address,
			Amount:        float64(u.receivedSats) / 1e8,
			BalanceSats:   u.balanceSats,
			Confirmations: u.confirmations,
			Label:         u.label,
			TxIDs:         u.txids,
		})
	}
	return out
}

func (p *CoreBackend) GetWalletTransaction(ctx context.Context, walletID, txid string) (*WalletTx, error) {
	name, err := p.walletName(ctx, walletID)
	if err != nil {
		return nil, err
	}
	raw, err := p.rpc.GetTransaction(ctx, name, txid)
	if err != nil {
		return nil, err
	}
	var tx WalletTx
	if err := json.Unmarshal(raw, &tx); err != nil {
		return nil, fmt.Errorf("decode gettransaction: %w", err)
	}
	return &tx, nil
}

func (p *CoreBackend) AddressHDPath(ctx context.Context, walletID, address string) (string, error) {
	name, err := p.walletName(ctx, walletID)
	if err != nil {
		return "", err
	}
	info, err := p.cachedAddress(ctx, walletID, name, address)
	return info.path, err
}

func (p *CoreBackend) OwnedAddresses(ctx context.Context, walletID string, addresses []string) (map[string]bool, error) {
	name, err := p.walletName(ctx, walletID)
	if err != nil {
		return nil, err
	}
	left, err := p.leftAccount(walletID)
	if err != nil {
		return nil, err
	}
	owned := make(map[string]bool, len(addresses))
	for _, address := range addresses {
		if address == "" {
			continue
		}
		if _, done := owned[address]; done {
			continue
		}
		info, err := p.rpc.GetAddressInfo(ctx, name, address)
		if err != nil {
			return nil, fmt.Errorf("get address info for %s: %w", address, err)
		}
		if !info.IsMine || onAccount(info.SeedPath(), left) {
			continue
		}
		owned[address] = info.IsChange
	}
	return owned, nil
}

// NextReceiveAddress returns the newest receive address Core issued, or mints
// one if that address received funds (the list counts mempool receives). Lets
// the receive page poll without burning the keypool, while staying entirely
// stateless across orchestrator restarts.
func (p *CoreBackend) NextReceiveAddress(ctx context.Context, walletID string, kind ScriptKind) (DerivedAddress, error) {
	p.issueMu.Lock()
	defer p.issueMu.Unlock()
	issued, err := p.issuedReceive(ctx, walletID, kind)
	if err != nil {
		return DerivedAddress{}, err
	}
	if issued.newest.Address != "" && issued.newest.Index >= issued.highestUsed {
		return DerivedAddress{Address: issued.newest.Address, HDPath: issued.newest.HDPath, Index: -1}, nil
	}
	return p.mintReceive(ctx, walletID, issued)
}

// IssueReceiveAddress mints the next address of the kind. The lock keeps two
// requests from going past the gap limit together.
func (p *CoreBackend) IssueReceiveAddress(ctx context.Context, walletID string, kind ScriptKind) (DerivedAddress, error) {
	p.issueMu.Lock()
	defer p.issueMu.Unlock()
	issued, err := p.issuedReceive(ctx, walletID, kind)
	if err != nil {
		return DerivedAddress{}, err
	}
	if err := checkReceiveGap(max(issued.newest.Index, issued.highestUsed)+1, issued.highestUsed); err != nil {
		return DerivedAddress{}, err
	}
	return p.mintReceive(ctx, walletID, issued)
}

// coreIssued is what Core issued on the receive chain of one script kind.
type coreIssued struct {
	name        string
	addressType string
	// newest is the unused address with the highest index; index -1 for none.
	newest DerivedAddress
	// highestUsed is the highest index that received funds, or -1.
	highestUsed int32
}

// issuedReceive reads the receive addresses of a kind that Core issued.
//
// Core also holds single BIP47 keys: the notification key and the per-sender
// payment keys. Their P2PKH addresses never enter the receive flow, because
// only an address from a ranged descriptor has an index.
func (p *CoreBackend) issuedReceive(ctx context.Context, walletID string, kind ScriptKind) (coreIssued, error) {
	name, err := p.walletName(ctx, walletID)
	if err != nil {
		return coreIssued{}, err
	}
	// ScriptUnknown is the default sentinel ("the wallet's natural kind"); resolve
	// it to the wallet's script kind, which defaults to native segwit.
	if kind == ScriptUnknown {
		kind = p.walletScriptKind(walletID)
	}
	addressType, ok := coreAddressType(kind)
	if !ok {
		return coreIssued{}, fmt.Errorf("unsupported address kind %s for the Bitcoin Core backend", kind)
	}
	addrs, err := p.rpc.listReceivedByAddress(ctx, name, true)
	if err != nil {
		return coreIssued{}, err
	}
	issued := coreIssued{name: name, addressType: addressType, newest: DerivedAddress{Index: -1}, highestUsed: -1}
	// A wallet can hold several script kinds, so a foreign-kind address is skipped.
	for _, a := range addrs {
		if !p.addressMatchesKind(a.Address, kind) {
			continue
		}
		info, err := p.cachedAddress(ctx, walletID, name, a.Address)
		if err != nil {
			return coreIssued{}, err
		}
		if !info.indexed || info.change {
			continue
		}
		switch {
		case a.Amount != 0 || len(a.TxIDs) != 0:
			issued.highestUsed = max(issued.highestUsed, info.index)
		case info.index > issued.newest.Index:
			issued.newest = DerivedAddress{Address: a.Address, HDPath: info.path, Index: info.index}
		}
	}
	return issued, nil
}

func (p *CoreBackend) mintReceive(ctx context.Context, walletID string, issued coreIssued) (DerivedAddress, error) {
	addr, err := p.rpc.GetNewAddress(ctx, issued.name, "", issued.addressType)
	if err != nil {
		return DerivedAddress{}, err
	}
	return p.describeAddress(ctx, walletID, addr), nil
}

// describeAddress attaches Core's hdkeypath for the one address being served.
// Bulk lists skip this: listreceivedbyaddress has no path, and a getaddressinfo
// per row would be N round-trips on a list the receive tab polls.
func (p *CoreBackend) describeAddress(ctx context.Context, walletID, address string) DerivedAddress {
	derived := DerivedAddress{Address: address, Index: -1}
	path, err := p.AddressHDPath(ctx, walletID, address)
	if err != nil {
		return derived
	}
	derived.HDPath = path
	return derived
}

// changeType is the change address type of a legacy or nested segwit wallet.
// Core picks bech32 by default, which such a wallet does not hold. It is "" for
// every other wallet, where Core picks the type.
func (p *CoreBackend) changeType(walletID string) string {
	w := p.svc.GetWalletByID(walletID)
	if w == nil {
		return ""
	}
	if _, ok := descriptorOnlyCoreReads(w); ok {
		return ""
	}
	kinds := ReceiveKinds(w, false)
	if len(kinds) != 1 {
		return ""
	}
	addressType, _ := coreAddressType(kinds[0])
	if addressType != "legacy" && addressType != "p2sh-segwit" {
		return ""
	}
	return addressType
}

// coreAddressType maps a script kind to Bitcoin Core's getnewaddress
// address_type argument.
func coreAddressType(kind ScriptKind) (string, bool) {
	switch kind {
	case ScriptLegacy, ScriptMultisigP2SH:
		return "legacy", true
	case ScriptNestedSegwit, ScriptMultisigNested:
		return "p2sh-segwit", true
	case ScriptNativeSegwit, ScriptMultisig:
		return "bech32", true
	case ScriptTaproot:
		return "bech32m", true
	default:
		return "", false
	}
}

// addressMatchesKind reports whether a decoded address is the concrete type the
// given script kind produces, so candidate filtering works for base58 (P2PKH,
// P2SH-P2WPKH) as well as bech32/bech32m kinds.
func (p *CoreBackend) addressMatchesKind(address string, kind ScriptKind) bool {
	net := p.net()
	if net == nil {
		return false
	}
	addr, err := DecodeAddress(address, net)
	if err != nil {
		return false
	}
	switch kind {
	case ScriptLegacy:
		_, ok := addr.(*btcutil.AddressPubKeyHash)
		return ok
	case ScriptNestedSegwit, ScriptMultisigNested, ScriptMultisigP2SH:
		_, ok := addr.(*btcutil.AddressScriptHash)
		return ok
	case ScriptNativeSegwit:
		_, ok := addr.(*btcutil.AddressWitnessPubKeyHash)
		return ok
	case ScriptMultisig:
		_, ok := addr.(*btcutil.AddressWitnessScriptHash)
		return ok
	case ScriptTaproot:
		_, ok := addr.(*btcutil.AddressTaproot)
		return ok
	default:
		return false
	}
}

func (p *CoreBackend) NextChangeAddress(ctx context.Context, walletID string) (string, error) {
	name, err := p.walletName(ctx, walletID)
	if err != nil {
		return "", err
	}
	kind := p.walletScriptKind(walletID)
	addressType, ok := coreAddressType(kind)
	if !ok {
		return "", fmt.Errorf("unsupported address kind %s for the Bitcoin Core backend", kind)
	}
	return p.rpc.GetRawChangeAddress(ctx, name, addressType)
}

// WatchKeys imports each key as a pkh() descriptor.
func (p *CoreBackend) WatchKeys(ctx context.Context, walletID string, keys []WatchKey) error {
	name, err := p.walletName(ctx, walletID)
	if err != nil {
		return err
	}
	descriptors := lo.Map(keys, func(k WatchKey, _ int) ImportDescriptor {
		return ImportDescriptor{
			Desc:      mustAddChecksum(fmt.Sprintf("pkh(%s)", k.WIF)),
			Active:    false,
			Timestamp: k.RescanFrom,
		}
	})
	results, err := p.rpc.ImportDescriptors(ctx, name, descriptors)
	if err != nil {
		return err
	}
	return importResultsErr(results)
}

// EnsureNotificationWatched loads the wallet. The load imports the notification
// key from the wallet's own seed and birthday.
func (p *CoreBackend) EnsureNotificationWatched(ctx context.Context, walletID string, _ WatchKey) error {
	_, err := p.walletName(ctx, walletID)
	return err
}

// RestoreWatchKeys does nothing: the Core wallet keeps imported descriptors.
func (p *CoreBackend) RestoreWatchKeys(context.Context, string, []WatchKey) error {
	return nil
}

// Send routes simple sends through Core's own coin selection
// (sendtoaddress/sendmany) and everything else — fee control, OP_RETURN,
// pinned inputs, replay protection — through the raw-tx path: build, fund,
// sign, broadcast.
func (p *CoreBackend) Send(ctx context.Context, walletID string, req SendRequest) (string, error) {
	name, err := p.walletName(ctx, walletID)
	if err != nil {
		return "", err
	}
	protect := ReplayProtect(p.svc.Network(), req.AllowReplay)

	unlock, err := p.lockFrozenCoins(ctx, walletID, name)
	if err != nil {
		return "", err
	}
	defer unlock()

	needsRawPath := req.OpReturnHex != "" ||
		req.FeeRateSatPerVB > 0 ||
		req.FixedFeeSats > 0 ||
		len(req.RequiredInputs) > 0 ||
		len(req.RawOutputs) > 0 ||
		len(req.ExternalInputs) > 0 ||
		req.CoinOrder != CoinOrderBackend ||
		p.changeType(walletID) != "" ||
		protect // custom serialization needs the raw-tx path

	if len(req.ExcludedInputs) > 0 {
		return "", errors.New("a Core wallet send takes no excluded inputs")
	}
	// External inputs carry no signature, so Core cannot size the fee for them.
	if len(req.ExternalInputs) > 0 && req.FixedFeeSats <= 0 {
		return "", errors.New("external inputs require a fixed fee")
	}

	payers, err := req.FeePayers()
	if err != nil {
		return "", err
	}
	if !needsRawPath {
		destinations := lo.MapValues(req.DestinationsSats, func(sats int64, _ string) float64 {
			return float64(sats) / 1e8
		})
		if len(destinations) == 1 {
			for addr, amount := range destinations {
				txid, err := p.rpc.SendToAddress(ctx, name, addr, amount, len(payers) > 0)
				if err != nil {
					return "", p.coreFundError(ctx, walletID, name, "send to address", nil, err)
				}
				return txid, nil
			}
		}
		txid, err := p.rpc.SendMany(ctx, name, destinations, payers)
		if err != nil {
			return "", p.coreFundError(ctx, walletID, name, "send many", nil, err)
		}
		return txid, nil
	}

	// Replay protection stamps a magic locktime; Core lowers the inputs it is
	// given below SEQUENCE_FINAL so the locktime takes effect.
	locktime := uint32(0)
	if protect {
		var err error
		if locktime, err = config.ECashReplayLockTime(); err != nil {
			return "", err
		}
	}

	outputs, totalDestinationSats := buildSendOutputs(req)
	inputs := make([]RawInput, 0, len(req.ExternalInputs)+len(req.RequiredInputs))
	externalSats := int64(0)
	// External inputs come first, so a sidechain CTIP stays at input 0.
	for _, in := range req.ExternalInputs {
		inputs = append(inputs, RawInput{TxID: in.TxID, Vout: in.Vout})
		externalSats += in.AmountSats
	}
	for _, in := range req.RequiredInputs {
		inputs = append(inputs, RawInput{TxID: in.TxID, Vout: in.Vout})
	}

	if req.FixedFeeSats > 0 {
		built, err := p.fixedFeeRawTx(ctx, walletID, name, req, inputs, outputs, totalDestinationSats, externalSats, locktime, "")
		if err != nil {
			return "", err
		}
		return p.signAndBroadcast(ctx, name, built.Hex, len(req.ExternalInputs) > 0)
	}

	if len(req.ExternalInputs) == 0 {
		if inputs, err = p.coinOrderInputs(ctx, walletID, req, inputs, outputs); err != nil {
			return "", err
		}
	}
	funded, err := p.fundWithCoreSelection(ctx, walletID, name, req, inputs, outputs, locktime, protect, "")
	if err != nil {
		return "", err
	}
	return p.signAndBroadcast(ctx, name, funded.Hex, false)
}

// fixedFeeRawTx builds the unsigned transaction of a fixed-fee send: the given
// inputs, or more of the largest coins when no input is pinned, and change
// above dust. An empty changeAddress takes a new one from the wallet.
func (p *CoreBackend) fixedFeeRawTx(
	ctx context.Context, walletID, name string, req SendRequest, inputs []RawInput, outputs []TxOutSpec,
	totalDestinationSats, externalSats int64, locktime uint32,
	changeAddress string,
) (*FundRawTransactionResult, error) {
	feeOnTopSats := req.FixedFeeSats
	payerIndex, err := singleFeePayerIndex(req, outputs)
	if err != nil {
		return nil, err
	}
	if payerIndex >= 0 {
		outputs = slices.Clone(outputs)
		payment := &outputs[payerIndex]
		paymentSats := req.DestinationsSats[payment.Address] - req.FixedFeeSats
		if minimumSats := dustForOutput(*payment, p.net()); paymentSats < minimumSats {
			return nil, connect.Errorf(connect.CodeInvalidArgument, "payment after the fee must be at least %d sats", minimumSats)
		}
		payment.AmountBTC = float64(paymentSats) / 1e8
		feeOnTopSats = 0
	}

	selectedInputAmountSats := externalSats
	if len(req.RequiredInputs) > 0 {
		// Core owns the pinned outpoints' real values; a caller-supplied
		// amount that is absent or too small would shrink the change output
		// and burn the difference as fee.
		requiredSats, err := p.requiredInputValueSats(ctx, name, req.RequiredInputs)
		if err != nil {
			return nil, err
		}
		selectedInputAmountSats += requiredSats
	}

	neededSats := totalDestinationSats + feeOnTopSats
	if len(req.RequiredInputs) == 0 && selectedInputAmountSats < neededSats {
		extra, extraSats, err := p.selectInputsForFixedFee(
			ctx, walletID, neededSats-selectedInputAmountSats, req.CoinOrder,
		)
		if err != nil {
			return nil, err
		}
		inputs = append(inputs, extra...)
		selectedInputAmountSats += extraSats
	}

	changeSats := selectedInputAmountSats - neededSats
	if changeSats < 0 {
		return nil, selectedCoinsTooFew(neededSats, selectedInputAmountSats)
	}

	feeSats, changePos := req.FixedFeeSats+changeSats, -1
	if changeSats >= fixedFeeChangeDustSats {
		if changeAddress == "" {
			if changeAddress, err = p.NextChangeAddress(ctx, walletID); err != nil {
				return nil, fmt.Errorf("get raw change address: %w", err)
			}
		}
		feeSats, changePos = req.FixedFeeSats, len(outputs)
		outputs = append(outputs, TxOutSpec{Address: changeAddress, AmountBTC: float64(changeSats) / 1e8})
	}

	rawHex, err := p.createRawTx(ctx, req, inputs, outputs, locktime)
	if err != nil {
		return nil, err
	}
	return &FundRawTransactionResult{Hex: rawHex, Fee: float64(feeSats) / 1e8, ChangePos: changePos}, nil
}

// fundWithCoreSelection lets Core add inputs, change and the fee to the send.
// An empty changeAddress lets Core pick the change address.
func (p *CoreBackend) fundWithCoreSelection(
	ctx context.Context, walletID, name string, req SendRequest, inputs []RawInput, outputs []TxOutSpec, locktime uint32, protect bool,
	changeAddress string,
) (*FundRawTransactionResult, error) {
	rawHex, err := p.createRawTx(ctx, req, inputs, outputs, locktime)
	if err != nil {
		return nil, err
	}

	options := map[string]interface{}{}
	if len(inputs) > 0 {
		options["add_inputs"] = false
	}
	if changeAddress != "" {
		options["changeAddress"] = changeAddress
	} else if changeType := p.changeType(walletID); changeType != "" {
		options["change_type"] = changeType
	}
	if len(req.RawOutputs) > 0 {
		// Core puts change at a random index, which can move a raw output off the index consensus reads.
		options["changePosition"] = len(outputs)
	}
	if req.FeeRateSatPerVB > 0 {
		options["fee_rate"] = coreFeeRate(req.FeeRateSatPerVB)
	}
	payerIndexes, err := feePayerIndexes(req, outputs)
	if err != nil {
		return nil, err
	}
	if len(payerIndexes) > 0 {
		options["subtractFeeFromOutputs"] = payerIndexes
	}
	if protect || req.Replaceable {
		// Inputs Core selects during funding must also be non-final, else the
		// locktime is ignored and there is no replay protection.
		options["replaceable"] = true
	}

	funded, err := p.rpc.FundRawTransaction(ctx, name, rawHex, options)
	if err != nil {
		return nil, p.coreFundError(ctx, walletID, name, "fund raw transaction", inputs, err)
	}
	return funded, nil
}

// createRawTx builds the unsigned transaction. createrawtransaction takes only
// addresses and OP_RETURN data, so bare scriptPubKeys are assembled here. Each
// input signals BIP125, as createrawtransaction's do, so a fee bump can follow.
func (p *CoreBackend) createRawTx(
	ctx context.Context, req SendRequest, inputs []RawInput, outputs []TxOutSpec, locktime uint32,
) (string, error) {
	if len(req.RawOutputs) == 0 && len(req.ExternalInputs) == 0 && !req.Replaceable {
		rawHex, err := p.rpc.CreateRawTransaction(ctx, inputs, rpcOutputs(outputs), locktime)
		if err != nil {
			return "", fmt.Errorf("create raw transaction: %w", err)
		}
		return rawHex, nil
	}

	tx := wire.NewMsgTx(wire.TxVersion)
	tx.LockTime = locktime
	for _, in := range inputs {
		hash, err := chainhash.NewHashFromStr(in.TxID)
		if err != nil {
			return "", fmt.Errorf("decode input txid %q: %w", in.TxID, err)
		}
		tx.AddTxIn(&wire.TxIn{
			PreviousOutPoint: *wire.NewOutPoint(hash, uint32(in.Vout)),
			Sequence:         bip125Sequence,
		})
	}
	for _, out := range outputs {
		txOut, err := outputToTxOut(out, p.net())
		if err != nil {
			return "", err
		}
		tx.AddTxOut(txOut)
	}

	var buf bytes.Buffer
	if err := tx.Serialize(&buf); err != nil {
		return "", fmt.Errorf("serialize transaction: %w", err)
	}
	return hex.EncodeToString(buf.Bytes()), nil
}

// rpcOutputs maps outputs onto createrawtransaction's wire shape.
func rpcOutputs(outputs []TxOutSpec) []map[string]interface{} {
	return lo.Map(outputs, func(o TxOutSpec, _ int) map[string]interface{} {
		if o.OpReturnHex != "" {
			return map[string]interface{}{"data": o.OpReturnHex}
		}
		return map[string]interface{}{o.Address: o.AmountBTC}
	})
}

// buildSendOutputs maps the request's destinations (plus optional OP_RETURN)
// to ordered outputs and returns the destination total in sats.
func buildSendOutputs(req SendRequest) ([]TxOutSpec, int64) {
	outputs := make([]TxOutSpec, 0, len(req.RawOutputs)+len(req.DestinationsSats)+1)
	totalDestinationSats := int64(0)
	// Raw outputs come first so consensus-ordered scripts (e.g. an OP_DRIVECHAIN
	// treasury immediately before its OP_RETURN address) keep their positions.
	for _, raw := range req.RawOutputs {
		outputs = append(outputs, raw)
		totalDestinationSats += raw.AmountSats
	}
	for address, sats := range req.DestinationsSats {
		outputs = append(outputs, TxOutSpec{Address: address, AmountBTC: float64(sats) / 1e8})
		totalDestinationSats += sats
	}
	if req.OpReturnHex != "" {
		outputs = append(outputs, TxOutSpec{OpReturnHex: req.OpReturnHex})
	}
	return outputs, totalDestinationSats
}

// requiredInputValueSats sums the pinned outpoints' on-chain values. The
// caller-supplied amounts are never trusted: an absent or understated one
// would silently shrink the change output and burn the difference as fee.
// minconf 0 so a pinned unconfirmed output (e.g. a replacement's own change)
// still resolves.
func (p *CoreBackend) requiredInputValueSats(ctx context.Context, name string, required []RequiredInput) (int64, error) {
	utxos, err := p.rpc.ListUnspentMinConf(ctx, name, 0)
	if err != nil {
		return 0, fmt.Errorf("list unspent: %w", err)
	}

	totalSats := int64(0)
	for _, in := range required {
		utxo, ok := lo.Find(utxos, func(u UTXO) bool {
			return u.TxID == in.TxID && u.Vout == in.Vout
		})
		if ok {
			totalSats += int64(math.Round(utxo.Amount * 1e8))
			continue
		}

		// A replacement pins the inputs of the transaction it replaces, and
		// that unconfirmed transaction already spends them, so listunspent
		// does not carry them. Read the value off the previous output.
		sats, err := p.prevOutValueSats(ctx, name, in)
		if err != nil {
			return 0, err
		}
		totalSats += sats
	}
	return totalSats, nil
}

// prevOutValueSats reads a pinned outpoint's value from the transaction that
// created it. The value comes from chain data, never from the caller, so a
// foreign outpoint the node cannot serve is still refused.
func (p *CoreBackend) prevOutValueSats(ctx context.Context, name string, in RequiredInput) (int64, error) {
	out, err := p.prevout(ctx, name, in.TxID, in.Vout, map[string]*RawTransaction{})
	if err != nil {
		return 0, fmt.Errorf("required input %s:%d is not a wallet UTXO: %w", in.TxID, in.Vout, err)
	}
	return int64(math.Round(out.Value * 1e8)), nil
}

// selectInputsForFixedFee picks spendable UTXOs largest-first until they
// cover requiredSats.
func (p *CoreBackend) selectInputsForFixedFee(
	ctx context.Context, walletID string, requiredSats int64, order CoinOrder,
) ([]RawInput, int64, error) {
	coins, err := p.selectableCoins(ctx, walletID)
	if err != nil {
		return nil, 0, err
	}
	selected, err := pickCoins(coins, order, func([]UTXO, bool) int64 { return requiredSats }, fixedFeeChangeDustSats)
	if err != nil {
		return nil, 0, err
	}
	inputs := lo.Map(selected, func(u UTXO, _ int) RawInput { return RawInput{TxID: u.TxID, Vout: u.Vout} })
	return inputs, lo.SumBy(selected, utxoSats), nil
}

// fixedFeeChangeDustSats is the smallest change a fixed-fee send keeps.
const fixedFeeChangeDustSats = 546

// selectableCoins lists the coins Core's own selection may spend: spendable,
// safe, and not locked.
func (p *CoreBackend) selectableCoins(ctx context.Context, walletID string) ([]orderedCoin[UTXO], error) {
	utxos, err := p.ListUnspent(ctx, walletID)
	if err != nil {
		return nil, fmt.Errorf("list unspent: %w", err)
	}
	var coins []orderedCoin[UTXO]
	for _, u := range utxos {
		if u.Spendable && u.Safe {
			coins = append(coins, orderedCoin[UTXO]{coin: u, sats: utxoSats(u)})
		}
	}
	return coins, nil
}

func utxoSats(u UTXO) int64 { return int64(math.Round(u.Amount * 1e8)) }

// coinOrderInputs selects the inputs of a fee-rate send in req.CoinOrder. It
// returns inputs as they are when the send pins coins or uses Core's selection.
func (p *CoreBackend) coinOrderInputs(
	ctx context.Context, walletID string, req SendRequest, inputs []RawInput, outputs []TxOutSpec,
) ([]RawInput, error) {
	if len(inputs) > 0 || req.CoinOrder == CoinOrderBackend || req.CoinOrder == CoinOrderBranchAndBound {
		return inputs, nil
	}
	if req.FeeRateSatPerVB <= 0 {
		return nil, connect.NewError(connect.CodeInvalidArgument, "a coin order needs a fee rate or a fixed fee")
	}
	coins, err := p.selectableCoins(ctx, walletID)
	if err != nil {
		return nil, err
	}
	totalSats := lo.Sum(lo.Values(req.DestinationsSats))
	outVsize, err := outputsVsize(outputs, p.net())
	if err != nil {
		return nil, err
	}
	// Core picks the change type from the destinations, so size it as the largest.
	changeVsize := outputVsizeForKind(ScriptTaproot)
	var sizeErr error
	need := func(selected []UTXO, withChange bool) int64 {
		if req.SubtractFeeFromAmount {
			return totalSats
		}
		inVsize := 0
		for _, u := range selected {
			weight, err := InputWeightUnits(u.Descriptor)
			if err != nil {
				sizeErr = fmt.Errorf("size input %s:%d: %w", u.TxID, u.Vout, err)
			}
			inVsize += (weight + 3) / 4
		}
		out := outVsize
		if withChange {
			out += changeVsize
		}
		return totalSats + estimateFeeSats(inVsize, out, req.FeeRateSatPerVB)
	}
	selected, err := pickCoins(coins, req.CoinOrder, need, 0)
	if sizeErr != nil {
		return nil, sizeErr
	}
	if err != nil {
		return nil, err
	}
	return lo.Map(selected, func(u UTXO, _ int) RawInput { return RawInput{TxID: u.TxID, Vout: u.Vout} }), nil
}

// signAndBroadcast signs via Core and broadcasts. Any replay locktime is
// already baked into rawHex, so the signature commits to it here.
func (p *CoreBackend) signAndBroadcast(ctx context.Context, name, rawHex string, hasExternalInputs bool) (string, error) {
	signed, err := p.rpc.SignRawTransactionWithWallet(ctx, name, rawHex)
	if err != nil {
		return "", fmt.Errorf("sign raw transaction: %w", err)
	}
	// An external input is never ours to sign, so Core always reports incomplete.
	if !signed.Complete && !hasExternalInputs {
		return "", errors.New("transaction signing incomplete")
	}

	return p.rpc.SendRawTransaction(ctx, signed.Hex)
}

func (p *CoreBackend) SignTransaction(ctx context.Context, walletID, rawHex string) (*SignRawTransactionResult, error) {
	name, err := p.walletName(ctx, walletID)
	if err != nil {
		return nil, err
	}
	return p.rpc.SignRawTransactionWithWallet(ctx, name, rawHex)
}

// CreatePSBT funds an unsigned PSBT with Core's coin selection. It takes
// destinations, OP_RETURN data, pinned inputs, a fee rate and fee subtraction.
func (p *CoreBackend) CreatePSBT(ctx context.Context, walletID string, req SendRequest) (string, error) {
	if len(req.ExternalInputs) > 0 || len(req.ExcludedInputs) > 0 || len(req.RawOutputs) > 0 {
		return "", connect.NewError(connect.CodeInvalidArgument,
			"a Core wallet PSBT takes no external inputs, excluded inputs or raw outputs")
	}
	name, err := p.walletName(ctx, walletID)
	if err != nil {
		return "", err
	}
	unlock, err := p.lockFrozenCoins(ctx, walletID, name)
	if err != nil {
		return "", err
	}
	defer unlock()

	inputs := lo.Map(req.RequiredInputs, func(in RequiredInput, _ int) RawInput {
		return RawInput{TxID: in.TxID, Vout: in.Vout}
	})
	options := map[string]interface{}{}
	if req.FeeRateSatPerVB > 0 {
		options["fee_rate"] = coreFeeRate(req.FeeRateSatPerVB)
	}
	if changeType := p.changeType(walletID); changeType != "" {
		options["change_type"] = changeType
	}
	locktime := uint32(0)
	protect := ReplayProtect(p.svc.Network(), req.AllowReplay)
	if protect {
		var err error
		if locktime, err = config.ECashReplayLockTime(); err != nil {
			return "", err
		}
	}
	if protect || req.Replaceable {
		// A final input makes Core ignore the replay locktime.
		options["replaceable"] = true
	}

	outputs, totalDestinationSats := buildSendOutputs(req)
	payerIndexes, err := feePayerIndexes(req, outputs)
	if err != nil {
		return "", err
	}
	if len(payerIndexes) > 0 {
		options["subtractFeeFromOutputs"] = payerIndexes
	}
	if req.FixedFeeSats > 0 {
		built, err := p.fixedFeeRawTx(ctx, walletID, name, req, inputs, outputs, totalDestinationSats, 0, locktime, "")
		if err != nil {
			return "", err
		}
		unsigned, err := psbtFromRawTx(built.Hex)
		if err != nil {
			return "", err
		}
		// An offline signer needs the coin records and key paths Core holds.
		filled, err := p.rpc.WalletFillPSBT(ctx, name, unsigned)
		if err != nil {
			return "", fmt.Errorf("fill psbt: %w", err)
		}
		return p.withCosignerXpubs(walletID, filled.PSBT)
	}
	if inputs, err = p.coinOrderInputs(ctx, walletID, req, inputs, outputs); err != nil {
		return "", err
	}
	if len(inputs) > 0 {
		options["add_inputs"] = false
	}
	funded, err := p.rpc.WalletCreateFundedPSBT(ctx, name, inputs, rpcOutputs(outputs), locktime, options)
	if err != nil {
		return "", p.coreFundError(ctx, walletID, name, "create funded psbt", inputs, err)
	}
	return p.withCosignerXpubs(walletID, funded.PSBT)
}

// withCosignerXpubs adds the cosigner xpubs to the PSBT of a multisig wallet,
// because a hardware signer needs them to register the policy.
func (p *CoreBackend) withCosignerXpubs(walletID, psbtBase64 string) (string, error) {
	w := p.svc.GetWalletByID(walletID)
	if w == nil || w.Multisig == nil {
		return psbtBase64, nil
	}
	d, err := multisigDescriptor(w, "", p.net())
	if err != nil {
		return "", err
	}
	packet, err := decodePSBTBase64(psbtBase64)
	if err != nil {
		return "", err
	}
	packet.XPubs = multisigGlobalXpubs(d)
	return packet.B64Encode()
}

// psbtFromRawTx wraps an unsigned raw transaction in a base64 PSBT.
func psbtFromRawTx(rawHex string) (string, error) {
	raw, err := hex.DecodeString(rawHex)
	if err != nil {
		return "", fmt.Errorf("decode raw transaction hex: %w", err)
	}
	var tx wire.MsgTx
	if err := tx.Deserialize(bytes.NewReader(raw)); err != nil {
		return "", fmt.Errorf("decode raw transaction: %w", err)
	}
	packet, err := psbt.NewFromUnsignedTx(&tx)
	if err != nil {
		return "", fmt.Errorf("wrap raw transaction in a psbt: %w", err)
	}
	return packet.B64Encode()
}

// SignPSBT adds the Core wallet's signatures to a base64 PSBT.
func (p *CoreBackend) SignPSBT(ctx context.Context, walletID, psbtBase64 string) (string, error) {
	name, err := p.walletName(ctx, walletID)
	if err != nil {
		return "", err
	}
	processed, err := p.rpc.WalletProcessPSBT(ctx, name, psbtBase64)
	if err != nil {
		return "", fmt.Errorf("sign psbt: %w", err)
	}
	return processed.PSBT, nil
}

// SignPSBTWithCosigner adds the signature of one held multisig cosigner. Core
// signs with every key the wallet holds, so the signer works on the PSBT alone.
func (p *CoreBackend) SignPSBTWithCosigner(_ context.Context, walletID, psbtBase64, cosignerXpub string) (string, error) {
	w := p.svc.GetWalletByID(walletID)
	if w == nil {
		return "", fmt.Errorf("wallet %s not found", walletID)
	}
	return signPSBTWithCosigner(w, psbtBase64, cosignerXpub, p.net(), p.log)
}

// PreviewBumpFee reports what a replacement of req.TxID costs, and which output
// pays for it. A transaction it cannot replace comes back with a Reason and no
// Plan, so the caller can tell the user why.
func (p *CoreBackend) PreviewBumpFee(ctx context.Context, walletID string, req BumpFeeRequest) (*BumpFeePreview, error) {
	name, err := p.walletName(ctx, walletID)
	if err != nil {
		return nil, err
	}
	preview, _, err := p.previewBumpFee(ctx, walletID, name, req)
	return preview, err
}

func (p *CoreBackend) feeMempoolEntry(ctx context.Context, txid string) (*MempoolEntry, error) {
	entry, err := p.rpc.GetMempoolEntry(ctx, txid)
	if err == nil {
		return entry, nil
	}

	var rpcErr *rpcError
	if errors.As(err, &rpcErr) && rpcErr.Code == coreTxNotFound {
		return nil, connect.Errorf(connect.CodeFailedPrecondition, "transaction %s is not in the mempool", txid).WithCause(err)
	}

	var connectionErr *net.OpError
	if errors.As(err, &connectionErr) {
		return nil, connect.NewError(connect.CodeUnavailable, "could not read the mempool").WithCause(err)
	}
	return nil, err
}

// replaceableEntry returns the mempool entry and the decoded form of txid. A
// wallet tx that the node dropped gets both from the wallet, so its fee can
// still go up. No mempool tx spends it, so it evicts no fee but its own.
func (p *CoreBackend) replaceableEntry(ctx context.Context, name, txid string) (*MempoolEntry, *RawTransaction, error) {
	entry, err := p.feeMempoolEntry(ctx, txid)
	if err == nil {
		tx, err := p.rpc.GetRawTransaction(ctx, txid)
		if err != nil {
			return nil, nil, err
		}
		return entry, tx, nil
	}
	if connect.CodeOf(err) != connect.CodeFailedPrecondition {
		return nil, nil, err
	}
	tx, dropped, werr := p.droppedWalletTx(ctx, name, txid)
	if werr != nil {
		return nil, nil, werr
	}
	if !dropped {
		return nil, nil, err
	}
	fee, err := p.walletTxFee(ctx, name, tx)
	if err != nil {
		return nil, nil, err
	}
	descendants, err := p.walletDescendants(ctx, name, txid)
	if err != nil {
		return nil, nil, err
	}
	walletEntry := &MempoolEntry{Vsize: int64(tx.Vsize), DescendantCount: 1 + int64(len(descendants)), NotInMempool: true}
	walletEntry.Fees.Base = float64(fee) / 1e8
	walletEntry.Fees.Descendant = walletEntry.Fees.Base
	return walletEntry, tx, nil
}

// notInMempool reports whether wallet tx txid waits for a block but the node
// holds it in no mempool.
func (p *CoreBackend) notInMempool(ctx context.Context, name, txid string) (bool, error) {
	_, err := p.feeMempoolEntry(ctx, txid)
	if err == nil {
		return false, nil
	}
	if connect.CodeOf(err) != connect.CodeFailedPrecondition {
		return false, err
	}
	_, dropped, err := p.droppedWalletTx(ctx, name, txid)
	return dropped, err
}

// droppedWalletTx returns the decoded form of wallet tx txid, and whether it is
// unconfirmed and not abandoned.
func (p *CoreBackend) droppedWalletTx(ctx context.Context, name, txid string) (*RawTransaction, bool, error) {
	raw, err := p.rpc.GetVerboseWalletTransaction(ctx, name, txid)
	if err != nil {
		return nil, false, err
	}
	var wtx struct {
		Confirmations int `json:"confirmations"`
		Details       []struct {
			Abandoned bool `json:"abandoned"`
		} `json:"details"`
		Decoded *RawTransaction `json:"decoded"`
	}
	if err := json.Unmarshal(raw, &wtx); err != nil {
		return nil, false, fmt.Errorf("decode gettransaction: %w", err)
	}
	if wtx.Decoded == nil {
		return nil, false, fmt.Errorf("gettransaction %s gave no decoded form", txid)
	}
	for _, d := range wtx.Details {
		if d.Abandoned {
			return wtx.Decoded, false, nil
		}
	}
	return wtx.Decoded, wtx.Confirmations == 0, nil
}

// walletTxFee is the inputs of tx less its outputs. An input spends a chain
// output or an output of another wallet tx.
func (p *CoreBackend) walletTxFee(ctx context.Context, name string, tx *RawTransaction) (int64, error) {
	var in, out int64
	parents := make(map[string]*RawTransaction)
	for _, vin := range tx.Vin {
		prev, err := p.prevout(ctx, name, vin.TxID, vin.Vout, parents)
		if err != nil {
			return 0, err
		}
		in += btcToSats(prev.Value)
	}
	for _, vout := range tx.Vout {
		out += btcToSats(vout.Value)
	}
	return in - out, nil
}

// walletDescendants lists the unconfirmed, not abandoned wallet txs that spend
// an output of txid, or of one of those, parents first.
func (p *CoreBackend) walletDescendants(ctx context.Context, name, txid string) ([]string, error) {
	txs, err := p.rpc.ListAllTransactions(ctx, name, true)
	if err != nil {
		return nil, err
	}
	parentsOf := make(map[string][]string)
	for _, tx := range txs {
		if tx.Confirmations != 0 || tx.Abandoned || tx.TxID == txid {
			continue
		}
		if _, read := parentsOf[tx.TxID]; read {
			continue
		}
		pending, err := p.rpc.GetDecodedWalletTransaction(ctx, name, tx.TxID)
		if err != nil {
			return nil, err
		}
		parentsOf[tx.TxID] = lo.Uniq(lo.Map(pending.Decoded.Vin, func(in DecodedWalletTxIn, _ int) string { return in.TxID }))
	}
	spent := map[string]bool{txid: true}
	var descendants []string
	for grew := true; grew; {
		grew = false
		for _, tx := range txs {
			if spent[tx.TxID] || !lo.ContainsBy(parentsOf[tx.TxID], func(parent string) bool { return spent[parent] }) {
				continue
			}
			spent[tx.TxID] = true
			descendants = append(descendants, tx.TxID)
			grew = true
		}
	}
	return descendants, nil
}

// droppedParents lists the wallet txs that txid spends from, directly or
// through another of them, that wait for a block in no mempool. Each comes
// before the txs that spend it, the order a node takes them in.
func (p *CoreBackend) droppedParents(ctx context.Context, name, txid string) ([]*DecodedWalletTransaction, error) {
	tx, err := p.rpc.GetDecodedWalletTransaction(ctx, name, txid)
	if err != nil {
		return nil, err
	}
	seen := map[string]bool{txid: true}
	var parents []*DecodedWalletTransaction
	var visit func(tx *DecodedWalletTransaction) error
	visit = func(tx *DecodedWalletTransaction) error {
		for _, in := range tx.Decoded.Vin {
			if in.TxID == "" || seen[in.TxID] {
				continue
			}
			seen[in.TxID] = true
			dropped, err := p.droppedParent(ctx, name, in.TxID, in.Vout)
			if err != nil {
				return err
			}
			if !dropped {
				continue
			}
			parent, err := p.rpc.GetDecodedWalletTransaction(ctx, name, in.TxID)
			if err != nil {
				return err
			}
			if err := visit(parent); err != nil {
				return err
			}
			parents = append(parents, parent)
		}
		return nil
	}
	if err := visit(tx); err != nil {
		return nil, err
	}
	return parents, nil
}

// droppedParent reports whether the output txid:vout is missing because
// wallet tx txid waits for a block in no mempool.
func (p *CoreBackend) droppedParent(ctx context.Context, name, txid string, vout int) (bool, error) {
	coin, err := p.rpc.GetTxOut(ctx, txid, vout)
	if err != nil {
		return false, fmt.Errorf("read the output %s:%d: %w", txid, vout, err)
	}
	if coin != nil {
		return false, nil
	}
	dropped, err := p.notInMempool(ctx, name, txid)
	var rpcErr *rpcError
	if errors.As(err, &rpcErr) && rpcErr.Code == coreTxNotFound {
		return false, nil
	}
	return dropped, err
}

// sendDroppedParents gives each dropped parent of txid to the node again, so
// the node can take txid or a replacement of it.
func (p *CoreBackend) sendDroppedParents(ctx context.Context, name, txid string) error {
	parents, err := p.droppedParents(ctx, name, txid)
	if err != nil {
		return err
	}
	for _, parent := range parents {
		if err := p.sendAgain(ctx, parent.Hex); err != nil {
			return fmt.Errorf("send the parent %s again: %w", parent.TxID, err)
		}
	}
	return nil
}

// sendAgain gives a wallet tx to the node. A refusal names the node's reason.
func (p *CoreBackend) sendAgain(ctx context.Context, rawHex string) error {
	if _, err := p.rpc.SendRawTransaction(ctx, rawHex); err != nil {
		var rpcErr *rpcError
		if errors.As(err, &rpcErr) {
			return connect.Errorf(connect.CodeFailedPrecondition, "could not send it again: %s", rpcErr.Message).WithCause(err)
		}
		return err
	}
	return nil
}

func (p *CoreBackend) previewBumpFee(ctx context.Context, walletID, name string, req BumpFeeRequest) (*BumpFeePreview, *RawTransaction, error) {
	entry, tx, err := p.replaceableEntry(ctx, name, req.TxID)
	if err != nil {
		return nil, nil, err
	}
	if entry.Vsize <= 0 {
		return nil, nil, fmt.Errorf("transaction %s reports no size", req.TxID)
	}
	oldFee := btcToSats(entry.Fees.Base)
	w := p.svc.GetWalletByID(walletID)

	outputs := make([]BumpFeeOutput, 0, len(tx.Vout))
	for _, vout := range tx.Vout {
		out := BumpFeeOutput{
			Vout:       vout.N,
			AmountSats: btcToSats(vout.Value),
			Address:    vout.ScriptPubKey.Address,
		}
		if out.Address != "" {
			kind := addressKind(out.Address, p.net())
			out.DustSats = dustThreshold(kind)
			out.VsizeBytes = int64(outputVsizeForKind(kind))
			info, err := p.rpc.GetAddressInfo(ctx, name, out.Address)
			if err != nil {
				return nil, nil, err
			}
			out.IsMine = info.IsMine
			out.IsChange = info.IsMine && info.IsChange
		} else {
			out.VsizeBytes = int64(outputVsizeForKind(ScriptLegacy))
		}
		outputs = append(outputs, out)
	}

	suggested := minBumpFeeRate(oldFee, entry.Vsize, len(tx.Vin))
	// A node with no fee history answers nothing; the floor above then stands.
	if rate, err := p.rpc.EstimateSmartFee(ctx, coreBumpFeeTarget); err == nil {
		if ceil := int64(math.Ceil(rate)); ceil > suggested {
			suggested = ceil
		}
	}
	preview := &BumpFeePreview{
		InputCount:    len(tx.Vin),
		VsizeVBytes:   entry.Vsize,
		OldFeeSats:    oldFee,
		OldFeeRate:    float64(oldFee) / float64(entry.Vsize),
		SuggestedRate: suggested,
		Outputs:       outputs,
		NotInMempool:  entry.NotInMempool,
	}
	preview.ChildReason = w.cannotSign(signChild)
	if reason := w.cannotSign(signReplacement); reason != "" {
		preview.Reason = reason
		return preview, tx, nil
	}

	// A replacement must outpay the transaction it replaces and every child of
	// it. Core's own bumpfee refuses such a parent, and so does this. It answers
	// before ownership, because a child blocks every path.
	if entry.DescendantCount > 1 {
		for i := range preview.Outputs {
			out := &preview.Outputs[i]
			if !out.IsMine {
				continue
			}
			unspent, err := p.rpc.OutputUnspent(ctx, req.TxID, out.Vout)
			if err != nil {
				return nil, nil, fmt.Errorf("read output %s:%d: %w", req.TxID, out.Vout, err)
			}
			out.Spent = !unspent
		}
		preview.HasChild = true
		preview.Reason = childReason(preview.Outputs)
		return preview, tx, nil
	}
	// Core reports the fee of a transaction only when this wallet paid it. A
	// transaction with no fee here spends inputs this wallet cannot sign, so it
	// has no replacement to build.
	raw, err := p.rpc.GetTransaction(ctx, name, req.TxID)
	if err != nil {
		preview.Reason = "this wallet does not hold the transaction, so it cannot build a replacement"
		return preview, tx, nil
	}
	var walletTx struct {
		Fee *float64 `json:"fee"`
	}
	if err := json.Unmarshal(raw, &walletTx); err != nil {
		return nil, nil, fmt.Errorf("decode gettransaction: %w", err)
	}
	if walletTx.Fee == nil {
		preview.Reason = "this wallet signs none of the inputs, so it cannot build a replacement"
		return preview, tx, nil
	}
	// Core reports the fee as the wallet's own debit less the outputs, so it
	// matches the real fee only when the wallet funds every input. A rebuild
	// signs them all again, and Core's own bumpfee refuses a foreign input too.
	if btcToSats(-*walletTx.Fee) != oldFee {
		preview.Reason = "this wallet signs only part of the inputs, so it cannot replace the transaction"
		return preview, tx, nil
	}

	preview.CanReplace = true
	rate := req.NewFeeRate
	if rate <= 0 {
		rate = suggested
	}
	chain, err := p.unconfirmedChain(ctx, req.TxID, entry)
	if err != nil {
		return nil, nil, err
	}
	bumpTx := bumpFeeTx{
		TxID:        req.TxID,
		OldFeeSats:  oldFee,
		VsizeBytes:  entry.Vsize,
		InputCount:  len(tx.Vin),
		OutputCount: len(tx.Vout),
		Chain:       chain,
	}
	// No coin Core adds can lift a rate under the replacement floor.
	if err := checkBumpFeeRate(bumpTx, rate); err != nil {
		preview.Reason = err.Error()
		return preview, tx, nil
	}
	// Core's own bumpfee adds a coin when the change cannot pay the higher fee,
	// so the change path holds even when the planner finds no room.
	keepOrder := keepsOutputOrder(outputs)
	preview.AddsInputs = req.FeeFromVout == nil && !keepOrder

	target, err := pickBumpFeeOutput(outputs, req.FeeFromVout)
	if err != nil {
		preview.Reason = err.Error()
		return preview, tx, nil
	}
	// A rebuild spends exactly what the transaction it replaces spends, so only
	// the change path reaches Core's own coin selection.
	preview.AddsInputs = target.IsChange && !keepOrder
	plan, err := planBumpFee(bumpTx, rate, target)
	if err != nil {
		preview.Reason = err.Error()
		return preview, tx, nil
	}
	preview.Plan = &plan
	return preview, tx, nil
}

// BumpFee replaces req.TxID with a transaction that pays a higher fee out of
// one output. Core's own bumpfee takes it from the change output; an output the
// user picks by hand is a rebuild, because bumpfee refuses to touch a payment.
func (p *CoreBackend) BumpFee(ctx context.Context, walletID string, req BumpFeeRequest) (*BumpFeeResult, error) {
	name, err := p.walletName(ctx, walletID)
	if err != nil {
		return nil, err
	}
	// A bump can reach for a wallet coin when the change cannot pay the raise.
	unlock, err := p.lockFrozenCoins(ctx, walletID, name)
	if err != nil {
		return nil, err
	}
	defer unlock()

	preview, tx, err := p.previewBumpFee(ctx, walletID, name, req)
	if err != nil {
		return nil, err
	}
	if !preview.CanReplace || (preview.Plan == nil && !preview.AddsInputs) {
		return nil, connect.NewError(connect.CodeFailedPrecondition, preview.Reason)
	}
	if preview.NotInMempool {
		if err := p.sendDroppedParents(ctx, name, req.TxID); err != nil {
			return nil, err
		}
	}
	plan := BumpFeePlan{OldFeeSats: preview.OldFeeSats, FeeFromVout: -1}
	if preview.Plan != nil {
		plan = *preview.Plan
	} else if change, ok := changeOutput(preview.Outputs); ok {
		plan.FeeFromVout = change.Vout
		plan.AmountBefore = change.AmountSats
	}
	rate := req.NewFeeRate
	if rate <= 0 {
		rate = preview.SuggestedRate
	}
	var targetAddress string
	for _, out := range preview.Outputs {
		if out.Vout == plan.FeeFromVout {
			targetAddress = out.Address
			break
		}
	}

	// Core's bumpfee adds an output to a transaction that pays only change, and
	// can move the outputs of a deposit, so those replacements are built here.
	paysARecipient := lo.SomeBy(preview.Outputs, func(o BumpFeeOutput) bool { return !o.IsChange })
	if preview.Plan == nil || (!plan.ReducesPayment && paysARecipient && !keepsOutputOrder(preview.Outputs)) {
		newTxID, err := p.rpc.BumpFee(ctx, name, req.TxID, rate)
		if err != nil {
			return nil, err
		}
		return &BumpFeeResult{NewTxID: newTxID, Plan: p.settledPlan(ctx, newTxID, targetAddress, plan)}, nil
	}

	inputs := lo.Map(tx.Vin, func(in RawTxIn, _ int) RawInput {
		return RawInput{TxID: in.TxID, Vout: in.Vout}
	})
	outputs := make([]TxOutSpec, 0, len(tx.Vout))
	for _, vout := range tx.Vout {
		amount := btcToSats(vout.Value)
		if vout.N == plan.FeeFromVout {
			if plan.OutputRemoved {
				continue
			}
			amount = plan.AmountAfter
		}
		out := TxOutSpec{AmountBTC: float64(amount) / 1e8, AmountSats: amount}
		if vout.ScriptPubKey.Address == "" {
			out.RawScriptHex = vout.ScriptPubKey.Hex
		} else {
			out.Address = vout.ScriptPubKey.Address
		}
		outputs = append(outputs, out)
	}
	// The replacement keeps the locktime of the transaction it replaces, so an
	// eCash send keeps its replay stamp.
	rawHex, err := p.createRawTx(ctx, SendRequest{Replaceable: true}, inputs, outputs, uint32(tx.Locktime))
	if err != nil {
		return nil, err
	}
	newTxID, err := p.signAndBroadcast(ctx, name, rawHex, false)
	if err != nil {
		return nil, err
	}
	return &BumpFeeResult{NewTxID: newTxID, Plan: p.settledPlan(ctx, newTxID, targetAddress, plan)}, nil
}

// settledPlan replaces the planned numbers with what the broadcast transaction
// really pays and really holds. Core picks its own inputs, size and output to
// reduce, so the plan alone would report numbers nobody paid.
func (p *CoreBackend) settledPlan(ctx context.Context, txid, targetAddress string, plan BumpFeePlan) BumpFeePlan {
	entry, err := p.rpc.GetMempoolEntry(ctx, txid)
	if err != nil || entry.Vsize <= 0 {
		p.log.Warn().Err(err).Str("txid", txid).Msg("replacement broadcast, but its own fee stays unread")
		return plan
	}
	plan.NewFeeSats = btcToSats(entry.Fees.Base)
	plan.ExtraFeeSats = plan.NewFeeSats - plan.OldFeeSats
	plan.NewFeeRate = float64(plan.NewFeeSats) / float64(entry.Vsize)

	raw, err := p.rpc.GetRawTransaction(ctx, txid)
	if err != nil || raw == nil {
		p.log.Warn().Err(err).Str("txid", txid).Msg("replacement broadcast, but its own outputs stay unread")
		return plan
	}
	if targetAddress == "" {
		return plan
	}
	plan.OutputRemoved = true
	plan.AmountAfter = 0
	for _, vout := range raw.Vout {
		if vout.ScriptPubKey.Address != targetAddress {
			continue
		}
		plan.OutputRemoved = false
		plan.FeeFromVout = vout.N
		plan.AmountAfter = btcToSats(vout.Value)
		break
	}
	return plan
}

// PreviewCancel reports what a cancel of txid returns to the wallet.
func (p *CoreBackend) PreviewCancel(ctx context.Context, walletID, txid string) (*CancelPreview, error) {
	name, err := p.walletName(ctx, walletID)
	if err != nil {
		return nil, err
	}
	preview, _, err := p.previewCancel(ctx, walletID, name, txid)
	return preview, err
}

// CancelTransaction replaces txid with a transaction that pays the wallet's
// own inputs of it back to the wallet.
func (p *CoreBackend) CancelTransaction(ctx context.Context, walletID, txid string, maxFeeSats int64) (*CancelResult, error) {
	name, err := p.walletName(ctx, walletID)
	if err != nil {
		return nil, err
	}
	preview, notInMempool, err := p.previewCancel(ctx, walletID, name, txid)
	if err != nil {
		return nil, err
	}
	if err := preview.allows(maxFeeSats); err != nil {
		return nil, err
	}
	if notInMempool {
		if err := p.sendDroppedParents(ctx, name, txid); err != nil {
			return nil, err
		}
	}
	newTxID, err := p.Send(ctx, walletID, cancelSend(*preview.Plan))
	if err != nil {
		return nil, err
	}
	return &CancelResult{NewTxID: newTxID, Plan: *preview.Plan}, nil
}

// previewCancel also reports whether txid waits for a block in no mempool.
func (p *CoreBackend) previewCancel(ctx context.Context, walletID, name, txid string) (*CancelPreview, bool, error) {
	if reason := p.svc.GetWalletByID(walletID).cannotSign(signCancel); reason != "" {
		return &CancelPreview{Reason: reason}, false, nil
	}
	entry, tx, err := p.replaceableEntry(ctx, name, txid)
	if err != nil {
		return nil, false, err
	}
	if entry.Vsize <= 0 {
		return nil, false, fmt.Errorf("transaction %s reports no size", txid)
	}
	own, err := p.ownInputs(ctx, name, tx)
	if err != nil {
		return nil, false, err
	}
	w := p.svc.GetWalletByID(walletID)
	if w == nil {
		return nil, false, fmt.Errorf("wallet %s not found", walletID)
	}
	d, err := DescriptorFor(w, w.scriptKind(), p.net())
	if err != nil {
		return nil, false, err
	}
	incremental, err := p.rpc.IncrementalRelayFeeSatPerKvB(ctx)
	if err != nil {
		return nil, false, err
	}
	var rate int64
	// A node with no fee history answers nothing; the BIP125 floor then stands.
	if estimate, err := p.rpc.EstimateSmartFee(ctx, coreBumpFeeTarget); err == nil {
		rate = int64(math.Ceil(estimate))
	}
	var descendants []CancelledTx
	if entry.DescendantCount > 1 {
		if descendants, err = p.cancelledDescendants(ctx, name, txid, entry.NotInMempool); err != nil {
			return nil, false, err
		}
	}
	plan, reason := planCancel(cancelTx{
		VsizeVBytes:          entry.Vsize,
		OwnInputs:            own,
		EvictedFeeSats:       btcToSats(entry.Fees.Descendant),
		InputVsize:           int64(walletInputVsize(d)),
		IncrementalSatPerKvB: incremental,
		RateSatPerVB:         rate,
		ChangeKind:           d.Kind,
		Descendants:          descendants,
	})
	return &CancelPreview{Plan: plan, Reason: reason}, entry.NotInMempool, nil
}

// cancelledDescendants lists the transactions that spend txid, with what each
// one moves into wallet name. The spenders of a tx in no mempool are wallet
// txs in no mempool too.
func (p *CoreBackend) cancelledDescendants(ctx context.Context, name, txid string, notInMempool bool) ([]CancelledTx, error) {
	var txids []string
	var err error
	if notInMempool {
		txids, err = p.walletDescendants(ctx, name, txid)
	} else {
		txids, err = p.rpc.GetMempoolDescendants(ctx, txid)
	}
	if err != nil {
		return nil, err
	}
	descendants := make([]CancelledTx, 0, len(txids))
	for _, id := range txids {
		raw, err := p.rpc.GetTransaction(ctx, name, id)
		var rpcErr *rpcError
		if errors.As(err, &rpcErr) && rpcErr.Code == coreTxNotFound {
			descendants = append(descendants, CancelledTx{TxID: id})
			continue
		}
		if err != nil {
			return nil, err
		}
		var walletTx struct {
			Amount float64 `json:"amount"`
			Fee    float64 `json:"fee"`
		}
		if err := json.Unmarshal(raw, &walletTx); err != nil {
			return nil, fmt.Errorf("decode gettransaction %s: %w", id, err)
		}
		descendants = append(descendants, CancelledTx{
			TxID:     id,
			InWallet: true,
			NetSats:  btcToSats(walletTx.Amount) + btcToSats(walletTx.Fee),
		})
	}
	return descendants, nil
}

// ownInputs returns the inputs of tx the wallet owns, with their values. Core
// carries no prevout for a mempool transaction, so each parent answers.
func (p *CoreBackend) ownInputs(ctx context.Context, name string, tx *RawTransaction) ([]RequiredInput, error) {
	parents := make(map[string]*RawTransaction)
	var own []RequiredInput
	for _, in := range tx.Vin {
		if in.Coinbase != "" {
			continue
		}
		out, err := p.prevout(ctx, name, in.TxID, in.Vout, parents)
		if err != nil {
			return nil, err
		}
		if out.ScriptPubKey.Address == "" {
			continue
		}
		info, err := p.rpc.GetAddressInfo(ctx, name, out.ScriptPubKey.Address)
		if err != nil {
			return nil, err
		}
		if !info.IsMine {
			continue
		}
		own = append(own, RequiredInput{TxID: in.TxID, Vout: in.Vout, AmountSats: btcToSats(out.Value)})
	}
	return own, nil
}

// prevout reads the output an outpoint names. A confirmed parent answers from
// the chain view, because a default node keeps no txindex and drops the parent
// from getrawtransaction. A parent in the mempool answers as a whole
// transaction. A parent in no mempool answers from the copy of wallet name.
// [parents] holds the parents this read already decoded.
func (p *CoreBackend) prevout(
	ctx context.Context, name, txid string, vout int, parents map[string]*RawTransaction,
) (*RawTxOut, error) {
	out, err := p.rpc.GetTxOut(ctx, txid, vout)
	if err != nil {
		return nil, fmt.Errorf("read the output %s:%d: %w", txid, vout, err)
	}
	if out != nil {
		return out, nil
	}
	parent, ok := parents[txid]
	if !ok {
		parent, err = p.rpc.GetRawTransaction(ctx, txid)
		var rpcErr *rpcError
		if errors.As(err, &rpcErr) && rpcErr.Code == coreTxNotFound {
			parent, _, err = p.droppedWalletTx(ctx, name, txid)
		}
		if err != nil {
			return nil, fmt.Errorf("read the parent %s: %w", txid, err)
		}
		parents[txid] = parent
	}
	if parent == nil || vout < 0 || vout >= len(parent.Vout) {
		return nil, fmt.Errorf("transaction %s has no output %d", txid, vout)
	}
	return &parent.Vout[vout], nil
}

// PreviewCpfp prices the child of req without a broadcast.
func (p *CoreBackend) PreviewCpfp(ctx context.Context, walletID string, req CpfpRequest) (*CpfpPreview, error) {
	name, err := p.walletName(ctx, walletID)
	if err != nil {
		return nil, err
	}
	preview, _, err := p.previewCpfp(ctx, walletID, name, req)
	return preview, err
}

// unconfirmedChain holds txid, from its mempool entry, and each unconfirmed
// ancestor of it.
func (p *CoreBackend) unconfirmedChain(ctx context.Context, txid string, entry *MempoolEntry) (map[string]unconfirmedTx, error) {
	chain := map[string]unconfirmedTx{
		txid: {FeeSats: btcToSats(entry.Fees.Base), Vsize: entry.Vsize, Parents: entry.Depends},
	}
	if len(entry.Depends) == 0 {
		return chain, nil
	}
	ancestors, err := p.rpc.GetMempoolAncestors(ctx, txid)
	if err != nil {
		return nil, fmt.Errorf("get mempool ancestors of %s: %w", txid, err)
	}
	for ancestor, a := range ancestors {
		chain[ancestor] = unconfirmedTx{FeeSats: btcToSats(a.Fees.Base), Vsize: a.Vsize, Parents: a.Depends}
	}
	return chain, nil
}

func (p *CoreBackend) previewCpfp(ctx context.Context, walletID, name string, req CpfpRequest) (*CpfpPreview, cpfpOutput, error) {
	if req.TargetRate < 0 {
		return nil, cpfpOutput{}, connect.NewError(connect.CodeInvalidArgument, "target fee rate must be positive")
	}
	// minconf 0: the parent we must spend is unconfirmed, so the default
	// (minconf 1) would hide it.
	utxos, err := p.ListUnspent(ctx, walletID)
	if err != nil {
		return nil, cpfpOutput{}, err
	}
	var outs []cpfpOutput
	for _, u := range utxos {
		if u.TxID == req.ParentTxID && u.Spendable {
			outs = append(outs, cpfpOutput{
				Vout: u.Vout, ValueSats: btcToSats(u.Amount), Address: u.Address, Confirmed: u.Confirmations > 0,
				Descriptor: u.Descriptor,
			})
		}
	}
	if len(outs) == 0 {
		dropped, err := p.notInMempool(ctx, name, req.ParentTxID)
		if err != nil {
			return nil, cpfpOutput{}, err
		}
		if dropped {
			return nil, cpfpOutput{}, connect.Errorf(connect.CodeFailedPrecondition,
				"the node dropped %s from its mempool, so no child can spend it. Send it again first", req.ParentTxID)
		}
	}
	out, err := pickCpfpOutput(req, outs)
	if err != nil {
		return nil, cpfpOutput{}, err
	}
	req.ParentVout = out.Vout
	if err := p.svc.checkCpfpParent(ctx, walletID, req); err != nil {
		return nil, cpfpOutput{}, err
	}

	entry, err := p.feeMempoolEntry(ctx, req.ParentTxID)
	if err != nil {
		return nil, cpfpOutput{}, err
	}
	chain, err := p.unconfirmedChain(ctx, req.ParentTxID, entry)
	if err != nil {
		return nil, cpfpOutput{}, err
	}

	// The address alone does not tell a multisig spend from a single key one.
	inWeight, err := InputWeightUnits(out.Descriptor)
	if err != nil {
		return nil, cpfpOutput{}, fmt.Errorf("size the input %s:%d of the child: %w", req.ParentTxID, out.Vout, err)
	}
	preview := &CpfpPreview{
		ParentVout:      out.Vout,
		ParentValueSats: out.ValueSats,
		ChildVsize:      int64(11 + (inWeight+3)/4 + outputVsizeForKind(p.walletScriptKind(walletID))),
		TargetRate:      req.TargetRate,
	}
	extra, err := p.cpfpCoins(ctx, walletID, utxos, req.ParentTxID)
	if err != nil {
		return nil, cpfpOutput{}, err
	}
	estimate, estimateErr := p.rpc.EstimateSmartFee(ctx, coreBumpFeeTarget)
	planCpfp(preview, req.ParentTxID, chain, estimate, estimateErr == nil, extra)
	if reason := p.svc.GetWalletByID(walletID).cannotSign(signChild); reason != "" {
		preview.Reason = reason
	}
	return preview, out, nil
}

// cpfpCoins lists the confirmed coins of utxos a child of parent can add.
func (p *CoreBackend) cpfpCoins(ctx context.Context, walletID string, utxos []UTXO, parent string) (CpfpCoins, error) {
	confirmed := lo.Filter(utxos, func(u UTXO, _ int) bool {
		return u.TxID != parent && u.Confirmations > 0 && u.Spendable && u.Safe
	})
	frozen, err := p.svc.FrozenCoins(ctx, walletID, lo.Map(confirmed, func(u UTXO, _ int) Outpoint {
		return Outpoint{TxID: u.TxID, Vout: u.Vout, Confirmed: true}
	}))
	if err != nil {
		return CpfpCoins{}, err
	}
	extra := CpfpCoins{OutputDustSats: dustThreshold(p.walletScriptKind(walletID))}
	for _, u := range confirmed {
		outpoint := Outpoint{TxID: u.TxID, Vout: u.Vout, Confirmed: true}
		if frozen[outpoint.Key()] {
			continue
		}
		// A coin with no known size cannot be priced into the child fee.
		weight, err := InputWeightUnits(u.Descriptor)
		if err != nil {
			continue
		}
		extra.Coins = append(extra.Coins, CpfpCoin{Outpoint: outpoint, ValueSats: utxoSats(u), InputVsize: int64(weight+3) / 4})
	}
	return extra, nil
}

func (p *CoreBackend) CreateCpfp(ctx context.Context, walletID string, req CpfpRequest) (string, error) {
	name, err := p.walletName(ctx, walletID)
	if err != nil {
		return "", err
	}
	if req.TargetRate <= 0 {
		return "", connect.NewError(connect.CodeInvalidArgument, "target fee rate must be positive")
	}
	if reason := p.svc.GetWalletByID(walletID).cannotSign(signChild); reason != "" {
		return "", connect.NewError(connect.CodeFailedPrecondition, reason)
	}
	preview, out, err := p.previewCpfp(ctx, walletID, name, req)
	if err != nil {
		return "", err
	}
	if preview.Reason != "" {
		return "", connect.NewError(connect.CodeInvalidArgument, preview.Reason)
	}

	// The child pays the wallet back on the change branch, so a later fee bump
	// of the child takes the fee from that output.
	childAddr, err := p.NextChangeAddress(ctx, walletID)
	if err != nil {
		return "", err
	}

	inputs := []RawInput{{TxID: req.ParentTxID, Vout: out.Vout}}
	if coin := preview.AddedCoin; coin != nil {
		inputs = append(inputs, RawInput{TxID: coin.Outpoint.TxID, Vout: coin.Outpoint.Vout})
	}
	outputs := []map[string]interface{}{{childAddr: btcutil.Amount(preview.AmountBackSats).ToBTC()}}
	rawHex, err := p.rpc.CreateRawTransaction(ctx, inputs, outputs, 0)
	if err != nil {
		return "", fmt.Errorf("create child tx: %w", err)
	}
	signed, err := p.rpc.SignRawTransactionWithWallet(ctx, name, rawHex)
	if err != nil {
		return "", fmt.Errorf("sign child tx: %w", err)
	}
	if !signed.Complete {
		return "", errors.New("child transaction signing incomplete")
	}
	return p.rpc.SendRawTransaction(ctx, signed.Hex)
}

var _ FeeEstimator = (*CoreBackend)(nil)

// EstimateFeeRate asks the node of the Core wallets.
func (p *CoreBackend) EstimateFeeRate(ctx context.Context, target int) (float64, error) {
	rate, _, err := p.rpc.smartFee(ctx, target)
	return rate, err
}

// Chain returns the Core-backed chain source.
func (p *CoreBackend) Chain() ChainSource {
	return coreChain{rpc: p.rpc}
}

// coreChain adapts CoreRPCClient to ChainSource.
type coreChain struct {
	rpc *CoreRPCClient
}

// coreTxNotFound is Core's RPC_INVALID_ADDRESS_OR_KEY, which getrawtransaction
// returns for a transaction neither the mempool nor a block holds.
const coreTxNotFound = -5

func (c coreChain) GetRawTransaction(ctx context.Context, txid string) (*RawTransaction, error) {
	tx, err := c.rpc.GetRawTransaction(ctx, txid)
	if err != nil {
		var rpcErr *rpcError
		// Only a node with a synced txindex and every block of the best header
		// can say a transaction is absent. Otherwise -5 also means "I cannot
		// look that up yet", and reading it as proof would stamp a confirmed
		// deposit as dropped.
		if errors.As(err, &rpcErr) && rpcErr.Code == coreTxNotFound {
			indexed, indexErr := c.rpc.TxIndexReady(ctx)
			if indexErr != nil {
				return nil, err
			}
			if !indexed {
				// No index, so -5 says this node cannot look the transaction
				// up. That describes the node, not the transaction.
				return nil, fmt.Errorf("%w: %s", ErrTxUnreadable, txid)
			}
			synced, syncErr := c.rpc.chainSynced(ctx)
			switch {
			case syncErr != nil:
				return nil, err
			case !synced:
				// A node still downloading blocks has not seen the transaction yet.
				return nil, fmt.Errorf("%w: %s", ErrTxUnreadable, txid)
			}
			return nil, fmt.Errorf("%w: %s", ErrTxNotFound, txid)
		}
		return nil, err
	}
	return tx, nil
}

func (c coreChain) GetBlockTransaction(ctx context.Context, txid, blockhash string) (*RawTransaction, error) {
	return c.rpc.GetBlockTransaction(ctx, txid, blockhash)
}

func (c coreChain) Broadcast(ctx context.Context, rawHex string) (string, error) {
	return c.rpc.SendRawTransaction(ctx, rawHex)
}

func (c coreChain) SpenderOf(ctx context.Context, txid string, vout int) (string, bool, error) {
	spender, err := c.rpc.TxSpendingPrevout(ctx, txid, vout)
	if err != nil {
		return "", false, err
	}
	return spender, spender != "", nil
}

func (c coreChain) TipHeight(ctx context.Context) (int, error) {
	return c.rpc.GetBlockCount(ctx)
}

// ============================================================================
// Core wallet creation (descriptor derivation + import)
// ============================================================================

// ensureBip47NotificationDescriptor starts the import of the wallet's BIP47
// notification P2PKH key (m/47'/0'/0'/0) into Core, one time for each network.
// The caller holds p.mu.
//
// Two signals gate it, and both are necessary. The wallet file names the
// networks whose import landed, because Core keeps a descriptor whose rescan
// failed and reports that address as its own with the history unread. Core
// answers for the datadir in use, because a network switch and a restored
// wallet file both leave the record standing over a Core wallet that lacks
// the key.
func (p *CoreBackend) ensureBip47NotificationDescriptor(ctx context.Context, walletID, walletName, seedHex string) error {
	net := p.net()
	if net == nil || p.bip47Importing[walletID] {
		return nil
	}
	notifPriv, notifAddr, err := bip47.DeriveOwnNotificationKey(seedHex, net)
	if err != nil {
		return fmt.Errorf("derive notification key: %w", err)
	}
	info, err := p.rpc.GetAddressInfo(ctx, walletName, notifAddr.EncodeAddress())
	if err != nil {
		return fmt.Errorf("read the notification address: %w", err)
	}
	w := p.svc.GetWalletByID(walletID)
	if info.IsMine && w != nil && w.Bip47NotificationImported[net.Name] {
		return nil
	}
	wif, err := btcutil.NewWIF(notifPriv, net, true)
	if err != nil {
		return fmt.Errorf("encode notification wif: %w", err)
	}
	rescanFrom := RescanFrom(w)
	if !p.bip47Waiting[walletID] {
		p.log.Info().Str("wallet", walletName).Int64("rescan_from", rescanFrom).Msg("importing the bip47 notification key")
	}
	p.bip47Importing[walletID] = true
	p.bip47Imports.Add(1)
	go p.importBip47Notification(context.WithoutCancel(ctx), walletID, walletName, net.Name, p.bip47Generation, ImportDescriptor{
		Desc:      mustAddChecksum(fmt.Sprintf("pkh(%s)", wif.String())),
		Active:    false,
		Timestamp: rescanFrom,
	})
	return nil
}

// importBip47Notification waits for Core to import the notification key and
// rescan, then records the outcome. A rescan runs for hours, so it holds no lock.
func (p *CoreBackend) importBip47Notification(ctx context.Context, walletID, walletName, network string, generation uint64, key ImportDescriptor) {
	defer p.bip47Imports.Done()
	err := p.importBip47NotificationKey(ctx, walletName, key)

	// p.mu also guards the wallet file record that ensureBip47NotificationDescriptor reads.
	p.mu.Lock()
	defer p.mu.Unlock()
	if err == nil {
		err = p.svc.MarkBip47NotificationImported(walletID, network)
	}
	// A network switch reset the state, and the new network runs its own import.
	if generation != p.bip47Generation {
		return
	}
	delete(p.bip47Importing, walletID)
	if err == nil {
		delete(p.bip47NotifRetry, walletID)
		delete(p.bip47Waiting, walletID)
		p.log.Info().Str("wallet", walletName).Msg("imported the bip47 notification key")
		return
	}
	p.bip47NotifRetry[walletID] = time.Now().Add(walletLoadingBackoff)
	if isWalletRescanningErr(err) {
		if !p.bip47Waiting[walletID] {
			p.bip47Waiting[walletID] = true
			p.log.Info().Str("wallet", walletName).Msg("Core is rescanning, the bip47 notification import waits")
		}
		return
	}
	delete(p.bip47Waiting, walletID)
	if isWalletNotLoadedErr(err) {
		delete(p.coreWallets, walletID)
		return
	}
	p.log.Warn().Err(err).Str("wallet", walletName).Msg("could not import the bip47 notification key")
}

func (p *CoreBackend) importBip47NotificationKey(ctx context.Context, walletName string, key ImportDescriptor) error {
	results, err := p.rpc.ImportDescriptorsAndWait(ctx, walletName, []ImportDescriptor{key})
	if err != nil {
		return fmt.Errorf("import bip47 notification descriptor: %w", err)
	}
	for i, r := range results {
		if r.Success {
			continue
		}
		msg := "unknown"
		if r.Error != nil {
			msg = r.Error.Message
		}
		return fmt.Errorf("bip47 descriptor %d import failed: %s", i, msg)
	}
	return nil
}

// RescanFrom is the unix time a scan for the coins of a wallet starts at. 0
// means genesis.
func RescanFrom(w *WalletData) int64 {
	// A restored seed holds history of any age. A wallet whose birthday this
	// install never recorded could have received one at any time.
	if w == nil || w.Imported || w.CreatedAt.IsZero() {
		return 0
	}
	return w.CreatedAt.Unix()
}

// importTimestamp is what Core rescans from: the seed's birth, or genesis when
// the seed is restored or its birth is unknown.
func importTimestamp(w *WalletData) any {
	return RescanFrom(w)
}

// retryBip47NotificationDescriptor re-imports a notification descriptor whose
// earlier import failed, so a transient failure doesn't leave an already
// cached wallet without it forever. No-op unless an import is outstanding and
// its backoff has elapsed. Caller holds p.mu.
// cachedWalletName returns the cached Core wallet name, after a due BIP47 retry
// has had its chance to drop it. Not ok means Core no longer holds the wallet,
// and the caller loads it again rather than acting on a name nothing answers.
// The caller holds p.mu.
func (p *CoreBackend) cachedWalletName(ctx context.Context, walletID string) (string, bool) {
	name, ok := p.coreWallets[walletID]
	if !ok {
		return "", false
	}
	// A legacy twin that came or went since Ensure changes the descriptors the
	// wallet needs, so Ensure runs again.
	w := p.svc.GetWalletByID(walletID)
	if w == nil {
		return "", false
	}
	legacyTwin, err := p.svc.LegacyTwin(w)
	if err != nil || legacyTwin != p.coreTwins[walletID] {
		delete(p.coreWallets, walletID)
		return "", false
	}
	// A wallet call already met "not loaded", so the name is dead whatever the
	// BIP47 retry says.
	if p.takeStale(name) {
		delete(p.coreWallets, walletID)
		return "", false
	}
	p.retryBip47NotificationDescriptor(ctx, walletID, name)
	if _, live := p.coreWallets[walletID]; !live {
		return "", false
	}
	return name, true
}

func (p *CoreBackend) retryBip47NotificationDescriptor(ctx context.Context, walletID, walletName string) {
	retryAt, pending := p.bip47NotifRetry[walletID]
	if !pending || time.Now().Before(retryAt) {
		return
	}
	w := p.svc.GetWalletByID(walletID)
	if w == nil {
		delete(p.bip47NotifRetry, walletID)
		return
	}
	if err := p.ensureBip47NotificationDescriptor(ctx, walletID, walletName, w.Master.SeedHex); err != nil {
		// Core no longer holds the wallet this name points at, so the cached
		// name is stale. Drop it and let the next Ensure load the wallet again.
		if isWalletNotLoadedErr(err) {
			delete(p.coreWallets, walletID)
			p.bip47NotifRetry[walletID] = time.Now().Add(walletLoadingBackoff)
			return
		}
		p.log.Warn().Err(err).Str("wallet", walletName).Msg("could not ensure bip47 notification descriptor")
		p.bip47NotifRetry[walletID] = time.Now().Add(walletLoadingBackoff)
		return
	}
	delete(p.bip47NotifRetry, walletID)
}

// descriptorOnlyCoreReads returns the stored descriptor of a watch-only wallet
// when the parser rejects it. Core reads more policies, such as wsh(multi(...)).
func descriptorOnlyCoreReads(w *WalletData) (string, bool) {
	stored := w.watchOnlyField("descriptor")
	if stored == "" {
		return "", false
	}
	_, err := ParseDescriptor(stored)
	return stored, err != nil
}

// createCoreWallet creates a Bitcoin Core descriptor wallet that holds every
// descriptor the wallet derives. A watch-only wallet holds no private key.
func (p *CoreBackend) createCoreWallet(ctx context.Context, walletName string, w *WalletData, legacyTwin, legacyUsed bool) error {
	if stored, ok := descriptorOnlyCoreReads(w); ok {
		body, err := stripDescriptorChecksum(stored)
		if err != nil {
			return err
		}
		desc, err := AddDescriptorChecksum(body)
		if err != nil {
			return err
		}
		return p.createAndImport(ctx, walletName, true, false, []ImportDescriptor{{
			Desc: desc, Active: true, Timestamp: importTimestamp(w), Range: []int{0, 999},
		}})
	}
	net := p.net()
	descriptors, err := WalletDescriptors(w, legacyTwin, net)
	if err != nil {
		return err
	}
	var imports []ImportDescriptor
	for _, d := range descriptors {
		pair, err := d.coreImports(net, importTimestamp(w))
		if err != nil {
			return err
		}
		imports = append(imports, pair...)
	}
	return p.createAndImport(ctx, walletName, w.IsWatchOnly(), legacyUsed, imports)
}

// purposeToCoreKind maps a BIP purpose to the single-sig kind Core imports for it.
func purposeToCoreKind(purpose uint32) (ScriptKind, bool) {
	switch purpose {
	case 44:
		return ScriptLegacy, true
	case 49:
		return ScriptNestedSegwit, true
	case 84:
		return ScriptNativeSegwit, true
	case 86:
		return ScriptTaproot, true
	default:
		return ScriptUnknown, false
	}
}

// createAndImport creates a Core wallet and imports descriptors. legacyUsed
// tells that the wallet's legacy addresses were given out.
func (p *CoreBackend) createAndImport(ctx context.Context, walletName string, disablePrivateKeys, legacyUsed bool, descriptors []ImportDescriptor) error {
	return createAndImport(ctx, p.rpc, p.log, walletName, disablePrivateKeys, false, legacyUsed, descriptors)
}

// createAndImport creates a Core wallet and imports descriptors. waitForRescan
// holds the import open until Core's rescan ends, however long it runs.
// legacyUsed makes a missing legacy pair scan from its timestamp.
func createAndImport(
	ctx context.Context, rpc *CoreRPCClient, log zerolog.Logger,
	walletName string, disablePrivateKeys, waitForRescan, legacyUsed bool, descriptors []ImportDescriptor,
) error {
	existing, err := rpc.ListWallets(ctx)
	if err != nil {
		return fmt.Errorf("list wallets: %w", err)
	}

	created := false
	if !lo.Contains(existing, walletName) {
		switch err := rpc.CreateWallet(ctx, walletName, disablePrivateKeys, true); {
		case err == nil:
			created = true
		case !strings.Contains(err.Error(), "already exists"):
			return fmt.Errorf("create wallet: %w", err)
		default:
			// A re-import of a loaded wallet makes Core rescan from its birthday.
			if loadErr := rpc.LoadWallet(ctx, walletName); loadErr != nil {
				return fmt.Errorf("load existing wallet: %w", loadErr)
			}
		}
	}

	// A createwallet that succeeds before a failing import leaves the wallet
	// listed with no active descriptor, so listwallets membership alone must not
	// skip the import. Ask the wallet instead: a restored wallet imports at
	// timestamp 0, and Core restarts a genesis rescan on every re-import of it.
	if !created {
		held, err := rpc.ActiveDescriptors(ctx, walletName)
		if isWalletNotLoadedErr(err) {
			// listwallets named it, so this path skipped the load. Core does not
			// hold it, and only a load fixes that — a retry asks the same
			// question and gets the same -18.
			log.Info().Str("wallet", walletName).Msg("core lists the wallet but does not hold it; loading it")
			if loadErr := rpc.LoadWallet(ctx, walletName); loadErr != nil && !isWalletAlreadyLoadedErr(loadErr) {
				return fmt.Errorf("load listed wallet: %w", loadErr)
			}
			held, err = rpc.ActiveDescriptors(ctx, walletName)
		}
		if err != nil {
			return fmt.Errorf("list descriptors: %w", err)
		}
		wanted := lo.Map(descriptors, func(d ImportDescriptor, _ int) string { return FingerprintOf(d.Desc) })
		if lo.SomeBy(held, func(h HeldDescriptor) bool { return !lo.Contains(wanted, h.Fingerprint) }) {
			return fmt.Errorf("%s: %w", walletName, ErrCoreWalletOtherSeed)
		}
		// Import only the slots Core lacks. Core refuses a used descriptor
		// again at the import range, and a re-import starts a rescan.
		slots := lo.SliceToMap(held, func(h HeldDescriptor) (DescriptorSlot, bool) { return h.Slot, true })
		descriptors = lo.Filter(descriptors, func(d ImportDescriptor, _ int) bool {
			return !slots[SlotOf(d.Desc, d.Internal)]
		})
		if len(descriptors) == 0 {
			return nil
		}
		// Before legacy receive the app gave out no m/44' address, so no coin waits there.
		if !legacyUsed && len(held) > 0 && lo.EveryBy(descriptors, func(d ImportDescriptor) bool { return strings.HasPrefix(d.Desc, "pkh(") }) {
			descriptors = lo.Map(descriptors, func(d ImportDescriptor, _ int) ImportDescriptor {
				d.Timestamp = "now"
				return d
			})
		}
	}

	importDescriptors := rpc.ImportDescriptors
	if waitForRescan {
		importDescriptors = rpc.ImportDescriptorsAndWait
	}
	results, err := importDescriptors(ctx, walletName, descriptors)
	if err != nil {
		return fmt.Errorf("import descriptors: %w", err)
	}
	if err := importResultsErr(results); err != nil {
		return err
	}

	if created {
		log.Info().Str("wallet", walletName).Msg("created Bitcoin Core wallet")
	}
	return nil
}

func importResultsErr(results []ImportDescriptorResult) error {
	for i, r := range results {
		if !r.Success {
			errMsg := "unknown"
			if r.Error != nil {
				errMsg = r.Error.Message
			}
			return fmt.Errorf("descriptor %d import failed: %s", i, errMsg)
		}
	}
	return nil
}

// leftAccount returns the path of the account whose coins walletID leaves to a
// legacy twin, or nil when the wallet owns every coin Core holds for it.
func (p *CoreBackend) leftAccount(walletID string) ([]uint32, error) {
	w := p.svc.GetWalletByID(walletID)
	if w == nil {
		return nil, fmt.Errorf("wallet %s not found", walletID)
	}
	twin, err := p.svc.LegacyTwin(w)
	if err != nil || !twin {
		return nil, err
	}
	account, err := accountPathFor(w, ScriptLegacy, p.net())
	if err != nil {
		return nil, err
	}
	return account.Indices(), nil
}

// onAccount reports whether hdPath derives below the account at path account.
func onAccount(hdPath string, account []uint32) bool {
	if len(account) == 0 {
		return false
	}
	levels, ok := parseOriginPath(hdPath)
	return ok && len(levels) > len(account) && slices.Equal(levels[:len(account)], account)
}

// leftCoins lists the coins Core holds for walletID that a legacy twin owns,
// the locked ones included, and apart the coinbase coins that cannot be spent yet.
func (p *CoreBackend) leftCoins(ctx context.Context, walletID, name string) (coins, immature []UTXO, err error) {
	left, err := p.leftAccount(walletID)
	if err != nil || left == nil {
		return nil, nil, err
	}
	utxos, err := p.rpc.ListUnspentMinConf(ctx, name, 0)
	if err != nil {
		return nil, nil, err
	}
	all, err := p.rpc.ListUnspentWithImmature(ctx, name)
	if err != nil {
		return nil, nil, err
	}
	spendable := make(map[string]bool, len(utxos))
	for _, u := range utxos {
		spendable[fmt.Sprintf("%s:%d", u.TxID, u.Vout)] = true
	}
	locked, err := p.rpc.ListLockUnspent(ctx, name)
	if err != nil {
		return nil, nil, err
	}
	for _, in := range locked {
		u, ok, err := p.lockedCoin(ctx, name, in)
		if err != nil {
			return nil, nil, err
		}
		if ok {
			utxos = append(utxos, u)
		}
	}
	onLeft := func(u UTXO) (bool, error) {
		info, err := p.cachedAddress(ctx, walletID, name, u.Address)
		if err != nil {
			return false, err
		}
		return onAccount(info.path, left), nil
	}
	for _, u := range utxos {
		ok, err := onLeft(u)
		if err != nil {
			return nil, nil, err
		}
		if ok {
			coins = append(coins, u)
		}
	}
	decoded := make(map[string]*coreTx)
	for _, u := range all {
		if spendable[fmt.Sprintf("%s:%d", u.TxID, u.Vout)] || u.Confirmations == 0 {
			continue
		}
		coinbase, err := p.isCoinbase(ctx, name, u.TxID, decoded)
		if err != nil {
			return nil, nil, err
		}
		if !coinbase {
			continue
		}
		ok, err := onLeft(u)
		if err != nil {
			return nil, nil, err
		}
		if ok {
			immature = append(immature, u)
		}
	}
	return coins, immature, nil
}

// isCoinbase reports whether the wallet tx txid is a coinbase.
func (p *CoreBackend) isCoinbase(ctx context.Context, name, txid string, decoded map[string]*coreTx) (bool, error) {
	key := name + ":" + txid
	p.spentMu.Lock()
	cached, ok := p.coinbaseTxs[key]
	p.spentMu.Unlock()
	if ok {
		return cached, nil
	}
	tx, err := p.decodedWalletTx(ctx, name, txid, decoded)
	if err != nil {
		return false, err
	}
	if tx == nil {
		return false, fmt.Errorf("wallet tx %s: %w", txid, ErrTxNotFound)
	}
	coinbase := blockchain.IsCoinBaseTx(tx.msg)
	p.spentMu.Lock()
	p.coinbaseTxs[key] = coinbase
	p.spentMu.Unlock()
	return coinbase, nil
}

// lockedCoin reads a locked output from its wallet tx. listunspent hides it.
func (p *CoreBackend) lockedCoin(ctx context.Context, name string, in RawInput) (UTXO, bool, error) {
	raw, err := p.rpc.GetTransaction(ctx, name, in.TxID)
	if err != nil {
		return UTXO{}, false, fmt.Errorf("read locked coin %s:%d: %w", in.TxID, in.Vout, err)
	}
	var tx WalletTx
	if err := json.Unmarshal(raw, &tx); err != nil {
		return UTXO{}, false, fmt.Errorf("decode gettransaction: %w", err)
	}
	for _, d := range tx.Details {
		if d.Vout == in.Vout && d.Category != "send" {
			return UTXO{
				TxID: in.TxID, Vout: in.Vout, Address: d.Address, Amount: d.Amount,
				Confirmations: int(tx.Confirmations), Safe: tx.Trusted,
			}, true, nil
		}
	}
	return UTXO{}, false, nil
}

// withoutCoins takes coins out of a balance. Core trusts an unconfirmed coin
// that it marks safe.
func withoutCoins(b WalletBalances, coins, immature []UTXO) WalletBalances {
	for _, u := range immature {
		b.Immature -= u.Amount
	}
	for _, u := range coins {
		if u.Confirmations > 0 || u.Safe {
			b.Trusted -= u.Amount
		} else {
			b.UntrustedPending -= u.Amount
		}
	}
	return b
}

// withoutLeftRows drops the history rows that pay an address of the account a
// legacy twin owns, and the sends that spend only coins of that account.
func (p *CoreBackend) withoutLeftRows(ctx context.Context, walletID, name string, rows []WalletTransaction) ([]WalletTransaction, error) {
	left, err := p.leftAccount(walletID)
	if err != nil || left == nil {
		return rows, err
	}
	onLeft := func(address string) (bool, error) {
		info, err := p.cachedAddress(ctx, walletID, name, address)
		if err != nil {
			return false, err
		}
		return onAccount(info.path, left), nil
	}
	decoded := make(map[string]*coreTx)
	out := make([]WalletTransaction, 0, len(rows))
	for _, row := range rows {
		var drop bool
		switch {
		case row.Category == "send" && row.TxID != "":
			spend, err := p.spentFrom(ctx, name, row.TxID, decoded)
			if err != nil {
				return nil, err
			}
			drop = len(spend.from) > 0
			for _, address := range spend.from {
				ok, err := onLeft(address)
				if err != nil {
					return nil, err
				}
				drop = drop && ok
			}
		case row.Category != "send" && row.Address != "":
			if drop, err = onLeft(row.Address); err != nil {
				return nil, err
			}
		}
		if !drop {
			out = append(out, row)
		}
	}
	return out, nil
}

// walletScriptKind resolves the script kind a Core wallet receives to.
func (p *CoreBackend) walletScriptKind(walletID string) ScriptKind {
	w := p.svc.GetWalletByID(walletID)
	if w == nil {
		return ScriptNativeSegwit
	}
	return w.scriptKind()
}

// coreFeeRate is satPerVB rounded up to the 0.001 sat/vB step that Bitcoin Core accepts.
func coreFeeRate(satPerVB float64) float64 {
	return math.Ceil(math.Round(satPerVB*1e6)/1e3) / 1e3
}
