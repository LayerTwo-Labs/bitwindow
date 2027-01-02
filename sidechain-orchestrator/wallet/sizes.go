package wallet

import (
	"encoding/hex"
	"fmt"
	"math"

	"github.com/btcsuite/btcd/btcutil"
	"github.com/btcsuite/btcd/chaincfg"
	"github.com/btcsuite/btcd/wire"
)

// dustRelayFeeRate is Bitcoin Core's fixed dust relay fee (sat/vB). Dust is
// feeRate-independent: an output is dust when its value is below the cost to
// relay it plus the cost to spend it later, both at this rate.
const dustRelayFeeRate = 3

// inputVsize is the vbytes to spend one single-sig input of a kind (Bitcoin Core
// / drongo estimates; witness inputs carry the segwit discount).
func inputVsize(kind ScriptKind) int {
	switch kind {
	case ScriptLegacy:
		return 148
	case ScriptNestedSegwit:
		return 91
	case ScriptTaproot:
		return 58
	default: // native segwit P2WPKH
		return 68
	}
}

// walletInputVsize returns the vbytes to spend one of a wallet's inputs, sized
// from its descriptor — accurate for m-of-n multisig, where the witness scales
// with the threshold and key count rather than a fixed 2-of-3 guess.
func walletInputVsize(d *Descriptor) int {
	switch d.Kind {
	case ScriptMultisig:
		return multisigInputVsize(d.Threshold, len(d.Keys), false)
	case ScriptMultisigNested:
		return multisigInputVsize(d.Threshold, len(d.Keys), true)
	case ScriptMultisigP2SH:
		return p2shMultisigInputVsize(d.Threshold, len(d.Keys))
	case ScriptMultisigTaproot:
		return taprootMultisigInputVsize(d.Threshold, len(d.Keys))
	default:
		return inputVsize(d.Kind)
	}
}

// taprootMultisigInputVsize estimates the vsize of spending a tr(sortedmulti_a)
// input: a P2TR base plus the witness-discounted script-path stack of m 64-byte
// schnorr sigs, (n-m) empty slots, the multi_a leaf script, and the control block.
func taprootMultisigInputVsize(threshold, nKeys int) int {
	leafScript := nKeys*33 + 3 // <32-byte key push> per key, then <m> OP_NUMEQUAL
	witness := 1 +             // stack item count
		threshold*65 + // m signatures (1-byte len + 64-byte schnorr)
		(nKeys - threshold) + // (n-m) empty slots (1 byte each)
		(1 + leafScript) + // leaf script push
		(1 + 33) // control block (single leaf: version + 32-byte internal key)
	base := 32 + 4 + 4 + 1 // outpoint + sequence + empty scriptSig len
	return base + (witness+3)/4
}

// multisigInputVsize estimates the vbytes to spend a P2WSH (or, when nested, a
// P2SH-P2WSH) sortedmulti input with the given threshold and key count.
func multisigInputVsize(threshold, nKeys int, nested bool) int {
	witnessScript := 3 + 34*nKeys // OP_m <nKeys pubkeys> OP_n OP_CHECKMULTISIG
	push := 1
	if witnessScript > 75 {
		push = 2 // OP_PUSHDATA1
	}
	// witness stack: item count + empty (OP_0) + threshold sigs (~72) + script.
	witness := 1 + 1 + threshold*(1+72) + push + witnessScript
	base := 32 + 4 + 4 + 1 // outpoint + sequence + empty scriptSig len
	if nested {
		base += 1 + 34 // scriptSig pushes the 34-byte P2WSH redeem program
	}
	return base + (witness+3)/4 // witness discounted 75%, rounded up
}

// p2shMultisigInputVsize estimates the vbytes to spend a legacy P2SH sortedmulti
// input (no witness discount).
func p2shMultisigInputVsize(threshold, nKeys int) int {
	redeem := 3 + 34*nKeys
	push := 1
	if redeem > 75 {
		push = 2 // OP_PUSHDATA1
	}
	scriptSig := 1 + threshold*(1+72) + push + redeem // OP_0 + sigs + redeemScript
	scriptSigLen := 1
	if scriptSig > 252 {
		scriptSigLen = 3
	}
	return 32 + 4 + 4 + scriptSigLen + scriptSig
}

// outputVsize is the serialized vbytes of one output.
func outputVsize(o TxOutSpec, net *chaincfg.Params) (int, error) {
	if o.RawScriptHex != "" {
		script, err := hex.DecodeString(o.RawScriptHex)
		if err != nil {
			return 0, fmt.Errorf("decode raw output script: %w", err)
		}
		return wire.NewTxOut(o.AmountSats, script).SerializeSize(), nil
	}
	if o.OpReturnHex != "" {
		data, err := hex.DecodeString(o.OpReturnHex)
		if err != nil {
			return 0, fmt.Errorf("decode op_return hex: %w", err)
		}
		script, err := opReturnScript(data)
		if err != nil {
			return 0, fmt.Errorf("build op_return script: %w", err)
		}
		return wire.NewTxOut(0, script).SerializeSize(), nil
	}
	return 8 + 1 + scriptPubKeyLen(addressKind(o.Address, net)), nil
}

// outputsVsize is the serialized vbytes of the outputs.
func outputsVsize(outputs []TxOutSpec, net *chaincfg.Params) (int, error) {
	total := 0
	for _, o := range outputs {
		size, err := outputVsize(o, net)
		if err != nil {
			return 0, err
		}
		total += size
	}
	return total, nil
}

// outputVsizeForKind sizes an output of a script kind (used for the wallet's
// change output, whose address isn't derived yet).
func outputVsizeForKind(kind ScriptKind) int {
	return 8 + 1 + scriptPubKeyLen(kind)
}

func scriptPubKeyLen(kind ScriptKind) int {
	switch kind {
	case ScriptLegacy:
		return 25 // P2PKH
	case ScriptNestedSegwit, ScriptMultisigP2SH, ScriptMultisigNested:
		return 23 // P2SH
	case ScriptTaproot, ScriptMultisig, ScriptMultisigTaproot:
		return 34 // P2TR / P2WSH
	default:
		return 22 // P2WPKH
	}
}

// addressKind classifies an address into the script kind whose sizing/dust it
// shares. Falls back to legacy (the most conservative dust) when undecodable.
func addressKind(address string, net *chaincfg.Params) ScriptKind {
	addr, err := DecodeAddress(address, net)
	if err != nil {
		return ScriptLegacy
	}
	switch addr.(type) {
	case *btcutil.AddressPubKeyHash:
		return ScriptLegacy
	case *btcutil.AddressScriptHash:
		return ScriptNestedSegwit // any P2SH output
	case *btcutil.AddressWitnessScriptHash:
		return ScriptMultisig // P2WSH output
	case *btcutil.AddressTaproot:
		return ScriptTaproot
	default:
		return ScriptNativeSegwit // P2WPKH
	}
}

// dustThreshold is Bitcoin Core's per-output-type dust: dustRelayFee times the
// output's size plus the cost to spend it. Witness-program outputs use the
// discounted input estimate; P2SH and legacy outputs use the full one. This is
// the policy a node actually enforces on our broadcast, so it stays correct
// regardless of the chosen fee rate.
func dustThreshold(kind ScriptKind) int64 {
	outSize := outputVsizeForKind(kind)
	inSize := 67 // witness program spend: 32+4+1+107/4+4
	switch kind {
	case ScriptLegacy, ScriptNestedSegwit, ScriptMultisigP2SH, ScriptMultisigNested:
		inSize = 148 // P2KH / P2SH scriptPubKey: non-witness for dust purposes
	}
	return int64(dustRelayFeeRate * (outSize + inSize))
}

// dustForOutput returns the dust threshold for a send output (0 for OP_RETURN,
// which is never dust).
func dustForOutput(o TxOutSpec, net *chaincfg.Params) int64 {
	if o.OpReturnHex != "" {
		return 0
	}
	return dustThreshold(addressKind(o.Address, net))
}

// estimateFeeSats returns the fee for a tx of inVsize total input vbytes and
// outVsize total output vbytes at feeRate sat/vB, plus ~11 vB of overhead.
func estimateFeeSats(inVsize, outVsize int, feeRate float64) int64 {
	vsize := 11 + inVsize + outVsize
	return int64(math.Ceil(float64(vsize) * feeRate))
}
