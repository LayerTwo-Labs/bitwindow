package wallet

import (
	"fmt"
	"maps"
	"slices"

	"connectrpc.com/connect/v2"
	"github.com/samber/lo"
)

// Shared types crossing the Backend interface. Field semantics follow
// Bitcoin Core's wallet RPC conventions and every backend must honor them:
// amounts are BTC floats, send amounts and fees are negative.

// UTXO is one unspent wallet output (listunspent shape). ReceivedAt is the
// unix time the wallet first saw or confirmed the output when the backend
// knows it directly; 0 means callers resolve it via GetWalletTransaction.
type UTXO struct {
	TxID          string  `json:"txid"`
	Vout          int     `json:"vout"`
	Address       string  `json:"address"`
	Label         string  `json:"label"`
	Amount        float64 `json:"amount"`
	Confirmations int     `json:"confirmations"`
	// BlockHeight is the absolute confirmation height. 0 when the coin is
	// unconfirmed, or when the backend counts confirmations only.
	BlockHeight int  `json:"-"`
	Spendable   bool `json:"spendable"`
	Solvable    bool `json:"solvable"`
	// Safe is true when a send of the wallet can spend the coin without a
	// pick. Core sets it false for an unconfirmed coin that another wallet sent.
	Safe       bool  `json:"safe"`
	ReceivedAt int64 `json:"-"`
	// HDPath is the BIP32 path of the owning address. Not unmarshalled: Core's
	// listunspent doesn't supply it.
	HDPath string `json:"-"`
	// Change is true when the owning address is on the wallet's internal chain.
	Change bool `json:"-"`
	// Descriptor is the output descriptor Core reports for this coin. It gives
	// the exact script kind, so the input's weight is a calculation, not a
	// guess from the address text.
	Descriptor string `json:"desc"`
	// InputWeightUnits is what spending this coin costs, for a backend that
	// knows its own script kind but reports no descriptor. 0 leaves the
	// calculation to Descriptor.
	InputWeightUnits int `json:"-"`
}

// WalletTransaction is one listtransactions entry: one row per affected
// wallet address per direction. Category is "send" or "receive" ("generate"
// / "immature" for coinbase). Amount is negative for sends; Fee is set on
// send entries only, as a negative BTC value.
type WalletTransaction struct {
	Address       string  `json:"address"`
	Category      string  `json:"category"`
	Amount        float64 `json:"amount"`
	Vout          int     `json:"vout"`
	Fee           float64 `json:"fee"`
	Confirmations int     `json:"confirmations"`
	BlockTime     int64   `json:"blocktime"`
	BlockHeight   uint32  `json:"blockheight"`
	Time          int64   `json:"time"`
	TimeReceived  int64   `json:"timereceived"`
	TxID          string  `json:"txid"`
	Label         string  `json:"label"`
	Abandoned     bool    `json:"abandoned"`
	// MaturityConfirmations is the count at which this backend can spend an
	// immature coinbase output. 0 for every other row.
	MaturityConfirmations int `json:"-"`
	// MempoolConflicts lists the mempool transactions that spend an input of
	// this one.
	MempoolConflicts []string `json:"mempoolconflicts"`
	// WalletConflicts lists the wallet transactions that spend an input of
	// this one.
	WalletConflicts []string `json:"walletconflicts"`
	// ReplacedByTxID names the fee bump of this wallet that replaced this one.
	ReplacedByTxID string `json:"replaced_by_txid"`
	// NotInMempool is true for an unconfirmed, not abandoned transaction that
	// the node holds no copy of. It cannot confirm until a node takes it again.
	NotInMempool bool `json:"-"`
}

// Replaced reports that a mempool transaction spends an input of this
// unconfirmed one, so this one cannot confirm.
func (t WalletTransaction) Replaced() bool {
	return t.Confirmations == 0 && len(t.MempoolConflicts) > 0
}

// Replacement names the transaction that spends an input of this one in its
// place, or "" when none does. live reports whether a txid can still confirm.
func (t WalletTransaction) Replacement(live func(txid string) bool) string {
	switch {
	case t.ReplacedByTxID != "":
		return t.ReplacedByTxID
	case t.Confirmations == 0 && len(t.MempoolConflicts) > 0:
		return t.MempoolConflicts[0]
	case t.Confirmations < 0:
		winner, _ := lo.Find(t.WalletConflicts, live)
		return winner
	}
	return ""
}

// Replaces lists the wallet transactions that this one took the place of. Only
// a transaction in a block or in the mempool can take the place of another.
func (t WalletTransaction) Replaces() []string {
	if t.Confirmations < 0 || t.Abandoned || t.NotInMempool || t.Replaced() {
		return nil
	}
	return t.WalletConflicts
}

// ReceivedByAddress aggregates what one wallet address has received,
// including zero-amount entries for known-but-unused addresses (minconf 0,
// so mempool receives count).
type ReceivedByAddress struct {
	Address string  `json:"address"`
	Amount  float64 `json:"amount"`
	// BalanceSats is what the address still holds. Amount counts every coin it
	// ever received, so the two part company once the address spends.
	BalanceSats   int64    `json:"-"`
	Confirmations int      `json:"confirmations"`
	Label         string   `json:"label"`
	TxIDs         []string `json:"txids"`
	Change        bool     `json:"change"`
	HDPath        string   `json:"hdpath"`
	// LastUsedAt is the unix time of the newest tx that pays to or spends from
	// the address; 0 when no tx touched it.
	LastUsedAt int64 `json:"-"`
}

// DerivedAddress is a served receive address plus the derivation it came from.
// HDPath is empty and Index -1 when the backend cannot report them.
type DerivedAddress struct {
	Address string
	HDPath  string
	Index   int32
}

// WalletTx is the wallet's view of one of its own transactions
// (gettransaction shape). TimeReceived is when this wallet first saw the
// tx; 0 when unknown (e.g. a freshly restored wallet).
type WalletTx struct {
	TxID          string  `json:"txid"`
	Amount        float64 `json:"amount"`
	Fee           float64 `json:"fee"`
	Confirmations int32   `json:"confirmations"`
	BlockTime     int64   `json:"blocktime"`
	Time          int64   `json:"time"`
	TimeReceived  int64   `json:"timereceived"`
	Hex           string  `json:"hex"`
	// Blockhash names the block that holds the tx. It is empty in the mempool.
	Blockhash string `json:"blockhash"`
	// Details holds one entry per wallet input or output. Only Core sets it.
	Details          []WalletTransaction `json:"details"`
	MempoolConflicts []string            `json:"mempoolconflicts"`
	WalletConflicts  []string            `json:"walletconflicts"`
	ReplacedByTxID   string              `json:"replaced_by_txid"`
	// Trusted is true for an unconfirmed tx that Core counts as trusted.
	Trusted bool `json:"trusted"`
}

// Replaced reports that a mempool transaction spends an input of this
// unconfirmed one, so this one cannot confirm.
func (t WalletTx) Replaced() bool {
	return t.Confirmations == 0 && len(t.MempoolConflicts) > 0
}

// Rows gives the transaction as the rows listtransactions gives for it.
func (t WalletTx) Rows() []WalletTransaction {
	rows := make([]WalletTransaction, 0, len(t.Details))
	for _, d := range t.Details {
		d.TxID = t.TxID
		d.Confirmations = int(t.Confirmations)
		d.BlockTime = t.BlockTime
		d.Time = t.Time
		d.TimeReceived = t.TimeReceived
		d.MempoolConflicts = t.MempoolConflicts
		d.WalletConflicts = t.WalletConflicts
		d.ReplacedByTxID = t.ReplacedByTxID
		rows = append(rows, d)
	}
	return withForeignInputFees(rows)
}

// withUnknownFee zeroes the fee of the rows of one tx, and adds deltaSats to
// its largest send, to another wallet where it has one. A tx that spends
// inputs of another wallet has no fee this wallet alone paid.
func withUnknownFee(rows []WalletTransaction, deltaSats int64) []WalletTransaction {
	out := slices.Clone(rows)
	output := func(row WalletTransaction) string { return fmt.Sprintf("%d:%s", row.Vout, row.Address) }
	own := make(map[string]bool)
	for _, row := range out {
		if row.Category != "send" {
			own[output(row)] = true
		}
	}
	ranksBefore := func(a, b WalletTransaction) bool {
		if own[output(a)] != own[output(b)] {
			return own[output(b)]
		}
		return a.Amount < b.Amount
	}
	target := -1
	for i, row := range out {
		out[i].Fee = 0
		if row.Category == "send" && (target < 0 || ranksBefore(row, out[target])) {
			target = i
		}
	}
	if target >= 0 {
		out[target].Amount = float64(btcToSats(out[target].Amount)+deltaSats) / 1e8
	}
	return out
}

// RawTransaction is a fully decoded transaction with chain context
// (verbose getrawtransaction shape). Confirmations is 0 for mempool txs.
type RawTransaction struct {
	TxID          string     `json:"txid"`
	Hash          string     `json:"hash"`
	Hex           string     `json:"hex"`
	Size          int32      `json:"size"`
	Vsize         int32      `json:"vsize"`
	Weight        int32      `json:"weight"`
	Version       int32      `json:"version"`
	Locktime      int32      `json:"locktime"`
	Blockhash     string     `json:"blockhash,omitempty"`
	Confirmations int32      `json:"confirmations"`
	BlockTime     int64      `json:"blocktime,omitempty"`
	Time          int64      `json:"time,omitempty"`
	Vin           []RawTxIn  `json:"vin"`
	Vout          []RawTxOut `json:"vout"`
}

// RawTxIn is one input of a decoded transaction. Coinbase is set (and TxID
// empty) for coinbase inputs.
type RawTxIn struct {
	TxID      string     `json:"txid,omitempty"`
	Vout      int        `json:"vout,omitempty"`
	Coinbase  string     `json:"coinbase,omitempty"`
	ScriptSig *ScriptSig `json:"scriptSig,omitempty"`
	Witness   []string   `json:"txinwitness,omitempty"`
	Sequence  int64      `json:"sequence"`
	// Prevout is the output this input spends, when the source sends it.
	Prevout *RawTxOut `json:"prevout,omitempty"`
}

// ScriptSig is a decoded input script.
type ScriptSig struct {
	Asm string `json:"asm"`
	Hex string `json:"hex"`
}

// RawTxOut is one output of a decoded transaction.
type RawTxOut struct {
	Value        float64      `json:"value"`
	N            int          `json:"n"`
	ScriptPubKey ScriptPubKey `json:"scriptPubKey"`
}

// ScriptPubKey is a decoded output script. Address is empty for
// non-standard and OP_RETURN ("nulldata") outputs.
type ScriptPubKey struct {
	Asm     string `json:"asm"`
	Hex     string `json:"hex"`
	Type    string `json:"type"`
	Address string `json:"address,omitempty"`
}

// RawInput identifies an outpoint to spend in a transaction under
// construction.
type RawInput struct {
	TxID string `json:"txid"`
	Vout int    `json:"vout"`
}

// FundRawTransactionResult is the funded tx. ChangePos is -1 when no
// change output was added.
type FundRawTransactionResult struct {
	Hex       string  `json:"hex"`
	Fee       float64 `json:"fee"`
	ChangePos int     `json:"changepos"`
}

// WalletCreateFundedPSBTResult is the funded PSBT. ChangePos is -1 when no
// change output was added.
type WalletCreateFundedPSBTResult struct {
	PSBT      string  `json:"psbt"`
	Fee       float64 `json:"fee"`
	ChangePos int     `json:"changepos"`
}

// WalletProcessPSBTResult is the PSBT after the wallet signs it.
type WalletProcessPSBTResult struct {
	PSBT     string `json:"psbt"`
	Complete bool   `json:"complete"`
}

// SignRawTransactionResult is the signed tx. Complete is true only when
// every input carries a valid signature.
type SignRawTransactionResult struct {
	Hex      string `json:"hex"`
	Complete bool   `json:"complete"`
}

// SendRequest is everything a backend needs to pay destinations: amounts,
// fee control (rate or fixed), an optional OP_RETURN payload, pinned inputs,
// and replay control. Backends reject fields they cannot honor.
type SendRequest struct {
	DestinationsSats      map[string]int64
	FeeRateSatPerVB       float64 // 0 = backend's own fee estimation
	FixedFeeSats          int64   // mutually exclusive with FeeRateSatPerVB
	OpReturnHex           string
	RequiredInputs        []RequiredInput
	SubtractFeeFromAmount bool
	// SubtractFeeFrom names the destination that pays the fee. Empty: the
	// sole destination pays it.
	SubtractFeeFrom string
	// AllowReplay drops the eCash network's magic nLockTime for one send, so
	// the transaction lands on Bitcoin too.
	AllowReplay bool
	// Replaceable signals BIP125, so a later transaction spending the same
	// inputs can replace this one.
	Replaceable bool
	// RawOutputs carry caller-supplied scriptPubKeys, placed in order before any
	// address/op_return outputs (e.g. a sidechain OP_DRIVECHAIN treasury output).
	RawOutputs []TxOutSpec
	// ExternalInputs are non-wallet UTXOs spent with an empty scriptSig and not
	// signed — for anyone-can-spend scripts like a sidechain CTIP.
	ExternalInputs []ExternalInput
	// ExcludedInputs are wallet coins the coin selection must leave alone.
	ExcludedInputs []RequiredInput
	// CoinOrder selects the coins when no input is pinned.
	CoinOrder CoinOrder
}

// FeePayers are the destinations whose amounts pay the fee: the named one,
// or every destination. Empty for a send that adds the fee on top.
func (r SendRequest) FeePayers() ([]string, error) {
	if !r.SubtractFeeFromAmount {
		return nil, nil
	}
	if r.SubtractFeeFrom != "" {
		if _, ok := r.DestinationsSats[r.SubtractFeeFrom]; !ok {
			return nil, connect.Errorf(connect.CodeInvalidArgument, "the fee payer %s is not a destination", r.SubtractFeeFrom)
		}
		return []string{r.SubtractFeeFrom}, nil
	}
	return slices.Sorted(maps.Keys(r.DestinationsSats)), nil
}

// feePayerIndexes are the indexes in outputs of the outputs that pay the fee.
func feePayerIndexes(req SendRequest, outputs []TxOutSpec) ([]int, error) {
	payers, err := req.FeePayers()
	if err != nil {
		return nil, err
	}
	var indexes []int
	for i, out := range outputs {
		if out.OpReturnHex == "" && out.RawScriptHex == "" && slices.Contains(payers, out.Address) {
			indexes = append(indexes, i)
		}
	}
	return indexes, nil
}

// singleFeePayerIndex is the index of the one output that pays the fee, or -1
// for a send that adds the fee on top.
func singleFeePayerIndex(req SendRequest, outputs []TxOutSpec) (int, error) {
	indexes, err := feePayerIndexes(req, outputs)
	switch {
	case err != nil:
		return -1, err
	case !req.SubtractFeeFromAmount:
		return -1, nil
	case len(indexes) != 1:
		return -1, connect.NewError(connect.CodeInvalidArgument, "subtractFeeFromAmount requires a single destination")
	}
	return indexes[0], nil
}

// RequiredInput pins one outpoint that the transaction must spend.
type RequiredInput struct {
	TxID       string
	Vout       int
	AmountSats int64
}

// ExternalInput is a UTXO the wallet does not own and does not sign; its script
// must be satisfiable with an empty scriptSig (e.g. a sidechain CTIP).
type ExternalInput struct {
	TxID            string
	Vout            int
	AmountSats      int64
	ScriptPubKeyHex string
}

// WatchKey is one private key whose address the backend must track.
type WatchKey struct {
	WIF        string // compressed-pubkey WIF private key
	RescanFrom int64  // unix time to scan from; 0 = genesis
}
