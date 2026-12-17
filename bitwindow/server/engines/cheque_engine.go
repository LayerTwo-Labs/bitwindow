package engines

import (
	"bytes"
	"context"
	"database/sql"
	"encoding/hex"
	"errors"
	"fmt"
	"math"
	"slices"
	"sync"
	"time"

	"connectrpc.com/connect/v2"
	"github.com/btcsuite/btcd/btcutil"
	"github.com/btcsuite/btcd/btcutil/hdkeychain"
	"github.com/btcsuite/btcd/chaincfg"
	"github.com/rs/zerolog"
	"github.com/samber/lo"

	"github.com/LayerTwo-Labs/sidesail/bitwindow/server/models/cheques"
)

// Derivation path for cheques: m/44'/0'/999'/{index}
const chequeAccount = 999

type ChequeRecovery struct {
	Index      uint32
	Address    string
	Amount     uint64
	Outputs    []cheques.FundingOutput
	KeyVersion uint32
	KeyDomain  string
	KeyScope   string
}

// ChequeKey is one cheque index under a key version and domain.
type ChequeKey struct {
	Index      uint32
	KeyVersion uint32
	KeyDomain  string
}

// ChequeScan is what a recovery scan found on the chain.
type ChequeScan struct {
	// Funded lists each index that holds coins.
	Funded []ChequeRecovery
	// Cashed lists each index that holds no coins, but that a transaction spent from.
	Cashed []ChequeKey
}

// ChequeEngine derives cheque keys from the wallet seed, and reads their
// addresses off the chain.
type ChequeEngine struct {
	db           *sql.DB
	walletEngine *WalletEngine
	chainParams  *chaincfg.Params
	chain        ChequeChain
	scanRetry    time.Duration
	network      string
	issueMu      sync.Mutex
	recoverMu    sync.Mutex
	recovered    map[string]bool
	scanLocks    map[string]*sync.Mutex
	addressLocks addressLocks
}

// addressLocks holds one mutex per cheque address.
type addressLocks struct {
	mu    sync.Mutex
	locks map[string]*sync.Mutex
}

// lock holds the mutex of each address until the returned func runs. It takes
// them in sorted order, so two callers cannot wait on each other.
func (l *addressLocks) lock(addresses ...string) func() {
	sorted := lo.Uniq(addresses)
	slices.Sort(sorted)
	held := make([]*sync.Mutex, 0, len(sorted))
	for _, address := range sorted {
		l.mu.Lock()
		if l.locks == nil {
			l.locks = map[string]*sync.Mutex{}
		}
		mutex, ok := l.locks[address]
		if !ok {
			mutex = &sync.Mutex{}
			l.locks[address] = mutex
		}
		l.mu.Unlock()
		mutex.Lock()
		held = append(held, mutex)
	}
	return func() {
		for _, mutex := range slices.Backward(held) {
			mutex.Unlock()
		}
	}
}

func NewChequeEngine(db *sql.DB, walletEngine *WalletEngine, chainParams *chaincfg.Params, chain ChequeChain, network string) *ChequeEngine {
	return &ChequeEngine{
		db:           db,
		walletEngine: walletEngine,
		chainParams:  chainParams,
		chain:        chain,
		scanRetry:    10 * time.Second,
		network:      network,
		recovered:    map[string]bool{},
		scanLocks:    map[string]*sync.Mutex{},
	}
}

func (e *ChequeEngine) GetChainParams() *chaincfg.Params {
	return e.chainParams
}

// deriveChequeKey derives the HD key at m/44'/0'/999'/{index}
func (e *ChequeEngine) deriveChequeKey(seedHex string, index uint32) (*hdkeychain.ExtendedKey, error) {
	return e.deriveChequePath(seedHex, []uint32{hdkeychain.HardenedKeyStart + 44,
		hdkeychain.HardenedKeyStart, hdkeychain.HardenedKeyStart + chequeAccount, index})
}

// DeriveChequeAddress derives the native segwit address at m/44'/0'/999'/{index}
func (e *ChequeEngine) DeriveChequeAddress(ctx context.Context, walletID string, index uint32) (string, error) {
	seedHex, err := e.walletEngine.GetWalletSeed(ctx, walletID)
	if err != nil {
		return "", err
	}

	return e.chequeAddress(seedHex, index)
}

// chequeAddress derives the native segwit (P2WPKH) address at
// m/44'/0'/999'/{index}.
func (e *ChequeEngine) chequeAddress(seedHex string, index uint32) (string, error) {
	chequeKey, err := e.deriveChequeKey(seedHex, index)
	if err != nil {
		return "", err
	}

	return e.chequeKeyAddress(chequeKey)
}

func (e *ChequeEngine) chequeKeyAddress(chequeKey *hdkeychain.ExtendedKey) (string, error) {
	pubKey, err := chequeKey.ECPubKey()
	if err != nil {
		return "", fmt.Errorf("get public key: %w", err)
	}

	pubKeyHash := btcutil.Hash160(pubKey.SerializeCompressed())
	address, err := btcutil.NewAddressWitnessPubKeyHash(pubKeyHash, e.chainParams)
	if err != nil {
		return "", fmt.Errorf("create witness address: %w", err)
	}

	return address.EncodeAddress(), nil
}

// DeriveChequePrivateKey derives the WIF private key at m/44'/0'/999'/{index}
func (e *ChequeEngine) DeriveChequePrivateKey(ctx context.Context, walletID string, index uint32) (string, error) {
	seedHex, err := e.walletEngine.GetWalletSeed(ctx, walletID)
	if err != nil {
		return "", err
	}

	chequeKey, err := e.deriveChequeKey(seedHex, index)
	if err != nil {
		return "", err
	}

	return e.chequeKeyWIF(chequeKey)
}

func (e *ChequeEngine) chequeKeyWIF(chequeKey *hdkeychain.ExtendedKey) (string, error) {
	privKey, err := chequeKey.ECPrivKey()
	if err != nil {
		return "", fmt.Errorf("get private key: %w", err)
	}

	wif, err := btcutil.NewWIF(privKey, e.chainParams, true)
	if err != nil {
		return "", fmt.Errorf("create WIF: %w", err)
	}

	return wif.String(), nil
}

// chequeGapLimit is the number of unused cheque indices in a row after the
// stored counter that ends a recovery scan.
const chequeGapLimit = 20

// ScanForFunds reads each cheque address from index 0 until gapLimit indices
// in a row at or above the stored counter hold no UTXO and no spent output.
func (e *ChequeEngine) ScanForFunds(ctx context.Context, walletID string, gapLimit int) (ChequeScan, error) {
	seedHex, err := e.walletEngine.GetWalletSeed(ctx, walletID)
	if err != nil {
		return ChequeScan{}, err
	}
	nextIndex, err := cheques.GetNextIndex(ctx, e.db, walletID)
	if err != nil {
		return ChequeScan{}, err
	}

	legacyRoot, err := e.legacyChequeRoot(seedHex)
	if err != nil {
		return ChequeScan{}, err
	}
	legacy, err := e.scanChequeFunds(ctx, legacyRoot, nextIndex, gapLimit, 0, "", "")
	if err != nil {
		return ChequeScan{}, err
	}
	root, domain, err := e.chequeRoot(ctx, walletID, seedHex, e.network)
	if err != nil {
		return ChequeScan{}, err
	}
	nextIndex, err = cheques.GetNextDomainIndex(ctx, e.db, domain)
	if err != nil {
		return ChequeScan{}, err
	}
	current, err := e.scanChequeFunds(ctx, root, nextIndex, gapLimit, 1, domain, e.network)
	if err != nil {
		return ChequeScan{}, err
	}
	return ChequeScan{
		Funded: append(legacy.Funded, current.Funded...),
		Cashed: append(legacy.Cashed, current.Cashed...),
	}, nil
}

func (e *ChequeEngine) scanChequeFunds(ctx context.Context, root *hdkeychain.ExtendedKey, nextIndex uint32, gapLimit int, version uint32, domain, scope string) (ChequeScan, error) {
	var scan ChequeScan

	empty := 0
	for i := uint32(0); empty < gapLimit; i++ {
		recovery, err := e.readChequeFunds(ctx, root, i, version, domain, scope)
		if err != nil {
			return ChequeScan{}, err
		}
		switch {
		case recovery != nil:
			scan.Funded = append(scan.Funded, *recovery)
		case i < nextIndex:
			continue
		default:
			cashed, err := e.chequeIndexCashed(ctx, root, i)
			if err != nil {
				return ChequeScan{}, err
			}
			if !cashed {
				empty++
				continue
			}
			scan.Cashed = append(scan.Cashed, ChequeKey{Index: i, KeyVersion: version, KeyDomain: domain})
		}
		empty = 0
	}

	return scan, nil
}

// chequeIndexCashed reports whether a transaction spent an output that paid
// the cheque address of index.
func (e *ChequeEngine) chequeIndexCashed(ctx context.Context, root *hdkeychain.ExtendedKey, index uint32) (bool, error) {
	address, err := e.chequeIndexAddress(root, index)
	if err != nil {
		return false, err
	}
	spends, err := e.chain.AddressSpends(ctx, address)
	if err != nil {
		return false, fmt.Errorf("read spends of cheque address %s: %w", address, err)
	}
	return len(spends) > 0, nil
}

func (e *ChequeEngine) chequeIndexAddress(root *hdkeychain.ExtendedKey, index uint32) (string, error) {
	key, err := root.Derive(index)
	if err != nil {
		return "", fmt.Errorf("derive cheque key %d: %w", index, err)
	}
	address, err := e.chequeKeyAddress(key)
	if err != nil {
		return "", fmt.Errorf("derive cheque address %d: %w", index, err)
	}
	return address, nil
}

// readChequeFunds reads the coins of one cheque index, nil when it has none.
func (e *ChequeEngine) readChequeFunds(ctx context.Context, root *hdkeychain.ExtendedKey, index, version uint32, domain, scope string) (*ChequeRecovery, error) {
	address, err := e.chequeIndexAddress(root, index)
	if err != nil {
		return nil, err
	}

	utxos, err := e.chain.AddressUnspent(ctx, address)
	if err != nil {
		return nil, fmt.Errorf("read cheque address %s: %w", address, err)
	}
	if len(utxos) == 0 {
		return nil, nil
	}

	recovery := &ChequeRecovery{Index: index, Address: address, KeyVersion: version, KeyDomain: domain, KeyScope: scope}
	for _, utxo := range utxos {
		recovery.Amount += uint64(utxo.ValueSats)
		recovery.Outputs = append(recovery.Outputs, cheques.FundingOutput{
			Txid: utxo.TxID, Vout: utxo.Vout, ValueSats: utxo.ValueSats, BlockHeight: utxo.Height,
		})
	}

	zerolog.Ctx(ctx).Info().
		Uint32("index", index).
		Str("address", address).
		Uint64("amount_sats", recovery.Amount).
		Msg("recovered funded cheque")
	return recovery, nil
}

// scanDeletedCheques reads each issued cheque index that has no stored cheque.
func (e *ChequeEngine) scanDeletedCheques(ctx context.Context, walletID string) ([]ChequeRecovery, error) {
	seedHex, err := e.walletEngine.GetWalletSeed(ctx, walletID)
	if err != nil {
		return nil, err
	}
	legacyRoot, err := e.legacyChequeRoot(seedHex)
	if err != nil {
		return nil, err
	}
	root, domain, err := e.chequeRoot(ctx, walletID, seedHex, e.network)
	if err != nil {
		return nil, err
	}
	legacyDeleted, err := cheques.DeletedIndices(ctx, e.db, walletID)
	if err != nil {
		return nil, err
	}
	deleted, err := cheques.DeletedDomainIndices(ctx, e.db, domain)
	if err != nil {
		return nil, err
	}

	var recoveries []ChequeRecovery
	for _, scan := range []struct {
		root          *hdkeychain.ExtendedKey
		indices       []uint32
		version       uint32
		domain, scope string
	}{
		{root: legacyRoot, indices: legacyDeleted},
		{root: root, indices: deleted, version: 1, domain: domain, scope: e.network},
	} {
		for _, index := range scan.indices {
			recovery, err := e.readChequeFunds(ctx, scan.root, index, scan.version, scan.domain, scan.scope)
			if err != nil {
				return nil, err
			}
			if recovery != nil {
				recoveries = append(recoveries, *recovery)
			}
		}
	}
	return recoveries, nil
}

func (e *ChequeEngine) legacyChequeRoot(seedHex string) (*hdkeychain.ExtendedKey, error) {
	return e.deriveChequePath(seedHex, []uint32{hdkeychain.HardenedKeyStart + 44,
		hdkeychain.HardenedKeyStart, hdkeychain.HardenedKeyStart + chequeAccount})
}

// ChequeFunding is what paid a cheque address. AmountSats is the sum of every
// output that paid it, OnCheckSats the part that no transaction spent.
type ChequeFunding struct {
	Funded      bool
	AmountSats  uint64
	OnCheckSats uint64
	CashedSats  uint64
	Txids       []string
	FundedAt    *time.Time
}

// sweptExternally is the sweep txid of a cheque that a transaction from
// outside this wallet emptied.
const sweptExternally = "swept_externally"

// CheckFunding reads every output that paid the cheque address, and stores
// each one with the transaction that spends it. An output that left the chain
// unspent, as a replaced funding transaction does, goes away. A cheque with
// outputs and none unspent is swept.
func (e *ChequeEngine) CheckFunding(ctx context.Context, cheque *cheques.Cheque) (ChequeFunding, error) {
	defer e.addressLocks.lock(cheque.Address)()

	// A sweep can record its spend after the caller read the cheque.
	current, err := cheques.Get(ctx, e.db, cheque.WalletID, cheque.ID)
	switch {
	case errors.Is(err, sql.ErrNoRows):
		return ChequeFunding{}, connect.NewError(connect.CodeNotFound, "cheque not found")
	case err != nil:
		return ChequeFunding{}, connect.NewError(connect.CodeInternal, fmt.Errorf("read cheque %d: %w", cheque.ID, err).Error()).WithCause(err)
	}
	return e.checkFunding(ctx, current)
}

// checkFunding is CheckFunding for a caller that holds the lock of the cheque address.
func (e *ChequeEngine) checkFunding(ctx context.Context, cheque *cheques.Cheque) (ChequeFunding, error) {
	log := zerolog.Ctx(ctx)

	utxos, err := e.chain.AddressUnspent(ctx, cheque.Address)
	if err != nil {
		return ChequeFunding{}, connect.NewError(connect.CodeUnavailable, fmt.Errorf("query UTXOs of %s: %w", cheque.Address, err).Error()).WithCause(err)
	}
	stored := cheque.Outputs

	ownSweep := lo.FromPtr(cheque.SweptTxid)
	// Only a cheque that never held coins skips the spend history.
	var spends []ChequeSpend
	if len(stored) > 0 || len(utxos) > 0 || cheque.ActualAmountSats != nil || cheque.SweptTxid != nil {
		spends, err = e.chain.AddressSpends(ctx, cheque.Address)
		if err != nil {
			return ChequeFunding{}, connect.NewError(connect.CodeUnavailable, fmt.Errorf("query spends of %s: %w", cheque.Address, err).Error()).WithCause(err)
		}
	}

	gone, err := e.ownSweepGone(ctx, ownSweep, stored, utxos, spends)
	if err != nil {
		return ChequeFunding{}, connect.NewError(connect.CodeUnavailable, fmt.Errorf("query sweep %s: %w", ownSweep, err).Error()).WithCause(err)
	}
	if gone {
		ownSweep = ""
	}

	outputs := chequeOutputs(stored, utxos, spends, ownSweep)
	onCheck := lo.SumBy(outputs, func(out cheques.FundingOutput) uint64 {
		return lo.Ternary(out.SpentTxid == "", uint64(out.ValueSats), 0)
	})

	var sweptTxid *string
	if len(outputs) > 0 && onCheck == 0 {
		sweptTxid = lo.ToPtr(sweptExternally)
		if ownSweep != "" && lo.ContainsBy(outputs, func(out cheques.FundingOutput) bool { return out.SpentTxid == ownSweep }) {
			sweptTxid = &ownSweep
		}
	}

	// A swept cheque from before output rows keeps its receipt when the chain
	// holds no history for it.
	keepLegacySweep := len(outputs) == 0 && len(stored) == 0 && cheque.SweptTxid != nil && cheque.ActualAmountSats != nil
	if !keepLegacySweep {
		if err := cheques.SyncFunding(ctx, e.db, cheque.WalletID, cheque.ID, outputs, sweptTxid); err != nil {
			return ChequeFunding{}, connect.NewError(connect.CodeInternal, fmt.Errorf("store cheque funding: %w", err).Error()).WithCause(err)
		}
	}

	updated, err := cheques.Get(ctx, e.db, cheque.WalletID, cheque.ID)
	if err != nil {
		return ChequeFunding{}, connect.NewError(connect.CodeInternal, fmt.Errorf("refetch cheque: %w", err).Error()).WithCause(err)
	}

	log.Debug().
		Int64("id", cheque.ID).
		Str("address", cheque.Address).
		Int("outputs", len(outputs)).
		Uint64("on_check_sats", updated.OnCheckSats()).
		Uint64("cashed_sats", updated.CashedSats()).
		Msg("cheque funding read")

	return ChequeFunding{
		Funded:      updated.IsFunded(),
		AmountSats:  lo.FromPtr(updated.ActualAmountSats),
		OnCheckSats: updated.OnCheckSats(),
		CashedSats:  updated.CashedSats(),
		Txids:       updated.FundedTxids,
		FundedAt:    updated.FundedAt,
	}, nil
}

// ownSweepGone reports whether the own sweep of a cheque left the chain: the
// chain holds a coin it spent, lists no spend by it, and holds no such
// transaction. The chain can list the sweep late, so only the last answer
// proves it gone.
func (e *ChequeEngine) ownSweepGone(ctx context.Context, ownSweep string, stored []cheques.FundingOutput, utxos []ChequeUTXO, spends []ChequeSpend) (bool, error) {
	if ownSweep == "" || ownSweep == sweptExternally {
		return false, nil
	}
	if lo.ContainsBy(spends, func(s ChequeSpend) bool { return s.SpentBy == ownSweep }) {
		return false, nil
	}
	sweptByOwn := lo.FilterMap(stored, func(out cheques.FundingOutput, _ int) (string, bool) {
		return out.Outpoint(), out.SpentTxid == ownSweep
	})
	unspentAgain := lo.ContainsBy(utxos, func(u ChequeUTXO) bool {
		return lo.Contains(sweptByOwn, cheques.FundingOutput{Txid: u.TxID, Vout: u.Vout}.Outpoint())
	})
	if !unspentAgain {
		return false, nil
	}
	found, err := e.chain.HasTransaction(ctx, ownSweep)
	if err != nil {
		return false, err
	}
	return !found, nil
}

// chequeOutputs merges the stored outputs of a cheque with what the chain
// holds now. A spend on the chain or the own sweep marks an output spent. A
// stored output that the chain neither holds nor spends goes away.
func chequeOutputs(stored []cheques.FundingOutput, utxos []ChequeUTXO, spends []ChequeSpend, ownSweep string) []cheques.FundingOutput {
	byOutpoint := map[string]cheques.FundingOutput{}
	var order []string
	put := func(out cheques.FundingOutput) {
		key := out.Outpoint()
		old, seen := byOutpoint[key]
		if !seen {
			order = append(order, key)
		}
		if out.BlockHeight == 0 {
			out.BlockHeight = old.BlockHeight
		}
		if out.SpentTxid == "" {
			out.SpentTxid = old.SpentTxid
			out.SpentHeight = old.SpentHeight
		}
		byOutpoint[key] = out
	}
	for _, out := range stored {
		// The chain can list the own sweep late; every other spend comes from the chain.
		if out.SpentTxid != "" && out.SpentTxid == ownSweep {
			put(out)
		}
	}
	for _, s := range spends {
		put(cheques.FundingOutput{Txid: s.TxID, Vout: s.Vout, ValueSats: s.ValueSats, SpentTxid: s.SpentBy, SpentHeight: s.SpentHeight})
	}
	for _, u := range utxos {
		// A chain source can list a coin for a short time after its spend, so
		// put keeps a known spend.
		put(cheques.FundingOutput{Txid: u.TxID, Vout: u.Vout, ValueSats: u.ValueSats, BlockHeight: u.Height})
	}
	heights := lo.SliceToMap(stored, func(out cheques.FundingOutput) (string, uint32) { return out.Outpoint(), out.BlockHeight })
	return lo.Map(order, func(key string, _ int) cheques.FundingOutput {
		out := byOutpoint[key]
		if out.BlockHeight == 0 {
			out.BlockHeight = heights[key]
		}
		return out
	})
}

// ChequeSweep is a broadcast sweep.
type ChequeSweep struct {
	Txid           string
	AmountSats     uint64
	ReceiveSats    uint64
	FeeSatPerVbyte uint64
}

// Sweep sends all coins of a private key to the destination and marks its stored cheque as swept.
func (e *ChequeEngine) Sweep(
	ctx context.Context, wifKey *btcutil.WIF, destination string, feeSatPerVbyte uint64,
) (ChequeSweep, error) {
	log := zerolog.Ctx(ctx)

	candidates, err := SweepCandidates(wifKey, e.chainParams)
	if err != nil {
		return ChequeSweep{}, connect.NewError(connect.CodeInternal, err.Error()).WithCause(err)
	}
	// A funding read must not store the chain from before the broadcast over the sweep.
	defer e.addressLocks.lock(lo.Map(candidates, func(c SweepCandidate, _ int) string { return c.Address })...)()

	sources, err := ResolveSweepSources(ctx, e.chain, wifKey, e.chainParams)
	if err != nil {
		return ChequeSweep{}, connect.NewError(connect.CodeUnavailable, fmt.Errorf("query UTXOs: %w", err).Error()).WithCause(err)
	}
	if sources.OutputCount() == 0 {
		return ChequeSweep{}, connect.NewError(connect.CodeNotFound, "no funds found at this address")
	}

	totalAmount := sources.TotalSats()
	addresses := lo.Map(sources, func(source SweepSource, _ int) string { return source.Address })

	log.Debug().Strs("addresses", addresses).Msg("sweep cheque: sweeping")

	type sweptCheque struct {
		cheque *cheques.Cheque
		source SweepSource
	}
	var swept []sweptCheque
	for _, source := range sources {
		cheque, err := cheques.GetUnsweptByAddress(ctx, e.db, source.Address)
		switch {
		case errors.Is(err, sql.ErrNoRows):
		case err != nil:
			return ChequeSweep{}, connect.NewError(connect.CodeInternal, fmt.Errorf("find cheque at %s: %w", source.Address, err).Error()).WithCause(err)
		default:
			// The stored outputs must match the chain before the sweep marks its spends.
			if _, err := e.checkFunding(ctx, cheque); err != nil {
				return ChequeSweep{}, err
			}
			swept = append(swept, sweptCheque{cheque: cheque, source: source})
		}
	}

	feeSatPerVbyte, err = e.SweepFeeRate(ctx, feeSatPerVbyte)
	if err != nil {
		return ChequeSweep{}, err
	}

	unsignedTx, err := BuildSweepTx(sources, destination, feeSatPerVbyte, e.chainParams)
	switch {
	case errors.Is(err, ErrInvalidSweep):
		return ChequeSweep{}, connect.NewError(connect.CodeInvalidArgument, fmt.Errorf("build transaction: %w", err).Error()).WithCause(err)
	case err != nil:
		return ChequeSweep{}, connect.NewError(connect.CodeInternal, fmt.Errorf("build transaction: %w", err).Error()).WithCause(err)
	}

	signedTx, err := SignSweepTx(unsignedTx, sources, wifKey, e.chainParams)
	if err != nil {
		return ChequeSweep{}, connect.NewError(connect.CodeInternal, fmt.Errorf("sign transaction: %w", err).Error()).WithCause(err)
	}

	var txBytes bytes.Buffer
	if err := signedTx.Serialize(&txBytes); err != nil {
		return ChequeSweep{}, connect.NewError(connect.CodeInternal, fmt.Errorf("serialize transaction: %w", err).Error()).WithCause(err)
	}

	txid, err := e.chain.Broadcast(ctx, hex.EncodeToString(txBytes.Bytes()))
	if err != nil {
		return ChequeSweep{}, fmt.Errorf("broadcast transaction: %w", err)
	}

	for _, s := range swept {
		cheque := s.cheque
		spent := lo.Map(s.source.UTXOs, func(utxo ChequeUTXO, _ int) cheques.FundingOutput {
			return cheques.FundingOutput{Txid: utxo.TxID, Vout: utxo.Vout, ValueSats: utxo.ValueSats, BlockHeight: utxo.Height}
		})
		if err := cheques.RecordSweep(ctx, e.db, cheque.WalletID, cheque.ID, txid, spent); err != nil {
			return ChequeSweep{}, connect.NewError(connect.CodeInternal, fmt.Errorf("mark cheque %d swept by %s: %w", cheque.ID, txid, err).Error()).WithCause(err)
		}
	}

	log.Info().
		Strs("from", addresses).
		Str("to", destination).
		Str("txid", txid).
		Uint64("amount_sats", totalAmount).
		Msg("cheque swept successfully")

	return ChequeSweep{
		Txid:           txid,
		AmountSats:     totalAmount,
		ReceiveSats:    uint64(signedTx.TxOut[0].Value),
		FeeSatPerVbyte: feeSatPerVbyte,
	}, nil
}

// SweepFeeRate gives the sweep fee rate in sat/vB: requested, or the 6-block
// estimate when requested is zero.
func (e *ChequeEngine) SweepFeeRate(ctx context.Context, requested uint64) (uint64, error) {
	if requested > 0 {
		return requested, nil
	}
	rate, err := e.chain.FeeRateSatPerVByte(ctx, 6)
	if err != nil {
		return 0, connect.NewError(connect.CodeUnavailable, fmt.Errorf("estimate fee: %w", err).Error()).WithCause(err)
	}
	return uint64(math.Ceil(rate)), nil
}

// Start runs cheque recovery in the background. The returned channel closes
// when recovery exits.
func (e *ChequeEngine) Start(ctx context.Context) <-chan struct{} {
	log := zerolog.Ctx(ctx)
	log.Info().Msg("cheque engine started")

	done := make(chan struct{})
	go func() {
		defer close(done)
		e.recoverChequesOnUnlock(ctx)
	}()
	return done
}

// RecoverWallet stores each funded cheque of the wallet seed that the chain
// holds, keeps each cashed cheque key from a new cheque, and gives the wallet
// the cheques of its seed that a removed wallet owned. After the first scan of
// a run it reads only the deleted cheques. It returns the number of funded
// cheques found.
func (e *ChequeEngine) RecoverWallet(ctx context.Context, walletID string) (int, error) {
	log := zerolog.Ctx(ctx)

	scanLock := e.walletScanLock(walletID)
	scanLock.Lock()
	defer scanLock.Unlock()

	firstScan := !e.isRecovered(walletID)
	var recoveries []ChequeRecovery
	var err error
	var cashed []ChequeKey
	if firstScan {
		var scan ChequeScan
		scan, err = e.ScanForFunds(ctx, walletID, chequeGapLimit)
		recoveries, cashed = scan.Funded, scan.Cashed
	} else {
		recoveries, err = e.scanDeletedCheques(ctx, walletID)
	}
	if connect.CodeOf(err) == connect.CodeFailedPrecondition {
		log.Debug().Str("wallet_id", walletID).Msg("cheque recovery: skip wallet with no seed")
		e.markRecovered(walletID)
		return 0, nil
	}
	if err != nil {
		return 0, err
	}

	if firstScan {
		if err := e.adoptChequesOfRemovedWallets(ctx, walletID, recoveries); err != nil {
			return 0, err
		}
	}
	for _, recovery := range recoveries {
		if err := cheques.CreateOrUpdateFromRecoveryVersioned(
			ctx, e.db, walletID, recovery.Index, recovery.Address, recovery.Outputs, recovery.Amount, recovery.KeyVersion, recovery.KeyDomain, recovery.KeyScope,
		); err != nil {
			return 0, fmt.Errorf("save recovered cheque %d: %w", recovery.Index, err)
		}
	}

	for _, key := range cashed {
		if err := cheques.ReserveIndex(ctx, e.db, walletID, key.Index, key.KeyVersion, key.KeyDomain); err != nil {
			return 0, fmt.Errorf("reserve cashed cheque index %d: %w", key.Index, err)
		}
	}

	if len(recoveries) > 0 {
		log.Info().
			Str("wallet_id", walletID).
			Int("count", len(recoveries)).
			Msg("found funded cheques during recovery scan")
	}
	e.markRecovered(walletID)
	return len(recoveries), nil
}

func (e *ChequeEngine) walletScanLock(walletID string) *sync.Mutex {
	e.recoverMu.Lock()
	defer e.recoverMu.Unlock()
	lock, ok := e.scanLocks[walletID]
	if !ok {
		lock = &sync.Mutex{}
		e.scanLocks[walletID] = lock
	}
	return lock
}

func (e *ChequeEngine) isRecovered(walletID string) bool {
	e.recoverMu.Lock()
	defer e.recoverMu.Unlock()
	return e.recovered[walletID]
}

func (e *ChequeEngine) markRecovered(walletID string) {
	e.recoverMu.Lock()
	defer e.recoverMu.Unlock()
	e.recovered[walletID] = true
}

func (e *ChequeEngine) adoptChequesOfRemovedWallets(ctx context.Context, walletID string, recoveries []ChequeRecovery) error {
	seedHex, err := e.walletEngine.GetWalletSeed(ctx, walletID)
	if err != nil {
		return err
	}
	_, domain, err := e.chequeRoot(ctx, walletID, seedHex, e.network)
	if err != nil {
		return err
	}
	wallets, err := e.walletEngine.GetAllWallets(ctx)
	if err != nil {
		return fmt.Errorf("list wallets: %w", err)
	}
	live := lo.Map(wallets, func(w WalletInfo, _ int) string { return w.ID })
	legacy := lo.FilterMap(recoveries, func(r ChequeRecovery, _ int) (string, bool) { return r.Address, r.KeyVersion == 0 })
	return cheques.AdoptFromRemovedWallets(ctx, e.db, walletID, live, domain, legacy)
}

// recoverChequesOnUnlock waits for wallet unlock, then recovers cheques for all wallets
func (e *ChequeEngine) recoverChequesOnUnlock(ctx context.Context) {
	log := zerolog.Ctx(ctx)

	log.Debug().Msg("waiting for wallet unlock for cheque recovery")

	for {
		unlocked, err := e.walletEngine.IsUnlocked(ctx)
		if err != nil {
			log.Debug().Err(err).Msg("cheque recovery: read the wallet state")
		}
		if unlocked {
			break
		}
		select {
		case <-ctx.Done():
			return
		case <-time.After(time.Second):
		}
	}

	log.Info().Msg("wallet unlocked, recovering cheques for all wallets")

	wallets, err := e.walletEngine.GetAllWallets(ctx)
	if err != nil {
		log.Error().Err(err).Msg("cheque recovery: get wallets")
		return
	}

	totalRecoveries := 0
	pending := wallets
	warned := map[string]bool{}
	for {
		var failed []WalletInfo
		for _, wallet := range pending {
			count, err := e.RecoverWallet(ctx, wallet.ID)
			if err != nil {
				// The chain source refuses reads while it boots, so scan again
				// later. A failure that stays is reported one time.
				level := zerolog.WarnLevel
				if IsBitcoinCoreStartupError(err.Error()) || warned[wallet.ID] {
					level = zerolog.DebugLevel
				}
				warned[wallet.ID] = true
				log.WithLevel(level).Err(err).Str("wallet_id", wallet.ID).Msg("scan wallet for cheque funds")
				failed = append(failed, wallet)
				continue
			}
			totalRecoveries += count
		}

		if len(failed) == 0 {
			break
		}
		pending = failed
		select {
		case <-ctx.Done():
			return
		case <-time.After(e.scanRetry):
		}
	}

	if totalRecoveries == 0 {
		log.Info().Msg("no funded cheques found during recovery scan across all wallets")
	} else {
		log.Info().Int("total_count", totalRecoveries).Msg("cheque recovery scan complete")
	}
}
