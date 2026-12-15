package wallet

import (
	"context"
	"testing"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

// signedDraft signs a 50 000 sat payment to dest, as a saved draft does, and
// does not broadcast it.
func signedDraft(t *testing.T, p *ElectrumBackend, w *WalletData, dest string) string {
	t.Helper()
	ctx := context.Background()
	scan, err := p.scanWallet(ctx, w.ID)
	require.NoError(t, err)
	packet, inputs, _, err := p.buildSendPSBT(ctx, w.ID, scan, SendRequest{
		DestinationsSats: map[string]int64{dest: 50_000},
		FixedFeeSats:     141,
	})
	require.NoError(t, err)
	_, err = signPSBT(packet, inputs, p.params())
	require.NoError(t, err)
	txHex, err := finalizeAndExtract(packet)
	require.NoError(t, err)
	return txHex
}

func TestElectrumBroadcastSignedShowsTheSendAndItsChange(t *testing.T) {
	p, fake, w, addr := droppedSendFixture(t)
	ctx := context.Background()
	txHex := signedDraft(t, p, w, electrumCancelForeignAddr)

	txid, err := p.BroadcastSigned(ctx, w.ID, txHex)
	require.NoError(t, err)
	require.Equal(t, []string{txHex}, fake.broadcast)
	// The index drops the spent coin before it reports the spend.
	fake.utxos[addr] = nil

	confirmed, unconfirmed, _, err := p.Balance(ctx, w.ID)
	require.NoError(t, err)
	assert.Zero(t, confirmed)
	assert.InDelta(t, 0.00149859, unconfirmed, 1e-12)

	rows, err := p.ListTransactions(ctx, w.ID, 0)
	require.NoError(t, err)
	sent := rowsOf(rows, txid)
	require.Len(t, sent, 1)
	assert.Equal(t, "send", sent[0].Category)
	assert.Equal(t, electrumCancelForeignAddr, sent[0].Address)
	assert.InDelta(t, -0.0005, sent[0].Amount, 1e-12)
	assert.InDelta(t, -0.00000141, sent[0].Fee, 1e-12)
	assert.Equal(t, 0, sent[0].Confirmations)
}

func TestElectrumBroadcastSignedTwiceCountsTheChangeOneTime(t *testing.T) {
	p, fake, w, addr := droppedSendFixture(t)
	ctx := context.Background()
	txHex := signedDraft(t, p, w, electrumCancelForeignAddr)

	fake.txByID[droppedFundingTxid] = EsploraTx{
		TxID:   droppedFundingTxid,
		Vout:   []EsploraVout{{ScriptPubKeyAddress: addr, Value: 200_000}},
		Status: EsploraStatus{Confirmed: true, BlockHeight: 100},
	}

	txid, err := p.BroadcastSigned(ctx, w.ID, txHex)
	require.NoError(t, err)
	fake.utxos[addr] = nil
	again, err := p.BroadcastSigned(ctx, w.ID, txHex)
	require.NoError(t, err)
	require.Equal(t, txid, again)

	confirmed, unconfirmed, _, err := p.Balance(ctx, w.ID)
	require.NoError(t, err)
	assert.Zero(t, confirmed)
	assert.InDelta(t, 0.00149859, unconfirmed, 1e-12)
	unspent, err := p.ListUnspent(ctx, w.ID)
	require.NoError(t, err)
	assert.Len(t, unspent, 1)
	rows, err := p.ListTransactions(ctx, w.ID, 0)
	require.NoError(t, err)
	assert.Len(t, rowsOf(rows, txid), 1)
}

func TestElectrumBroadcastSignedKeepsNoRecordOfARejectedSend(t *testing.T) {
	p, fake, w, _ := droppedSendFixture(t)
	ctx := context.Background()
	txHex := signedDraft(t, p, w, electrumCancelForeignAddr)
	fake.broadcastErr = assert.AnError

	_, err := p.BroadcastSigned(ctx, w.ID, txHex)
	require.ErrorIs(t, err, assert.AnError)

	sent, err := p.svc.sentTxs(ctx, p.svc.Network(), w.ID)
	require.NoError(t, err)
	assert.Empty(t, sent)
	confirmed, unconfirmed, _, err := p.Balance(ctx, w.ID)
	require.NoError(t, err)
	assert.InDelta(t, 0.002, confirmed, 1e-12)
	assert.Zero(t, unconfirmed)
}

func TestElectrumBroadcastSignedCreditsAnAddressPastTheScan(t *testing.T) {
	p, fake, w, addr := droppedSendFixture(t)
	ctx := context.Background()
	scan, err := p.scanWallet(ctx, w.ID)
	require.NoError(t, err)
	past, err := p.nextUnusedAddrFromScan(w.ID, scan, w.scriptKind(), true, uint32(len(scan.addrs)))
	require.NoError(t, err)
	require.False(t, scan.owns(past.address))
	txHex := signedDraft(t, p, w, past.address)

	_, err = p.BroadcastSigned(ctx, w.ID, txHex)
	require.NoError(t, err)
	fake.utxos[addr] = nil

	_, unconfirmed, _, err := p.Balance(ctx, w.ID)
	require.NoError(t, err)
	assert.InDelta(t, 0.00199859, unconfirmed, 1e-12)
}
