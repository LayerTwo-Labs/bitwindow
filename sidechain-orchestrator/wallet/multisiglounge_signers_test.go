package wallet

import (
	"bytes"
	"encoding/hex"
	"encoding/json"
	"os"
	"testing"

	"github.com/btcsuite/btcd/btcutil/psbt"
	"github.com/btcsuite/btcd/wire"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

// loungeSignedTx finalizes the 2-of-3 test spend signed by the given keys.
func loungeSignedTx(t *testing.T, accts []int) *wire.MsgTx {
	t.Helper()
	packet := loungeMultisigPSBTSignedBy(t, loungeTestAccts(t), accts...)
	require.NoError(t, psbt.MaybeFinalizeAll(packet))
	tx, err := psbt.Extract(packet)
	require.NoError(t, err)
	return tx
}

func TestMultisigTxSignersNamesTheSigningKeys(t *testing.T) {
	group, _ := loungeTestKeys(t)
	described := loungeMultisigPSBTSignedBy(t, loungeTestAccts(t))

	for _, signers := range [][]int{{0, 1}, {0, 2}, {1, 2}} {
		got, err := txSigners(loungeSignedTx(t, signers), described, group)
		require.NoError(t, err)
		assert.Equal(t, signers, got)
	}
}

func TestMultisigTxSignersOfATxThatSpendsNoGroupCoin(t *testing.T) {
	group, _ := loungeTestKeys(t)
	described := loungeMultisigPSBTSignedBy(t, loungeTestAccts(t))
	described.Inputs[0] = psbt.PInput{}

	got, err := txSigners(loungeSignedTx(t, []int{0, 2}), described, group)
	require.NoError(t, err)
	assert.Empty(t, got)
}

func TestMultisigTxSignersReadsHexAndPsbt(t *testing.T) {
	group, _ := loungeTestKeys(t)
	var buf bytes.Buffer
	require.NoError(t, loungeSignedTx(t, []int{1, 2}).Serialize(&buf))
	described := psbtToBase64(t, loungeMultisigPSBTSignedBy(t, loungeTestAccts(t)))

	got, err := MultisigTxSigners(hex.EncodeToString(buf.Bytes()), described, group)
	require.NoError(t, err)
	assert.Equal(t, []int{1, 2}, got)
}

func TestMultisigTxSignersRefusesAnotherTx(t *testing.T) {
	group, _ := loungeTestKeys(t)
	foreign := loungeForeignPSBT(t)

	_, err := txSigners(loungeSignedTx(t, []int{0, 2}), foreign, group)
	require.Error(t, err)
}

// The fixture is a 2-of-3 wsh spend of two coins from bitcoind regtest, signed
// by keys 1 and 3, with the PSBT that walletprocesspsbt of the watch wallet gives.
func TestMultisigTxSignersOfACoreSpend(t *testing.T) {
	raw, err := os.ReadFile("testdata/multisig_spend_signed_by_keys_1_3.json")
	require.NoError(t, err)
	var fixture struct {
		TxHex         string `json:"tx_hex"`
		DescribedPsbt string `json:"described_psbt"`
		Keys          []struct {
			Xpub        string `json:"xpub"`
			Fingerprint string `json:"fingerprint"`
			OriginPath  string `json:"origin_path"`
		} `json:"keys"`
		Signers []int `json:"signers"`
	}
	require.NoError(t, json.Unmarshal(raw, &fixture))
	group := MultisigLoungeGroup{M: 2, N: len(fixture.Keys)}
	for _, k := range fixture.Keys {
		group.Keys = append(group.Keys, MultisigLoungeKey{Xpub: k.Xpub, Fingerprint: k.Fingerprint, OriginPath: k.OriginPath})
	}

	got, err := MultisigTxSigners(fixture.TxHex, fixture.DescribedPsbt, group)
	require.NoError(t, err)
	assert.Equal(t, fixture.Signers, got)
}
