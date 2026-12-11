package api

import (
	"context"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"slices"
	"sort"
	"strings"

	"connectrpc.com/connect/v2"
	"github.com/btcsuite/btcd/wire"

	pb "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/explorer/v1"
	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/rpc"
	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/sidechain/sidechainesplora"
)

// withdrawalPayout is what a withdrawal pays out. The two spellings both
// appear on the wire: get_transaction writes the plain pair, and the human
// readable form renames them.
type withdrawalPayout struct {
	Value       uint64 `json:"value"`
	MainFee     uint64 `json:"main_fee"`
	ValueSats   uint64 `json:"value_sats"`
	MainFeeSats uint64 `json:"main_fee_sats"`
	MainAddress string `json:"main_address"`
}

// contentWithdrawal is a withdrawal output as a chain writes it. A plain
// output names it Withdrawal, and a filled one names it BitcoinWithdrawal.
type contentWithdrawal struct {
	Withdrawal        *withdrawalPayout `json:"Withdrawal"`
	BitcoinWithdrawal *withdrawalPayout `json:"BitcoinWithdrawal"`
}

// nodeBundle is the pending withdrawal bundle as a node writes it.
//
// The payouts sit in spend_utxos, as [outpoint, output] pairs. The tx beside
// them is the mainchain transaction, and its outputs carry no content.
type nodeBundle struct {
	HeightCreated uint32            `json:"height_created"`
	SpendUtxos    []json.RawMessage `json:"spend_utxos"`
	Tx            *blindedTx        `json:"tx"`
}

// blindedTx is the bundle's M6 with no inputs, as the node writes it.
type blindedTx struct {
	Version  int32             `json:"version"`
	LockTime uint32            `json:"lock_time"`
	Input    []json.RawMessage `json:"input"`
	Output   []struct {
		Value        int64  `json:"value"`
		ScriptPubkey string `json:"script_pubkey"`
	} `json:"output"`
}

// m6id is the txid of the blinded M6, in the node's hex order, or "" if the tx cannot be read.
func (tx *blindedTx) m6id() string {
	if tx == nil || len(tx.Input) != 0 || len(tx.Output) == 0 {
		return ""
	}
	msg := wire.NewMsgTx(tx.Version)
	msg.LockTime = tx.LockTime
	for _, o := range tx.Output {
		script, err := hex.DecodeString(o.ScriptPubkey)
		if err != nil {
			return ""
		}
		msg.AddTxOut(wire.NewTxOut(o.Value, script))
	}
	return msg.TxHash().String()
}

// spentOutput reads the output half of one spend_utxos pair.
type spentOutput struct {
	Content json.RawMessage `json:"content"`
}

// parseBundle reads the node's own bundle JSON into the explorer shape. A
// chain with no bundle answers a message that says so.
func parseBundle(raw json.RawMessage) *pb.WithdrawalBundle {
	out := &pb.WithdrawalBundle{MaxWeight: maxWithdrawalBundleWeight}
	if len(raw) == 0 || string(raw) == "null" {
		return out
	}
	var bundle nodeBundle
	if err := json.Unmarshal(raw, &bundle); err != nil {
		return out
	}

	for _, pair := range bundle.SpendUtxos {
		var spent []json.RawMessage
		if err := json.Unmarshal(pair, &spent); err != nil || len(spent) != 2 {
			continue
		}
		var output spentOutput
		if err := json.Unmarshal(spent[1], &output); err != nil {
			continue
		}
		w, ok := readWithdrawal(output.Content)
		if !ok {
			continue
		}
		out.Withdrawals = append(out.Withdrawals, w)
	}
	if len(out.Withdrawals) == 0 {
		return out
	}

	// The bundle pays the highest mainchain fee first, which is the order the
	// chain itself takes them in.
	sort.SliceStable(out.Withdrawals, func(i, j int) bool {
		return out.Withdrawals[i].MainFeeSats > out.Withdrawals[j].MainFeeSats
	})

	out.Present = true
	out.HeightCreated = bundle.HeightCreated
	out.M6Id = bundle.Tx.m6id()
	weight := uint32(baseWithdrawalBundleWeight)
	for _, w := range out.Withdrawals {
		weight += weightPerWithdrawalOutput
		w.CumulativeWeight = weight
		out.TotalValueSats += w.ValueSats
		out.TotalMainFeesSats += w.MainFeeSats
	}
	out.TotalWeight = weight
	return out
}

// readWithdrawal reads one withdrawal output. An output that carries a plain
// value is not part of the payout, so it answers false.
func readWithdrawal(raw json.RawMessage) (*pb.Withdrawal, bool) {
	var content contentWithdrawal
	if err := json.Unmarshal(raw, &content); err != nil {
		return nil, false
	}
	payout := content.Withdrawal
	if payout == nil {
		payout = content.BitcoinWithdrawal
	}
	if payout == nil {
		return nil, false
	}
	return &pb.Withdrawal{
		MainAddress: payout.MainAddress,
		ValueSats:   int64(max(payout.Value, payout.ValueSats)),
		MainFeeSats: int64(max(payout.MainFee, payout.MainFeeSats)),
	}, true
}

// contentValue reads the sats a plain output holds. A single asset chain
// names it Value, and a multi asset chain names it BitcoinSats.
func contentValue(raw json.RawMessage) int64 {
	var content struct {
		Value       *int64 `json:"Value"`
		BitcoinSats *int64 `json:"BitcoinSats"`
	}
	if err := json.Unmarshal(raw, &content); err != nil {
		return 0
	}
	switch {
	case content.Value != nil:
		return *content.Value
	case content.BitcoinSats != nil:
		return *content.BitcoinSats
	}
	return 0
}

// newTransaction reads one indexed transaction into the explorer shape.
func newTransaction(tx sidechainesplora.Tx) *pb.Transaction {
	out := &pb.Transaction{
		Txid:        tx.Txid,
		Kind:        pb.Kind_KIND_TRANSFER,
		FeeSats:     tx.Fee,
		SizeBytes:   int64(tx.Size),
		Confirmed:   tx.Status.Confirmed,
		BlockHeight: tx.Status.BlockHeight,
		BlockHash:   tx.Status.BlockHash,
		BlockTime:   tx.Status.BlockTime,
	}

	for _, in := range tx.Vin {
		coin := &pb.Coin{Txid: in.Txid, Vout: in.Vout}
		if in.Prevout != nil {
			coin.Address = in.Prevout.ScriptPubKeyAddress
			coin.ValueSats = in.Prevout.Value
			coin.OutpointKind = in.Prevout.OutpointKind
			coin.ContentType = in.Prevout.ContentType
			if in.Prevout.OutpointKind == sidechainesplora.KindDeposit {
				out.Kind = pb.Kind_KIND_DEPOSIT
			}
		}
		out.Inputs = append(out.Inputs, coin)
	}

	for _, o := range tx.Vout {
		coin := &pb.Coin{
			Address:      o.ScriptPubKeyAddress,
			ValueSats:    o.Value,
			OutpointKind: o.OutpointKind,
			ContentType:  o.ContentType,
		}
		if w, ok := readWithdrawal(o.Content); ok {
			coin.MainAddress = w.MainAddress
			coin.MainFeeSats = w.MainFeeSats
			// The index stores what the coin cost, which is the payout and
			// the mainchain fee together. The two read back apart.
			coin.ValueSats = w.ValueSats
			out.Kind = pb.Kind_KIND_WITHDRAWAL
		}
		out.Outputs = append(out.Outputs, coin)
	}
	return out
}

// nodeBundleRecord is one bundle as get_withdrawal_bundle writes it. Info is
// {"Known": bundle} when the node built the bundle, and "Unknown" or
// {"UnknownConfirmed": ...} when it only saw the mainchain hold it.
type nodeBundleRecord struct {
	Info   json.RawMessage `json:"info"`
	Status string          `json:"status"`
}

// nodeWithdrawalBundle reads one bundle the node knows by hash. The enforcer
// sends an M6ID in consensus byte order, and a node reads it as a txid.
func nodeWithdrawalBundle(ctx context.Context, src source, consensusM6id string) (*pb.WithdrawalBundle, error) {
	m6id, err := reverseHex(consensusM6id)
	if err != nil {
		return nil, connect.Errorf(connect.CodeInvalidArgument, "read the m6id: %v", err)
	}
	raw, err := src.node.CallRaw(ctx, "get_withdrawal_bundle", []string{m6id})
	if rpc.LacksMethod(err) {
		return nil, connect.Errorf(connect.CodeUnimplemented,
			"this %s node serves no get_withdrawal_bundle, so it cannot read a submitted bundle", src.name)
	}
	if err != nil {
		return nil, connect.NewError(connect.CodeUnavailable, err.Error()).WithCause(err)
	}
	return parseBundleRecord(src.name, m6id, raw)
}

func parseBundleRecord(chain, m6id string, raw json.RawMessage) (*pb.WithdrawalBundle, error) {
	if len(raw) == 0 || string(raw) == "null" {
		return nil, connect.Errorf(connect.CodeNotFound, "%s holds no bundle %s", chain, m6id)
	}
	var record nodeBundleRecord
	if err := json.Unmarshal(raw, &record); err != nil {
		return nil, connect.Errorf(connect.CodeInternal, "read bundle %s: %v", m6id, err)
	}
	var info struct {
		Known json.RawMessage `json:"Known"`
	}
	if err := json.Unmarshal(record.Info, &info); err != nil || len(info.Known) == 0 {
		return nil, connect.Errorf(connect.CodeFailedPrecondition,
			"%s did not build bundle %s, so it holds no withdrawals for it", chain, m6id)
	}
	bundle := parseBundle(info.Known)
	bundle.M6Id = m6id
	return bundle, nil
}

func reverseHex(in string) (string, error) {
	b, err := hex.DecodeString(strings.TrimSpace(in))
	if err != nil {
		return "", err
	}
	if len(b) != 32 {
		return "", fmt.Errorf("want 32 bytes, got %d", len(b))
	}
	slices.Reverse(b)
	return hex.EncodeToString(b), nil
}
