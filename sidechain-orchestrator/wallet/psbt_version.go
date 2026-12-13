package wallet

import (
	"bytes"
	"encoding/base64"
	"encoding/binary"
	"errors"
	"fmt"
	"io"
	"strings"

	"github.com/btcsuite/btcd/btcutil/psbt"
	"github.com/btcsuite/btcd/chaincfg/chainhash"
	"github.com/btcsuite/btcd/wire"
)

// BIP 370 key types that PSBT version 0 does not have.
const (
	psbtGlobalUnsignedTx      = 0x00
	psbtGlobalTxVersion       = 0x02
	psbtGlobalFallbackLock    = 0x03
	psbtGlobalInputCount      = 0x04
	psbtGlobalOutputCount     = 0x05
	psbtGlobalTxModifiable    = 0x06
	psbtGlobalVersion         = 0xfb
	psbtInPreviousTxid        = 0x0e
	psbtInOutputIndex         = 0x0f
	psbtInSequence            = 0x10
	psbtInRequiredTimeLock    = 0x11
	psbtInRequiredHeightLock  = 0x12
	psbtOutAmount             = 0x03
	psbtOutScript             = 0x04
	locktimeThresholdForTimes = 500000000
)

var psbtMagic = []byte{0x70, 0x73, 0x62, 0x74, 0xff}

type psbtPair struct {
	key   []byte
	value []byte
}

type psbtMap []psbtPair

func (m psbtMap) get(keyType byte) ([]byte, bool) {
	for _, p := range m {
		if len(p.key) == 1 && p.key[0] == keyType {
			return p.value, true
		}
	}
	return nil, false
}

// without returns m with no pair of a key type in drop.
func (m psbtMap) without(drop ...byte) psbtMap {
	out := make(psbtMap, 0, len(m))
	for _, p := range m {
		if len(p.key) > 0 && bytes.IndexByte(drop, p.key[0]) >= 0 {
			continue
		}
		out = append(out, p)
	}
	return out
}

// singleByteKeys checks that each pair of a key type in types has no key data.
func (m psbtMap) singleByteKeys(types ...byte) error {
	for _, p := range m {
		if len(p.key) > 1 && bytes.IndexByte(types, p.key[0]) >= 0 {
			return fmt.Errorf("psbt key type 0x%02x has key data", p.key[0])
		}
	}
	return nil
}

func readPsbtMap(r *bytes.Reader) (psbtMap, error) {
	var m psbtMap
	seen := map[string]bool{}
	for {
		keyLen, err := wire.ReadVarInt(r, 0)
		if err != nil {
			return nil, fmt.Errorf("read key length: %w", err)
		}
		if keyLen == 0 {
			return m, nil
		}
		key, err := readPsbtBytes(r, keyLen)
		if err != nil {
			return nil, fmt.Errorf("read key: %w", err)
		}
		valLen, err := wire.ReadVarInt(r, 0)
		if err != nil {
			return nil, fmt.Errorf("read value length: %w", err)
		}
		value, err := readPsbtBytes(r, valLen)
		if err != nil {
			return nil, fmt.Errorf("read value: %w", err)
		}
		if seen[string(key)] {
			return nil, fmt.Errorf("psbt key 0x%x is in the map two times", key)
		}
		seen[string(key)] = true
		m = append(m, psbtPair{key: key, value: value})
	}
}

func readPsbtBytes(r *bytes.Reader, n uint64) ([]byte, error) {
	if n > uint64(r.Len()) {
		return nil, io.ErrUnexpectedEOF
	}
	b := make([]byte, n)
	if _, err := io.ReadFull(r, b); err != nil {
		return nil, err
	}
	return b, nil
}

func writePsbtMap(w *bytes.Buffer, m psbtMap) error {
	for _, p := range m {
		if err := wire.WriteVarBytes(w, 0, p.key); err != nil {
			return err
		}
		if err := wire.WriteVarBytes(w, 0, p.value); err != nil {
			return err
		}
	}
	return w.WriteByte(0x00)
}

func psbtUint32(m psbtMap, keyType byte, name string) (uint32, bool, error) {
	v, ok := m.get(keyType)
	if !ok {
		return 0, false, nil
	}
	if len(v) != 4 {
		return 0, false, fmt.Errorf("%s has %d bytes, want 4", name, len(v))
	}
	return binary.LittleEndian.Uint32(v), true, nil
}

// psbtCount reads a map count. Each map takes at least one byte of the rest.
func psbtCount(m psbtMap, keyType byte, name string, rest int) (int, error) {
	v, ok := m.get(keyType)
	if !ok {
		return 0, fmt.Errorf("version 2 psbt has no %s", name)
	}
	n, err := wire.ReadVarInt(bytes.NewReader(v), 0)
	if err != nil {
		return 0, fmt.Errorf("read %s: %w", name, err)
	}
	if n > uint64(rest) {
		return 0, fmt.Errorf("%s %d is more than the psbt holds", name, n)
	}
	return int(n), nil
}

// PsbtV0 returns a base64 PSBT as version 0. A version 2 PSBT (BIP 370), as
// newer Core builds give by default, gets its unsigned transaction back.
func PsbtV0(psbtBase64 string) (string, error) {
	raw, err := base64.StdEncoding.DecodeString(strings.TrimSpace(psbtBase64))
	if err != nil {
		return "", fmt.Errorf("decode base64 psbt: %w", err)
	}
	v0, err := psbtV0Bytes(raw)
	if err != nil {
		return "", err
	}
	return base64.StdEncoding.EncodeToString(v0), nil
}

// ParsePsbt reads a base64 PSBT of version 0 or 2.
func ParsePsbt(psbtBase64 string) (*psbt.Packet, error) {
	raw, err := base64.StdEncoding.DecodeString(strings.TrimSpace(psbtBase64))
	if err != nil {
		return nil, fmt.Errorf("decode base64 psbt: %w", err)
	}
	return parsePsbtBytes(raw)
}

// parsePsbtBytes reads a binary PSBT of version 0 or 2.
func parsePsbtBytes(raw []byte) (*psbt.Packet, error) {
	v0, err := psbtV0Bytes(raw)
	if err != nil {
		return nil, fmt.Errorf("parse psbt: %w", err)
	}
	packet, err := psbt.NewFromRawBytes(bytes.NewReader(v0), false)
	if err != nil {
		return nil, fmt.Errorf("parse psbt: %w", err)
	}
	return packet, nil
}

func psbtV0Bytes(raw []byte) ([]byte, error) {
	if !bytes.HasPrefix(raw, psbtMagic) {
		return nil, errors.New("psbt has no magic bytes")
	}
	r := bytes.NewReader(raw[len(psbtMagic):])
	global, err := readPsbtMap(r)
	if err != nil {
		return nil, fmt.Errorf("read psbt globals: %w", err)
	}
	version, hasVersion, err := psbtUint32(global, psbtGlobalVersion, "psbt version")
	if err != nil {
		return nil, err
	}
	if !hasVersion || version == 0 {
		return raw, nil
	}
	if version != 2 {
		return nil, fmt.Errorf("psbt version %d is not supported", version)
	}
	if err := global.singleByteKeys(psbtGlobalUnsignedTx, psbtGlobalTxVersion, psbtGlobalFallbackLock,
		psbtGlobalInputCount, psbtGlobalOutputCount, psbtGlobalTxModifiable, psbtGlobalVersion); err != nil {
		return nil, err
	}
	if _, ok := global.get(psbtGlobalUnsignedTx); ok {
		return nil, errors.New("version 2 psbt has an unsigned transaction")
	}

	nIn, err := psbtCount(global, psbtGlobalInputCount, "input count", r.Len())
	if err != nil {
		return nil, err
	}
	nOut, err := psbtCount(global, psbtGlobalOutputCount, "output count", r.Len())
	if err != nil {
		return nil, err
	}
	inputs := make([]psbtMap, nIn)
	for i := range inputs {
		if inputs[i], err = readPsbtMap(r); err != nil {
			return nil, fmt.Errorf("read psbt input %d: %w", i, err)
		}
	}
	outputs := make([]psbtMap, nOut)
	for i := range outputs {
		if outputs[i], err = readPsbtMap(r); err != nil {
			return nil, fmt.Errorf("read psbt output %d: %w", i, err)
		}
	}
	if r.Len() != 0 {
		return nil, fmt.Errorf("psbt has %d bytes after its last map", r.Len())
	}

	txVersion, ok, err := psbtUint32(global, psbtGlobalTxVersion, "tx version")
	if err != nil {
		return nil, err
	}
	if !ok {
		return nil, errors.New("version 2 psbt has no tx version")
	}
	tx := wire.NewMsgTx(int32(txVersion))
	for i, in := range inputs {
		if err := in.singleByteKeys(psbtInPreviousTxid, psbtInOutputIndex, psbtInSequence,
			psbtInRequiredTimeLock, psbtInRequiredHeightLock); err != nil {
			return nil, fmt.Errorf("psbt input %d: %w", i, err)
		}
		txid, ok := in.get(psbtInPreviousTxid)
		if !ok || len(txid) != chainhash.HashSize {
			return nil, fmt.Errorf("psbt input %d has no previous txid", i)
		}
		index, ok, err := psbtUint32(in, psbtInOutputIndex, "output index")
		if err != nil {
			return nil, fmt.Errorf("psbt input %d: %w", i, err)
		}
		if !ok {
			return nil, fmt.Errorf("psbt input %d has no output index", i)
		}
		sequence, ok, err := psbtUint32(in, psbtInSequence, "sequence")
		if err != nil {
			return nil, fmt.Errorf("psbt input %d: %w", i, err)
		}
		if !ok {
			sequence = wire.MaxTxInSequenceNum
		}
		var hash chainhash.Hash
		copy(hash[:], txid)
		txIn := wire.NewTxIn(wire.NewOutPoint(&hash, index), nil, nil)
		txIn.Sequence = sequence
		tx.AddTxIn(txIn)
	}
	for i, out := range outputs {
		if err := out.singleByteKeys(psbtOutAmount, psbtOutScript); err != nil {
			return nil, fmt.Errorf("psbt output %d: %w", i, err)
		}
		amount, ok := out.get(psbtOutAmount)
		if !ok || len(amount) != 8 {
			return nil, fmt.Errorf("psbt output %d has no amount", i)
		}
		script, ok := out.get(psbtOutScript)
		if !ok {
			return nil, fmt.Errorf("psbt output %d has no script", i)
		}
		tx.AddTxOut(wire.NewTxOut(int64(binary.LittleEndian.Uint64(amount)), script))
	}
	if tx.LockTime, err = psbtLockTime(global, inputs); err != nil {
		return nil, err
	}

	var txBuf bytes.Buffer
	if err := tx.SerializeNoWitness(&txBuf); err != nil {
		return nil, fmt.Errorf("serialize unsigned tx: %w", err)
	}
	var out bytes.Buffer
	out.Write(psbtMagic)
	v0Global := append(psbtMap{{key: []byte{psbtGlobalUnsignedTx}, value: txBuf.Bytes()}},
		global.without(psbtGlobalTxVersion, psbtGlobalFallbackLock, psbtGlobalInputCount,
			psbtGlobalOutputCount, psbtGlobalTxModifiable, psbtGlobalVersion)...)
	if err := writePsbtMap(&out, v0Global); err != nil {
		return nil, err
	}
	for _, in := range inputs {
		if err := writePsbtMap(&out, in.without(psbtInPreviousTxid, psbtInOutputIndex, psbtInSequence,
			psbtInRequiredTimeLock, psbtInRequiredHeightLock)); err != nil {
			return nil, err
		}
	}
	for _, o := range outputs {
		if err := writePsbtMap(&out, o.without(psbtOutAmount, psbtOutScript)); err != nil {
			return nil, err
		}
	}
	return out.Bytes(), nil
}

// psbtLockTime is the locktime of a version 2 PSBT, as BIP 370 computes it.
func psbtLockTime(global psbtMap, inputs []psbtMap) (uint32, error) {
	var maxTime, maxHeight uint32
	anyRequired, allHeight, allTime := false, true, true
	for i, in := range inputs {
		t, hasTime, err := psbtUint32(in, psbtInRequiredTimeLock, "required time locktime")
		if err != nil {
			return 0, fmt.Errorf("psbt input %d: %w", i, err)
		}
		h, hasHeight, err := psbtUint32(in, psbtInRequiredHeightLock, "required height locktime")
		if err != nil {
			return 0, fmt.Errorf("psbt input %d: %w", i, err)
		}
		if !hasTime && !hasHeight {
			continue
		}
		anyRequired = true
		if hasTime && t < locktimeThresholdForTimes {
			return 0, fmt.Errorf("psbt input %d: required time locktime %d is a height", i, t)
		}
		if hasHeight && (h == 0 || h >= locktimeThresholdForTimes) {
			return 0, fmt.Errorf("psbt input %d: required height locktime %d is not a height", i, h)
		}
		allHeight = allHeight && hasHeight
		allTime = allTime && hasTime
		maxTime = max(maxTime, t)
		maxHeight = max(maxHeight, h)
	}
	if !anyRequired {
		fallback, _, err := psbtUint32(global, psbtGlobalFallbackLock, "fallback locktime")
		return fallback, err
	}
	switch {
	case allHeight:
		return maxHeight, nil
	case allTime:
		return maxTime, nil
	}
	return 0, errors.New("psbt inputs need both a height and a time locktime")
}
