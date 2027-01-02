package wallet

import (
	"bytes"
	"context"
	"encoding/hex"
	"fmt"
	"math"
	"sort"
	"strings"
	"time"

	"connectrpc.com/connect/v2"
	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/config"
	"github.com/btcsuite/btcd/chaincfg"
	"github.com/btcsuite/btcd/txscript"
	"github.com/btcsuite/btcd/wire"
	"github.com/samber/lo"
)

// SendPreview is the fee and size of a send that the backend built but did
// not sign or broadcast.
type SendPreview struct {
	FeeSats     int64
	VsizeVBytes int64
	// Inputs are the coins the send spends. A send that pins them pays FeeSats.
	Inputs []RequiredInput
	// Outputs are the outputs of the send, with the change.
	Outputs []SendPreviewOutput
}

// SendPreviewOutput is one output of a previewed send. Address is the
// destination as the request names it, and empty for change and OP_RETURN.
type SendPreviewOutput struct {
	Address    string
	AmountSats int64
	IsChange   bool
}

// previewOutputs names the outputs of tx. changePos is -1 for a send with no
// change.
func previewOutputs(tx *wire.MsgTx, req SendRequest, changePos int, net *chaincfg.Params) ([]SendPreviewOutput, error) {
	addresses := make(map[string]string, len(req.DestinationsSats))
	for address := range req.DestinationsSats {
		out, err := outputToTxOut(TxOutSpec{Address: address}, net)
		if err != nil {
			return nil, err
		}
		addresses[string(out.PkScript)] = address
	}
	return lo.Map(tx.TxOut, func(out *wire.TxOut, i int) SendPreviewOutput {
		if i == changePos {
			return SendPreviewOutput{AmountSats: out.Value, IsChange: true}
		}
		return SendPreviewOutput{Address: addresses[string(out.PkScript)], AmountSats: out.Value}
	}), nil
}

// signedVsize is the vsize of tx after its inputs are signed. inputWeights
// holds the full weight of each input, in the order of tx.TxIn.
func signedVsize(tx *wire.MsgTx, inputWeights []int) (int64, error) {
	if len(inputWeights) != len(tx.TxIn) {
		return 0, fmt.Errorf("have %d input weights for %d inputs", len(inputWeights), len(tx.TxIn))
	}
	const unsignedInputBytes = 32 + 4 + 1 + 4
	const segwitMarkerAndFlagWeight = 2
	weight := (tx.SerializeSizeStripped()-unsignedInputBytes*len(tx.TxIn))*4 + segwitMarkerAndFlagWeight
	for _, w := range inputWeights {
		weight += w
	}
	return int64((weight + 3) / 4), nil
}

func refuseExcludedRequiredInputs(req SendRequest) error {
	for _, ex := range req.ExcludedInputs {
		for _, in := range req.RequiredInputs {
			if in.TxID == ex.TxID && in.Vout == ex.Vout {
				return connect.Errorf(connect.CodeInvalidArgument,
					"input %s:%d is both required and excluded", in.TxID, in.Vout)
			}
		}
	}
	return nil
}

// requireSendPreviewFee refuses a payment preview with no rate and no fixed
// fee. A send with only an OP_RETURN output can take the send default.
func requireSendPreviewFee(req SendRequest) error {
	if req.FeeRateSatPerVB <= 0 && req.FixedFeeSats <= 0 && (len(req.DestinationsSats) > 0 || len(req.RawOutputs) > 0) {
		return connect.NewError(connect.CodeInvalidArgument, "a send preview needs a fee rate or a fixed fee")
	}
	return nil
}

// PreviewSend builds the send as Send does, at req's fee rate or fixed fee, and
// reports its coins, outputs, fee and size without a signature or a broadcast.
func (p *CoreBackend) PreviewSend(ctx context.Context, walletID string, req SendRequest) (_ *SendPreview, err error) {
	if err := requireSendPreviewFee(req); err != nil {
		return nil, err
	}
	if err := refuseExcludedRequiredInputs(req); err != nil {
		return nil, err
	}
	name, err := p.walletName(ctx, walletID)
	if err != nil {
		return nil, err
	}
	p.previewRunMu.Lock()
	defer p.previewRunMu.Unlock()
	unlock, err := p.lockFrozenCoins(ctx, walletID, name)
	if err != nil {
		return nil, err
	}
	defer unlock()
	if len(req.ExcludedInputs) > 0 {
		excluded := lo.Map(req.ExcludedInputs, func(in RequiredInput, _ int) RawInput {
			return RawInput{TxID: in.TxID, Vout: in.Vout}
		})
		if err := p.rpc.LockUnspent(ctx, name, false, excluded); err != nil {
			return nil, fmt.Errorf("lock excluded inputs: %w", err)
		}
		defer func() {
			free, cancel := context.WithTimeout(context.WithoutCancel(ctx), 30*time.Second)
			defer cancel()
			if unlockErr := p.rpc.LockUnspent(free, name, true, excluded); unlockErr != nil && err == nil {
				err = fmt.Errorf("unlock excluded inputs: %w", unlockErr)
			}
		}()
	}

	protect := ReplayProtect(p.svc.Network(), req.AllowReplay)
	locktime := uint32(0)
	if protect {
		if locktime, err = config.ECashReplayLockTime(); err != nil {
			return nil, err
		}
	}
	outputs, totalDestinationSats := buildSendOutputs(req)
	inputs := make([]RawInput, 0, len(req.RequiredInputs))
	for _, in := range req.RequiredInputs {
		inputs = append(inputs, RawInput{TxID: in.TxID, Vout: in.Vout})
	}

	// Core picks the change type from the destination types, so one cached
	// change address serves one set of destination kinds.
	kinds := lo.Uniq(lo.Map(lo.Keys(req.DestinationsSats), func(addr string, _ int) string {
		return fmt.Sprint(addressKind(addr, p.net()))
	}))
	sort.Strings(kinds)
	if req.FixedFeeSats > 0 {
		// A fixed-fee send takes its change type from the wallet.
		kinds = []string{"fixed"}
	}
	changeKey := p.net().Name + "|" + name + "|" + strings.Join(kinds, ",")
	p.previewMu.Lock()
	changeAddress := p.previewChange[changeKey]
	p.previewMu.Unlock()

	var funded *FundRawTransactionResult
	if req.FixedFeeSats > 0 {
		funded, err = p.fixedFeeRawTx(ctx, walletID, name, req, inputs, outputs, totalDestinationSats, 0, locktime, changeAddress)
	} else {
		if inputs, err = p.coinOrderInputs(ctx, walletID, req, inputs, outputs); err != nil {
			return nil, err
		}
		funded, err = p.fundWithCoreSelection(ctx, walletID, name, req, inputs, outputs, locktime, protect, changeAddress)
	}
	if err != nil {
		return nil, err
	}
	raw, err := hex.DecodeString(funded.Hex)
	if err != nil {
		return nil, fmt.Errorf("decode funded transaction: %w", err)
	}
	var tx wire.MsgTx
	if err := tx.DeserializeNoWitness(bytes.NewReader(raw)); err != nil {
		return nil, fmt.Errorf("decode funded transaction: %w", err)
	}
	if changeAddress == "" && funded.ChangePos >= 0 {
		if funded.ChangePos >= len(tx.TxOut) {
			return nil, fmt.Errorf("change position %d is past %d outputs", funded.ChangePos, len(tx.TxOut))
		}
		_, addrs, _, err := txscript.ExtractPkScriptAddrs(tx.TxOut[funded.ChangePos].PkScript, p.net())
		if err != nil {
			return nil, fmt.Errorf("read change address: %w", err)
		}
		if len(addrs) != 1 {
			return nil, fmt.Errorf("change output pays %d addresses", len(addrs))
		}
		p.previewMu.Lock()
		if p.previewChange == nil {
			p.previewChange = make(map[string]string)
		}
		p.previewChange[changeKey] = addrs[0].EncodeAddress()
		p.previewMu.Unlock()
	}

	utxos, err := p.rpc.ListUnspentMinConf(ctx, name, 0)
	if err != nil {
		return nil, fmt.Errorf("list unspent: %w", err)
	}
	byOutpoint := make(map[string]UTXO, len(utxos))
	for _, u := range utxos {
		byOutpoint[fmt.Sprintf("%s:%d", u.TxID, u.Vout)] = u
	}
	weights := make([]int, 0, len(tx.TxIn))
	spent := make([]RequiredInput, 0, len(tx.TxIn))
	for _, in := range tx.TxIn {
		outpoint := in.PreviousOutPoint.String()
		u, ok := byOutpoint[outpoint]
		if !ok {
			return nil, fmt.Errorf("funded input %s is not a wallet UTXO", outpoint)
		}
		w, err := InputWeightUnits(u.Descriptor)
		if err != nil {
			return nil, fmt.Errorf("size input %s: %w", outpoint, err)
		}
		weights = append(weights, w)
		spent = append(spent, RequiredInput{
			TxID: u.TxID, Vout: u.Vout, AmountSats: int64(math.Round(u.Amount * 1e8)),
		})
	}
	vsize, err := signedVsize(&tx, weights)
	if err != nil {
		return nil, err
	}
	outs, err := previewOutputs(&tx, req, funded.ChangePos, p.net())
	if err != nil {
		return nil, err
	}
	preview := &SendPreview{
		FeeSats: int64(math.Round(funded.Fee * 1e8)), VsizeVBytes: vsize, Inputs: spent, Outputs: outs,
	}
	floor := 0.0
	if req.FixedFeeSats > 0 {
		if floor, err = p.rpc.MempoolMinFeeRate(ctx); err != nil {
			return nil, fmt.Errorf("read the relay fee floor: %w", err)
		}
	}
	if err := checkRelayable(preview, req, floor, p.net()); err != nil {
		return nil, err
	}
	return preview, nil
}

// checkRelayable refuses a send that nodes do not relay: a payment below dust,
// or a fixed fee below floorSatPerVB or above the broadcast limit. Core funding
// and the electrum fee rate already keep a rate send inside that range.
func checkRelayable(preview *SendPreview, req SendRequest, floorSatPerVB float64, net *chaincfg.Params) error {
	for _, out := range preview.Outputs {
		if out.IsChange || out.Address == "" {
			continue
		}
		if minimum := dustThreshold(addressKind(out.Address, net)); out.AmountSats < minimum {
			return connect.Errorf(connect.CodeInvalidArgument,
				"the payment to %s is %d sats. Nodes relay a payment of %d sats or more.", out.Address, out.AmountSats, minimum)
		}
	}
	if req.FixedFeeSats <= 0 || preview.VsizeVBytes <= 0 {
		return nil
	}
	rate := float64(preview.FeeSats) / float64(preview.VsizeVBytes)
	if rate < floorSatPerVB {
		return connect.Errorf(connect.CodeInvalidArgument,
			"the fee of %d sats is %.2f sat/vB. Nodes relay a fee of %.2f sat/vB or more, %d sats for this send.",
			preview.FeeSats, rate, floorSatPerVB, int64(math.Ceil(floorSatPerVB*float64(preview.VsizeVBytes))))
	}
	if err := checkFeeLimit(preview.FeeSats, preview.VsizeVBytes); err != nil {
		return connect.Errorf(connect.CodeInvalidArgument, "%v.", err)
	}
	return nil
}

// checkFeeLimit refuses a fee of feeSats for vsize vbytes over the fee the
// wallet broadcasts.
func checkFeeLimit(feeSats, vsize int64) error {
	rate := float64(feeSats) / float64(vsize)
	if feeSats > MaxFeeSats || rate > MaxFeeRateSatPerVB {
		return fmt.Errorf("the fee of %d sats is %.0f sat/vB. The wallet broadcasts a fee of at most %d sats and %d sat/vB",
			feeSats, rate, MaxFeeSats, MaxFeeRateSatPerVB)
	}
	return nil
}

// PreviewSend builds the send as Send does, at req's fee rate or fixed fee, and
// reports its coins, outputs, fee and size without a signature or a broadcast.
func (p *ElectrumBackend) PreviewSend(ctx context.Context, walletID string, req SendRequest) (*SendPreview, error) {
	if err := requireSendPreviewFee(req); err != nil {
		return nil, err
	}
	if err := p.requireElectrum(walletID); err != nil {
		return nil, err
	}
	scan, err := p.scanForSend(ctx, walletID, req)
	if err != nil {
		return nil, err
	}
	packet, psbtInputs, effect, err := p.buildSendPSBT(ctx, walletID, scan, req)
	if err != nil {
		return nil, err
	}
	w := p.svc.GetWalletByID(walletID)
	if w == nil {
		return nil, fmt.Errorf("wallet %s not found", walletID)
	}
	d, err := p.walletDescriptor(w)
	if err != nil {
		return nil, err
	}

	var feeSats int64
	weights := make([]int, 0, len(psbtInputs))
	spent := make([]RequiredInput, 0, len(psbtInputs))
	for _, in := range psbtInputs {
		feeSats += in.amount
		weights = append(weights, walletInputVsize(d)*4)
		spent = append(spent, RequiredInput{
			TxID: in.outpoint.Hash.String(), Vout: int(in.outpoint.Index), AmountSats: in.amount,
		})
	}
	for _, out := range packet.UnsignedTx.TxOut {
		feeSats -= out.Value
	}
	vsize, err := signedVsize(packet.UnsignedTx, weights)
	if err != nil {
		return nil, err
	}
	changePos := -1
	if effect.change != nil {
		changePos = len(packet.UnsignedTx.TxOut) - 1
	}
	outs, err := previewOutputs(packet.UnsignedTx, req, changePos, p.params())
	if err != nil {
		return nil, err
	}
	preview := &SendPreview{FeeSats: feeSats, VsizeVBytes: vsize, Inputs: spent, Outputs: outs}
	if err := checkRelayable(preview, req, minRelayFeeRate, p.params()); err != nil {
		return nil, err
	}
	return preview, nil
}
