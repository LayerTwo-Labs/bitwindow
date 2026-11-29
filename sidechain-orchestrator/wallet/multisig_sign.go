package wallet

import (
	"bytes"
	"encoding/binary"
	"errors"
	"fmt"

	"github.com/btcsuite/btcd/btcutil/psbt"
	"github.com/btcsuite/btcd/chaincfg"
	"github.com/rs/zerolog"
)

// signPSBTWithCosigner signs a multisig PSBT with a single held cosigner's key
// (identified by xpub), leaving the other legs for their own signers. It derives
// each input's signing key at the exact path the PSBT records, so no chain scan
// is needed — the per-keystore "Sign" action.
func signPSBTWithCosigner(
	w *WalletData, psbtBase64, cosignerXpub string, net *chaincfg.Params, log zerolog.Logger,
) (string, error) {
	if w.Multisig == nil {
		return "", errors.New("wallet is not a multisig wallet")
	}
	packet, err := decodePSBTBase64(psbtBase64)
	if err != nil {
		return "", err
	}
	desc, err := multisigDescriptor(w, cosignerXpub, net)
	if err != nil {
		return "", err
	}
	inputs := make([]psbtInput, len(packet.Inputs))
	for i := range packet.Inputs {
		out, err := authenticatedPrevOut(packet, i)
		if err != nil {
			return "", fmt.Errorf("psbt input %d %w", i, err)
		}
		if out == nil {
			return "", fmt.Errorf("psbt input %d missing prevout", i)
		}
		inputs[i] = psbtInput{
			outpoint: packet.UnsignedTx.TxIn[i].PreviousOutPoint,
			amount:   out.Value,
			external: packet.Inputs[i].FinalScriptSig != nil || packet.Inputs[i].FinalScriptWitness != nil,
		}
		if inputs[i].external {
			continue
		}
		change, index, ok := chainIndexFromInput(packet.Inputs[i])
		if !ok {
			return "", fmt.Errorf("psbt input %d has no derivation path to sign from", i)
		}
		sa, err := deriveScannedAddr(desc, change, index, net)
		if err != nil {
			return "", err
		}
		if !bytes.Equal(sa.scriptPubKey, out.PkScript) {
			return "", fmt.Errorf("psbt input %d does not pay an address of this multisig wallet", i)
		}
		inputs[i].addr = sa
		// A hardware signer refuses a multisig path that is not BIP48 or BIP45,
		// and it names neither the key nor the path in its answer.
		paths := make([]string, 0, len(packet.Inputs[i].Bip32Derivation))
		for _, d := range packet.Inputs[i].Bip32Derivation {
			var fp [4]byte
			binary.LittleEndian.PutUint32(fp[:], d.MasterKeyFingerprint)
			paths = append(paths, fmt.Sprintf("%x=%s", fp, pathString(d.Bip32Path)))
		}
		// The device signs over the amount the packet carries; this backend checks
		// the signature against the amount it looks up. A difference between the
		// two reads as a bad signature and says nothing about the cause.
		var packetAmount int64 = -1
		if wu := packet.Inputs[i].WitnessUtxo; wu != nil {
			packetAmount = wu.Value
		}
		log.Info().
			Str("wallet", w.ID).
			Int("input", i).
			Str("kind", sa.kind.String()).
			Int64("amount", out.Value).
			Int64("packet_amount", packetAmount).
			Int("witness_script_bytes", len(packet.Inputs[i].WitnessScript)).
			Uint32("sighash", uint32(packet.Inputs[i].SighashType)).
			Bool("change", change).
			Uint32("index", index).
			Int("keys", len(desc.Keys)).
			Int("derivations", len(sa.derivations)).
			Int("global_xpubs", len(packet.XPubs)).
			Strs("paths", paths).
			Msg("multisig input ready to sign")
	}
	if _, err := signPSBT(packet, inputs, net); err != nil {
		return "", err
	}
	return packet.B64Encode()
}

// chainIndexFromInput reads (change, index) from a PSBT input's BIP32 derivation
// path — its last two elements are the chain (0/1) and address index. Handles
// both the ECDSA (Bip32Derivation) and taproot (TaprootBip32Derivation) forms.
func chainIndexFromInput(in psbt.PInput) (change bool, index uint32, ok bool) {
	for _, d := range in.Bip32Derivation {
		if len(d.Bip32Path) >= 2 {
			return d.Bip32Path[len(d.Bip32Path)-2] == 1, d.Bip32Path[len(d.Bip32Path)-1], true
		}
	}
	for _, d := range in.TaprootBip32Derivation {
		if len(d.Bip32Path) >= 2 {
			return d.Bip32Path[len(d.Bip32Path)-2] == 1, d.Bip32Path[len(d.Bip32Path)-1], true
		}
	}
	return false, 0, false
}
