package wallet

import (
	"bytes"
	"encoding/base64"
	"encoding/binary"
	"strings"
	"testing"

	"github.com/btcsuite/btcd/btcutil/psbt"
	"github.com/btcsuite/btcd/wire"
	"github.com/stretchr/testify/require"
)

// The same transactions from Bitcoin Core 32.1 (regtest), as PSBT version 0 and version 2.
const coreCreatePsbtV0 = "cHNidP8BAHsCAAAAAs42NkFZUd4rD3o40NuwknGKOCp9R6qPMvVaVHTKf2QmAAAAAAD9////Zam7hG35+OKDkZrF6FowqLH9sSX3xLadSetq5v88myIAAAAAAP3///8BgNHwCAAAAAAWABTvClBnvM3XAkul6QXunNM6+54ZZAAAAAAAAAAA"
const coreCreatePsbtV2 = "cHNidP8BAgQCAAAAAQMEAAAAAAEEAQIBBQEBAfsEAgAAAAABDiDONjZBWVHeKw96ONDbsJJxijgqfUeqjzL1WlR0yn9kJgEPBAAAAAABEAT9////AAEOIGWpu4Rt+fjig5GaxehaMKix/bEl98S2nUnraub/PJsiAQ8EAAAAAAEQBP3///8AAQMIgNHwCAAAAAABBBYAFO8KUGe8zdcCS6XpBe6c0zr7nhlkAA=="
const coreFundedPsbtV0 = "cHNidP8BAJoCAAAAAs42NkFZUd4rD3o40NuwknGKOCp9R6qPMvVaVHTKf2QmAAAAAAD9////Zam7hG35+OKDkZrF6FowqLH9sSX3xLadSetq5v88myIAAAAAAP3///8CALygZQEAAAAWABTvClBnvM3XAkul6QXunNM6+54ZZGAma+4AAAAAFgAUMEr0HZxYmyZwAL4Lrfo4IlK0BVwAAAAAAAEAgwIAAAABAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAD/////AlIA/v///wIA8gUqAQAAABYAFBw6+sGOnm6Tu7mQOsNddQg2zDcxAAAAAAAAAAAmaiSqIant4vYcP3HR3v0/qZnfo2lTdVxpBol5mWK0i+vYNpdOjPkBAAAAAQEfAPIFKgEAAAAWABQcOvrBjp5uk7u5kDrDXXUINsw3MSIGAv652cgw4wX1ElwHgAH3GzDI2Xd9PZN0W03U98XHYvgqGIrzjFtUAACAAQAAgAAAAIAAAAAAAAAAAAABAIMCAAAAAQAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA/////wJRAP7///8CAPIFKgEAAAAWABQcOvrBjp5uk7u5kDrDXXUINsw3MQAAAAAAAAAAJmokqiGp7eL2HD9x0d79P6mZ36NpU3VcaQaJeZlitIvr2DaXToz5AAAAAAEBHwDyBSoBAAAAFgAUHDr6wY6ebpO7uZA6w111CDbMNzEiBgL+udnIMOMF9RJcB4AB9xswyNl3fT2TdFtN1PfFx2L4KhiK84xbVAAAgAEAAIAAAACAAAAAAAAAAAAAIgICQLsRaEaSFqq1yMs3tO5yl+4qmcJhQtugFH37xzmKS/EYivOMW1QAAIABAACAAAAAgAAAAAABAAAAACICAiZbaoudpgo9jJ9xrk/T3CNrKAI3OVkK6RnX2BKZVeXeGIrzjFtUAACAAQAAgAAAAIABAAAAAAAAAAA="
const coreFundedPsbtV2 = "cHNidP8BAgQCAAAAAQMEAAAAAAEEAQIBBQECAfsEAgAAAAABAIMCAAAAAQAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA/////wJSAP7///8CAPIFKgEAAAAWABQcOvrBjp5uk7u5kDrDXXUINsw3MQAAAAAAAAAAJmokqiGp7eL2HD9x0d79P6mZ36NpU3VcaQaJeZlitIvr2DaXToz5AQAAAAEBHwDyBSoBAAAAFgAUHDr6wY6ebpO7uZA6w111CDbMNzEiBgL+udnIMOMF9RJcB4AB9xswyNl3fT2TdFtN1PfFx2L4KhiK84xbVAAAgAEAAIAAAACAAAAAAAAAAAABDiDONjZBWVHeKw96ONDbsJJxijgqfUeqjzL1WlR0yn9kJgEPBAAAAAABEAT9////AAEAgwIAAAABAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAD/////AlEA/v///wIA8gUqAQAAABYAFBw6+sGOnm6Tu7mQOsNddQg2zDcxAAAAAAAAAAAmaiSqIant4vYcP3HR3v0/qZnfo2lTdVxpBol5mWK0i+vYNpdOjPkAAAAAAQEfAPIFKgEAAAAWABQcOvrBjp5uk7u5kDrDXXUINsw3MSIGAv652cgw4wX1ElwHgAH3GzDI2Xd9PZN0W03U98XHYvgqGIrzjFtUAACAAQAAgAAAAIAAAAAAAAAAAAEOIGWpu4Rt+fjig5GaxehaMKix/bEl98S2nUnraub/PJsiAQ8EAAAAAAEQBP3///8AIgICQLsRaEaSFqq1yMs3tO5yl+4qmcJhQtugFH37xzmKS/EYivOMW1QAAIABAACAAAAAgAAAAAABAAAAAQMIALygZQEAAAABBBYAFO8KUGe8zdcCS6XpBe6c0zr7nhlkACICAiZbaoudpgo9jJ9xrk/T3CNrKAI3OVkK6RnX2BKZVeXeGIrzjFtUAACAAQAAgAAAAIABAAAAAAAAAAEDCGAma+4AAAAAAQQWABQwSvQdnFibJnAAvgut+jgiUrQFXAA="
const coreFundedTxid = "5ac33ff528d37b35957273994a237c192f8681e8354f8d7983fb79017a7bc01e"

func TestPsbtV0FromCore(t *testing.T) {
	t.Run("createpsbt", func(t *testing.T) {
		got, err := PsbtV0(coreCreatePsbtV2)
		require.NoError(t, err)
		require.Equal(t, coreCreatePsbtV0, got)
	})

	t.Run("walletcreatefundedpsbt", func(t *testing.T) {
		got, err := PsbtV0(coreFundedPsbtV2)
		require.NoError(t, err)
		require.Equal(t, coreFundedPsbtV0, got)

		packet, err := psbt.NewFromRawBytes(strings.NewReader(got), true)
		require.NoError(t, err)
		require.Equal(t, coreFundedTxid, packet.UnsignedTx.TxHash().String())
		require.Len(t, packet.Inputs, 2)
		for _, in := range packet.Inputs {
			require.NotNil(t, in.WitnessUtxo)
			require.NotEmpty(t, in.Bip32Derivation)
		}
	})

	t.Run("version 0 stays the same", func(t *testing.T) {
		got, err := PsbtV0(coreFundedPsbtV0)
		require.NoError(t, err)
		require.Equal(t, coreFundedPsbtV0, got)
	})

	t.Run("readers take version 2", func(t *testing.T) {
		want, err := PsbtOutpoints(coreFundedPsbtV0)
		require.NoError(t, err)
		require.Len(t, want, 2)
		got, err := PsbtOutpoints(coreFundedPsbtV2)
		require.NoError(t, err)
		require.Equal(t, want, got)
	})
}

func v2Psbt(t *testing.T, global []psbtPair, inputs ...[]psbtPair) string {
	t.Helper()
	u32 := func(v uint32) []byte { return binary.LittleEndian.AppendUint32(nil, v) }
	var count bytes.Buffer
	require.NoError(t, wire.WriteVarInt(&count, 0, uint64(len(inputs))))
	g := append(psbtMap{
		{key: []byte{psbtGlobalTxVersion}, value: u32(2)},
		{key: []byte{psbtGlobalInputCount}, value: count.Bytes()},
		{key: []byte{psbtGlobalOutputCount}, value: []byte{1}},
		{key: []byte{psbtGlobalVersion}, value: u32(2)},
	}, global...)
	var buf bytes.Buffer
	buf.Write(psbtMagic)
	require.NoError(t, writePsbtMap(&buf, g))
	for i, extra := range inputs {
		in := append(psbtMap{
			{key: []byte{psbtInPreviousTxid}, value: bytes.Repeat([]byte{byte(i + 1)}, 32)},
			{key: []byte{psbtInOutputIndex}, value: u32(uint32(i))},
		}, extra...)
		require.NoError(t, writePsbtMap(&buf, in))
	}
	require.NoError(t, writePsbtMap(&buf, psbtMap{
		{key: []byte{psbtOutAmount}, value: binary.LittleEndian.AppendUint64(nil, 1000)},
		{key: []byte{psbtOutScript}, value: []byte{0x51}},
	}))
	return base64.StdEncoding.EncodeToString(buf.Bytes())
}

func TestPsbtV0LockTime(t *testing.T) {
	u32 := func(v uint32) []byte { return binary.LittleEndian.AppendUint32(nil, v) }
	fallback := psbtPair{key: []byte{psbtGlobalFallbackLock}, value: u32(150)}
	height := func(h uint32) psbtPair { return psbtPair{key: []byte{psbtInRequiredHeightLock}, value: u32(h)} }
	timeLock := func(s uint32) psbtPair { return psbtPair{key: []byte{psbtInRequiredTimeLock}, value: u32(s)} }

	tests := []struct {
		name    string
		global  []psbtPair
		inputs  [][]psbtPair
		want    uint32
		wantErr string
	}{
		{name: "no lock and no fallback", inputs: [][]psbtPair{nil}, want: 0},
		{name: "fallback", global: []psbtPair{fallback}, inputs: [][]psbtPair{nil, nil}, want: 150},
		{name: "max height wins over fallback", global: []psbtPair{fallback}, inputs: [][]psbtPair{{height(200)}, nil, {height(300)}}, want: 300},
		{name: "height when all take both", inputs: [][]psbtPair{{height(200), timeLock(600000000)}}, want: 200},
		{name: "time when one takes time only", inputs: [][]psbtPair{{height(200), timeLock(600000000)}, {timeLock(700000000)}}, want: 700000000},
		{name: "height and time apart", inputs: [][]psbtPair{{height(200)}, {timeLock(700000000)}}, wantErr: "both a height and a time"},
	}
	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			got, err := PsbtV0(v2Psbt(t, tc.global, tc.inputs...))
			if tc.wantErr != "" {
				require.ErrorContains(t, err, tc.wantErr)
				return
			}
			require.NoError(t, err)
			packet, err := psbt.NewFromRawBytes(strings.NewReader(got), true)
			require.NoError(t, err)
			require.Equal(t, tc.want, packet.UnsignedTx.LockTime)
			require.Equal(t, wire.MaxTxInSequenceNum, packet.UnsignedTx.TxIn[0].Sequence)
			require.Equal(t, int64(1000), packet.UnsignedTx.TxOut[0].Value)
		})
	}
}

func TestPsbtV0Refuses(t *testing.T) {
	raw, err := base64.StdEncoding.DecodeString(coreFundedPsbtV2)
	require.NoError(t, err)
	sequenceWithKeyData := psbtPair{key: []byte{psbtInSequence, 0x01}, value: []byte{0, 0, 0, 0}}
	secondTxid := psbtPair{key: []byte{psbtInPreviousTxid}, value: bytes.Repeat([]byte{9}, 32)}
	for name, in := range map[string]string{
		"key data on a tx field": v2Psbt(t, nil, []psbtPair{sequenceWithKeyData}),
		"duplicate key":          v2Psbt(t, nil, []psbtPair{secondTxid}),
		"not base64":             "%%%",
		"no magic":               base64.StdEncoding.EncodeToString([]byte("abcdef")),
		"cut off":                base64.StdEncoding.EncodeToString(raw[:len(raw)/2]),
		"version 1":              base64.StdEncoding.EncodeToString(append(append([]byte{}, psbtMagic...), 0x01, psbtGlobalVersion, 0x04, 1, 0, 0, 0, 0x00)),
		"huge counts":            base64.StdEncoding.EncodeToString(append(append([]byte{}, psbtMagic...), 0x01, psbtGlobalVersion, 0x04, 2, 0, 0, 0, 0x01, psbtGlobalTxVersion, 0x04, 2, 0, 0, 0, 0x01, psbtGlobalInputCount, 0x05, 0xfe, 0xff, 0xff, 0xff, 0x7f, 0x00)),
	} {
		t.Run(name, func(t *testing.T) {
			_, err := PsbtV0(in)
			require.Error(t, err)
		})
	}
}
