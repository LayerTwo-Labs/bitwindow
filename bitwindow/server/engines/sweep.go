package engines

import (
	"context"
	"errors"
	"fmt"

	"github.com/btcsuite/btcd/btcutil"
	"github.com/btcsuite/btcd/chaincfg"
	"github.com/btcsuite/btcd/chaincfg/chainhash"
	"github.com/btcsuite/btcd/txscript"
	"github.com/btcsuite/btcd/wire"

	orchwallet "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/wallet"
)

// SweepAddressKind is the script kind of an address a private key controls.
type SweepAddressKind int

const (
	SweepAddressUnknown SweepAddressKind = iota
	SweepAddressP2WPKH
	SweepAddressP2PKH
)

func (k SweepAddressKind) String() string {
	switch k {
	case SweepAddressP2WPKH:
		return "p2wpkh"
	case SweepAddressP2PKH:
		return "p2pkh"
	case SweepAddressUnknown:
		return "unknown"
	default:
		return "unknown"
	}
}

const (
	p2pkhInputVbytes             = 148
	uncompressedP2PKHInputVbytes = 180
)

// ScriptOutputVbytes is what one output costs: 8 value + the script length
// prefix + the script. A taproot output is 12 vbytes wider than a segwit one.
func ScriptOutputVbytes(pkScript []byte) uint64 {
	return uint64(8 + 1 + len(pkScript))
}

// SweepCandidate is one address a private key can spend from.
type SweepCandidate struct {
	Address string
	Kind    SweepAddressKind
}

// SweepSource is the address a sweep spends from, and what it holds.
type SweepSource struct {
	Address string
	Kind    SweepAddressKind
	// Compressed is true when the key signs with a 33-byte public key.
	Compressed bool
	UTXOs      []ChequeUTXO
}

// SweepSources are the addresses a sweep spends from in one transaction.
type SweepSources []SweepSource

// TotalSats is the value of every output the sources hold.
func (s SweepSources) TotalSats() uint64 {
	var total uint64
	for _, source := range s {
		for _, utxo := range source.UTXOs {
			total += uint64(utxo.ValueSats)
		}
	}
	return total
}

// OutputCount is the number of outputs the sources hold.
func (s SweepSources) OutputCount() int {
	count := 0
	for _, source := range s {
		count += len(source.UTXOs)
	}
	return count
}

// SweepCandidates derives every address a private key controls, best first.
// A key that encodes an uncompressed public key has no segwit address.
func SweepCandidates(wif *btcutil.WIF, params *chaincfg.Params) ([]SweepCandidate, error) {
	pubKey := wif.PrivKey.PubKey()

	serialized := pubKey.SerializeUncompressed()
	if wif.CompressPubKey {
		serialized = pubKey.SerializeCompressed()
	}

	candidates := make([]SweepCandidate, 0, 2)

	if wif.CompressPubKey {
		witness, err := btcutil.NewAddressWitnessPubKeyHash(btcutil.Hash160(serialized), params)
		if err != nil {
			return nil, fmt.Errorf("derive p2wpkh address: %w", err)
		}
		candidates = append(candidates, SweepCandidate{Address: witness.EncodeAddress(), Kind: SweepAddressP2WPKH})
	}

	legacy, err := btcutil.NewAddressPubKeyHash(btcutil.Hash160(serialized), params)
	if err != nil {
		return nil, fmt.Errorf("derive p2pkh address: %w", err)
	}
	candidates = append(candidates, SweepCandidate{Address: legacy.EncodeAddress(), Kind: SweepAddressP2PKH})

	return candidates, nil
}

// ResolveSweepSources finds each address of a private key that holds coins, and
// falls back to the first candidate so the caller can report what it checked.
func ResolveSweepSources(
	ctx context.Context,
	chain ChequeChain,
	wif *btcutil.WIF,
	params *chaincfg.Params,
) (SweepSources, error) {
	candidates, err := SweepCandidates(wif, params)
	if err != nil {
		return nil, err
	}

	var sources SweepSources
	for _, candidate := range candidates {
		utxos, err := chain.AddressUnspent(ctx, candidate.Address)
		if err != nil {
			return nil, fmt.Errorf("query %s utxos: %w", candidate.Kind, err)
		}
		if len(utxos) > 0 {
			sources = append(sources, SweepSource{Address: candidate.Address, Kind: candidate.Kind, Compressed: wif.CompressPubKey, UTXOs: utxos})
		}
	}
	if len(sources) == 0 {
		return SweepSources{{Address: candidates[0].Address, Kind: candidates[0].Kind, Compressed: wif.CompressPubKey}}, nil
	}

	return sources, nil
}

// inputVbytes is the size of one input that spends from the source.
func (s SweepSource) inputVbytes() int {
	switch {
	case s.Kind != SweepAddressP2PKH:
		return InputVbytes
	case s.Compressed:
		return p2pkhInputVbytes
	default:
		return uncompressedP2PKHInputVbytes
	}
}

// SweepVbytes is the size of a sweep that spends every output of the sources
// into a single output of outputVbytes.
func SweepVbytes(sources SweepSources, outputVbytes uint64) uint64 {
	inputs, legacyInputs, witnessInputs := 0, 0, 0
	for _, source := range sources {
		count := len(source.UTXOs)
		inputs += count * source.inputVbytes()
		if source.Kind == SweepAddressP2PKH {
			legacyInputs += count
		} else {
			witnessInputs += count
		}
	}
	// Next to a witness input, each legacy input holds an empty witness of one
	// weight unit. OverheadVbytes rounds up by two units.
	if witnessInputs > 0 && legacyInputs > 2 {
		inputs += (legacyInputs - 2 + 3) / 4
	}
	return uint64(inputs+OverheadVbytes) + outputVbytes
}

// SweepFeeSats is what a sweep of the sources costs at the given rate, paying to
// an output of outputVbytes. Pass OutputVbytes when the destination is not
// chosen yet: it sizes the narrowest one.
func SweepFeeSats(sources SweepSources, feeSatPerVbyte uint64, outputVbytes uint64) uint64 {
	return SweepVbytes(sources, outputVbytes) * feeSatPerVbyte
}

// ErrInvalidSweep marks a sweep that the caller input makes impossible.
var ErrInvalidSweep = errors.New("invalid sweep")

// SweepOutputScript is the output script of a sweep to destAddress.
func SweepOutputScript(destAddress string, params *chaincfg.Params) ([]byte, error) {
	destAddr, err := btcutil.DecodeAddress(destAddress, params)
	if err != nil {
		return nil, fmt.Errorf("%w: decode destination address: %w", ErrInvalidSweep, err)
	}
	if !destAddr.IsForNet(params) {
		return nil, fmt.Errorf("%w: destination address is for another network", ErrInvalidSweep)
	}

	pkScript, err := txscript.PayToAddrScript(destAddr)
	if err != nil {
		return nil, fmt.Errorf("create output script: %w", err)
	}
	return pkScript, nil
}

// BuildSweepTx builds the unsigned sweep, paying everything the sources hold
// minus the fee to one destination.
func BuildSweepTx(
	sources SweepSources,
	destAddress string,
	feeSatPerVbyte uint64,
	params *chaincfg.Params,
) (*wire.MsgTx, error) {
	if feeSatPerVbyte > orchwallet.MaxFeeRateSatPerVB {
		return nil, fmt.Errorf("%w: fee rate %d sat/vB is above the cap of %d sat/vB", ErrInvalidSweep, feeSatPerVbyte, orchwallet.MaxFeeRateSatPerVB)
	}

	pkScript, err := SweepOutputScript(destAddress, params)
	if err != nil {
		return nil, err
	}

	totalSats := sources.TotalSats()
	feeSats := SweepFeeSats(sources, feeSatPerVbyte, ScriptOutputVbytes(pkScript))
	if feeSats > orchwallet.MaxFeeSats {
		return nil, fmt.Errorf("%w: fee %d sats is above the cap of %d sats", ErrInvalidSweep, feeSats, orchwallet.MaxFeeSats)
	}
	if totalSats <= feeSats {
		return nil, fmt.Errorf("%w: insufficient funds: total %d sats, fee %d sats", ErrInvalidSweep, totalSats, feeSats)
	}

	tx := wire.NewMsgTx(wire.TxVersion)
	for _, source := range sources {
		for _, utxo := range source.UTXOs {
			txHash, err := chainhash.NewHashFromStr(utxo.TxID)
			if err != nil {
				return nil, fmt.Errorf("parse txid: %w", err)
			}
			tx.AddTxIn(wire.NewTxIn(wire.NewOutPoint(txHash, uint32(utxo.Vout)), nil, nil))
		}
	}
	out := wire.NewTxOut(int64(totalSats-feeSats), pkScript)
	if dust := dustThreshold(out); out.Value < dust {
		return nil, fmt.Errorf("%w: too small to sweep: %d sats after a fee of %d sats is below the dust limit of %d sats", ErrInvalidSweep, out.Value, feeSats, dust)
	}
	tx.AddTxOut(out)

	return tx, nil
}

// dustThreshold is the smallest value Bitcoin Core relays in out, at its
// default dust relay fee of 3 sat/vB (GetDustThreshold in policy.cpp).
func dustThreshold(out *wire.TxOut) int64 {
	spendSize := 148
	if txscript.IsWitnessProgram(out.PkScript) {
		spendSize = 67
	}
	return 3 * int64(out.SerializeSize()+spendSize)
}

// SignSweepTx signs every input with the key that controls the source addresses.
func SignSweepTx(
	tx *wire.MsgTx,
	sources SweepSources,
	wif *btcutil.WIF,
	params *chaincfg.Params,
) (*wire.MsgTx, error) {
	input := 0
	for _, source := range sources {
		sourceAddr, err := btcutil.DecodeAddress(source.Address, params)
		if err != nil {
			return nil, fmt.Errorf("decode source address: %w", err)
		}
		pkScript, err := txscript.PayToAddrScript(sourceAddr)
		if err != nil {
			return nil, fmt.Errorf("create source script: %w", err)
		}
		for _, utxo := range source.UTXOs {
			if err := signSweepInput(tx, input, source.Kind, pkScript, utxo.ValueSats, wif); err != nil {
				return nil, err
			}
			input++
		}
	}

	return tx, nil
}

func signSweepInput(tx *wire.MsgTx, input int, kind SweepAddressKind, pkScript []byte, valueSats int64, wif *btcutil.WIF) error {
	switch kind {
	case SweepAddressP2WPKH:
		witness, err := txscript.WitnessSignature(
			tx,
			txscript.NewTxSigHashes(tx, txscript.NewCannedPrevOutputFetcher(pkScript, valueSats)),
			input,
			valueSats,
			pkScript,
			txscript.SigHashAll,
			wif.PrivKey,
			wif.CompressPubKey,
		)
		if err != nil {
			return fmt.Errorf("sign witness input %d: %w", input, err)
		}
		tx.TxIn[input].Witness = witness

	case SweepAddressP2PKH:
		sigScript, err := txscript.SignatureScript(
			tx,
			input,
			pkScript,
			txscript.SigHashAll,
			wif.PrivKey,
			wif.CompressPubKey,
		)
		if err != nil {
			return fmt.Errorf("sign input %d: %w", input, err)
		}
		tx.TxIn[input].SignatureScript = sigScript

	case SweepAddressUnknown:
		return fmt.Errorf("cannot sign %s input", kind)

	default:
		return fmt.Errorf("cannot sign %s input", kind)
	}
	return nil
}
