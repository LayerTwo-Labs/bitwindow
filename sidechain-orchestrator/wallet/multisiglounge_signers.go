package wallet

import (
	"bytes"
	"encoding/hex"
	"errors"
	"fmt"

	"github.com/btcsuite/btcd/btcec/v2"
	"github.com/btcsuite/btcd/btcec/v2/ecdsa"
	"github.com/btcsuite/btcd/btcec/v2/schnorr"
	"github.com/btcsuite/btcd/btcutil/psbt"
	"github.com/btcsuite/btcd/txscript"
	"github.com/btcsuite/btcd/wire"
)

// MultisigTxSigners returns the index in the group's keys of each key whose
// signature is on every group input of the signed tx. A tx that spends no group
// coin has no signers. describedPsbt is the tx as a PSBT that holds the
// previous output, the script and the derivation of each group input, as
// walletprocesspsbt fills it.
func MultisigTxSigners(txHex, describedPsbt string, group MultisigLoungeGroup) ([]int, error) {
	raw, err := hex.DecodeString(txHex)
	if err != nil {
		return nil, fmt.Errorf("decode tx hex: %w", err)
	}
	var tx wire.MsgTx
	if err := tx.Deserialize(bytes.NewReader(raw)); err != nil {
		return nil, fmt.Errorf("parse tx: %w", err)
	}
	described, err := decodePsbt(describedPsbt)
	if err != nil {
		return nil, err
	}
	return txSigners(&tx, described, group)
}

func txSigners(tx *wire.MsgTx, described *psbt.Packet, group MultisigLoungeGroup) ([]int, error) {
	if len(described.UnsignedTx.TxIn) != len(tx.TxIn) {
		return nil, errors.New("described psbt has another input count than the transaction")
	}
	for i, in := range tx.TxIn {
		if described.UnsignedTx.TxIn[i].PreviousOutPoint != in.PreviousOutPoint {
			return nil, fmt.Errorf("described psbt input %d spends another coin", i)
		}
	}
	prevOuts := make(map[wire.OutPoint]*wire.TxOut, len(tx.TxIn))
	var groupInputs []int
	taproot := false
	for i, in := range described.Inputs {
		prevOut, err := authenticatedPrevOut(described, i)
		if err != nil {
			return nil, fmt.Errorf("input %d %w", i, err)
		}
		if prevOut != nil {
			prevOuts[tx.TxIn[i].PreviousOutPoint] = prevOut
		}
		if in.WitnessScript == nil && in.RedeemScript == nil && len(in.TaprootLeafScript) == 0 {
			continue
		}
		groupInputs = append(groupInputs, i)
		taproot = taproot || txscript.IsPayToTaproot(prevOut.PkScript)
	}
	if len(groupInputs) == 0 {
		return []int{}, nil
	}
	accts, err := groupAccountKeys(group)
	if err != nil {
		return nil, err
	}
	origins, err := groupKeyOrigins(group)
	if err != nil {
		return nil, err
	}
	for _, in := range tx.TxIn {
		if prevOuts[in.PreviousOutPoint] != nil {
			continue
		}
		if taproot {
			return nil, fmt.Errorf("previous output of %s is unknown; a taproot signature commits to it", in.PreviousOutPoint)
		}
		// A segwit v0 or legacy signature does not commit to the outputs other inputs spend.
		prevOuts[in.PreviousOutPoint] = &wire.TxOut{}
	}
	fetcher := txscript.NewMultiPrevOutFetcher(prevOuts)
	sigHashes := txscript.NewTxSigHashes(tx, fetcher)

	signedAll := make([]bool, len(accts))
	for k := range signedAll {
		signedAll[k] = true
	}
	for _, i := range groupInputs {
		prevOut := prevOuts[tx.TxIn[i].PreviousOutPoint]
		bound, err := verifyInputBelongsToGroup(described.Inputs[i], prevOut, group.M, accts, origins)
		if err != nil {
			return nil, fmt.Errorf("input %d %w", i, err)
		}
		signed, err := inputSigners(tx, i, prevOut, bound, sigHashes, fetcher)
		if err != nil {
			return nil, fmt.Errorf("input %d %w", i, err)
		}
		for k := range signedAll {
			signedAll[k] = signedAll[k] && signed[k]
		}
	}

	signers := []int{}
	for k, s := range signedAll {
		if s {
			signers = append(signers, k)
		}
	}
	return signers, nil
}

// inputSigners reports, for each key of the bound input, whether a signature
// in the final witness or scriptSig of input i verifies against that key.
func inputSigners(
	tx *wire.MsgTx, i int, prevOut *wire.TxOut, bound boundInput,
	sigHashes *txscript.TxSigHashes, fetcher txscript.PrevOutputFetcher,
) ([]bool, error) {
	signed := make([]bool, len(bound.pubs))
	mark := func(verify func(pub *btcec.PublicKey) bool) {
		for k, pub := range bound.pubs {
			if !signed[k] && verify(pub) {
				signed[k] = true
			}
		}
	}

	switch bound.kind {
	case ScriptMultisig, ScriptMultisigNested:
		wit := tx.TxIn[i].Witness
		if len(wit) < 2 {
			return nil, errors.New("has no multisig witness")
		}
		script := wit[len(wit)-1]
		for _, sig := range wit[1 : len(wit)-1] {
			hash, parsed, err := ecdsaSigHash(sig, func(ht txscript.SigHashType) ([]byte, error) {
				return txscript.CalcWitnessSigHash(script, sigHashes, ht, tx, i, prevOut.Value)
			})
			if err != nil {
				return nil, err
			}
			if parsed != nil {
				mark(func(pub *btcec.PublicKey) bool { return parsed.Verify(hash, pub) })
			}
		}

	case ScriptMultisigP2SH:
		pushes, err := txscript.PushedData(tx.TxIn[i].SignatureScript)
		if err != nil {
			return nil, fmt.Errorf("has an unreadable scriptSig: %w", err)
		}
		if len(pushes) < 2 {
			return nil, errors.New("has no multisig scriptSig")
		}
		script := pushes[len(pushes)-1]
		for _, sig := range pushes[:len(pushes)-1] {
			hash, parsed, err := ecdsaSigHash(sig, func(ht txscript.SigHashType) ([]byte, error) {
				return txscript.CalcSignatureHash(script, ht, tx, i)
			})
			if err != nil {
				return nil, err
			}
			if parsed != nil {
				mark(func(pub *btcec.PublicKey) bool { return parsed.Verify(hash, pub) })
			}
		}

	case ScriptMultisigTaproot:
		wit := tx.TxIn[i].Witness
		if len(wit) < 3 {
			return nil, errors.New("has no taproot script-path witness")
		}
		leaf := txscript.NewBaseTapLeaf(wit[len(wit)-2])
		for _, sig := range wit[:len(wit)-2] {
			hashType := txscript.SigHashDefault
			switch len(sig) {
			case schnorr.SignatureSize:
			case schnorr.SignatureSize + 1:
				hashType = txscript.SigHashType(sig[schnorr.SignatureSize])
			default:
				continue
			}
			parsed, err := schnorr.ParseSignature(sig[:schnorr.SignatureSize])
			if err != nil {
				continue
			}
			hash, err := txscript.CalcTapscriptSignaturehash(sigHashes, hashType, tx, i, fetcher, leaf)
			if err != nil {
				return nil, fmt.Errorf("taproot sighash: %w", err)
			}
			mark(func(pub *btcec.PublicKey) bool { return parsed.Verify(hash, pub) })
		}

	default:
		return nil, fmt.Errorf("has a script kind %d that is not multisig", bound.kind)
	}
	return signed, nil
}

// ecdsaSigHash parses a DER signature with its sighash byte and computes the
// hash it signs. It gives a nil signature for a push that is not a signature.
func ecdsaSigHash(sig []byte, calc func(txscript.SigHashType) ([]byte, error)) ([]byte, *ecdsa.Signature, error) {
	if len(sig) < 2 {
		return nil, nil, nil
	}
	parsed, err := ecdsa.ParseDERSignature(sig[:len(sig)-1])
	if err != nil {
		return nil, nil, nil
	}
	hash, err := calc(txscript.SigHashType(sig[len(sig)-1]))
	if err != nil {
		return nil, nil, fmt.Errorf("sighash: %w", err)
	}
	return hash, parsed, nil
}
