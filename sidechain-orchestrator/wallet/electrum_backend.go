package wallet

import (
	"bytes"
	"context"
	"encoding/binary"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"math"
	"net"
	neturl "net/url"
	"slices"
	"sort"
	"strconv"
	"strings"
	"sync"
	"time"

	"connectrpc.com/connect/v2"
	"github.com/btcsuite/btcd/btcec/v2"
	"github.com/btcsuite/btcd/btcutil"
	"github.com/btcsuite/btcd/btcutil/hdkeychain"
	"github.com/btcsuite/btcd/btcutil/psbt"
	"github.com/btcsuite/btcd/chaincfg"
	"github.com/btcsuite/btcd/chaincfg/chainhash"
	"github.com/btcsuite/btcd/txscript"
	"github.com/btcsuite/btcd/wire"
	"github.com/rs/zerolog"
	"github.com/samber/lo"
	"golang.org/x/sync/errgroup"
	"golang.org/x/sync/singleflight"

	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/config"
	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/replay"
)

const (
	// electrumGapLimit is the BIP44 gap limit: scanning a chain stops after
	// this many consecutive unused addresses.
	electrumGapLimit = 20
	// electrumRefreshGapLimit is the lookahead a refresh walks past the last
	// used address. A refresh runs every few seconds, so the full BIP44 gap
	// costs four times the requests to find the same coins.
	electrumRefreshGapLimit = 5
	// electrumDeepScanEvery forces the full gap again, so a payment to an
	// address past the refresh lookahead still lands.
	electrumDeepScanEvery = 5 * time.Minute
	// electrumBumpFeeTarget is the confirmation target, in blocks, behind the
	// fee rate a fee bump suggests.
	electrumBumpFeeTarget = 3
	// electrumMaxWalk is the most addresses one walk touches on one chain,
	// whatever a previous walk reached. It holds the cost of a scan even when an
	// index calls every address it hears about used.
	electrumMaxWalk = 50_000
	// electrumMaxChainScan is how far one walk reaches past the highest index a
	// previous walk saw in use, so each scan carries the chain forward from
	// where the last one stopped.
	electrumMaxChainScan = 10_000
	// electrumWalkParallel is how many address reads one walk keeps in flight.
	electrumWalkParallel = electrumGapLimit
	// electrumOwnOutputWindow is how far past a used index the wallet derives to
	// tell whether it owns an output of its own transaction. Core hands out a
	// change key from a keypool it tops up 1000 at a time.
	electrumOwnOutputWindow = 1000
	// electrumPollTTL re-walks the cache this often even without a new block,
	// so mempool funds surface within seconds instead of at the next block.
	electrumPollTTL = 15 * time.Second
	// electrumPushTTL replaces the poll interval once push subscriptions carry
	// mempool activity, leaving the re-walk as a safety net.
	electrumPushTTL = 5 * time.Minute
	// coinbaseMaturity is the number of confirmations a coinbase output must
	// have before the mempool accepts a spend of it.
	coinbaseMaturity = 100
)

// ElectrumBackend serves a wallet with no local Core or enforcer: it derives
// BIP84 keys from the wallet seed, reads chain state from an Esplora REST
// backend, and builds/signs/broadcasts transactions in-process.
// SwappableChainSource is a ChainDataSource whose endpoint can be changed at
// runtime. *EsploraClient implements it; in-memory test backends need not.
type SwappableChainSource interface {
	ChainDataSource
	BaseURLs() []string
	SetBaseURLs([]string)
	ProxyConfig() (bool, string)
	SetProxy(enabled bool, proxyAddr string) error
}

type ElectrumBackend struct {
	svc       *Service
	client    ChainDataSource
	netParams ParamsFunc
	log       zerolog.Logger

	// maxWalk is the address budget of one walk on one chain.
	maxWalk int

	// proxyChange fans a successful Tor config change out to side clients
	// (the split engine's mainnet client), so every esplora read obeys the
	// same routing. Registered at boot, before the server accepts calls.
	proxyChange []func(enabled bool, proxyAddr string) error

	mu          sync.Mutex
	watchKeys   map[string][]WatchKey    // walletID -> extra keys to track
	warm        map[string]bool          // walletID -> a scan is available to serve
	liveScanned map[string]bool          // walletID -> a live walk finished this process
	deepAt      map[string]time.Time     // walletID -> when the full-gap walk last ran
	warmScan    map[string]*electrumScan // walletID -> cached scan, served between blocks
	tipAt       map[string]int           // walletID -> chain tip the cached scan reflects
	scanAt      map[string]time.Time     // walletID -> when the cached scan was taken
	spends      map[string]uint64        // walletID -> sends folded into the cache, so a walk can tell it is older
	lastScan    map[string][]byte        // walletID -> last persisted scan bytes (skip rewrites)
	firstSeen   map[string]int64         // network/walletID/txid -> unix time the wallet first saw it unconfirmed
	spendsSaved map[string]bool          // network/walletID/txid -> the coins it spends are in electrum_spends
	// addrSpots holds walletID -> address -> where it sits on the derivation
	// chains, with the window each chain derives through.
	addrSpots       map[string]map[string]addressSpot
	addrSpotWindows map[string]map[walletChain]uint32
	// otherAddrs holds walletID -> the output addresses the map does not
	// derive, so a refresh looks each one up one time.
	otherAddrs map[string]map[string]bool

	// generation changes on every network switch, so a read that checked out a
	// scan before the switch can tell its result belongs to the previous chain.
	generation uint64

	// issueMu makes a read of the issued index and the write after it one step.
	issueMu sync.Mutex

	// scanLocks serialises live scans per wallet so concurrent readers
	// (balance, txs, utxos, stats all poll at once) collapse into a single
	// gap-walk instead of each firing its own burst of Esplora requests.
	scanMu    sync.Mutex
	scanLocks map[string]*sync.Mutex
	// scanFlight gives all readers of a wallet one walk, so a failed walk
	// reaches each of them and is not run again by each.
	scanFlight singleflight.Group

	// Push subscriptions: scripthash -> last status and -> walletID, so a server
	// push refreshes exactly the affected wallet instead of polling.
	subMu      sync.Mutex
	subStatus  map[string]string
	shWallet   map[string]string
	consumerCh <-chan ElectrumNotification

	// The descriptor build runs on every balance read; the warning is a
	// property of the wallet, so it reads one time.
	warnedNoOrigin sync.Map
}

var (
	_ Backend      = (*ElectrumBackend)(nil)
	_ Bip47Backend = (*ElectrumBackend)(nil)
)

// NewElectrumBackend creates an Esplora-backed wallet backend.
func NewElectrumBackend(svc *Service, client ChainDataSource, params ParamsFunc, log zerolog.Logger) *ElectrumBackend {
	b := &ElectrumBackend{
		svc:         svc,
		client:      client,
		netParams:   params,
		maxWalk:     electrumMaxWalk,
		log:         log.With().Str("component", "electrum-backend").Logger(),
		watchKeys:   make(map[string][]WatchKey),
		warm:        make(map[string]bool),
		liveScanned: make(map[string]bool),
		deepAt:      make(map[string]time.Time),
		warmScan:    make(map[string]*electrumScan),
		tipAt:       make(map[string]int),
		scanAt:      make(map[string]time.Time),
		spends:      make(map[string]uint64),
		lastScan:    make(map[string][]byte),
		firstSeen:   make(map[string]int64),
		spendsSaved: make(map[string]bool),

		addrSpots:       make(map[string]map[string]addressSpot),
		addrSpotWindows: make(map[string]map[walletChain]uint32),
		otherAddrs:      make(map[string]map[string]bool),

		scanLocks: make(map[string]*sync.Mutex),
		subStatus: make(map[string]string),
		shWallet:  make(map[string]string),
	}
	return b
}

// params reports the params of the network the chain source is pointed at
// right now, so derivation can never disagree with the server being read.
func (p *ElectrumBackend) params() *chaincfg.Params {
	if ps, ok := p.client.(ParamsSource); ok {
		if n := ps.Params(); n != nil {
			return n
		}
	}
	return p.netParams.Resolve()
}

// Available reports whether the current network has a wallet chain source.
func (p *ElectrumBackend) Available() bool {
	if ns, ok := p.client.(*NetworkChainSource); ok {
		return ns.Available()
	}
	return true
}

// dropScanCaches clears cached scans and subscription state. For a changed
// chain view on the same network — a new server, a proxy change, a reconnect.
func (p *ElectrumBackend) dropScanCaches() {
	p.mu.Lock()
	p.generation++
	p.warmScan = make(map[string]*electrumScan)
	p.tipAt = make(map[string]int)
	p.scanAt = make(map[string]time.Time)
	p.warm = make(map[string]bool)
	p.liveScanned = make(map[string]bool)
	p.deepAt = make(map[string]time.Time)
	p.lastScan = make(map[string][]byte)
	p.mu.Unlock()

	p.subMu.Lock()
	p.subStatus = make(map[string]string)
	p.shWallet = make(map[string]string)
	p.subMu.Unlock()
}

// ResetNetworkState drops everything derived from the previous network,
// including the watch keys and scan locks a chain-view reset keeps.
func (p *ElectrumBackend) ResetNetworkState() {
	p.dropScanCaches()

	p.mu.Lock()
	p.watchKeys = make(map[string][]WatchKey)
	// A network gives an address its prefix, so the derived map cannot carry over.
	p.addrSpots = make(map[string]map[string]addressSpot)
	p.addrSpotWindows = make(map[string]map[walletChain]uint32)
	p.otherAddrs = make(map[string]map[string]bool)
	p.mu.Unlock()

	p.scanMu.Lock()
	p.scanLocks = make(map[string]*sync.Mutex)
	p.scanMu.Unlock()

	p.log.Info().Msg("dropped wallet chain state after network switch")
}

// FeeRateForTarget returns the chain source's sat/vB estimate for a
// confirmation target, and errors when the source has none.
func (p *ElectrumBackend) FeeRateForTarget(ctx context.Context, target int) (float64, error) {
	return p.client.FeeRateForTarget(ctx, target)
}

var _ FeeEstimator = (*ElectrumBackend)(nil)

// EstimateFeeRate asks the chain source of the electrum wallets.
func (p *ElectrumBackend) EstimateFeeRate(ctx context.Context, target int) (float64, error) {
	return p.client.FeeRateForTarget(ctx, target)
}

// scannedAddr is one derived (or watched) address with its key and current
// funding stats.
type scannedAddr struct {
	address         string
	priv            *btcec.PrivateKey
	pub             *btcec.PublicKey
	scriptPubKey    []byte
	redeem          []byte              // P2SH-P2WPKH redeem (nested segwit)
	witnessScript   []byte              // P2WSH multisig script
	multisigPrivs   []*btcec.PrivateKey // multisig: the keys this wallet holds
	tapInternal     *btcec.PublicKey    // taproot internal key
	tapLeafScript   []byte              // tr sortedmulti_a: the tapleaf multi_a script
	tapControlBlock []byte              // tr sortedmulti_a: the leaf's control block
	kind            ScriptKind
	change          bool
	index           uint32
	hdPath          string
	derivations     []keyDerivation // PSBT key-derivation records (signer key matching)
	status          string          // electrum scripthash status; '' when unused or unknown
	stats           EsploraAddressStats
	// utxos and txs are the address's chain data, fetched alongside stats and
	// cached on the scan so balance/utxo/history reads never re-hit Esplora.
	// Both are empty for an unused address.
	utxos []EsploraUTXO
	txs   []EsploraTx
}

type electrumScan struct {
	addrs     []scannedAddr
	byAddr    map[string]scannedAddr
	keys      mapKeySource
	watchOnly bool // no seed: addresses derive from an xpub, cannot sign
	kinds     []ScriptKind
}

func (s *electrumScan) owns(address string) bool {
	_, ok := s.byAddr[address]
	return ok
}

// mapKeySource resolves addresses to private keys for SignTransactionLocal.
type mapKeySource map[string]*btcec.PrivateKey

func (m mapKeySource) PrivKeyForAddress(address string) (*btcec.PrivateKey, bool) {
	k, ok := m[address]
	return k, ok
}

func (p *ElectrumBackend) Ensure(ctx context.Context, walletID string) (string, error) {
	if p.svc.GetWalletByID(walletID) == nil {
		return "", fmt.Errorf("wallet %s not found", walletID)
	}
	return walletID, nil
}

func (p *ElectrumBackend) Forget(ctx context.Context, walletID string) error {
	return nil
}

func (p *ElectrumBackend) EnsureAll(ctx context.Context) (int, error) {
	return lo.CountBy(p.svc.GetAllWallets(), func(w WalletData) bool {
		return w.WalletType == WalletTypeElectrum
	}), nil
}

func (p *ElectrumBackend) Balance(ctx context.Context, walletID string) (float64, float64, float64, error) {
	scan, err := p.scanWallet(ctx, walletID)
	if err != nil {
		return 0, 0, 0, err
	}
	// The coins the wallet holds are the balance, so this and ListUnspent
	// answer from one set. A funded-minus-spent total from the index inflates
	// the balance whenever the index misses a spend, and an M5 deposit pays
	// nonstandard outputs that an index can miss.
	immature, err := p.immatureCoinbase(ctx, scan)
	if err != nil {
		return 0, 0, 0, err
	}
	trusted := trustedTxs(scan)
	var confirmed, pending, maturing int64
	for _, a := range scan.addrs {
		for _, u := range a.utxos {
			if immature[fmt.Sprintf("%s:%d", u.TxID, u.Vout)] {
				maturing += u.Value
				continue
			}
			if u.Status.Confirmed || trusted(u.TxID) {
				confirmed += u.Value
				continue
			}
			pending += u.Value
		}
	}
	return float64(confirmed) / 1e8, float64(pending) / 1e8, float64(maturing) / 1e8, nil
}

// trustedTxs applies the trust rule of Core's getbalances: a mempool
// transaction is trusted when it spends only trusted coins of this wallet.
func trustedTxs(scan *electrumScan) func(txid string) bool {
	txByID := map[string]EsploraTx{}
	for _, a := range scan.addrs {
		for _, tx := range a.txs {
			txByID[tx.TxID] = tx
		}
	}
	memo := map[string]bool{}
	var isTrusted func(txid string) bool
	isTrusted = func(txid string) bool {
		if known, ok := memo[txid]; ok {
			return known
		}
		tx, ok := txByID[txid]
		if !ok {
			return false
		}
		if tx.Status.Confirmed {
			return true
		}
		memo[txid] = len(tx.Vin) > 0 && lo.EveryBy(tx.Vin, func(in EsploraVin) bool {
			return in.Prevout != nil && scan.owns(in.Prevout.ScriptPubKeyAddress) && isTrusted(in.TxID)
		})
		return memo[txid]
	}
	return isTrusted
}

func (p *ElectrumBackend) ListUnspent(ctx context.Context, walletID string) ([]UTXO, error) {
	scan, err := p.scanWallet(ctx, walletID)
	if err != nil {
		return nil, err
	}
	tip, err := p.client.TipHeight(ctx)
	if err != nil {
		return nil, err
	}
	immature, err := p.immatureCoinbase(ctx, scan)
	if err != nil {
		return nil, err
	}
	now := time.Now().Unix()
	var out []UTXO
	for _, a := range scan.addrs {
		// Bitcoin Core does not list an immature coinbase output either.
		mature := lo.Filter(a.utxos, func(u EsploraUTXO, _ int) bool {
			return !immature[fmt.Sprintf("%s:%d", u.TxID, u.Vout)]
		})
		for _, u := range mature {
			receivedAt, err := p.txTime(ctx, walletID, u.TxID, u.Status, now)
			if err != nil {
				return nil, err
			}
			out = append(out, UTXO{
				TxID:          u.TxID,
				Vout:          u.Vout,
				Address:       a.address,
				Amount:        float64(u.Value) / 1e8,
				Confirmations: confsFor(u.Status, tip),
				BlockHeight:   heightFor(u.Status),
				// Watch-only wallets hold no keys, so their coins are solvable
				// (we know the script) but not spendable.
				Spendable: !scan.watchOnly,
				Solvable:  true,
				// A send of this backend spends every coin it lists.
				Safe:       true,
				ReceivedAt: receivedAt,
				HDPath:     a.hdPath,
				Change:     a.change,
				// Electrum reports no descriptor, but the scan knows each
				// address's script kind, so the weight is still exact.
				InputWeightUnits: inputWeightForKind(a.kind),
			})
		}
	}
	return out, nil
}

// inputWeightForKind reports 0 for a kind this cannot size, which leaves the
// caller to decide what to do with the coin.
func inputWeightForKind(kind ScriptKind) int {
	weight, err := InputWeightUnitsForKind(kind)
	if err != nil {
		return 0
	}
	return weight
}

func (p *ElectrumBackend) ListTransactions(ctx context.Context, walletID string, count int) ([]WalletTransaction, error) {
	return p.ListTransactionsRange(ctx, walletID, count, 0)
}

func (p *ElectrumBackend) ListTransactionsRange(ctx context.Context, walletID string, count, skip int) ([]WalletTransaction, error) {
	scan, err := p.scanWallet(ctx, walletID)
	if err != nil {
		return nil, err
	}
	tip, err := p.client.TipHeight(ctx)
	if err != nil {
		return nil, err
	}

	txByID := scanTxs(scan)
	replaced, err := p.replacedTxs(ctx, walletID, txByID)
	if err != nil {
		return nil, err
	}

	now := time.Now().Unix()
	var rows []WalletTransaction
	for _, tx := range txByID {
		at, err := p.txTime(ctx, walletID, tx.TxID, tx.Status, now)
		if err != nil {
			return nil, err
		}
		for _, row := range walletRowsForTx(tx, scan, tip, at) {
			row.WalletConflicts = replaced[tx.TxID]
			rows = append(rows, row)
		}
	}
	dropped, err := p.droppedSends(ctx, walletID, scan, txByID)
	if err != nil {
		return nil, err
	}
	for _, sent := range dropped {
		tx := sent.tx
		tx.Status = EsploraStatus{}
		at, err := p.txTime(ctx, walletID, tx.TxID, sent.tx.Status, now)
		if err != nil {
			return nil, err
		}
		for _, row := range walletRowsForTx(tx, scan, tip, at) {
			row.NotInMempool = true
			rows = append(rows, row)
		}
	}

	// Newest first, matching Core's listtransactions default ordering after
	// the frontend reverses it; sort by time descending here.
	sort.SliceStable(rows, func(i, j int) bool {
		if rows[i].Time == rows[j].Time {
			return rows[i].TxID < rows[j].TxID
		}
		return rows[i].Time > rows[j].Time
	})

	if skip >= len(rows) {
		return nil, nil
	}
	rows = rows[skip:]
	if count > 0 && count < len(rows) {
		rows = rows[:count]
	}
	return rows, nil
}

func (p *ElectrumBackend) ListReceivedByAddress(ctx context.Context, walletID string) ([]ReceivedByAddress, error) {
	// Shares the tip-gated scan the rest of the wallet reads use, so the receive
	// list reflects the same chain state as the balance instead of a stale cache.
	scan, err := p.scanWallet(ctx, walletID)
	if err != nil {
		return nil, err
	}
	tip, err := p.client.TipHeight(ctx)
	if err != nil {
		return nil, err
	}
	immature, err := p.immatureCoinbase(ctx, scan)
	if err != nil {
		return nil, err
	}
	held := heldSats(scan, immature)

	// The scan walks the full gap-limit lookahead, but the list should stop at
	// the highest index that has received funds, tracked per derivation chain
	// (script kind × external/change), since each is independent. External chains
	// also show the addresses the user issued and the next unused one (the one
	// the receive screen hands out); change chains do not — an unused change address is never offered manually.
	type chainKey struct {
		kind   ScriptKind
		change bool
	}
	highestReceived := make(map[chainKey]int)
	for _, a := range scan.addrs {
		if a.hdPath == "" {
			continue
		}
		key := chainKey{a.kind, a.change}
		if _, ok := highestReceived[key]; !ok {
			highestReceived[key] = -1
		}
		received := a.stats.ChainStats.FundedTxoCount > 0 || a.stats.MempoolStats.FundedTxoCount > 0
		if received && int(a.index) > highestReceived[key] {
			highestReceived[key] = int(a.index)
		}
	}

	issued := make(map[ScriptKind]int)
	for key := range highestReceived {
		index, err := p.svc.issuedIndex(ctx, p.svc.Network(), walletID, key.kind)
		if err != nil {
			return nil, err
		}
		issued[key.kind] = int(index)
	}

	now := time.Now().Unix()
	out := make([]ReceivedByAddress, 0, len(scan.addrs))
	for _, a := range scan.addrs {
		if a.hdPath == "" {
			// A watch key, such as a BIP47 payment address, shows once it received,
			// as Core lists an imported key. The BIP47 window grows on that row.
			if a.stats.ChainStats.FundedTxoCount == 0 && a.stats.MempoolStats.FundedTxoCount == 0 {
				continue
			}
		} else {
			limit := highestReceived[chainKey{a.kind, a.change}]
			if !a.change {
				limit = max(limit+1, issued[a.kind])
			}
			if int(a.index) > limit {
				continue
			}
		}
		// Amount counts every coin the address received, on-chain and in the
		// mempool. BalanceSats is what it still holds. The receive column reads
		// the balance; the BIP47 import window reads the receipts.
		gross := a.stats.ChainStats.FundedTxoSum + a.stats.MempoolStats.FundedTxoSum
		entry := ReceivedByAddress{
			Address:     a.address,
			Amount:      float64(gross) / 1e8,
			BalanceSats: held[a.address],
			Change:      a.change,
			HDPath:      a.hdPath,
		}
		for _, tx := range a.txs {
			entry.TxIDs = append(entry.TxIDs, tx.TxID)
			if c := confsFor(tx.Status, tip); c > entry.Confirmations {
				entry.Confirmations = c
			}
			at, err := p.txTime(ctx, walletID, tx.TxID, tx.Status, now)
			if err != nil {
				return nil, err
			}
			entry.LastUsedAt = max(entry.LastUsedAt, at)
		}
		out = append(out, entry)
	}
	return out, nil
}

func (p *ElectrumBackend) GetWalletTransaction(ctx context.Context, walletID, txid string) (*WalletTx, error) {
	scan, err := p.scanWallet(ctx, walletID)
	if err != nil {
		return nil, err
	}
	tip, err := p.client.TipHeight(ctx)
	if err != nil {
		return nil, err
	}
	known := scanTxs(scan)
	dropped, err := p.droppedSends(ctx, walletID, scan, known)
	if err != nil {
		return nil, err
	}
	if sent, ok := lo.Find(dropped, func(s sentTx) bool { return s.tx.TxID == txid }); ok {
		tx := sent.tx
		tx.Status = EsploraStatus{}
		return p.walletTx(ctx, walletID, tx, sent.tx.Status, sent.raw, scan, tip)
	}
	// A cached scan that still lists txid can hide a dropped send, so only a
	// scan without it makes a 404 proof that the chain lost the transaction.
	lost := func(err error) error {
		if _, cached := known[txid]; cached {
			return err
		}
		return esploraTxError(err, txid)
	}
	tx, err := p.client.Tx(ctx, txid)
	if err != nil {
		return nil, lost(err)
	}
	rawHex, err := p.client.TxHex(ctx, txid)
	if err != nil {
		return nil, lost(err)
	}
	return p.walletTx(ctx, walletID, tx, tx.Status, rawHex, scan, tip)
}

// scanTxs keys every transaction of scan by its txid.
func scanTxs(scan *electrumScan) map[string]EsploraTx {
	all := lo.FlatMap(scan.addrs, func(a scannedAddr, _ int) []EsploraTx { return a.txs })
	return lo.KeyBy(all, func(tx EsploraTx) string { return tx.TxID })
}

// walletTx gives tx as the wallet reads it. seen dates an unconfirmed tx.
func (p *ElectrumBackend) walletTx(ctx context.Context, walletID string, tx EsploraTx, seen EsploraStatus, rawHex string, scan *electrumScan, tip int) (*WalletTx, error) {
	ownIn, ownOut := walletFlow(tx, scan)
	fee := 0.0
	amountSats := ownOut - ownIn
	if ownIn > 0 {
		// We funded the tx, so the fee left our wallet inside ownIn; add it back
		// so Amount is the payment only (the fee is reported separately), matching
		// Core's listtransactions semantics.
		fee = -float64(tx.Fee) / 1e8
		amountSats += tx.Fee
	}
	at, err := p.txTime(ctx, walletID, tx.TxID, seen, time.Now().Unix())
	if err != nil {
		return nil, err
	}
	return &WalletTx{
		TxID:          tx.TxID,
		Amount:        float64(amountSats) / 1e8,
		Fee:           fee,
		Confirmations: int32(confsFor(tx.Status, tip)),
		BlockTime:     tx.Status.BlockTime,
		Time:          at,
		Hex:           rawHex,
	}, nil
}

func (p *ElectrumBackend) AddressHDPath(ctx context.Context, walletID, address string) (string, error) {
	scan, err := p.scanWallet(ctx, walletID)
	if err != nil {
		return "", err
	}
	return scan.byAddr[address].hdPath, nil
}

func (p *ElectrumBackend) OwnedAddresses(ctx context.Context, walletID string, addresses []string) (map[string]bool, error) {
	scan, err := p.scanWallet(ctx, walletID)
	if err != nil {
		return nil, err
	}
	owned := make(map[string]bool, len(addresses))
	for _, address := range addresses {
		if address == "" {
			continue
		}
		if a, ok := scan.byAddr[address]; ok {
			owned[address] = a.change
		}
	}
	return owned, nil
}

func (p *ElectrumBackend) NextReceiveAddress(ctx context.Context, walletID string, kind ScriptKind) (DerivedAddress, error) {
	w, target, err := p.receiveTarget(walletID, kind)
	if err != nil {
		return DerivedAddress{}, err
	}
	issued, err := p.svc.issuedIndex(ctx, p.svc.Network(), w.ID, target)
	if err != nil {
		return DerivedAddress{}, err
	}
	return p.nextUnused(walletID, target, false, issued)
}

// IssueReceiveAddress moves the receive chain to the unused address after the
// current one. The next read walks the chain through it.
func (p *ElectrumBackend) IssueReceiveAddress(ctx context.Context, walletID string, kind ScriptKind) (DerivedAddress, error) {
	w, target, err := p.receiveTarget(walletID, kind)
	if err != nil {
		return DerivedAddress{}, err
	}
	p.issueMu.Lock()
	defer p.issueMu.Unlock()
	network := p.svc.Network()
	issued, err := p.svc.issuedIndex(ctx, network, w.ID, target)
	if err != nil {
		return DerivedAddress{}, err
	}
	current, err := p.nextUnused(walletID, target, false, issued)
	if err != nil {
		return DerivedAddress{}, err
	}
	next, err := p.nextUnused(walletID, target, false, uint32(current.Index)+1)
	if err != nil {
		return DerivedAddress{}, err
	}
	highestUsed, err := p.svc.highestUsedIndex(ctx, network, w.ID, target)
	if err != nil {
		return DerivedAddress{}, err
	}
	if err := checkReceiveGap(next.Index, highestUsed); err != nil {
		return DerivedAddress{}, err
	}
	if err := p.svc.saveIssuedIndex(ctx, network, w.ID, target, uint32(next.Index)); err != nil {
		return DerivedAddress{}, err
	}
	p.invalidate(walletID)
	return next, nil
}

// receiveTarget resolves the script kind of a receive request.
func (p *ElectrumBackend) receiveTarget(walletID string, kind ScriptKind) (*WalletData, ScriptKind, error) {
	w := p.svc.GetWalletByID(walletID)
	if w == nil {
		return nil, ScriptUnknown, fmt.Errorf("wallet %s not found", walletID)
	}
	// ScriptUnknown is the default sentinel ("the wallet's natural kind").
	target := kind
	if target == ScriptUnknown {
		target = w.scriptKind()
	}
	// A multisig wallet has exactly one address kind — the one its descriptor
	// defines. A single-sig address type (native-segwit/taproot/…) doesn't apply,
	// so always serve the wallet's own kind instead of rejecting the request.
	if w.Multisig != nil {
		target = w.scriptKind()
	}
	// Serving a kind the wallet doesn't derive would yield an address it can
	// neither track nor spend, so reject it rather than silently downgrade.
	kinds, err := p.receiveKinds(w)
	if err != nil {
		return nil, ScriptUnknown, err
	}
	if !lo.Contains(kinds, target) {
		return nil, ScriptUnknown, connect.Errorf(
			connect.CodeUnimplemented,
			"electrum wallet does not derive %s addresses", target,
		)
	}
	return w, target, nil
}

func (p *ElectrumBackend) NextChangeAddress(ctx context.Context, walletID string) (string, error) {
	w := p.svc.GetWalletByID(walletID)
	if w == nil {
		return "", fmt.Errorf("wallet %s not found", walletID)
	}
	derived, err := p.nextUnused(walletID, w.scriptKind(), true, 0)
	return derived.Address, err
}

// nextUnused picks the next unused address of a kind with no network call: a
// plain SELECT for the lowest-index address, at or past from, with no history, and
// when none is on record (fresh wallet, or every stored address is used) it
// derives the next index locally. Either way it is instant — address allocation
// never blocks on a scan. The background scan keeps electrum_addresses current.
func (p *ElectrumBackend) nextUnused(walletID string, kind ScriptKind, change bool, from uint32) (DerivedAddress, error) {
	w := p.svc.GetWalletByID(walletID)
	if w == nil {
		return DerivedAddress{}, fmt.Errorf("wallet %s not found", walletID)
	}
	network := p.svc.Network()
	if addr, idx, ok := p.svc.firstUnusedAddress(network, walletID, kind, change, from); ok {
		return DerivedAddress{Address: addr, HDPath: p.hdPathFor(w, kind, change, idx), Index: int32(idx)}, nil
	}
	derivers, err := p.kindDerivers(w, kind)
	if err != nil {
		return DerivedAddress{}, err
	}
	index := max(from, uint32(p.svc.maxAddressIndex(network, walletID, kind, change)+1))
	a, err := derivers[chainIndex(change)](index)
	if err != nil {
		return DerivedAddress{}, err
	}
	return DerivedAddress{Address: a.address, HDPath: a.hdPath, Index: int32(a.index)}, nil
}

// hdPathFor builds the path for a stored address, whose kind/change/index the
// database records but whose path string it deliberately does not.
func (p *ElectrumBackend) hdPathFor(w *WalletData, kind ScriptKind, change bool, index uint32) string {
	d, err := p.walletDescriptorFor(w, kind)
	if err != nil {
		return ""
	}
	return descriptorHDPath(d, p.params(), change, index)
}

// nextUnusedAddrFromScan returns the next unused address on a chain from an
// existing scan (with derivation records), at or past from, for the send path that builds a
// change output without a second wallet scan.
func (p *ElectrumBackend) nextUnusedAddrFromScan(walletID string, scan *electrumScan, kind ScriptKind, change bool, from uint32) (scannedAddr, error) {
	highest := -1
	for _, a := range scan.addrs {
		// Skip BIP47 watch keys (empty hdPath); they aren't part of the
		// derivation chain. Watch-only chain addresses have no priv key but
		// still advance the chain, so the chain marker is hdPath, not priv.
		if a.hdPath == "" || a.change != change || a.kind != kind {
			continue
		}
		if int(a.index) > highest {
			highest = int(a.index)
		}
		if a.index >= from && !a.stats.Used() {
			return a, nil
		}
	}
	// Every scanned address is used — derive the next index past the scan.
	w := p.svc.GetWalletByID(walletID)
	if w == nil {
		return scannedAddr{}, fmt.Errorf("wallet %s not found", walletID)
	}
	derivers, err := p.kindDerivers(w, kind)
	if err != nil {
		return scannedAddr{}, err
	}
	a, err := derivers[chainIndex(change)](max(from, uint32(highest+1)))
	if err != nil {
		return scannedAddr{}, err
	}
	return a, nil
}

// WatchKeys records extra keys (BIP47 per-sender payment windows) so their
// P2PKH addresses are scanned and spendable.
func (p *ElectrumBackend) WatchKeys(ctx context.Context, walletID string, keys []WatchKey) error {
	if len(keys) == 0 {
		return nil
	}
	p.mu.Lock()
	defer p.mu.Unlock()
	existing := p.watchKeys[walletID]
	seen := make(map[string]bool, len(existing))
	for _, k := range existing {
		seen[k.WIF] = true
	}
	added := false
	for _, k := range keys {
		if !seen[k.WIF] {
			existing = append(existing, k)
			seen[k.WIF] = true
			added = true
		}
	}
	p.watchKeys[walletID] = existing
	if added {
		// The cache is keyed on a fixed address set + chain tip. BIP47 grows the
		// address set mid-session without a new block, so tip-gating alone would
		// keep serving the stale scan and never see payments to the new
		// addresses. Drop the cache to force a re-walk on the next read.
		delete(p.warmScan, walletID)
		delete(p.scanAt, walletID)
	}
	return nil
}

// EnsureNotificationWatched registers the wallet's own BIP47 notification key so
// the scan tracks its notification address and inbound notification txs surface
// in ListTransactionsRange.
func (p *ElectrumBackend) EnsureNotificationWatched(ctx context.Context, walletID string, notifKey WatchKey) error {
	return p.WatchKeys(ctx, walletID, []WatchKey{notifKey})
}

// RestoreWatchKeys registers the keys again, because watch keys live only in
// memory.
func (p *ElectrumBackend) RestoreWatchKeys(ctx context.Context, walletID string, keys []WatchKey) error {
	return p.WatchKeys(ctx, walletID, keys)
}

func (p *ElectrumBackend) Send(ctx context.Context, walletID string, req SendRequest) (string, error) {
	scan, err := p.scanForSend(ctx, walletID, req)
	if err != nil {
		return "", err
	}
	if scan.watchOnly {
		return "", errors.New("watch-only electrum wallet cannot sign or send")
	}
	packet, psbtInputs, effect, err := p.buildSendPSBT(ctx, walletID, scan, req)
	if err != nil {
		return "", err
	}
	return p.signAndBroadcast(ctx, walletID, packet, psbtInputs, effect, ReplayProtect(p.svc.Network(), req.AllowReplay))
}

// signAndBroadcast signs the wallet's inputs in packet, finalizes, broadcasts,
// and folds the spend into the cached scan. replayProtect stamps the magic
// nLockTime and non-final sequences before signing.
func (p *ElectrumBackend) signAndBroadcast(ctx context.Context, walletID string, packet *psbt.Packet, psbtInputs []psbtInput, effect *spendEffect, replayProtect bool) (string, error) {
	net := p.params()
	if replayProtect {
		lockTime, err := config.ECashReplayLockTime()
		if err != nil {
			return "", err
		}
		replay.ApplyLockTime(packet.UnsignedTx, lockTime)
	}
	signedCount, err := signPSBT(packet, psbtInputs, net)
	if err != nil {
		return "", fmt.Errorf("sign psbt: %w", err)
	}
	// External inputs (e.g. a CTIP) are pre-finalized and need no signature; only
	// the wallet's own inputs must be signed.
	walletInputs := 0
	for i := range psbtInputs {
		if !psbtInputs[i].external {
			walletInputs++
		}
	}
	if signedCount < walletInputs {
		return "", errors.New("transaction signing incomplete")
	}
	hexToSend, err := finalizeAndExtract(packet)
	if err != nil {
		p.logRejectedPacket(packet, err)
		return "", err
	}
	return p.broadcastRecorded(ctx, walletID, hexToSend, effect, packet)
}

// broadcastRecorded saves a signed send, broadcasts it, and folds it into the
// cached scan, so balance and history show it before the index pushes it.
func (p *ElectrumBackend) broadcastRecorded(ctx context.Context, walletID, hexToSend string, effect *spendEffect, packet *psbt.Packet) (string, error) {
	txid, err := signedTxID(hexToSend)
	if err != nil {
		return "", err
	}
	network := p.svc.Network()
	sent := buildSentTx(txid, effect, packet, p.params(), time.Now().Unix())
	if err := p.svc.saveSentTx(ctx, network, walletID, sent, hexToSend); err != nil {
		return "", err
	}
	broadcastID, err := p.client.Broadcast(ctx, hexToSend)
	if err != nil {
		if deleteErr := p.svc.deleteSentTx(ctx, network, walletID, txid); deleteErr != nil {
			return "", errors.Join(err, deleteErr)
		}
		return "", err
	}
	p.applySpend(walletID, broadcastID, effect, packet)
	return broadcastID, nil
}

// BroadcastSigned sends a transaction the wallet signed outside Send, such as
// a saved draft, and records it as Send does.
func (p *ElectrumBackend) BroadcastSigned(ctx context.Context, walletID, txHex string) (string, error) {
	scan, err := p.scanWallet(ctx, walletID)
	if err != nil {
		return "", err
	}
	raw, err := hex.DecodeString(txHex)
	if err != nil {
		return "", fmt.Errorf("decode signed transaction: %w", err)
	}
	var tx wire.MsgTx
	if err := tx.Deserialize(bytes.NewReader(raw)); err != nil {
		return "", fmt.Errorf("decode signed transaction: %w", err)
	}
	if lo.ContainsBy(scan.addrs, func(a scannedAddr) bool { return holdsTx(a.txs, tx.TxHash().String()) }) {
		return p.client.Broadcast(ctx, txHex)
	}
	effect, err := p.signedTxEffect(ctx, walletID, scan, &tx)
	if err != nil {
		return "", err
	}
	return p.broadcastRecorded(ctx, walletID, txHex, effect, &psbt.Packet{UnsignedTx: &tx})
}

// signedTxEffect finds the wallet coins tx spends and the outputs it pays back
// to the wallet.
func (p *ElectrumBackend) signedTxEffect(ctx context.Context, walletID string, scan *electrumScan, tx *wire.MsgTx) (*spendEffect, error) {
	pool := p.spendableUTXOs(scan)
	effect := &spendEffect{}
	inputs := make([]RequiredInput, 0, len(tx.TxIn))
	for _, in := range tx.TxIn {
		txid, vout := in.PreviousOutPoint.Hash.String(), int(in.PreviousOutPoint.Index)
		inputs = append(inputs, RequiredInput{TxID: txid, Vout: vout})
		if u, ok := findUTXO(pool, txid, vout); ok {
			effect.spent = append(effect.spent, u)
			continue
		}
		prev, err := p.client.Tx(ctx, txid)
		if err != nil {
			return nil, fmt.Errorf("read input tx %s: %w", txid, err)
		}
		if vout >= len(prev.Vout) {
			return nil, fmt.Errorf("input %s:%d names no output", txid, vout)
		}
		out := prev.Vout[vout]
		if scan.owns(out.ScriptPubKeyAddress) {
			effect.spent = append(effect.spent, electrumUTXO{txid: txid, vout: vout, address: out.ScriptPubKeyAddress, amountSats: out.Value})
			continue
		}
		effect.external = append(effect.external, ExternalInput{TxID: txid, Vout: vout, AmountSats: out.Value, ScriptPubKeyHex: out.ScriptPubKey})
	}
	if txid, evicted, ok := replacedChain(scan, inputs); ok {
		effect.replaces, effect.replacedTxID, effect.evicted = true, txid, evicted
	}
	for i, out := range tx.TxOut {
		_, addrs, _, err := txscript.ExtractPkScriptAddrs(out.PkScript, p.params())
		if err != nil || len(addrs) == 0 {
			continue
		}
		sa, ok := scan.byAddr[addrs[0].EncodeAddress()]
		if !ok {
			if sa, ok, err = p.addrPastScan(walletID, scan, addrs[0].EncodeAddress()); err != nil {
				return nil, err
			}
		}
		if ok {
			effect.credited = append(effect.credited, walletCredit{addr: sa, sats: out.Value, vout: i})
		}
	}
	return effect, nil
}

// signedTxID is the txid of a signed transaction in hex.
func signedTxID(rawHex string) (string, error) {
	raw, err := hex.DecodeString(rawHex)
	if err != nil {
		return "", fmt.Errorf("decode signed transaction: %w", err)
	}
	var tx wire.MsgTx
	if err := tx.Deserialize(bytes.NewReader(raw)); err != nil {
		return "", fmt.Errorf("decode signed transaction: %w", err)
	}
	return tx.TxHash().String(), nil
}

// holdsTx reports whether the history already carries that transaction.
func holdsTx(txs []EsploraTx, txid string) bool {
	for _, t := range txs {
		if t.TxID == txid {
			return true
		}
	}
	return false
}

// unconfirmedSpenders lists the unconfirmed transactions that spend an output
// of tx, and those that spend them in turn. A payee's spend shows only in the
// mempool history of the address it spends from, so each output address is read.
func (p *ElectrumBackend) unconfirmedSpenders(ctx context.Context, tx EsploraTx) ([]EsploraTx, error) {
	var spenders []EsploraTx
	seen := map[string]bool{tx.TxID: true}
	queue := []EsploraTx{tx}
	for len(queue) > 0 {
		parent := queue[0]
		queue = queue[1:]
		addresses := lo.Uniq(lo.FilterMap(parent.Vout, func(o EsploraVout, _ int) (string, bool) {
			return o.ScriptPubKeyAddress, o.ScriptPubKeyAddress != ""
		}))
		for _, address := range addresses {
			pool, err := p.client.AddressMempoolTxs(ctx, address)
			if err != nil {
				return nil, fmt.Errorf("read the spends of %s: %w", parent.TxID, err)
			}
			for _, h := range pool {
				if seen[h.TxID] || !spendsFrom(h, parent.TxID) {
					continue
				}
				seen[h.TxID] = true
				spenders = append(spenders, h)
				queue = append(queue, h)
			}
		}
	}
	return spenders, nil
}

func spendsFrom(tx EsploraTx, parent string) bool {
	return lo.SomeBy(tx.Vin, func(in EsploraVin) bool { return in.TxID == parent })
}

// scanHoldsUnconfirmedParentOf reports whether an input of tx spends a
// transaction the scan holds unconfirmed. Each input is the wallet's own, so
// the scan holds the transaction that funds it.
func scanHoldsUnconfirmedParentOf(scan *electrumScan, tx EsploraTx) bool {
	parents := lo.SliceToMap(tx.Vin, func(in EsploraVin) (string, bool) { return in.TxID, true })
	for _, a := range scan.addrs {
		for _, t := range a.txs {
			if parents[t.TxID] && !t.Status.Confirmed {
				return true
			}
		}
	}
	return false
}

// creditScan adds one output the send pays to this wallet into the cached scan,
// so balance and UTXO reads carry it before the next walk.
func creditScan(scan *electrumScan, txid string, sentTx EsploraTx, addr scannedAddr, sats int64, vout int) {
	if vout < 0 {
		return
	}
	utxo := EsploraUTXO{TxID: txid, Vout: vout, Value: sats}
	if i := indexOfAddr(scan.addrs, addr.address); i >= 0 {
		a := &scan.addrs[i]
		a.utxos = append(append([]EsploraUTXO(nil), a.utxos...), utxo)
		a.stats.MempoolStats.FundedTxoSum += sats
		a.stats.MempoolStats.FundedTxoCount++
		if !holdsTx(a.txs, txid) {
			a.stats.MempoolStats.TxCount++
			a.txs = append(append([]EsploraTx(nil), a.txs...), sentTx)
		}
		return
	}
	ca := addr
	ca.utxos = []EsploraUTXO{utxo}
	ca.txs = []EsploraTx{sentTx}
	ca.stats.Address = ca.address
	ca.stats.MempoolStats.FundedTxoSum += sats
	ca.stats.MempoolStats.FundedTxoCount++
	ca.stats.MempoolStats.TxCount++
	scan.addrs = append(scan.addrs, ca)
}

// findVout returns the index of the output paying script for sats, or -1.
func findVout(packet *psbt.Packet, script []byte, sats int64) int {
	for i, out := range packet.UnsignedTx.TxOut {
		if bytes.Equal(out.PkScript, script) && out.Value == sats {
			return i
		}
	}
	return -1
}

// walletCredit is one output a send pays back to this wallet.
type walletCredit struct {
	addr scannedAddr
	sats int64
	vout int
}

// spendEffect captures what a send consumed and produced so the cached scan can
// be updated in place after broadcast instead of re-walking the wallet: the
// inputs it spent and the change it created (change is nil when none).
type spendEffect struct {
	spent      []electrumUTXO
	external   []ExternalInput
	change     *scannedAddr
	changeSats int64
	// evicted holds outputs the broadcast kills without spending them: the
	// outputs of a transaction that a replacement pushes out of the mempool.
	// They leave the cache, but they are not inputs of the new transaction.
	evicted []electrumUTXO
	// credited holds every output the send pays to this wallet, for a send that
	// pays itself on more than the change branch.
	credited []walletCredit
	// replacedTxID is the transaction this one pushes out of the mempool.
	replacedTxID string
	// replaces marks a transaction that replaces another one. The cache already
	// counts its inputs as spent, because the transaction it replaces spent
	// them, so only the outputs move.
	replaces bool
}

// applySpend folds a just-broadcast send into the cached scan with no network
// call: it drops the spent UTXOs (marking their addresses mempool-spent) and
// adds the change UTXO (marking the change address mempool-funded), so balance
// and UTXO reads reflect the send at once. The next block's scan reconciles this
// optimistic view against the chain.
func (p *ElectrumBackend) applySpend(walletID, txid string, effect *spendEffect, packet *psbt.Packet) {
	net := p.params()
	if effect == nil {
		return
	}
	p.mu.Lock()
	cached := p.warmScan[walletID]
	p.mu.Unlock()
	if cached == nil {
		return // nothing cached; the next read scans fresh anyway
	}
	scan := copyScan(cached)

	// The synthesized mempool tx, stamped now so it sorts to the top of history
	// as the newest entry. The next block's scan replaces it with the confirmed
	// version from Esplora.
	sentTx := buildSentTx(txid, effect, packet, net, time.Now().Unix())

	dead := map[string]bool{}
	if effect.replacedTxID != "" {
		dead[effect.replacedTxID] = true
	}
	if len(dead) > 0 {
		for i := range scan.addrs {
			a := &scan.addrs[i]
			a.txs = lo.Filter(a.txs, func(t EsploraTx, _ int) bool { return !dead[t.TxID] })
		}
	}

	gone := append(append([]electrumUTXO(nil), effect.spent...), effect.evicted...)
	spentOutpoints := make(map[string]bool, len(gone))
	for _, u := range gone {
		spentOutpoints[fmt.Sprintf("%s:%d", u.txid, u.vout)] = true
	}
	// Every address the send touches carries its history row, but a replacement
	// spends what the transaction it replaces already spent: counting those
	// inputs again would drop the balance by their whole value.
	touched := make(map[string]bool, len(gone))
	for _, u := range gone {
		touched[u.address] = true
	}
	counted := effect.evicted
	if !effect.replaces {
		counted = gone
	}
	spentByAddr := make(map[string]int64)
	for _, u := range counted {
		spentByAddr[u.address] += u.amountSats
	}
	for i := range scan.addrs {
		a := &scan.addrs[i]
		if !touched[a.address] {
			continue
		}
		a.utxos = lo.Filter(a.utxos, func(u EsploraUTXO, _ int) bool {
			return !spentOutpoints[fmt.Sprintf("%s:%d", u.TxID, u.Vout)]
		})
		if sats, counts := spentByAddr[a.address]; counts {
			a.stats.MempoolStats.SpentTxoSum += sats
			a.stats.MempoolStats.SpentTxoCount++
		}
		if !holdsTx(a.txs, txid) {
			a.stats.MempoolStats.TxCount++
			a.txs = append(append([]EsploraTx(nil), a.txs...), sentTx)
		}
	}

	if effect.change != nil {
		creditScan(scan, txid, sentTx, *effect.change, effect.changeSats, findVout(packet, effect.change.scriptPubKey, effect.changeSats))
	}
	for _, credit := range effect.credited {
		creditScan(scan, txid, sentTx, credit.addr, credit.sats, credit.vout)
	}

	finalizeScan(scan)
	p.mu.Lock()
	p.warmScan[walletID] = scan
	p.spends[walletID]++
	tip := p.tipAt[walletID]
	p.mu.Unlock()
	p.persistScan(p.svc.Network(), walletID, scan, tip)
}

// buildSentTx reconstructs the Esplora view of a just-broadcast send from the
// data we already hold: the prevouts it spent (address + value) and the outputs
// it created (decoded from the packet). Marked unconfirmed and stamped at now so
// history and walletRowsForTx render it exactly like the real tx will.
func buildSentTx(txid string, effect *spendEffect, packet *psbt.Packet, net *chaincfg.Params, now int64) EsploraTx {
	var inSum int64
	vin := lo.Map(effect.external, func(ei ExternalInput, _ int) EsploraVin {
		inSum += ei.AmountSats
		return EsploraVin{
			TxID:    ei.TxID,
			Vout:    ei.Vout,
			Prevout: &EsploraVout{ScriptPubKey: ei.ScriptPubKeyHex, Value: ei.AmountSats},
		}
	})
	vin = append(vin, lo.Map(effect.spent, func(u electrumUTXO, _ int) EsploraVin {
		inSum += u.amountSats
		return EsploraVin{
			TxID:    u.txid,
			Vout:    u.vout,
			Prevout: &EsploraVout{ScriptPubKeyAddress: u.address, Value: u.amountSats},
		}
	})...)
	var outSum int64
	vout := lo.Map(packet.UnsignedTx.TxOut, func(out *wire.TxOut, _ int) EsploraVout {
		outSum += out.Value
		addr := ""
		if _, addrs, _, err := txscript.ExtractPkScriptAddrs(out.PkScript, net); err == nil && len(addrs) > 0 {
			addr = addrs[0].EncodeAddress()
		}
		return EsploraVout{ScriptPubKey: hex.EncodeToString(out.PkScript), ScriptPubKeyAddress: addr, Value: out.Value}
	})
	return EsploraTx{
		TxID:   txid,
		Vin:    vin,
		Vout:   vout,
		Fee:    inSum - outSum,
		Status: EsploraStatus{Confirmed: false, BlockTime: now},
	}
}

// copyScan returns a copy of a scan with fresh addrs/byAddr/keys containers, so
// applySpend can mutate it without racing readers of the original.
func copyScan(s *electrumScan) *electrumScan {
	return &electrumScan{
		addrs:     append([]scannedAddr(nil), s.addrs...),
		byAddr:    make(map[string]scannedAddr, len(s.byAddr)),
		keys:      make(mapKeySource, len(s.keys)),
		watchOnly: s.watchOnly,
		kinds:     s.kinds,
	}
}

func indexOfAddr(addrs []scannedAddr, address string) int {
	for i := range addrs {
		if addrs[i].address == address {
			return i
		}
	}
	return -1
}

// buildSendPSBT performs coin selection and builds an unsigned PSBT for a send.
// It does not require signing keys, so it serves both Send and CreatePSBT
// (including watch-only wallets, which produce a PSBT for an external signer).
func (p *ElectrumBackend) buildSendPSBT(ctx context.Context, walletID string, scan *electrumScan, req SendRequest) (*psbt.Packet, []psbtInput, *spendEffect, error) {
	net := p.params()
	if req.FeeRateSatPerVB > 0 && req.FixedFeeSats > 0 {
		return nil, nil, nil, errors.New("fee rate and fixed fee are mutually exclusive")
	}
	outputs, totalOutSats := buildSendOutputs(req)
	payerIndex, err := singleFeePayerIndex(req, outputs)
	if err != nil {
		return nil, nil, nil, err
	}

	pool := p.spendableUTXOs(scan)
	immature, err := p.immatureCoinbase(ctx, scan)
	if err != nil {
		return nil, nil, nil, err
	}

	// External (non-wallet) inputs — e.g. an anyone-can-spend sidechain CTIP —
	// contribute their value toward the outputs but are not signed by us. Their
	// vsize is not added to fee estimation, so callers that supply them use a
	// fixed fee (FixedFeeSats).
	externalSats := int64(0)
	for _, ei := range req.ExternalInputs {
		externalSats += ei.AmountSats
	}

	// Pin required inputs, then fill from the remaining pool largest-first.
	required := make(map[string]bool)
	var selected []electrumUTXO
	selectedSats := externalSats
	for _, ri := range req.RequiredInputs {
		key := fmt.Sprintf("%s:%d", ri.TxID, ri.Vout)
		required[key] = true
		if immature[key] {
			return nil, nil, nil, fmt.Errorf("required input %s is a coinbase output with fewer than %d confirmations", key, coinbaseMaturity)
		}
		u, ok := findUTXO(pool, ri.TxID, ri.Vout)
		if !ok {
			// A replacement pins the inputs of the transaction it replaces, and
			// that unconfirmed transaction already spends them, so the UTXO scan
			// does not carry them. Read the output back off the chain.
			var err error
			u, err = p.pinnedInputUTXO(ctx, scan, ri)
			if err != nil {
				return nil, nil, nil, err
			}
		}
		selected = append(selected, u)
		selectedSats += u.amountSats
	}
	if err := refuseExcludedRequiredInputs(req); err != nil {
		return nil, nil, nil, err
	}
	excluded := lo.SliceToMap(req.ExcludedInputs, func(in RequiredInput) (string, bool) {
		return fmt.Sprintf("%s:%d", in.TxID, in.Vout), true
	})
	remaining := lo.Filter(pool, func(u electrumUTXO, _ int) bool {
		key := fmt.Sprintf("%s:%d", u.txid, u.vout)
		return !required[key] && !immature[key] && !excluded[key]
	})
	// A coin a live BMM bid holds is the largest coin the wallet lists, so
	// largest-first selection takes it first and the send dies with the bid.
	remaining, frozenErr := p.dropFrozenCoins(ctx, walletID, remaining)
	if frozenErr != nil {
		return nil, nil, nil, frozenErr
	}

	// A rate the caller did not set must come from the chain, never from a
	// stand-in: a send at a made-up rate cannot confirm on a busy chain.
	feeRate := req.FeeRateSatPerVB
	if feeRate <= 0 && req.FixedFeeSats <= 0 {
		estimate, err := p.client.FeeRateForTarget(ctx, SendFeeTarget)
		if err != nil {
			return nil, nil, nil, fmt.Errorf("no fee estimate for %d blocks: %w", SendFeeTarget, err)
		}
		feeRate = max(estimate, float64(minRelayFeeRate))
	}

	// Per-type sizing: input vsize from the wallet descriptor (accurate for
	// m-of-n multisig), output vsize per recipient script type, plus the change
	// output (the wallet's own type) unless a send leaves none.
	w := p.svc.GetWalletByID(walletID)
	if w == nil {
		return nil, nil, nil, fmt.Errorf("wallet %s not found", walletID)
	}
	d, err := p.walletDescriptor(w)
	if err != nil {
		return nil, nil, nil, err
	}
	inVsize := walletInputVsize(d)
	outputsSize, err := outputsVsize(outputs, net)
	if err != nil {
		return nil, nil, nil, err
	}
	changeDust := dustThreshold(d.Kind)
	withChange := true
	feeSats := func(in []electrumUTXO) int64 {
		if req.FixedFeeSats > 0 {
			return req.FixedFeeSats
		}
		inTotal := 0
		for _, u := range in {
			// A BIP47 watch key has no hdPath and spends as P2PKH.
			if a, ok := scan.byAddr[u.address]; ok && a.hdPath == "" {
				inTotal += inputVsize(ScriptLegacy)
			} else {
				inTotal += inVsize
			}
		}
		outVsize := outputsSize
		if withChange {
			outVsize += outputVsizeForKind(d.Kind)
		}
		return estimateFeeSats(inTotal, outVsize, feeRate)
	}

	if len(selected) == 0 && len(req.ExternalInputs) == 0 && req.CoinOrder != CoinOrderBackend {
		coins := lo.Map(remaining, func(u electrumUTXO, _ int) orderedCoin[electrumUTXO] {
			return orderedCoin[electrumUTXO]{coin: u, sats: u.amountSats}
		})
		need := func(in []electrumUTXO, change bool) int64 {
			if req.SubtractFeeFromAmount {
				return totalOutSats
			}
			withChange = change
			defer func() { withChange = true }()
			return totalOutSats + feeSats(in)
		}
		changeCostSats := changeDust
		if req.FixedFeeSats <= 0 {
			changeCostSats += int64(math.Ceil(float64(outputVsizeForKind(d.Kind)) * feeRate))
		}
		picked, err := pickCoins(coins, req.CoinOrder, need, changeCostSats)
		if err != nil {
			return nil, nil, nil, err
		}
		selected = picked
		selectedSats = lo.SumBy(picked, func(u electrumUTXO) int64 { return u.amountSats })
	}
	sort.Slice(remaining, func(i, j int) bool { return remaining[i].amountSats > remaining[j].amountSats })
	i := 0
	for {
		fee := feeSats(selected)
		// Subtract-fee sends take the fee out of the payer's output, so they only
		// need to cover the output total; change (if any) returns as normal.
		target := totalOutSats + fee
		if req.SubtractFeeFromAmount {
			target = totalOutSats
		}
		if len(selected) > 0 && selectedSats >= target {
			break
		}
		// Coins that pay the send with no change need no more coins.
		if len(selected) > 0 && !req.SubtractFeeFromAmount {
			withChange = false
			if selectedSats >= totalOutSats+feeSats(selected) {
				break
			}
			withChange = true
		}
		if i >= len(remaining) {
			return nil, nil, nil, NewInsufficientFundsError(target, selectedSats)
		}
		selected = append(selected, remaining[i])
		selectedSats += remaining[i].amountSats
		i++
	}

	// Subtract-fee change is known before the fee (its selection target ignores
	// fee), so drop the assumed change output when none will clear dust.
	if req.SubtractFeeFromAmount && selectedSats-totalOutSats < changeDust {
		withChange = false
	}
	fee := feeSats(selected)
	var changeSats int64
	if req.SubtractFeeFromAmount {
		if payerIndex < 0 {
			return nil, nil, nil, errors.New("subtractFeeFromAmount requires a payable destination")
		}
		// Take the fee out of the payer's output; the rest of the selected value
		// returns as change, matching Bitcoin Core's subtract-fee semantics.
		payer := &outputs[payerIndex]
		reduced := int64(math.Round(payer.AmountBTC*1e8)) - fee
		if reduced < dustForOutput(*payer, net) {
			return nil, nil, nil, fmt.Errorf("fee %d sats exceeds the output to %s", fee, payer.Address)
		}
		payer.AmountBTC = float64(reduced) / 1e8
		changeSats = selectedSats - totalOutSats
	} else {
		changeSats = selectedSats - totalOutSats - fee
	}
	if changeSats < 0 {
		return nil, nil, nil, NewInsufficientFundsError(selectedSats-changeSats, selectedSats)
	}
	effect := &spendEffect{spent: selected, external: req.ExternalInputs}
	// Pinned inputs that a mempool transaction already spends make this a
	// replacement: the cache counts those inputs spent, so only the outputs
	// move, and the transactions it evicts leave the cache with it.
	if txid, evicted, ok := replacedChain(scan, req.RequiredInputs); ok {
		effect.replaces = true
		effect.replacedTxID = txid
		effect.evicted = evicted
	}
	// A consolidation or a send to self pays this wallet on the receive branch.
	ownRecipients := map[int]scannedAddr{}
	for i, out := range outputs {
		if sa, owned := scan.byAddr[out.Address]; owned && out.Address != "" {
			outputs[i] = out.describeOwned(sa)
			ownRecipients[i] = sa
		}
	}
	if withChange && changeSats >= changeDust {
		changeAddr, err := p.nextUnusedAddrFromScan(walletID, scan, w.scriptKind(), true, 0)
		if err != nil {
			return nil, nil, nil, fmt.Errorf("derive change address: %w", err)
		}
		effect.change = &changeAddr
		effect.changeSats = changeSats
		outputs = append(outputs, TxOutSpec{
			Address:   changeAddr.address,
			AmountBTC: float64(changeSats) / 1e8,
		}.describeOwned(changeAddr))
	}

	// External inputs come first (e.g. the CTIP at input 0), then wallet inputs.
	psbtInputs := make([]psbtInput, 0, len(req.ExternalInputs)+len(selected))
	for _, ei := range req.ExternalInputs {
		h, err := chainhash.NewHashFromStr(ei.TxID)
		if err != nil {
			return nil, nil, nil, fmt.Errorf("parse external input txid %q: %w", ei.TxID, err)
		}
		psbtInputs = append(psbtInputs, psbtInput{
			outpoint: wire.OutPoint{Hash: *h, Index: uint32(ei.Vout)},
			amount:   ei.AmountSats,
			external: true,
		})
	}
	for _, u := range selected {
		sa, ok := scan.byAddr[u.address]
		if !ok {
			return nil, nil, nil, fmt.Errorf("no derivation info for input address %s", u.address)
		}
		h, err := chainhash.NewHashFromStr(u.txid)
		if err != nil {
			return nil, nil, nil, fmt.Errorf("parse input txid %q: %w", u.txid, err)
		}
		psbtInputs = append(psbtInputs, psbtInput{
			outpoint: wire.OutPoint{Hash: *h, Index: uint32(u.vout)},
			amount:   u.amountSats,
			addr:     sa,
		})
	}

	packet, err := buildPSBT(psbtInputs, outputs, net, p.prevTxFetcher(ctx))
	if err != nil {
		return nil, nil, nil, fmt.Errorf("build psbt: %w", err)
	}
	for vout, sa := range ownRecipients {
		effect.credited = append(effect.credited, walletCredit{addr: sa, sats: packet.UnsignedTx.TxOut[vout].Value, vout: vout})
	}
	// Multisig hardware signers need the cosigner xpubs to register the policy.
	packet.XPubs = multisigGlobalXpubs(d)
	return packet, psbtInputs, effect, nil
}

func (p *ElectrumBackend) requireElectrum(walletID string) error {
	w := p.svc.GetWalletByID(walletID)
	if w == nil {
		return fmt.Errorf("wallet %s not found", walletID)
	}
	if w.WalletType != WalletTypeElectrum {
		return fmt.Errorf("wallet %s is not an electrum wallet", walletID)
	}
	return nil
}

// CreatePSBT builds an unsigned PSBT for a send and returns it base64-encoded.
func (p *ElectrumBackend) CreatePSBT(ctx context.Context, walletID string, req SendRequest) (string, error) {
	if err := p.requireElectrum(walletID); err != nil {
		return "", err
	}
	scan, err := p.scanForSend(ctx, walletID, req)
	if err != nil {
		return "", err
	}
	packet, _, _, err := p.buildSendPSBT(ctx, walletID, scan, req)
	if err != nil {
		return "", err
	}
	if ReplayProtect(p.svc.Network(), req.AllowReplay) {
		lockTime, err := config.ECashReplayLockTime()
		if err != nil {
			return "", err
		}
		replay.ApplyLockTime(packet.UnsignedTx, lockTime)
	}
	return packet.B64Encode()
}

// SignPSBT adds this wallet's signatures to a base64 PSBT and returns the
// updated PSBT. Inputs whose keys it doesn't hold are left for other signers.
func (p *ElectrumBackend) SignPSBT(ctx context.Context, walletID, psbtBase64 string) (string, error) {
	net := p.params()
	if err := p.requireElectrum(walletID); err != nil {
		return "", err
	}
	packet, err := decodePSBTBase64(psbtBase64)
	if err != nil {
		return "", err
	}
	scan, err := p.scanWallet(ctx, walletID)
	if err != nil {
		return "", err
	}
	inputs, err := p.psbtInputsFromPacket(packet, scan)
	if err != nil {
		return "", err
	}
	if _, err := signPSBT(packet, inputs, net); err != nil {
		return "", err
	}
	return packet.B64Encode()
}

// SignPSBTWithCosigner adds the signature of one held multisig cosigner.
func (p *ElectrumBackend) SignPSBTWithCosigner(_ context.Context, walletID, psbtBase64, cosignerXpub string) (string, error) {
	if err := p.requireElectrum(walletID); err != nil {
		return "", err
	}
	w := p.svc.GetWalletByID(walletID)
	if w == nil {
		return "", fmt.Errorf("wallet %s not found", walletID)
	}
	p.warnNoOrigin(w)
	return signPSBTWithCosigner(w, psbtBase64, cosignerXpub, p.params(), p.log)
}

// CombinePSBT merges signatures from several base64 PSBTs of the same tx.
func (p *ElectrumBackend) CombinePSBT(psbtsBase64 []string) (string, error) {
	if len(psbtsBase64) == 0 {
		return "", errors.New("no psbts to combine")
	}
	base, err := decodePSBTBase64(psbtsBase64[0])
	if err != nil {
		return "", err
	}
	others := make([]*psbt.Packet, 0, len(psbtsBase64)-1)
	for _, b := range psbtsBase64[1:] {
		o, err := decodePSBTBase64(b)
		if err != nil {
			return "", err
		}
		others = append(others, o)
	}
	if err := combinePSBT(base, others...); err != nil {
		return "", err
	}
	return base.B64Encode()
}

// FinalizePSBT finalizes a fully-signed base64 PSBT and returns the raw tx hex.
func (p *ElectrumBackend) FinalizePSBT(psbtBase64 string) (string, error) {
	packet, err := decodePSBTBase64(psbtBase64)
	if err != nil {
		return "", err
	}
	raw, err := finalizeAndExtract(packet)
	if err != nil {
		p.logRejectedPacket(packet, err)
		return "", err
	}
	return raw, nil
}

// logRejectedPacket writes what a finalizer rejected. A signature a device gives
// and this backend refuses is the one failure the packet alone explains, so the
// report carries the packet, the transaction, and every key the input names.
func (p *ElectrumBackend) logRejectedPacket(packet *psbt.Packet, cause error) {
	event := p.log.Error().Err(cause)
	if b64, err := packet.B64Encode(); err == nil {
		event = event.Str("psbt", b64)
	}
	if packet.UnsignedTx != nil {
		event = event.Str("txid", packet.UnsignedTx.TxHash().String())
	}
	for i := range packet.Inputs {
		in := &packet.Inputs[i]
		keys := make([]string, 0, len(in.Bip32Derivation))
		for _, d := range in.Bip32Derivation {
			var fp [4]byte
			binary.LittleEndian.PutUint32(fp[:], d.MasterKeyFingerprint)
			keys = append(keys, fmt.Sprintf("%x=%s=%x", fp, pathString(d.Bip32Path), d.PubKey))
		}
		sigs := make([]string, 0, len(in.PartialSigs))
		for _, ps := range in.PartialSigs {
			sigs = append(sigs, fmt.Sprintf("%x=%x", ps.PubKey, ps.Signature))
		}
		event = event.
			Strs(fmt.Sprintf("input%d_keys", i), keys).
			Strs(fmt.Sprintf("input%d_sigs", i), sigs).
			Str(fmt.Sprintf("input%d_witness_script", i), hex.EncodeToString(in.WitnessScript))
	}
	event.Msg("the finalizer rejected this packet")
}

// psbtInputsFromPacket reconstructs the per-input signing metadata for a PSBT by
// scanning the wallet and matching each input's prevout to a derived address.
func (p *ElectrumBackend) psbtInputsFromPacket(packet *psbt.Packet, scan *electrumScan) ([]psbtInput, error) {
	net := p.params()
	inputs := make([]psbtInput, len(packet.Inputs))
	for i := range packet.Inputs {
		out, err := authenticatedPrevOut(packet, i)
		if err != nil {
			return nil, fmt.Errorf("psbt input %d %w", i, err)
		}
		if out == nil {
			return nil, fmt.Errorf("psbt input %d missing prevout", i)
		}
		inputs[i] = psbtInput{
			outpoint: packet.UnsignedTx.TxIn[i].PreviousOutPoint,
			amount:   out.Value,
			external: packet.Inputs[i].FinalScriptSig != nil || packet.Inputs[i].FinalScriptWitness != nil,
		}
		if inputs[i].external {
			continue
		}
		_, addrs, _, err := txscript.ExtractPkScriptAddrs(out.PkScript, net)
		if err != nil || len(addrs) == 0 {
			return nil, fmt.Errorf("psbt input %d: cannot resolve address", i)
		}
		sa, ok := scan.byAddr[addrs[0].EncodeAddress()]
		if !ok {
			return nil, fmt.Errorf("psbt input %d address %s is not in this wallet", i, addrs[0].EncodeAddress())
		}
		inputs[i].addr = sa
	}
	return inputs, nil
}

func decodePSBTBase64(b64 string) (*psbt.Packet, error) {
	packet, err := ParsePsbt(b64)
	if err != nil {
		return nil, fmt.Errorf("decode psbt: %w", err)
	}
	return packet, nil
}

// prevTxFetcher returns a function that fetches and decodes a previous
// transaction by txid, for populating the non-witness UTXO of legacy inputs.
func (p *ElectrumBackend) prevTxFetcher(ctx context.Context) prevTxFunc {
	return func(txid string) (*wire.MsgTx, error) {
		rawHex, err := p.client.TxHex(ctx, txid)
		if err != nil {
			return nil, err
		}
		return decodeTxWithID(txid, rawHex)
	}
}

// decodeTxWithID decodes rawHex and refuses it unless it hashes to txid.
func decodeTxWithID(txid, rawHex string) (*wire.MsgTx, error) {
	b, err := hex.DecodeString(strings.TrimSpace(rawHex))
	if err != nil {
		return nil, fmt.Errorf("decode tx hex %s: %w", txid, err)
	}
	var tx wire.MsgTx
	if err := tx.Deserialize(bytes.NewReader(b)); err != nil {
		return nil, fmt.Errorf("deserialize tx %s: %w", txid, err)
	}
	if got := tx.TxHash().String(); !strings.EqualFold(got, txid) {
		return nil, fmt.Errorf("server answered tx %s with tx %s", txid, got)
	}
	return &tx, nil
}

// verifiedTx returns the server's JSON for txid after it checks that JSON
// against the raw transaction, which itself must hash to txid.
func (p *ElectrumBackend) verifiedTx(ctx context.Context, txid string) (EsploraTx, error) {
	tx, err := p.client.Tx(ctx, txid)
	if err != nil {
		return EsploraTx{}, err
	}
	rawHex, err := p.client.TxHex(ctx, txid)
	if err != nil {
		return EsploraTx{}, err
	}
	msg, err := decodeTxWithID(txid, rawHex)
	if err != nil {
		return EsploraTx{}, err
	}
	if err := txJSONMatchesRaw(tx, msg, p.params()); err != nil {
		return EsploraTx{}, fmt.Errorf("server tx %s: %w", txid, err)
	}
	return tx, nil
}

func txJSONMatchesRaw(tx EsploraTx, msg *wire.MsgTx, net *chaincfg.Params) error {
	if !strings.EqualFold(tx.TxID, msg.TxHash().String()) {
		return fmt.Errorf("json names tx %s", tx.TxID)
	}
	if uint32(tx.Locktime) != msg.LockTime {
		return errors.New("json locktime differs from the raw tx")
	}
	if len(tx.Vin) != len(msg.TxIn) {
		return errors.New("json input count differs from the raw tx")
	}
	for i, vin := range tx.Vin {
		op := msg.TxIn[i].PreviousOutPoint
		if !strings.EqualFold(vin.TxID, op.Hash.String()) || vin.Vout < 0 || uint32(vin.Vout) != op.Index {
			return fmt.Errorf("json input %d differs from the raw tx", i)
		}
	}
	if len(tx.Vout) != len(msg.TxOut) {
		return errors.New("json output count differs from the raw tx")
	}
	for i, vout := range tx.Vout {
		out := msg.TxOut[i]
		if vout.Value != out.Value || !strings.EqualFold(vout.ScriptPubKey, hex.EncodeToString(out.PkScript)) {
			return fmt.Errorf("json output %d differs from the raw tx", i)
		}
		if vout.ScriptPubKeyAddress != "" && vout.ScriptPubKeyAddress != scriptAddress(out.PkScript, net) {
			return fmt.Errorf("json output %d address differs from the raw tx", i)
		}
	}
	return nil
}

func (p *ElectrumBackend) SignTransaction(ctx context.Context, walletID, rawHex string) (*SignRawTransactionResult, error) {
	net := p.params()
	scan, err := p.scanWallet(ctx, walletID)
	if err != nil {
		return nil, err
	}
	raw, err := hex.DecodeString(rawHex)
	if err != nil {
		return nil, fmt.Errorf("decode tx hex: %w", err)
	}
	var tx wire.MsgTx
	if err := tx.Deserialize(bytes.NewReader(raw)); err != nil {
		return nil, fmt.Errorf("deserialize tx: %w", err)
	}
	fetchPrev := p.prevTxFetcher(ctx)
	prevOuts := make(map[wire.OutPoint]PrevOut, len(tx.TxIn))
	for _, in := range tx.TxIn {
		prevTxID := in.PreviousOutPoint.Hash.String()
		prevTx, err := fetchPrev(prevTxID)
		if err != nil {
			return nil, fmt.Errorf("fetch prevout %s: %w", prevTxID, err)
		}
		idx := int(in.PreviousOutPoint.Index)
		if idx >= len(prevTx.TxOut) {
			return nil, fmt.Errorf("prevout %s:%d out of range", prevTxID, idx)
		}
		out := prevTx.TxOut[idx]
		prevOuts[in.PreviousOutPoint] = PrevOut{Address: scriptAddress(out.PkScript, net), AmountSats: out.Value}
	}
	return SignTransactionLocal(rawHex, prevOuts, scan.keys, net)
}

// PreviewBumpFee reports what a replacement of req.TxID costs, and which output
// pays for it. A transaction it cannot replace comes back with a Reason and no
// Plan, so the caller can tell the user why.
func (p *ElectrumBackend) PreviewBumpFee(ctx context.Context, walletID string, req BumpFeeRequest) (*BumpFeePreview, error) {
	if err := p.requireElectrum(walletID); err != nil {
		return nil, err
	}
	scan, err := p.scanWallet(ctx, walletID)
	if err != nil {
		return nil, err
	}
	tx, err := p.verifiedTx(ctx, req.TxID)
	if err != nil {
		return nil, err
	}
	return p.previewBumpFee(ctx, p.svc.GetWalletByID(walletID), scan, tx, req)
}

func (p *ElectrumBackend) previewBumpFee(ctx context.Context, w *WalletData, scan *electrumScan, tx EsploraTx, req BumpFeeRequest) (*BumpFeePreview, error) {
	net := p.params()
	if tx.Status.Confirmed {
		return nil, connect.Errorf(connect.CodeFailedPrecondition, "transaction %s is confirmed", tx.TxID)
	}
	if tx.Weight <= 0 {
		return nil, fmt.Errorf("transaction %s reports no weight", tx.TxID)
	}
	vsize := int64(math.Ceil(float64(tx.Weight) / 4))

	outputs := make([]BumpFeeOutput, 0, len(tx.Vout))
	for i, vout := range tx.Vout {
		out := BumpFeeOutput{Vout: i, AmountSats: vout.Value, Address: vout.ScriptPubKeyAddress}
		if sa, owned := scan.byAddr[vout.ScriptPubKeyAddress]; owned {
			out.IsMine = true
			out.IsChange = sa.change
		}
		if out.Address != "" {
			kind := addressKind(out.Address, net)
			out.DustSats = dustThreshold(kind)
			out.VsizeBytes = int64(outputVsizeForKind(kind))
		}
		outputs = append(outputs, out)
	}

	// No estimate leaves the suggestion empty: the preview still reports what
	// the user needs to name a rate or to pay a child instead.
	var suggested int64
	estimate, estimateErr := p.FeeRateForTarget(ctx, electrumBumpFeeTarget)
	if estimateErr == nil {
		suggested = max(int64(math.Ceil(estimate)), minBumpFeeRate(tx.Fee, vsize, len(tx.Vin)))
	}
	preview := &BumpFeePreview{
		InputCount:    len(tx.Vin),
		VsizeVBytes:   vsize,
		OldFeeSats:    tx.Fee,
		OldFeeRate:    float64(tx.Fee) / float64(vsize),
		SuggestedRate: suggested,
		Outputs:       outputs,
		ChildReason:   w.cannotSign(signChild),
	}

	if reason := w.cannotSign(signReplacement); reason != "" {
		preview.Reason = reason
		return preview, nil
	}
	spenders, err := p.unconfirmedSpenders(ctx, tx)
	if err != nil {
		return nil, err
	}
	if len(spenders) > 0 {
		spent := map[int]bool{}
		for _, child := range spenders {
			for _, in := range child.Vin {
				if in.TxID == tx.TxID {
					spent[in.Vout] = true
				}
			}
		}
		for i := range preview.Outputs {
			preview.Outputs[i].Spent = preview.Outputs[i].IsMine && spent[preview.Outputs[i].Vout]
		}
		preview.HasChild = true
		preview.Reason = childReason(preview.Outputs)
		return preview, nil
	}
	for _, vin := range tx.Vin {
		if vin.Prevout == nil || !scan.owns(vin.Prevout.ScriptPubKeyAddress) {
			preview.Reason = fmt.Sprintf("this wallet signs none of input %s:%d, so it cannot build a replacement", vin.TxID, vin.Vout)
			return preview, nil
		}
	}

	preview.CanReplace = true

	rate := req.NewFeeRate
	if rate <= 0 {
		if suggested == 0 {
			preview.Reason = fmt.Sprintf("no fee estimate for %d blocks: %v", electrumBumpFeeTarget, estimateErr)
			return preview, nil
		}
		rate = suggested
	}
	target, err := pickBumpFeeOutput(outputs, req.FeeFromVout)
	if err != nil {
		preview.Reason = err.Error()
		return preview, nil
	}
	var chain map[string]unconfirmedTx
	if scanHoldsUnconfirmedParentOf(scan, tx) {
		if chain, err = p.unconfirmedChain(ctx, tx.TxID); err != nil {
			return nil, err
		}
	}
	plan, err := planBumpFee(bumpFeeTx{
		TxID:        tx.TxID,
		OldFeeSats:  tx.Fee,
		VsizeBytes:  vsize,
		InputCount:  len(tx.Vin),
		OutputCount: len(tx.Vout),
		Chain:       chain,
	}, rate, target)
	if err != nil {
		preview.Reason = err.Error()
		return preview, nil
	}
	preview.Plan = &plan
	return preview, nil
}

// BumpFee replaces req.TxID with a transaction that spends the same inputs and
// pays the same recipients, but pays a higher fee out of one output. Every
// signature of the original dies with the changed output, so the replacement is
// built and signed from the start.
func (p *ElectrumBackend) BumpFee(ctx context.Context, walletID string, req BumpFeeRequest) (*BumpFeeResult, error) {
	if err := p.requireElectrum(walletID); err != nil {
		return nil, err
	}
	scan, err := p.scanWallet(ctx, walletID)
	if err != nil {
		return nil, err
	}
	if scan.watchOnly {
		return nil, connect.NewError(connect.CodeFailedPrecondition, "watch-only electrum wallet cannot sign or send")
	}
	tx, err := p.verifiedTx(ctx, req.TxID)
	if err != nil {
		return nil, err
	}
	preview, err := p.previewBumpFee(ctx, p.svc.GetWalletByID(walletID), scan, tx, req)
	if err != nil {
		return nil, err
	}
	if preview.Plan == nil {
		return nil, connect.NewError(connect.CodeFailedPrecondition, preview.Reason)
	}
	plan := *preview.Plan

	net := p.params()
	psbtInputs := make([]psbtInput, 0, len(tx.Vin))
	spent := make([]electrumUTXO, 0, len(tx.Vin))
	for _, vin := range tx.Vin {
		sa, ok := scan.byAddr[vin.Prevout.ScriptPubKeyAddress]
		if !ok {
			return nil, fmt.Errorf("no derivation info for input address %s", vin.Prevout.ScriptPubKeyAddress)
		}
		h, err := chainhash.NewHashFromStr(vin.TxID)
		if err != nil {
			return nil, fmt.Errorf("parse input txid %q: %w", vin.TxID, err)
		}
		psbtInputs = append(psbtInputs, psbtInput{
			outpoint: wire.OutPoint{Hash: *h, Index: uint32(vin.Vout)},
			amount:   vin.Prevout.Value,
			addr:     sa,
		})
		spent = append(spent, electrumUTXO{
			txid:       vin.TxID,
			vout:       vin.Vout,
			address:    sa.address,
			amountSats: vin.Prevout.Value,
		})
	}

	// The replaced transaction dies with its own outputs. The cached scan holds
	// them as spendable, so they leave the cache with it.
	var evicted []electrumUTXO
	for i, vout := range tx.Vout {
		if !scan.owns(vout.ScriptPubKeyAddress) {
			continue
		}
		evicted = append(evicted, electrumUTXO{
			txid:       tx.TxID,
			vout:       i,
			address:    vout.ScriptPubKeyAddress,
			amountSats: vout.Value,
		})
	}

	effect := &spendEffect{spent: spent, evicted: evicted, replaces: true, replacedTxID: tx.TxID}
	outputs := make([]TxOutSpec, 0, len(tx.Vout))
	for i, vout := range tx.Vout {
		amount := vout.Value
		if i == plan.FeeFromVout {
			if plan.OutputRemoved {
				continue
			}
			amount = plan.AmountAfter
		}
		spec := TxOutSpec{AmountBTC: float64(amount) / 1e8, AmountSats: amount}
		if vout.ScriptPubKeyAddress == "" {
			spec.RawScriptHex = vout.ScriptPubKey
			outputs = append(outputs, spec)
			continue
		}
		spec.Address = vout.ScriptPubKeyAddress
		if sa, owned := scan.byAddr[vout.ScriptPubKeyAddress]; owned {
			spec = spec.describeOwned(sa)
			// Every output this wallet owns goes back into the cache, not only
			// the change one: a consolidation pays itself on the receive branch.
			effect.credited = append(effect.credited, walletCredit{addr: sa, sats: amount, vout: len(outputs)})
		}
		outputs = append(outputs, spec)
	}

	packet, err := buildPSBT(psbtInputs, outputs, net, p.prevTxFetcher(ctx))
	if err != nil {
		return nil, err
	}
	// The replacement keeps the locktime of the transaction it replaces, so an
	// eCash send keeps its replay stamp.
	packet.UnsignedTx.LockTime = uint32(tx.Locktime)

	newTxID, err := p.signAndBroadcast(ctx, walletID, packet, psbtInputs, effect, false)
	if err != nil {
		return nil, err
	}
	return &BumpFeeResult{NewTxID: newTxID, Plan: plan}, nil
}

// PreviewCancel reports what a cancel of txid returns to the wallet.
func (p *ElectrumBackend) PreviewCancel(ctx context.Context, walletID, txid string) (*CancelPreview, error) {
	if err := p.requireElectrum(walletID); err != nil {
		return nil, err
	}
	scan, err := p.scanWallet(ctx, walletID)
	if err != nil {
		return nil, err
	}
	return p.previewCancel(ctx, walletID, scan, txid)
}

// CancelTransaction replaces txid with a transaction that pays the wallet's
// own inputs of it back to the wallet.
func (p *ElectrumBackend) CancelTransaction(ctx context.Context, walletID, txid string, maxFeeSats int64) (*CancelResult, error) {
	if err := p.requireElectrum(walletID); err != nil {
		return nil, err
	}
	scan, err := p.scanWallet(ctx, walletID)
	if err != nil {
		return nil, err
	}
	preview, err := p.previewCancel(ctx, walletID, scan, txid)
	if err != nil {
		return nil, err
	}
	if err := preview.allows(maxFeeSats); err != nil {
		return nil, err
	}
	newTxID, err := p.Send(ctx, walletID, cancelSend(*preview.Plan))
	if err != nil {
		return nil, err
	}
	return &CancelResult{NewTxID: newTxID, Plan: *preview.Plan}, nil
}

func (p *ElectrumBackend) previewCancel(ctx context.Context, walletID string, scan *electrumScan, txid string) (*CancelPreview, error) {
	tx, err := p.client.Tx(ctx, txid)
	if err != nil {
		return nil, err
	}
	if tx.Status.Confirmed {
		return nil, connect.Errorf(connect.CodeFailedPrecondition, "transaction %s is confirmed", txid)
	}
	if tx.Weight <= 0 {
		return nil, fmt.Errorf("transaction %s reports no weight", txid)
	}
	w := p.svc.GetWalletByID(walletID)
	if w == nil {
		return nil, fmt.Errorf("wallet %s not found", walletID)
	}
	if reason := w.cannotSign(signCancel); reason != "" {
		return &CancelPreview{Reason: reason}, nil
	}
	d, err := p.walletDescriptor(w)
	if err != nil {
		return nil, err
	}

	var own []RequiredInput
	for _, vin := range tx.Vin {
		if vin.Prevout == nil || !scan.owns(vin.Prevout.ScriptPubKeyAddress) {
			continue
		}
		own = append(own, RequiredInput{TxID: vin.TxID, Vout: vin.Vout, AmountSats: vin.Prevout.Value})
	}

	spenders, err := p.unconfirmedSpenders(ctx, tx)
	if err != nil {
		return nil, err
	}
	evictedSats := tx.Fee
	var descendants []CancelledTx
	for _, child := range spenders {
		evictedSats += child.Fee
		ownIn, ownOut := walletFlow(child, scan)
		inWallet := ownIn > 0 || ownOut > 0
		descendants = append(descendants, CancelledTx{TxID: child.TxID, InWallet: inWallet, NetSats: ownOut - ownIn})
	}

	var rate int64
	// No estimate leaves the BIP125 floor to price the cancel.
	if estimate, err := p.FeeRateForTarget(ctx, electrumBumpFeeTarget); err == nil {
		rate = int64(math.Ceil(estimate))
	}
	plan, reason := planCancel(cancelTx{
		VsizeVBytes:          int64(math.Ceil(float64(tx.Weight) / 4)),
		OwnInputs:            own,
		EvictedFeeSats:       evictedSats,
		InputVsize:           int64(walletInputVsize(d)),
		IncrementalSatPerKvB: electrumIncrementalSatPerKvB,
		RateSatPerVB:         rate,
		ChangeKind:           d.Kind,
		Descendants:          descendants,
	})
	return &CancelPreview{Plan: plan, Reason: reason}, nil
}

// PreviewCpfp prices the child of req without a broadcast.
func (p *ElectrumBackend) PreviewCpfp(ctx context.Context, walletID string, req CpfpRequest) (*CpfpPreview, error) {
	if err := p.requireElectrum(walletID); err != nil {
		return nil, err
	}
	scan, err := p.scanWallet(ctx, walletID)
	if err != nil {
		return nil, err
	}
	preview, _, err := p.previewCpfp(ctx, walletID, scan, req)
	return preview, err
}

func (p *ElectrumBackend) previewCpfp(ctx context.Context, walletID string, scan *electrumScan, req CpfpRequest) (*CpfpPreview, electrumUTXO, error) {
	if req.TargetRate < 0 {
		return nil, electrumUTXO{}, connect.NewError(connect.CodeInvalidArgument, "target fee rate must be positive")
	}
	var outs []cpfpOutput
	for _, u := range p.spendableUTXOs(scan) {
		if u.txid == req.ParentTxID {
			outs = append(outs, cpfpOutput{Vout: u.vout, ValueSats: u.amountSats, Address: u.address, Confirmed: u.confirmed})
		}
	}
	out, err := pickCpfpOutput(req, outs)
	if err != nil {
		return nil, electrumUTXO{}, err
	}
	req.ParentVout = out.Vout
	if err := p.svc.checkCpfpParent(ctx, walletID, req); err != nil {
		return nil, electrumUTXO{}, err
	}

	chain, err := p.unconfirmedChain(ctx, req.ParentTxID)
	if err != nil {
		return nil, electrumUTXO{}, err
	}

	w := p.svc.GetWalletByID(walletID)
	if w == nil {
		return nil, electrumUTXO{}, fmt.Errorf("wallet %s not found", walletID)
	}
	d, err := p.walletDescriptor(w)
	if err != nil {
		return nil, electrumUTXO{}, err
	}
	// A BIP47 watch key has no hdPath and spends as P2PKH.
	inVsize := func(address string) int {
		if a, ok := scan.byAddr[address]; ok && a.hdPath == "" {
			return inputVsize(ScriptLegacy)
		}
		return walletInputVsize(d)
	}
	preview := &CpfpPreview{
		ParentVout:      out.Vout,
		ParentValueSats: out.ValueSats,
		ChildVsize:      int64(11 + inVsize(out.Address) + outputVsizeForKind(d.Kind)),
		TargetRate:      req.TargetRate,
	}
	immature, err := p.immatureCoinbase(ctx, scan)
	if err != nil {
		return nil, electrumUTXO{}, err
	}
	pool, err := p.dropFrozenCoins(ctx, walletID, lo.Filter(p.spendableUTXOs(scan), func(u electrumUTXO, _ int) bool {
		return u.confirmed && u.txid != req.ParentTxID && !immature[fmt.Sprintf("%s:%d", u.txid, u.vout)]
	}))
	if err != nil {
		return nil, electrumUTXO{}, err
	}
	extra := CpfpCoins{
		OutputDustSats: dustThreshold(d.Kind),
		Coins: lo.Map(pool, func(u electrumUTXO, _ int) CpfpCoin {
			return CpfpCoin{
				Outpoint:   Outpoint{TxID: u.txid, Vout: u.vout, Confirmed: true},
				ValueSats:  u.amountSats,
				InputVsize: int64(inVsize(u.address)),
			}
		}),
	}
	estimate, estimateErr := p.FeeRateForTarget(ctx, electrumBumpFeeTarget)
	planCpfp(preview, req.ParentTxID, chain, estimate, estimateErr == nil, extra)
	if reason := w.cannotSign(signChild); reason != "" {
		preview.Reason = reason
	}
	utxo := electrumUTXO{txid: req.ParentTxID, vout: out.Vout, address: out.Address, amountSats: out.ValueSats}
	return preview, utxo, nil
}

// unconfirmedChain reads parent and each unconfirmed ancestor of it.
func (p *ElectrumBackend) unconfirmedChain(ctx context.Context, parent string) (map[string]unconfirmedTx, error) {
	chain := map[string]unconfirmedTx{}
	confirmed := map[string]bool{}
	queue := []string{parent}
	for len(queue) > 0 {
		txid := queue[0]
		queue = queue[1:]
		if _, ok := chain[txid]; ok {
			continue
		}
		if len(chain) >= maxCpfpAncestors {
			return nil, connect.Errorf(connect.CodeFailedPrecondition,
				"%s waits on more than %d unconfirmed transactions", parent, maxCpfpAncestors)
		}
		tx, err := p.client.Tx(ctx, txid)
		if err != nil {
			return nil, fmt.Errorf("fetch unconfirmed tx %s: %w", txid, err)
		}
		node := unconfirmedTx{FeeSats: tx.Fee, Vsize: int64(math.Ceil(float64(tx.Weight) / 4))}
		for _, in := range tx.Vin {
			if in.IsCoinbase || confirmed[in.TxID] {
				continue
			}
			if _, ok := chain[in.TxID]; !ok {
				// A lone Electrum tx fetch carries no height, so the address history decides.
				status, err := p.TxStatus(ctx, in.TxID)
				if err != nil {
					return nil, fmt.Errorf("read the status of input tx %s: %w", in.TxID, err)
				}
				if status.Confirmed {
					confirmed[in.TxID] = true
					continue
				}
			}
			if !lo.Contains(node.Parents, in.TxID) {
				node.Parents = append(node.Parents, in.TxID)
				queue = append(queue, in.TxID)
			}
		}
		chain[txid] = node
	}
	return chain, nil
}

// CreateCpfp builds a child transaction that spends an unconfirmed wallet UTXO
// back to a fresh wallet address, with a fee chosen so the child and the
// unconfirmed chain under it reach req.TargetRate.
func (p *ElectrumBackend) CreateCpfp(ctx context.Context, walletID string, req CpfpRequest) (string, error) {
	if err := p.requireElectrum(walletID); err != nil {
		return "", err
	}
	if req.TargetRate <= 0 {
		return "", connect.NewError(connect.CodeInvalidArgument, "target fee rate must be positive")
	}

	scan, err := p.scanWallet(ctx, walletID)
	if err != nil {
		return "", err
	}
	if scan.watchOnly {
		return "", errors.New("watch-only electrum wallet cannot sign or send")
	}
	preview, parentUTXO, err := p.previewCpfp(ctx, walletID, scan, req)
	if err != nil {
		return "", err
	}
	if preview.Reason != "" {
		return "", connect.NewError(connect.CodeInvalidArgument, preview.Reason)
	}

	// The child pays the wallet back on the change branch, so a later fee bump
	// of the child takes the fee from that output.
	w := p.svc.GetWalletByID(walletID)
	childAddr, err := p.nextUnusedAddrFromScan(walletID, scan, w.scriptKind(), true, 0)
	if err != nil {
		return "", fmt.Errorf("derive child address: %w", err)
	}

	inputs := []RequiredInput{{TxID: parentUTXO.txid, Vout: parentUTXO.vout, AmountSats: parentUTXO.amountSats}}
	if coin := preview.AddedCoin; coin != nil {
		inputs = append(inputs, RequiredInput{TxID: coin.Outpoint.TxID, Vout: coin.Outpoint.Vout, AmountSats: coin.ValueSats})
	}
	req2 := SendRequest{
		DestinationsSats:      map[string]int64{childAddr.address: preview.AmountBackSats + preview.ChildFeeSats},
		FixedFeeSats:          preview.ChildFeeSats,
		SubtractFeeFromAmount: true,
		RequiredInputs:        inputs,
	}
	packet, psbtInputs, effect, err := p.buildSendPSBT(ctx, walletID, scan, req2)
	if err != nil {
		return "", err
	}
	return p.signAndBroadcast(ctx, walletID, packet, psbtInputs, effect, false)
}

func (p *ElectrumBackend) Chain() ChainSource {
	return esploraChain{client: p.client}
}

// TxStatus reads the chain status of txid from the history of an address it
// touches. Electrum reports the status of a lone transaction from a cache that
// lags a new block.
func (p *ElectrumBackend) TxStatus(ctx context.Context, txid string) (EsploraStatus, error) {
	tx, err := p.client.Tx(ctx, txid)
	if err != nil {
		return EsploraStatus{}, err
	}
	var addresses []string
	for _, out := range tx.Vout {
		addresses = append(addresses, out.ScriptPubKeyAddress)
	}
	for _, in := range tx.Vin {
		if in.Prevout != nil {
			addresses = append(addresses, in.Prevout.ScriptPubKeyAddress)
		}
	}
	address, ok := lo.Find(addresses, func(a string) bool { return a != "" })
	if !ok {
		return EsploraStatus{}, fmt.Errorf("transaction %s touches no address", txid)
	}
	history, err := p.client.AddressTxs(ctx, address)
	if err != nil {
		return EsploraStatus{}, err
	}
	for _, h := range history {
		if h.TxID == txid {
			return h.Status, nil
		}
	}
	return EsploraStatus{}, fmt.Errorf("the history of %s names no transaction %s", address, txid)
}

// ServerURL returns the wallet's current primary Esplora endpoint, or "" when
// the backend's client does not expose one.
func (p *ElectrumBackend) ServerURL() string {
	sw, ok := p.client.(SwappableChainSource)
	if !ok {
		return ""
	}
	roots := sw.BaseURLs()
	if len(roots) == 0 {
		return ""
	}
	return roots[0]
}

// SetServerURL points the wallet at a different Esplora endpoint at runtime. The
// switch is validated before it commits: the new endpoint must be a well-formed
// http/https URL and must answer a tip-height probe. On any failure the previous
// endpoint is restored and an error is returned, so the wallet is never left
// disconnected. On success the new tip height is returned and the choice is
// persisted. Swapping only the client's URL list is safe with in-flight reads:
// requests that already captured the old list finish against it, new ones use
// the new endpoint.
func (p *ElectrumBackend) SetServerURL(ctx context.Context, url string) (int, error) {
	sw, ok := p.client.(SwappableChainSource)
	if !ok {
		return 0, connect.NewError(connect.CodeUnimplemented, "this wallet's backend does not support switching servers")
	}
	normalized, err := normalizeEsploraURL(url)
	if err != nil {
		return 0, connect.NewError(connect.CodeInvalidArgument, err.Error()).WithCause(err)
	}

	prev := sw.BaseURLs()
	sw.SetBaseURLs([]string{normalized})

	tip, err := sw.TipHeight(ctx)
	if err != nil {
		sw.SetBaseURLs(prev)
		return 0, connect.NewError(connect.CodeUnavailable, fmt.Errorf("server %s unreachable, kept previous server: %w", normalized, err).Error())
	}

	// The new endpoint serves a different chain view, so every cached scan is
	// stale. Drop them so reads re-walk against the new server.
	p.dropScanCaches()

	return tip, nil
}

// TorConfig reports whether the wallet routes chain connections through a SOCKS5
// proxy and the proxy address, or (false, "") when the backend can't proxy.
func (p *ElectrumBackend) TorConfig() (bool, string) {
	sw, ok := p.client.(SwappableChainSource)
	if !ok {
		return false, ""
	}
	return sw.ProxyConfig()
}

// SetTorConfig routes (or stops routing) the wallet's chain connections through a
// SOCKS5 proxy. When enabling, proxyAddr must be a valid host:port and is probed
// with a tip-height request before committing; on any failure the previous proxy
// config is restored and an error returned, so the wallet is never left
// disconnected. On success the new tip height is returned and cached scans are
// dropped (the new route may reach a different server view).
func (p *ElectrumBackend) SetTorConfig(ctx context.Context, enabled bool, proxyAddr string) (int, error) {
	sw, ok := p.client.(SwappableChainSource)
	if !ok {
		return 0, connect.NewError(connect.CodeUnimplemented, "this wallet's backend does not support tor routing")
	}
	if enabled {
		normalized, err := normalizeProxyAddr(proxyAddr)
		if err != nil {
			return 0, connect.NewError(connect.CodeInvalidArgument, err.Error()).WithCause(err)
		}
		proxyAddr = normalized
	}

	prevEnabled, prevProxy := sw.ProxyConfig()
	if err := sw.SetProxy(enabled, proxyAddr); err != nil {
		return 0, connect.NewError(connect.CodeInvalidArgument, err.Error()).WithCause(err)
	}

	tip, err := sw.TipHeight(ctx)
	if err != nil {
		_ = sw.SetProxy(prevEnabled, prevProxy)
		return 0, connect.NewError(connect.CodeUnavailable, fmt.Errorf("proxy %s unreachable, kept previous tor config: %w", proxyAddr, err).Error())
	}

	for _, fn := range p.proxyChange {
		if err := fn(enabled, proxyAddr); err != nil {
			_ = sw.SetProxy(prevEnabled, prevProxy)
			return 0, connect.NewError(connect.CodeInvalidArgument, fmt.Errorf("apply tor config to side client: %w", err).Error())
		}
	}

	p.dropScanCaches()

	return tip, nil
}

// OnProxyChange registers a callback that runs on every successful Tor config
// change. Call before the server accepts requests.
func (p *ElectrumBackend) OnProxyChange(fn func(enabled bool, proxyAddr string) error) {
	p.proxyChange = append(p.proxyChange, fn)
}

// normalizeProxyAddr validates a SOCKS5 proxy address of the form host:port.
func normalizeProxyAddr(raw string) (string, error) {
	trimmed := strings.TrimSpace(raw)
	if trimmed == "" {
		return "", errors.New("proxy address is required when tor is enabled")
	}
	host, port, err := net.SplitHostPort(trimmed)
	if err != nil {
		return "", fmt.Errorf("proxy address must be host:port: %w", err)
	}
	if host == "" {
		return "", errors.New("proxy address must include a host")
	}
	if n, err := strconv.Atoi(port); err != nil || n < 1 || n > 65535 {
		return "", fmt.Errorf("proxy port must be 1-65535, got %q", port)
	}
	return trimmed, nil
}

// normalizeEsploraURL validates a user-supplied chain-source endpoint and
// returns it trimmed of a trailing slash. It must be an absolute URL with a
// host, either an Esplora REST API (http/https) or an Electrum-protocol server
// (ssl/tcp), which is what a network's Fulcrum backend publishes.
func normalizeEsploraURL(raw string) (string, error) {
	trimmed := strings.TrimSpace(raw)
	if trimmed == "" {
		return "", errors.New("server URL is required")
	}
	u, err := neturl.Parse(trimmed)
	if err != nil {
		return "", fmt.Errorf("invalid server URL: %w", err)
	}
	switch u.Scheme {
	case "http", "https", "ssl", "tcp":
	default:
		return "", fmt.Errorf("server URL must be http, https, ssl or tcp, got %q", u.Scheme)
	}
	if u.Host == "" {
		return "", errors.New("server URL must include a host")
	}
	return strings.TrimRight(trimmed, "/"), nil
}

// esploraChain adapts a ChainDataSource to the wallet-agnostic ChainSource.
type esploraChain struct {
	client ChainDataSource
}

func (c esploraChain) GetRawTransaction(ctx context.Context, txid string) (*RawTransaction, error) {
	tx, err := c.client.Tx(ctx, txid)
	if err != nil {
		return nil, esploraTxError(err, txid)
	}
	rawHex, err := c.client.TxHex(ctx, txid)
	if err != nil {
		return nil, esploraTxError(err, txid)
	}
	tip, err := c.client.TipHeight(ctx)
	if err != nil {
		return nil, err
	}
	return esploraTxToRaw(tx, rawHex, tip), nil
}

func (c esploraChain) Broadcast(ctx context.Context, rawHex string) (string, error) {
	return c.client.Broadcast(ctx, rawHex)
}

// outspendSource is the part of Esplora that names a spender. ElectrumClient
// satisfies ChainDataSource but not this: its protocol has no such call.
// esploraTxError turns a 404 into ErrTxNotFound. A rate limit, a timeout or a
// malformed body stays what it was: those prove nothing about the transaction.
func esploraTxError(err error, txid string) error {
	if allNotFound(err) {
		return fmt.Errorf("%w: %s", ErrTxNotFound, txid)
	}
	return err
}

// allNotFound reports whether every source that answered said the chain holds
// no such transaction. A fallback joins the errors of each source, so one such
// answer beside a Fulcrum timeout proves nothing: that server may still hold
// it. This is the one place that reads a per-source failure as proof.
func allNotFound(err error) bool {
	joined, ok := err.(interface{ Unwrap() []error })
	if !ok {
		var electrum *electrumError
		if errors.As(err, &electrum) {
			return electrum.missingTx()
		}
		return isNotFound(err)
	}
	parts := joined.Unwrap()
	if len(parts) == 0 {
		return false
	}
	for _, part := range parts {
		if !allNotFound(part) {
			return false
		}
	}
	return true
}

type outspendSource interface {
	Outspend(ctx context.Context, txid string, vout int) (EsploraOutspend, bool, error)
}

func (c esploraChain) SpenderOf(ctx context.Context, txid string, vout int) (string, bool, error) {
	source, ok := c.client.(outspendSource)
	if !ok {
		return "", false, ErrSpenderUnknown
	}
	spend, held, err := source.Outspend(ctx, txid, vout)
	if err != nil {
		return "", false, err
	}
	// No server holds the funding transaction, so "unspent" would be a guess.
	if !held {
		return "", false, ErrSpenderUnknown
	}
	if !spend.Spent {
		return "", false, nil
	}
	return spend.Txid, true, nil
}

func (c esploraChain) TipHeight(ctx context.Context) (int, error) {
	return c.client.TipHeight(ctx)
}

// ============================================================================
// Derivation + scanning
// ============================================================================

// walletDescriptor builds the parsed output descriptor for a wallet's primary
// script kind — the kind used for change and fee sizing.
func (p *ElectrumBackend) walletDescriptor(w *WalletData) (*Descriptor, error) {
	return p.walletDescriptorFor(w, w.scriptKind())
}

// walletDescriptorFor builds the descriptor for one of a wallet's script kinds.
func (p *ElectrumBackend) walletDescriptorFor(w *WalletData, kind ScriptKind) (*Descriptor, error) {
	p.warnNoOrigin(w)
	return DescriptorFor(w, kind, p.params())
}

// multisigSigningDescriptorFor builds the multisig descriptor that signs with
// the held cosigners, or with the one cosigner onlyXpub names.
func (p *ElectrumBackend) multisigSigningDescriptorFor(w *WalletData, onlyXpub string) (*Descriptor, error) {
	p.warnNoOrigin(w)
	return multisigDescriptor(w, onlyXpub, p.params())
}

// warnNoOrigin names each multisig cosigner that has no key origin, one time
// for each wallet. A hardware signer cannot place such a key in the script it
// rebuilds, and the device reports only a bad signature.
func (p *ElectrumBackend) warnNoOrigin(w *WalletData) {
	if w.Multisig == nil {
		return
	}
	var noOrigin []string
	for _, c := range w.Multisig.Cosigners {
		if c.Fingerprint == "" {
			noOrigin = append(noOrigin, shortXpub(c.Xpub))
		}
	}
	if len(noOrigin) == 0 {
		return
	}
	if _, seen := p.warnedNoOrigin.LoadOrStore(w.ID, true); seen {
		return
	}
	p.log.Warn().
		Str("wallet", w.ID).
		Strs("cosigners", noOrigin).
		Msg("cosigner has no key origin; a hardware signer cannot rebuild this script")
}

// shortXpub names a key in a log line without printing the whole thing.
func shortXpub(xpub string) string {
	if len(xpub) <= 16 {
		return xpub
	}
	return xpub[:12] + "…" + xpub[len(xpub)-4:]
}

// deriveAddr is deriveScannedAddr on the network of the backend.
func (p *ElectrumBackend) deriveAddr(d *Descriptor, change bool, index uint32) (scannedAddr, error) {
	return deriveScannedAddr(d, change, index, p.params())
}

// deriveScannedAddr resolves one address of a descriptor, enriching it with the signing
// metadata: the private key (hot wallets), scriptPubKey, and redeem/tap material.
func deriveScannedAddr(d *Descriptor, change bool, index uint32, net *chaincfg.Params) (scannedAddr, error) {
	ds, pub, err := d.DeriveScript(change, index, net)
	if err != nil {
		return scannedAddr{}, err
	}
	derivations, err := d.derivations(change, index)
	if err != nil {
		return scannedAddr{}, err
	}
	a := scannedAddr{
		address:      ds.address.EncodeAddress(),
		pub:          pub,
		scriptPubKey: ds.scriptPubKey,
		redeem:       ds.redeemScript,
		tapInternal:  ds.tapInternal,
		kind:         d.Kind,
		change:       change,
		index:        index,
		hdPath:       descriptorHDPath(d, net, change, index),
		derivations:  derivations,
	}
	if d.Kind.isMultisig() {
		a.witnessScript = ds.witnessScript
		for _, k := range d.Keys {
			priv, ok, err := deriveChildPrivIfPossible(k.Account, chainIndex(change), index)
			if err != nil {
				return scannedAddr{}, err
			}
			if ok {
				a.multisigPrivs = append(a.multisigPrivs, priv)
			}
		}
	} else if d.Kind.isTaprootMultisig() {
		a.tapInternal = ds.tapInternal
		a.tapLeafScript = ds.tapLeafScript
		a.tapControlBlock = ds.tapControlBlock
		for _, k := range d.Keys {
			priv, ok, err := deriveChildPrivIfPossible(k.Account, chainIndex(change), index)
			if err != nil {
				return scannedAddr{}, err
			}
			if ok {
				a.multisigPrivs = append(a.multisigPrivs, priv)
			}
		}
	} else {
		priv, ok, err := deriveChildPrivIfPossible(d.Keys[0].Account, chainIndex(change), index)
		if err != nil {
			return scannedAddr{}, err
		}
		if ok {
			a.priv = priv
		}
	}
	return a, nil
}

// descriptorHDPath formats the full BIP derivation path for display, using the
// descriptor's resolved account origin so a custom account/path is reflected.
func descriptorHDPath(d *Descriptor, net *chaincfg.Params, change bool, index uint32) string {
	if path, ok := sharedOriginPath(d); ok {
		return fmt.Sprintf("m/%s/%d/%d", formatOriginPath(path), chainIndex(change), index)
	}
	if purpose, ok := d.Kind.Purpose(); ok && net != nil {
		return fmt.Sprintf("m/%d'/%d'/0'/%d/%d", purpose, net.HDCoinType, chainIndex(change), index)
	}
	return fmt.Sprintf("m/%d/%d", chainIndex(change), index)
}

// sharedOriginPath returns the origin every key derives from. Cosigners with
// differing origins have no single path, so the caller falls back.
func sharedOriginPath(d *Descriptor) ([]uint32, bool) {
	var shared []uint32
	for i, key := range d.Keys {
		_, path, ok := parseOrigin(key.Origin)
		if !ok || len(path) == 0 {
			return nil, false
		}
		if i == 0 {
			shared = path
			continue
		}
		if !slices.Equal(shared, path) {
			return nil, false
		}
	}
	return shared, len(shared) > 0
}

// formatOriginPath renders BIP32 child numbers, marking the hardened ones.
func formatOriginPath(path []uint32) string {
	parts := make([]string, len(path))
	for i, v := range path {
		if v >= hdkeychain.HardenedKeyStart {
			parts[i] = strconv.FormatUint(uint64(v-hdkeychain.HardenedKeyStart), 10) + "'"
			continue
		}
		parts[i] = strconv.FormatUint(uint64(v), 10)
	}
	return strings.Join(parts, "/")
}

func chainIndex(change bool) uint32 {
	if change {
		return 1
	}
	return 0
}

// scanWallet returns a wallet scan, served from the persisted cache on the
// first call after boot. Use it for passive reads (balance, history).
func (p *ElectrumBackend) scanWallet(ctx context.Context, walletID string) (*electrumScan, error) {
	if scan := p.cachedScan(ctx, walletID); scan != nil {
		return scan, nil
	}
	// The shared walk must not stop when the reader that started it leaves.
	key := fmt.Sprintf("%s:%d", walletID, p.chainGeneration())
	flight := p.scanFlight.DoChan(key, func() (any, error) {
		return p.scan(context.WithoutCancel(ctx), walletID, true)
	})
	select {
	case res := <-flight:
		if res.Err != nil {
			return nil, res.Err
		}
		return res.Val.(*electrumScan), nil
	case <-ctx.Done():
		return nil, ctx.Err()
	}
}

// scanForSend builds a send from the cached scan. Scripthash push subscriptions
// keep the cache current, so a send no longer needs a full live re-walk.
func (p *ElectrumBackend) scanForSend(ctx context.Context, walletID string, _ SendRequest) (*electrumScan, error) {
	return p.scanWallet(ctx, walletID)
}

func (p *ElectrumBackend) scan(ctx context.Context, walletID string, allowCache bool) (*electrumScan, error) {
	w := p.svc.GetWalletByID(walletID)
	if w == nil {
		return nil, fmt.Errorf("wallet %s not found", walletID)
	}

	if allowCache {
		// Sparrow-style: scan a wallet once, then serve from an in-memory cache
		// between blocks. A wallet's balance/history can't change without a new
		// block, so reads do a single cheap tip check instead of re-deriving the
		// whole chain over Esplora on every poll.
		if scan := p.cachedScan(ctx, walletID); scan != nil {
			return scan, nil
		}
	}

	// Serialise scans per wallet: when several readers miss the cache at once
	// (cold boot, or just after a new block), only one walks the chain; the
	// rest wait and then get the cache it just populated.
	unlock := p.lockScan(walletID)
	defer unlock()

	// Stamped before the walk: a switch part-way through leaves a scan built
	// against the outgoing chain, so its result is discarded rather than stored.
	network := p.svc.Network()
	gen := p.chainGeneration()

	if allowCache {
		if scan := p.cachedScan(ctx, walletID); scan != nil {
			return scan, nil
		}
		// Cold-boot fast path: rebuild the previous scan from disk with no network.
		if scan, ok := p.loadColdScan(network, walletID, w); ok {
			tip, hasTip := p.svc.loadSyncCheckpoint(network, walletID)
			p.cacheScanAt(gen, walletID, scan, tip, hasTip)
			// Without this the cache is served on the push TTL while nothing is
			// subscribed, so an incoming payment would wait for the re-walk.
			go p.subscribeScan(walletID, scan)
			return scan, nil
		}
	}

	scan := &electrumScan{
		byAddr: make(map[string]scannedAddr),
		keys:   make(mapKeySource),
	}

	scan.watchOnly = w.IsWatchOnly()
	chainNames := []string{"external", "change"}
	// Only stream per-address progress on a wallet's first scan this process
	// (the initial sync). Warm wallets re-scan on routine balance polls, and
	// streaming those would spin the bottom-nav "Scanning…" status forever.
	p.mu.Lock()
	initial := !p.liveScanned[walletID]
	// A refresh walks a short lookahead past the last used address. The full
	// gap returns on the first scan, on a rescan the user asked for, and every
	// electrumDeepScanEvery after that.
	deep := !allowCache || initial || time.Since(p.deepAt[walletID]) >= electrumDeepScanEvery
	if deep {
		p.deepAt[walletID] = time.Now()
	}
	prior := p.warmScan[walletID]
	spends := p.spends[walletID]
	p.mu.Unlock()
	// prior holds the wallet's last known chain data (warm cache, else the
	// on-disk scan). Addresses whose stats are unchanged copy their UTXOs and
	// transactions from it instead of re-fetching, so only what moved hits
	// the network.
	if prior == nil {
		if cold, _, ok := p.rebuildScanFromDisk(network, walletID, w); ok {
			prior = cold
		}
	}
	defer p.svc.syncReporter.publish(walletID, SyncProgress{Phase: SyncIdle, Message: "Idle"})
	if behind := p.blocksBehind(ctx, network, walletID); behind > 0 {
		p.svc.syncReporter.publish(walletID, catchupProgress(behind))
	}
	kinds, err := p.receiveKinds(w)
	if err != nil {
		return nil, err
	}
	scan.kinds = kinds
	for _, kind := range kinds {
		derivers, err := p.kindDerivers(w, kind)
		if err != nil {
			return nil, err
		}
		for i, d := range derivers {
			chain := "external"
			if i < len(chainNames) {
				chain = chainNames[i]
			}
			var issued uint32
			if i == 0 {
				if issued, err = p.svc.issuedIndex(ctx, network, walletID, kind); err != nil {
					return nil, err
				}
			}
			addrs, hitCeiling, err := p.scanChain(ctx, walletID, chain, d, prior, issued, deep, initial)
			if err != nil {
				return nil, err
			}
			if hitCeiling {
				// The walk left addresses unread, so the next one takes the full
				// gap again rather than the short lookahead.
				p.mu.Lock()
				p.deepAt[walletID] = time.Time{}
				p.mu.Unlock()
			}
			scan.addrs = append(scan.addrs, addrs...)
		}
	}

	p.mu.Lock()
	watch := append([]WatchKey(nil), p.watchKeys[walletID]...)
	p.mu.Unlock()
	for _, k := range watch {
		a, err := p.watchKeyAddr(ctx, walletID, k, prior)
		if err != nil {
			return nil, fmt.Errorf("scan bip47 watch key: %w", err)
		}
		scan.addrs = append(scan.addrs, a)
	}

	if err := p.addOwnOutputs(ctx, walletID, w, scan, prior); err != nil {
		return nil, err
	}
	p.svc.syncReporter.publish(walletID, SyncProgress{Phase: SyncDone, Message: "Up to date"})

	finalizeScan(scan)
	if gen != p.chainGeneration() {
		return nil, fmt.Errorf("network changed during scan of wallet %s", walletID)
	}
	tip, tipErr := p.client.TipHeight(ctx)
	p.mu.Lock()
	// A send broadcast during the walk is in the cache but maybe not in this
	// walk, so the walk must not replace the cache. The next read walks again.
	if folded := p.warmScan[walletID]; folded != nil && p.spends[walletID] != spends {
		p.mu.Unlock()
		return folded, nil
	}
	p.warm[walletID] = true
	p.liveScanned[walletID] = true
	p.mu.Unlock()
	p.persistScan(network, walletID, scan, tip)
	p.cacheScanAt(gen, walletID, scan, tip, tipErr == nil)
	go p.subscribeScan(walletID, scan)
	return scan, nil
}

// subscribeScan registers every scanned address's scripthash for server pushes
// and records its status, so a change refreshes only this wallet. Electrum only.
// electrumSubscriber is the push-subscription surface of an Electrum client,
// matched by interface so wrappers like NetworkChainSource keep live sync.
type electrumSubscriber interface {
	SubscribeHeaders(ctx context.Context) (int, error)
	ScriptHash(address string) (string, error)
	Subscribe(ctx context.Context, scriptHash string) (string, error)
	Notifications() <-chan ElectrumNotification
}

// startNotificationConsumer relays pushes from the active client, re-binding
// when it changes: a non-subscribing client offers no channel to consume.
func (p *ElectrumBackend) startNotificationConsumer(ec electrumSubscriber) {
	ch := ec.Notifications()
	if ch == nil {
		return
	}
	p.subMu.Lock()
	defer p.subMu.Unlock()
	if p.consumerCh == ch {
		return
	}
	p.consumerCh = ch
	go p.consumeNotifications(ch)
}

func (p *ElectrumBackend) subscribeScan(walletID string, scan *electrumScan) {
	ec, ok := p.client.(electrumSubscriber)
	if !ok {
		return
	}
	p.startNotificationConsumer(ec)
	ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()
	_, _ = ec.SubscribeHeaders(ctx)
	for _, a := range scan.addrs {
		p.statusFor(ctx, walletID, a.address)
	}
}

// statusFor returns the server's scripthash status for an address, subscribing
// on first sight so later reads are answered from push-maintained state.
func (p *ElectrumBackend) statusFor(ctx context.Context, walletID, address string) (string, bool) {
	if !p.pushCapable() {
		return "", false
	}
	ec := p.client.(electrumSubscriber)
	sh, err := ec.ScriptHash(address)
	if err != nil {
		return "", false
	}

	p.subMu.Lock()
	status, known := p.subStatus[sh]
	p.subMu.Unlock()
	if known {
		return status, true
	}

	p.startNotificationConsumer(ec)
	status, err = ec.Subscribe(ctx, sh)
	if err != nil {
		return "", false
	}
	p.subMu.Lock()
	p.shWallet[sh] = walletID
	p.subStatus[sh] = status
	p.subMu.Unlock()
	return status, true
}

// consumeNotifications turns server pushes into cache invalidation + a change
// fan-out, so incoming funds surface within ~1s instead of on a poll timer.
func (p *ElectrumBackend) consumeNotifications(ch <-chan ElectrumNotification) {
	for n := range ch {
		switch n.Kind {
		case "scripthash":
			p.subMu.Lock()
			walletID, known := p.shWallet[n.ScriptHash]
			changed := known && p.subStatus[n.ScriptHash] != n.Status
			if changed {
				p.subStatus[n.ScriptHash] = n.Status
			}
			p.subMu.Unlock()
			if changed {
				p.invalidate(walletID)
				p.svc.notifyChanged()
			}
		case "headers":
			p.svc.notifyChanged()
		case "reconnect":
			p.onElectrumReconnect()
		}
	}
}

func (p *ElectrumBackend) invalidate(walletID string) {
	p.mu.Lock()
	delete(p.warmScan, walletID)
	delete(p.tipAt, walletID)
	delete(p.scanAt, walletID)
	p.mu.Unlock()
}

// onElectrumReconnect drops all subscription state and warm caches; the next
// read re-scans and re-subscribes on the fresh socket.
func (p *ElectrumBackend) onElectrumReconnect() {
	p.dropScanCaches()
	p.svc.notifyChanged()
}

// lockScan returns the per-wallet scan mutex (creating it on first use), locked.
// Call the returned func to unlock.
func (p *ElectrumBackend) lockScan(walletID string) func() {
	p.scanMu.Lock()
	m := p.scanLocks[walletID]
	if m == nil {
		m = &sync.Mutex{}
		p.scanLocks[walletID] = m
	}
	p.scanMu.Unlock()
	m.Lock()
	return m.Unlock
}

// cachedScan returns the in-memory scan when it still reflects the current chain
// tip. Between blocks a wallet's funds can't change, so a read is served from
// cache after one cheap TipHeight call instead of a full re-walk. Returns nil
// when there is no cache or a new block has arrived (the caller re-walks once
// and refreshes the cache).
// holdsKinds reports whether a scan walked the kinds the wallet owns now. A
// legacy twin added or removed since then changes them.
func (p *ElectrumBackend) holdsKinds(walletID string, scan *electrumScan) bool {
	w := p.svc.GetWalletByID(walletID)
	if w == nil {
		return false
	}
	kinds, err := p.receiveKinds(w)
	return err == nil && slices.Equal(kinds, scan.kinds)
}

func (p *ElectrumBackend) cachedScan(ctx context.Context, walletID string) *electrumScan {
	p.mu.Lock()
	scan := p.warmScan[walletID]
	at, hasTip := p.tipAt[walletID]
	fresh := time.Since(p.scanAt[walletID]) < p.scanTTL()
	gen := p.generation
	p.mu.Unlock()
	if scan == nil {
		return nil
	}
	// TipHeight resolves the current network and can switch it, which drops the
	// caches — but not this already-checked-out scan.
	tip, err := p.client.TipHeight(ctx)
	if gen != p.chainGeneration() || !p.holdsKinds(walletID, scan) {
		return nil
	}
	if err != nil {
		return scan // network blip: serve cache rather than re-walk or fail the read
	}
	if hasTip && tip == at && fresh {
		return scan // no new block and cache still fresh → nothing changed
	}
	return nil // new block, or cache aged out: re-walk once to catch mempool activity
}

// blocksBehind reports how far a wallet's stored scan trails the chain tip, or
// 0 when it has no checkpoint or the tip is unknown.
func (p *ElectrumBackend) blocksBehind(ctx context.Context, network, walletID string) int {
	stored, ok := p.svc.loadSyncCheckpoint(network, walletID)
	if !ok {
		return 0
	}
	tip, err := p.client.TipHeight(ctx)
	if err != nil || tip <= stored {
		return 0
	}
	return tip - stored
}

// pushCapable reports real push delivery. NetworkChainSource satisfies the
// interface on every network, so only a live channel proves electrum is behind.
func (p *ElectrumBackend) pushCapable() bool {
	ec, ok := p.client.(electrumSubscriber)
	return ok && ec.Notifications() != nil
}

// scanTTL is how long a cached scan is served without a new block. Pushes
// already report mempool activity, so a subscribing client re-walks far less.
func (p *ElectrumBackend) scanTTL() time.Duration {
	if p.pushCapable() {
		return electrumPushTTL
	}
	return electrumPollTTL
}

// chainGeneration reports the current cache epoch, which changes whenever the
// network, endpoint or connection does.
func (p *ElectrumBackend) chainGeneration() uint64 {
	p.mu.Lock()
	defer p.mu.Unlock()
	return p.generation
}

// cacheScanAt stores a completed scan as the in-memory cache, tagged with the
// chain tip it reflects so cachedScan can detect staleness on the next block.
func (p *ElectrumBackend) cacheScanAt(gen uint64, walletID string, scan *electrumScan, tip int, hasTip bool) {
	p.mu.Lock()
	defer p.mu.Unlock()
	if p.generation != gen {
		return // switched mid-scan: storing this would re-cache the old chain
	}
	p.warmScan[walletID] = scan
	p.scanAt[walletID] = time.Now()
	if hasTip {
		p.tipAt[walletID] = tip
	} else {
		delete(p.tipAt, walletID) // unknown tip → force a refresh on the next read
	}
}

// loadColdScan rebuilds a wallet's scan from its persisted cache without any
// network calls, used once per process before the first live scan. ok is false
// when warm, when no cache exists, or on any derive error. On success it marks
// the wallet warm so the next read serves the cache instead of re-walking.
func (p *ElectrumBackend) loadColdScan(network, walletID string, w *WalletData) (*electrumScan, bool) {
	p.mu.Lock()
	warm := p.warm[walletID]
	p.mu.Unlock()
	if warm {
		return nil, false
	}
	scan, ps, ok := p.rebuildScanFromDisk(network, walletID, w)
	if !ok {
		return nil, false
	}
	p.mu.Lock()
	p.warm[walletID] = true
	p.lastScan[walletID], _ = json.Marshal(ps)
	p.mu.Unlock()
	p.log.Debug().Str("wallet", walletID).Int("addrs", len(scan.addrs)).Msg("electrum scan loaded from cache")
	return scan, true
}

// rebuildScanFromDisk reconstructs a wallet's scan purely from its persisted
// cache: keys and scripts are re-derived from the descriptor, stats come from
// disk, and no network call is made. It mutates no backend state, so reads that
// only need the known chain (e.g. address allocation) can use it freely. ok is
// false when no cache exists or the persisted addresses drift from derivation.
func (p *ElectrumBackend) rebuildScanFromDisk(network, walletID string, w *WalletData) (*electrumScan, *persistedScan, bool) {
	ps, ok := p.svc.loadElectrumScan(network, walletID)
	if !ok {
		return nil, nil, false
	}
	scan := &electrumScan{
		byAddr:    make(map[string]scannedAddr),
		keys:      make(mapKeySource),
		watchOnly: w.IsWatchOnly(),
	}
	kinds, err := p.receiveKinds(w)
	if err != nil {
		return nil, nil, false
	}
	scan.kinds = kinds
	descByKind := make(map[ScriptKind]*Descriptor)
	for _, pa := range ps.Addrs {
		if !lo.Contains(kinds, pa.Kind) {
			continue
		}
		d, ok := descByKind[pa.Kind]
		if !ok {
			var err error
			d, err = p.walletDescriptorFor(w, pa.Kind)
			if err != nil {
				return nil, nil, false
			}
			descByKind[pa.Kind] = d
		}
		a, err := p.deriveAddr(d, pa.Change, pa.Index)
		if err != nil || a.address != pa.Address {
			return nil, nil, false // cache drift — fall back to a live scan
		}
		a.status = pa.Status
		a.stats = pa.Stats
		a.utxos = pa.UTXOs
		a.txs = pa.Txs
		scan.addrs = append(scan.addrs, a)
	}
	for _, kind := range kinds {
		if descByKind[kind] == nil {
			return nil, nil, false
		}
	}
	finalizeScan(scan)
	return scan, ps, true
}

// finalizeScan builds the by-address and key lookups from a scan's addresses.
func finalizeScan(scan *electrumScan) {
	for _, a := range scan.addrs {
		scan.byAddr[a.address] = a
		if a.priv != nil {
			scan.keys[a.address] = a.priv
		}
	}
}

// persistScan writes the wallet's chain scan to disk, skipping the write when
// nothing changed since the last persist. BIP47 watch keys (no hdPath) are not
// part of the derivation chain and are excluded.
func (p *ElectrumBackend) persistScan(network, walletID string, scan *electrumScan, tip int) {
	ps := persistedScan{WalletID: walletID}
	ps.Addrs = lo.FilterMap(scan.addrs, func(a scannedAddr, _ int) (persistedAddr, bool) {
		if a.hdPath == "" {
			return persistedAddr{}, false
		}
		return persistedAddr{
			Kind: a.kind, Change: a.change, Index: a.index, Address: a.address,
			Status: a.status, Stats: a.stats, UTXOs: a.utxos, Txs: a.txs,
		}, true
	})
	data, err := json.Marshal(ps)
	if err != nil {
		return
	}
	p.mu.Lock()
	unchanged := bytes.Equal(p.lastScan[walletID], data)
	p.mu.Unlock()
	// A quiet wallet still advances: leaving the checkpoint behind would report
	// a forever-growing catch-up and force a re-walk on the next cold load.
	if unchanged {
		if err := p.svc.saveSyncCheckpoint(network, walletID, tip); err != nil {
			p.log.Warn().Err(err).Str("wallet", walletID).Msg("advance sync checkpoint failed")
		}
		return
	}
	if err := p.svc.saveElectrumScan(network, walletID, &ps, tip); err != nil {
		p.log.Warn().Err(err).Str("wallet", walletID).Msg("persist electrum scan failed")
		return // don't record the write as done — retry on the next scan
	}
	p.mu.Lock()
	p.lastScan[walletID] = data
	p.mu.Unlock()
}

// chainDeriver derives the address+key at an index of one derivation chain.
type chainDeriver func(index uint32) (scannedAddr, error)

func (p *ElectrumBackend) receiveKinds(w *WalletData) ([]ScriptKind, error) {
	legacyTwin, err := p.svc.LegacyTwin(w)
	if err != nil {
		return nil, err
	}
	return ReceiveKinds(w, legacyTwin), nil
}

// kindDerivers returns the external (index 0) and change (index 1) address
// derivers for one script kind of a wallet, built from that kind's descriptor.
func (p *ElectrumBackend) kindDerivers(w *WalletData, kind ScriptKind) ([]chainDeriver, error) {
	d, err := p.walletDescriptorFor(w, kind)
	if err != nil {
		return nil, err
	}
	out := make([]chainDeriver, 2)
	for ci, change := range []bool{false, true} {
		out[ci] = func(i uint32) (scannedAddr, error) {
			return p.deriveAddr(d, change, i)
		}
	}
	return out, nil
}

// gapLimitFor reports how many unused addresses in a row end a walk. A deep
// walk takes the BIP44 gap; a refresh takes the short lookahead.
func gapLimitFor(deep bool) int {
	if deep {
		return electrumGapLimit
	}
	return electrumRefreshGapLimit
}

// priorHighestUsed reports the highest index a previous scan saw in use on one
// chain. A refresh walks through that index before it applies its lookahead,
// so a coin further out than the lookahead stays in the wallet.
func priorHighestUsed(prior *electrumScan, kind ScriptKind, change bool) uint32 {
	if prior == nil {
		return 0
	}
	var highest uint32
	for _, a := range prior.addrs {
		if a.kind == kind && a.change == change && a.stats.Used() && a.index > highest {
			highest = a.index
		}
	}
	return highest
}

// scanChain walks one chain, through the issued index at least, so a payment to
// an address the user handed out shows on the next walk. It reports whether the walk ended at a ceiling
// with addresses left unread.
func (p *ElectrumBackend) scanChain(ctx context.Context, walletID, chain string, derive chainDeriver, prior *electrumScan, issued uint32, deep, reportProgress bool) ([]scannedAddr, bool, error) {
	var out []scannedAddr
	gap := gapLimitFor(deep)
	consecutiveUnused := 0
	found := 0
	var keepThrough uint32
	hitCeiling := false
	var window []scannedAddr
	var windowFrom uint32
	for i := uint32(0); ; i++ {
		a, err := derive(i)
		if err != nil {
			return nil, false, err
		}
		if i == 0 {
			keepThrough = max(issued, priorHighestUsed(prior, a.kind, a.change))
		}
		if i > keepThrough && consecutiveUnused >= gap {
			break
		}
		// A wallet that pays itself a change coin every block leaves no gap, so
		// the walk ends this far past the index the last one reached, and the
		// next walk carries the chain further.
		if i > keepThrough && i-keepThrough >= electrumMaxChainScan {
			hitCeiling = true
			break
		}
		if len(out) >= p.maxWalk {
			hitCeiling = true
			break
		}
		if reportProgress {
			p.svc.syncReporter.publish(walletID, scanProgress(chain, len(out), found))
		}
		if i-windowFrom >= uint32(len(window)) {
			n := walkWindow(i, keepThrough, gap, consecutiveUnused, len(out), p.maxWalk, electrumMaxChainScan)
			if window, err = p.hydrateWindow(ctx, walletID, derive, i, n, prior); err != nil {
				return nil, false, err
			}
			windowFrom = i
		}
		a = window[i-windowFrom]
		out = append(out, a)
		if a.stats.Used() {
			consecutiveUnused = 0
			found++
		} else {
			consecutiveUnused++
		}
	}
	if hitCeiling {
		p.log.Warn().Str("wallet_id", walletID).Str("chain", chain).Int("addresses", len(out)).
			Msg("the address walk hit its ceiling, so a coin further out waits for the next walk")
	}
	return out, hitCeiling, nil
}

// walkWindow is how many addresses from index i a walk reads before it can
// stop, so a window holds no address the walk then skips.
func walkWindow(i, keepThrough uint32, gap, unused, walked, maxWalk, maxChainScan int) int {
	n := gap - unused
	if i <= keepThrough {
		n = max(n, int(keepThrough-i)+1)
	}
	n = min(n, maxWalk-walked, int(keepThrough)+maxChainScan-int(i))
	return max(n, 1)
}

// hydrateWindow reads n addresses from index from, in index order, with at
// most electrumWalkParallel reads in flight.
func (p *ElectrumBackend) hydrateWindow(ctx context.Context, walletID string, derive chainDeriver, from uint32, n int, prior *electrumScan) ([]scannedAddr, error) {
	window := make([]scannedAddr, n)
	for k := range window {
		a, err := derive(from + uint32(k))
		if err != nil {
			return nil, err
		}
		window[k] = a
	}
	g, gctx := errgroup.WithContext(ctx)
	g.SetLimit(electrumWalkParallel)
	for k := range window {
		g.Go(func() error { return p.hydrate(gctx, walletID, &window[k], prior) })
	}
	if err := g.Wait(); err != nil {
		return nil, err
	}
	return window, nil
}

// hydrate fills an address's stats and, when it has history, its UTXOs and
// transactions, copying anything whose status or stats did not move.
func (p *ElectrumBackend) hydrate(ctx context.Context, walletID string, a *scannedAddr, prior *electrumScan) error {
	// Read before any fetch: data gathered after a status can only be newer.
	status, hasStatus := p.statusFor(ctx, walletID, a.address)
	if hasStatus && prior != nil {
		// An empty status means the server holds no history, so a used prior
		// holds a send that no server took.
		if prev, ok := prior.byAddr[a.address]; ok && prev.status == status && (status != "" || !prev.stats.Used()) {
			a.status = prev.status
			a.stats = prev.stats
			a.txs = prev.txs
			// The status is the last one the index pushed, and the same index
			// reports the coins, so it shows no spend the index missed.
			if !prev.stats.Used() {
				a.utxos = prev.utxos
				return nil
			}
			utxos, err := p.client.AddressUTXOs(ctx, a.address)
			if err != nil {
				return fmt.Errorf("address utxos %s: %w", a.address, err)
			}
			a.utxos = utxos
			return nil
		}
	}

	stats, err := p.client.AddressStats(ctx, a.address)
	if err != nil {
		return fmt.Errorf("address stats %s: %w", a.address, err)
	}
	a.status = status
	a.stats = stats
	if !stats.Used() {
		return nil
	}
	// Equal totals do not prove equal coins: an index that misses an M5 spend
	// serves the totals from before it. The history behind those totals holds,
	// and it costs a page walk, so only the coins are read again. A replacement
	// keeps the totals of the transaction it pushes out, so mempool history is
	// always read again.
	var cachedTxs []EsploraTx
	var haveTxs bool
	if prior != nil && stats.MempoolStats.TxCount == 0 {
		if prev, ok := prior.byAddr[a.address]; ok && prev.stats == stats {
			cachedTxs, haveTxs = prev.txs, true
		}
	}
	utxos, err := p.client.AddressUTXOs(ctx, a.address)
	if err != nil {
		return fmt.Errorf("address utxos %s: %w", a.address, err)
	}
	a.utxos = utxos
	if haveTxs {
		a.txs = cachedTxs
		return nil
	}
	txs, err := p.client.AddressTxs(ctx, a.address)
	if err != nil {
		return fmt.Errorf("address txs %s: %w", a.address, err)
	}
	a.txs = txs
	return nil
}

func (p *ElectrumBackend) watchKeyAddr(ctx context.Context, walletID string, k WatchKey, prior *electrumScan) (scannedAddr, error) {
	net := p.params()
	wif, err := btcutil.DecodeWIF(k.WIF)
	if err != nil {
		return scannedAddr{}, fmt.Errorf("decode watch WIF: %w", err)
	}
	pub := wif.PrivKey.PubKey()
	addr, err := btcutil.NewAddressPubKeyHash(btcutil.Hash160(pub.SerializeCompressed()), net)
	if err != nil {
		return scannedAddr{}, fmt.Errorf("watch key address: %w", err)
	}
	script, err := txscript.PayToAddrScript(addr)
	if err != nil {
		return scannedAddr{}, fmt.Errorf("watch key script: %w", err)
	}
	a := scannedAddr{address: addr.EncodeAddress(), priv: wif.PrivKey, pub: pub, scriptPubKey: script, kind: ScriptLegacy}
	if err := p.hydrate(ctx, walletID, &a, prior); err != nil {
		return scannedAddr{}, err
	}
	return a, nil
}

// ============================================================================
// Mapping helpers
// ============================================================================

type electrumUTXO struct {
	txid       string
	vout       int
	address    string
	amountSats int64
	confirmed  bool
}

func (p *ElectrumBackend) spendableUTXOs(scan *electrumScan) []electrumUTXO {
	return lo.FlatMap(scan.addrs, func(a scannedAddr, _ int) []electrumUTXO {
		return lo.Map(a.utxos, func(u EsploraUTXO, _ int) electrumUTXO {
			return electrumUTXO{
				txid:       u.TxID,
				vout:       u.Vout,
				address:    a.address,
				amountSats: u.Value,
				confirmed:  u.Status.Confirmed,
			}
		})
	})
}

// pinnedInputUTXO resolves an input the UTXO scan does not carry, which is what
// a replacement's pinned inputs look like once the transaction it replaces
// spends them. The wallet has to own the output, because it signs for it.
func (p *ElectrumBackend) pinnedInputUTXO(
	ctx context.Context, scan *electrumScan, ri RequiredInput,
) (electrumUTXO, error) {
	key := fmt.Sprintf("%s:%d", ri.TxID, ri.Vout)
	tx, err := p.client.Tx(ctx, ri.TxID)
	if err != nil {
		return electrumUTXO{}, fmt.Errorf("required input %s is not a wallet UTXO: %w", key, err)
	}
	if ri.Vout < 0 || ri.Vout >= len(tx.Vout) {
		return electrumUTXO{}, fmt.Errorf("required input %s is not a wallet UTXO", key)
	}
	out := tx.Vout[ri.Vout]
	if !scan.owns(out.ScriptPubKeyAddress) {
		return electrumUTXO{}, fmt.Errorf("required input %s belongs to another wallet", key)
	}
	return electrumUTXO{
		txid:       ri.TxID,
		vout:       ri.Vout,
		address:    out.ScriptPubKeyAddress,
		amountSats: out.Value,
		confirmed:  tx.Status.Confirmed,
	}, nil
}

// replacedChain names the unconfirmed transaction that already spends a pinned
// input, and every wallet output that dies with it. That transaction is the one
// a replacement pushes out of the mempool, and the unconfirmed transactions
// built on its change go with it.
//
// It finds nothing when the pinned inputs are still unspent, which is an
// ordinary send rather than a replacement.
func replacedChain(scan *electrumScan, required []RequiredInput) (string, []electrumUTXO, bool) {
	pinned := make(map[string]bool, len(required))
	for _, ri := range required {
		pinned[fmt.Sprintf("%s:%d", ri.TxID, ri.Vout)] = true
	}

	root := ""
	forEachUnconfirmed(scan, func(tx EsploraTx) bool {
		for _, vin := range tx.Vin {
			if pinned[fmt.Sprintf("%s:%d", vin.TxID, vin.Vout)] {
				root = tx.TxID
				return true
			}
		}
		return false
	})
	if root == "" {
		return "", nil, false
	}

	// Every unconfirmed transaction that descends from the root dies with it,
	// so the cache has to drop their outputs too.
	dead := unconfirmedFamily(scan, root)

	// An output that another evicted transaction already spends is not a live
	// coin. Counting it would drop the balance by its value a second time, so
	// only the outputs the chain never spent belong in the delta.
	spentInside := map[string]bool{}
	forEachUnconfirmed(scan, func(tx EsploraTx) bool {
		if !dead[tx.TxID] {
			return false
		}
		for _, vin := range tx.Vin {
			spentInside[fmt.Sprintf("%s:%d", vin.TxID, vin.Vout)] = true
		}
		return false
	})

	var evicted []electrumUTXO
	seen := map[string]bool{}
	forEachUnconfirmed(scan, func(tx EsploraTx) bool {
		if !dead[tx.TxID] {
			return false
		}
		for i, out := range tx.Vout {
			key := fmt.Sprintf("%s:%d", tx.TxID, i)
			if seen[key] || spentInside[key] || !scan.owns(out.ScriptPubKeyAddress) {
				continue
			}
			seen[key] = true
			evicted = append(evicted, electrumUTXO{
				txid:       tx.TxID,
				vout:       i,
				address:    out.ScriptPubKeyAddress,
				amountSats: out.Value,
			})
		}
		return false
	})
	return root, evicted, true
}

// unconfirmedFamily names root and every unconfirmed transaction of the scan
// that descends from it.
func unconfirmedFamily(scan *electrumScan, root string) map[string]bool {
	family := map[string]bool{root: true}
	for grew := true; grew; {
		grew = false
		forEachUnconfirmed(scan, func(tx EsploraTx) bool {
			if family[tx.TxID] {
				return false
			}
			for _, vin := range tx.Vin {
				if family[vin.TxID] {
					family[tx.TxID] = true
					grew = true
					return false
				}
			}
			return false
		})
	}
	return family
}

// forEachUnconfirmed visits every unconfirmed transaction the scan holds, once
// per transaction. It stops early when visit reports true.
func forEachUnconfirmed(scan *electrumScan, visit func(EsploraTx) bool) {
	seen := map[string]bool{}
	for _, a := range scan.addrs {
		for _, tx := range a.txs {
			if tx.Status.Confirmed || seen[tx.TxID] {
				continue
			}
			seen[tx.TxID] = true
			if visit(tx) {
				return
			}
		}
	}
}

// heldSats gives what each scanned address holds: its coins less the immature
// coinbase outputs, the same set that Balance and ListUnspent read.
func heldSats(scan *electrumScan, immature map[string]bool) map[string]int64 {
	held := make(map[string]int64, len(scan.addrs))
	for _, a := range scan.addrs {
		for _, u := range a.utxos {
			if !immature[fmt.Sprintf("%s:%d", u.TxID, u.Vout)] {
				held[a.address] += u.Value
			}
		}
	}
	return held
}

// immatureCoinbase returns the "txid:vout" keys of the scan's unspent coinbase
// outputs that a transaction in the next block cannot spend. It reads the tip
// only when the wallet holds an unspent coinbase output.
func (p *ElectrumBackend) immatureCoinbase(ctx context.Context, scan *electrumScan) (map[string]bool, error) {
	unspent := map[string]bool{}
	for _, a := range scan.addrs {
		for _, u := range a.utxos {
			unspent[u.TxID] = true
		}
	}
	var coinbases []EsploraTx
	for _, a := range scan.addrs {
		for _, tx := range a.txs {
			if unspent[tx.TxID] && len(tx.Vin) > 0 && tx.Vin[0].IsCoinbase {
				coinbases = append(coinbases, tx)
			}
		}
	}
	immature := map[string]bool{}
	if len(coinbases) == 0 {
		return immature, nil
	}
	tip, err := p.client.TipHeight(ctx)
	if err != nil {
		return nil, err
	}
	for _, tx := range coinbases {
		if confsFor(tx.Status, tip) >= coinbaseMaturity {
			continue
		}
		for i := range tx.Vout {
			immature[fmt.Sprintf("%s:%d", tx.TxID, i)] = true
		}
	}
	return immature, nil
}

func findUTXO(pool []electrumUTXO, txid string, vout int) (electrumUTXO, bool) {
	return lo.Find(pool, func(u electrumUTXO) bool {
		return u.txid == txid && u.vout == vout
	})
}

// walletFlow returns the sats flowing out of and into the wallet for a tx:
// ownIn = value of prevouts the wallet controls, ownOut = value of outputs
// paying the wallet.
func walletFlow(tx EsploraTx, scan *electrumScan) (ownIn, ownOut int64) {
	for _, vin := range tx.Vin {
		if vin.Prevout != nil && scan.owns(vin.Prevout.ScriptPubKeyAddress) {
			ownIn += vin.Prevout.Value
		}
	}
	for _, vout := range tx.Vout {
		if scan.owns(vout.ScriptPubKeyAddress) {
			ownOut += vout.Value
		}
	}
	return ownIn, ownOut
}

// foreignInputSats sums the inputs the wallet does not own that spend the
// script an output pays. A deposit spends the slot's treasury and pays it back,
// so only the rest of that output leaves the wallet.
func foreignInputSats(tx EsploraTx, scan *electrumScan, script string) int64 {
	if script == "" {
		return 0
	}
	var sats int64
	for _, vin := range tx.Vin {
		if vin.Prevout != nil && vin.Prevout.ScriptPubKey == script && !scan.owns(vin.Prevout.ScriptPubKeyAddress) {
			sats += vin.Prevout.Value
		}
	}
	return sats
}

// txTime is the block time of a confirmed tx. An index reports no time for a
// mempool tx, so an unconfirmed tx gets the time the wallet first saw it.
func (p *ElectrumBackend) txTime(ctx context.Context, walletID, txid string, status EsploraStatus, now int64) (int64, error) {
	if status.Confirmed {
		return status.BlockTime, nil
	}
	network := p.svc.Network()
	key := network + "/" + walletID + "/" + txid
	p.mu.Lock()
	seen, ok := p.firstSeen[key]
	p.mu.Unlock()
	if ok {
		return seen, nil
	}
	at := status.BlockTime
	if at == 0 {
		at = now
	}
	seen, err := p.svc.firstSeenAt(ctx, network, walletID, txid, at)
	if err != nil {
		return 0, err
	}
	p.mu.Lock()
	p.firstSeen[key] = seen
	p.mu.Unlock()
	return seen, nil
}

// replacedTxs stores the coins each new unconfirmed tx of txByID spends, and
// maps each tx of txByID to the wallet txs it took the place of.
func (p *ElectrumBackend) replacedTxs(ctx context.Context, walletID string, txByID map[string]EsploraTx) (map[string][]string, error) {
	network := p.svc.Network()
	var unsaved []EsploraTx
	p.mu.Lock()
	for txid, tx := range txByID {
		if !tx.Status.Confirmed && !p.spendsSaved[network+"/"+walletID+"/"+txid] {
			unsaved = append(unsaved, tx)
		}
	}
	p.mu.Unlock()
	if err := p.svc.saveSpends(ctx, network, walletID, unsaved); err != nil {
		return nil, err
	}
	p.mu.Lock()
	for _, tx := range unsaved {
		p.spendsSaved[network+"/"+walletID+"/"+tx.TxID] = true
	}
	p.mu.Unlock()
	return p.svc.replacedTxs(ctx, network, walletID, txByID)
}

// walletRowsForTx maps one Esplora tx to listtransactions-style rows: a send
// row per external destination when the wallet funded any input, otherwise a
// receive row per output paying the wallet.
func walletRowsForTx(tx EsploraTx, scan *electrumScan, tip int, txTime int64) []WalletTransaction {
	ownIn, ownOut := walletFlow(tx, scan)
	confs := confsFor(tx.Status, tip)
	var rows []WalletTransaction

	if ownIn > 0 {
		feeApplied := false
		for _, vout := range tx.Vout {
			if scan.owns(vout.ScriptPubKeyAddress) {
				continue // change back to us is not a payment row
			}
			row := WalletTransaction{
				Address:       vout.ScriptPubKeyAddress,
				Category:      "send",
				Amount:        -float64(vout.Value-foreignInputSats(tx, scan, vout.ScriptPubKey)) / 1e8,
				Confirmations: confs,
				BlockTime:     tx.Status.BlockTime,
				BlockHeight:   uint32(tx.Status.BlockHeight),
				Time:          txTime,
				TxID:          tx.TxID,
			}
			if !feeApplied {
				row.Fee = -float64(tx.Fee) / 1e8
				feeApplied = true
			}
			rows = append(rows, row)
		}
		if len(rows) == 0 {
			rows = selfPaymentRows(tx, scan, confs, txTime)
		}
		if len(rows) == 0 {
			// Every output is change, so no row names a payment. Emit one so
			// the tx and its fee still appear in history.
			var addr string
			if len(tx.Vout) > 0 {
				addr = tx.Vout[0].ScriptPubKeyAddress
			}
			rows = append(rows, WalletTransaction{
				Address:       addr,
				Category:      "send",
				Amount:        0,
				Fee:           -float64(tx.Fee) / 1e8,
				Confirmations: confs,
				BlockTime:     tx.Status.BlockTime,
				BlockHeight:   uint32(tx.Status.BlockHeight),
				Time:          txTime,
				TxID:          tx.TxID,
			})
		}
		return withWalletFlow(tx, scan, rows, ownOut-ownIn)
	}

	category := "receive"
	maturity := 0
	if len(tx.Vin) > 0 && tx.Vin[0].IsCoinbase {
		category = "generate"
		if confs < coinbaseMaturity {
			category = "immature"
			maturity = coinbaseMaturity
		}
	}
	for n, vout := range tx.Vout {
		if !scan.owns(vout.ScriptPubKeyAddress) {
			continue
		}
		rows = append(rows, WalletTransaction{
			Address:       vout.ScriptPubKeyAddress,
			Category:      category,
			Amount:        float64(vout.Value) / 1e8,
			Vout:          n,
			Confirmations: confs,
			BlockTime:     tx.Status.BlockTime,
			BlockHeight:   uint32(tx.Status.BlockHeight),
			Time:          txTime,
			TxID:          tx.TxID,

			MaturityConfirmations: maturity,
		})
	}
	return rows
}

// withWalletFlow gives the rows of one tx an unknown fee when the tx spends an
// input of another wallet, other than a treasury it pays back, and makes them
// add up to flowSats, the balance change.
func withWalletFlow(tx EsploraTx, scan *electrumScan, rows []WalletTransaction, flowSats int64) []WalletTransaction {
	paidBack := make(map[string]bool)
	for _, vout := range tx.Vout {
		paidBack[vout.ScriptPubKey] = vout.ScriptPubKey != ""
	}
	foreign := lo.ContainsBy(tx.Vin, func(vin EsploraVin) bool {
		return vin.Prevout != nil && !scan.owns(vin.Prevout.ScriptPubKeyAddress) && !paidBack[vin.Prevout.ScriptPubKey]
	})
	if !foreign {
		return rows
	}
	var amounts int64
	for _, row := range rows {
		amounts += btcToSats(row.Amount)
	}
	return withUnknownFee(rows, flowSats-amounts)
}

// selfPaymentRows lists a payment to the wallet's own receive addresses as Core
// does: a send and a receive row per output, and the fee on the first send.
func selfPaymentRows(tx EsploraTx, scan *electrumScan, confs int, txTime int64) []WalletTransaction {
	var rows []WalletTransaction
	for n, vout := range tx.Vout {
		own, ok := scan.byAddr[vout.ScriptPubKeyAddress]
		if !ok || own.change {
			continue
		}
		row := WalletTransaction{
			Address:       vout.ScriptPubKeyAddress,
			Vout:          n,
			Confirmations: confs,
			BlockTime:     tx.Status.BlockTime,
			BlockHeight:   uint32(tx.Status.BlockHeight),
			Time:          txTime,
			TxID:          tx.TxID,
		}
		send, receive := row, row
		send.Category, send.Amount = "send", -float64(vout.Value)/1e8
		if len(rows) == 0 {
			send.Fee = -float64(tx.Fee) / 1e8
		}
		receive.Category, receive.Amount = "receive", float64(vout.Value)/1e8
		rows = append(rows, send, receive)
	}
	return rows
}

func esploraTxToRaw(tx EsploraTx, rawHex string, tip int) *RawTransaction {
	raw := &RawTransaction{
		TxID:          tx.TxID,
		Hash:          tx.TxID,
		Hex:           rawHex,
		Size:          tx.Size,
		Vsize:         int32(math.Ceil(float64(tx.Weight) / 4)),
		Weight:        tx.Weight,
		Version:       tx.Version,
		Locktime:      tx.Locktime,
		Blockhash:     tx.Status.BlockHash,
		Confirmations: int32(confsFor(tx.Status, tip)),
		BlockTime:     tx.Status.BlockTime,
		Time:          tx.Status.BlockTime,
	}
	for _, vin := range tx.Vin {
		in := RawTxIn{Vout: vin.Vout, Sequence: vin.Sequence, Witness: vin.Witness}
		if vin.IsCoinbase {
			in.Coinbase = vin.ScriptSig
		} else {
			in.TxID = vin.TxID
			in.ScriptSig = &ScriptSig{Hex: vin.ScriptSig}
		}
		raw.Vin = append(raw.Vin, in)
	}
	for n, vout := range tx.Vout {
		raw.Vout = append(raw.Vout, RawTxOut{
			Value: float64(vout.Value) / 1e8,
			N:     n,
			ScriptPubKey: ScriptPubKey{
				Asm:     vout.ScriptPubKeyAsm,
				Hex:     vout.ScriptPubKey,
				Type:    vout.ScriptPubKeyType,
				Address: vout.ScriptPubKeyAddress,
			},
		})
	}
	return raw
}

func heightFor(status EsploraStatus) int {
	if !status.Confirmed {
		return 0
	}
	return status.BlockHeight
}

func confsFor(status EsploraStatus, tip int) int {
	if !status.Confirmed || status.BlockHeight == 0 {
		return 0
	}
	// The tip is cached, so a fresh status can name a block past it.
	return max(tip, status.BlockHeight) - status.BlockHeight + 1
}

// estimateFeeSats approximates the fee for a P2WPKH tx with nIn inputs and
// nOut outputs at feeRate sat/vB (~68 vB/input, ~31 vB/output, 11 vB base).
