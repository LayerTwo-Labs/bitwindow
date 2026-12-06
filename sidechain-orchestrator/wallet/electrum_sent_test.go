package wallet

import (
	"context"
	"errors"
	"testing"
	"time"

	"connectrpc.com/connect/v2"
	"github.com/btcsuite/btcd/chaincfg"
	"github.com/rs/zerolog"
	"github.com/samber/lo"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

const droppedFundingTxid = "7777777777777777777777777777777777777777777777777777777777777777"

// droppedSendFixture holds one confirmed coin of 200 000 sats.
func droppedSendFixture(t *testing.T) (*ElectrumBackend, *fakeEsplora, *WalletData, string) {
	t.Helper()
	p, fake, w, addr := newElectrumFixture(t)
	fake.tip = 110
	fake.stats[addr] = EsploraAddressStats{
		Address:    addr,
		ChainStats: EsploraTxoStats{FundedTxoCount: 1, FundedTxoSum: 200_000, TxCount: 1},
	}
	fake.utxos[addr] = []EsploraUTXO{
		{TxID: droppedFundingTxid, Vout: 0, Value: 200_000, Status: EsploraStatus{Confirmed: true, BlockHeight: 100}},
	}
	return p, fake, w, addr
}

// sendThatTheIndexDrops sends 50 000 sats. The index never shows the send, as
// when its mempool drops it, and the next read scans the index again.
func sendThatTheIndexDrops(t *testing.T, p *ElectrumBackend, fake *fakeEsplora, w *WalletData) string {
	t.Helper()
	_, err := p.Send(context.Background(), w.ID, SendRequest{
		DestinationsSats: map[string]int64{electrumCancelForeignAddr: 50_000},
		FixedFeeSats:     141,
	})
	require.NoError(t, err)
	require.Len(t, fake.broadcast, 1)
	txid, err := signedTxID(fake.broadcast[0])
	require.NoError(t, err)
	p.invalidate(w.ID)
	return txid
}

func rowsOf(rows []WalletTransaction, txid string) []WalletTransaction {
	return lo.Filter(rows, func(row WalletTransaction, _ int) bool { return row.TxID == txid })
}

func TestElectrumHistoryKeepsADroppedSend(t *testing.T) {
	p, fake, w, _ := droppedSendFixture(t)
	txid := sendThatTheIndexDrops(t, p, fake, w)

	rows, err := p.ListTransactions(context.Background(), w.ID, 0)
	require.NoError(t, err)
	sent := rowsOf(rows, txid)
	require.Len(t, sent, 1)
	assert.True(t, sent[0].NotInMempool)
	assert.Equal(t, "send", sent[0].Category)
	assert.Equal(t, electrumCancelForeignAddr, sent[0].Address)
	assert.InDelta(t, -0.0005, sent[0].Amount, 1e-12)
	assert.InDelta(t, -0.00000141, sent[0].Fee, 1e-12)
	assert.Equal(t, 0, sent[0].Confirmations)
	assert.Zero(t, sent[0].BlockTime)
	assert.NotZero(t, sent[0].Time)
}

func TestElectrumHistoryLeavesOutASendWhoseCoinIsSpentElsewhere(t *testing.T) {
	p, fake, w, addr := droppedSendFixture(t)
	txid := sendThatTheIndexDrops(t, p, fake, w)
	fake.utxos[addr] = nil

	rows, err := p.ListTransactions(context.Background(), w.ID, 0)
	require.NoError(t, err)
	assert.Empty(t, rowsOf(rows, txid))
}

func TestElectrumHistoryShowsASendInTheIndexOneTime(t *testing.T) {
	p, fake, w, addr := droppedSendFixture(t)
	txid := sendThatTheIndexDrops(t, p, fake, w)
	inIndex := EsploraTx{
		TxID: txid,
		Fee:  141,
		Vin:  []EsploraVin{{TxID: droppedFundingTxid, Vout: 0, Prevout: &EsploraVout{ScriptPubKeyAddress: addr, Value: 200_000}}},
		Vout: []EsploraVout{{ScriptPubKeyAddress: electrumCancelForeignAddr, Value: 50_000}},
	}
	fake.txs[addr] = []EsploraTx{inIndex}

	rows, err := p.ListTransactions(context.Background(), w.ID, 0)
	require.NoError(t, err)
	sent := rowsOf(rows, txid)
	require.Len(t, sent, 1)
	assert.False(t, sent[0].NotInMempool)
}

func TestElectrumGetWalletTransactionReadsADroppedSend(t *testing.T) {
	p, fake, w, _ := droppedSendFixture(t)
	txid := sendThatTheIndexDrops(t, p, fake, w)

	tx, err := p.GetWalletTransaction(context.Background(), w.ID, txid)
	require.NoError(t, err)
	assert.Equal(t, fake.broadcast[0], tx.Hex)
	assert.InDelta(t, -0.0005, tx.Amount, 1e-12)
	assert.InDelta(t, -0.00000141, tx.Fee, 1e-12)
	assert.Equal(t, int32(0), tx.Confirmations)
}

func TestElectrumGetWalletTransactionSaysAReplacedSendIsGone(t *testing.T) {
	p, fake, w, addr := droppedSendFixture(t)
	txid := sendThatTheIndexDrops(t, p, fake, w)
	fake.utxos[addr] = nil

	_, err := p.GetWalletTransaction(context.Background(), w.ID, txid)
	require.ErrorIs(t, err, ErrTxNotFound)
}

func TestElectrumGetWalletTransactionKeepsADroppedSendTheCachedScanHolds(t *testing.T) {
	p, fake, w, _ := droppedSendFixture(t)
	txid, err := p.Send(context.Background(), w.ID, SendRequest{
		DestinationsSats: map[string]int64{electrumCancelForeignAddr: 50_000},
		FixedFeeSats:     141,
	})
	require.NoError(t, err)
	require.Len(t, fake.broadcast, 1)
	require.Contains(t, scanTxsOf(t, p, w.ID), txid)

	_, err = p.GetWalletTransaction(context.Background(), w.ID, txid)
	assert.NotErrorIs(t, err, ErrTxNotFound)
}

func scanTxsOf(t *testing.T, p *ElectrumBackend, walletID string) map[string]EsploraTx {
	t.Helper()
	scan, err := p.scanWallet(context.Background(), walletID)
	require.NoError(t, err)
	return scanTxs(scan)
}

func TestElectrumSendAgainGivesTheDroppedSendToTheServer(t *testing.T) {
	p, fake, w, _ := droppedSendFixture(t)
	txid := sendThatTheIndexDrops(t, p, fake, w)

	require.NoError(t, p.SendAgain(context.Background(), w.ID, txid))
	require.Len(t, fake.broadcast, 2)
	assert.Equal(t, fake.broadcast[0], fake.broadcast[1])
}

func TestElectrumSendAgainRefusesATxThatIsNotADroppedSend(t *testing.T) {
	p, fake, w, addr := droppedSendFixture(t)
	txid := sendThatTheIndexDrops(t, p, fake, w)
	fake.utxos[addr] = nil

	err := p.SendAgain(context.Background(), w.ID, txid)
	require.Error(t, err)
	assert.Equal(t, connect.CodeFailedPrecondition, connect.CodeOf(err))
	assert.Len(t, fake.broadcast, 1)
}

func TestElectrumSendAgainNamesTheReasonTheServerRefusedIt(t *testing.T) {
	p, fake, w, _ := droppedSendFixture(t)
	txid := sendThatTheIndexDrops(t, p, fake, w)
	fake.broadcastErr = errors.New("min relay fee not met")

	err := p.SendAgain(context.Background(), w.ID, txid)
	require.ErrorContains(t, err, "min relay fee not met")
}

func TestElectrumRefusedSendLeavesNoHistoryRow(t *testing.T) {
	p, fake, w, _ := droppedSendFixture(t)
	fake.broadcastErr = errors.New("bad-txns-inputs-missingorspent")

	_, err := p.Send(context.Background(), w.ID, SendRequest{
		DestinationsSats: map[string]int64{electrumCancelForeignAddr: 50_000},
		FixedFeeSats:     141,
	})
	require.ErrorContains(t, err, "missingorspent")
	p.invalidate(w.ID)

	rows, err := p.ListTransactions(context.Background(), w.ID, 0)
	require.NoError(t, err)
	assert.Empty(t, rows)
}

func TestElectrumUnconfirmedTxKeepsItsTimeAfterARestart(t *testing.T) {
	p, fake, w, addr := newElectrumFixture(t)
	ctx := context.Background()
	const incoming = "8888888888888888888888888888888888888888888888888888888888888888"
	tx := EsploraTx{
		TxID: incoming,
		Vin:  []EsploraVin{{TxID: electrumCancelForeignTxid, Prevout: &EsploraVout{ScriptPubKeyAddress: electrumCancelForeignAddr, Value: 80_000}}},
		Vout: []EsploraVout{{ScriptPubKeyAddress: addr, Value: 70_000}},
	}
	fake.tip = 110
	fake.stats[addr] = EsploraAddressStats{Address: addr, MempoolStats: EsploraTxoStats{FundedTxoCount: 1, FundedTxoSum: 70_000, TxCount: 1}}
	fake.utxos[addr] = []EsploraUTXO{{TxID: incoming, Vout: 0, Value: 70_000}}
	fake.txs[addr] = []EsploraTx{tx}

	before, err := p.ListTransactions(ctx, w.ID, 0)
	require.NoError(t, err)
	require.Len(t, before, 1)

	time.Sleep(1100 * time.Millisecond)
	restarted := NewElectrumBackend(p.svc, fake, StaticParams(&chaincfg.SigNetParams), zerolog.New(zerolog.NewTestWriter(t)))
	after, err := restarted.ListTransactions(ctx, w.ID, 0)
	require.NoError(t, err)
	require.Len(t, after, 1)
	assert.Equal(t, before[0].Time, after[0].Time)

	utxos, err := restarted.ListUnspent(ctx, w.ID)
	require.NoError(t, err)
	require.Len(t, utxos, 1)
	assert.Equal(t, before[0].Time, utxos[0].ReceivedAt)
}

// parentAndChildSends records a dropped parent and a dropped child that
// spends the parent's change, both sent in the same second.
func parentAndChildSends(t *testing.T) (*ElectrumBackend, *fakeEsplora, *WalletData, string) {
	t.Helper()
	p, fake, w, addr := droppedSendFixture(t)
	ctx := context.Background()
	change, err := p.NextChangeAddress(ctx, w.ID)
	require.NoError(t, err)
	const parentID = "9999999999999999999999999999999999999999999999999999999999999999"
	const childID = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
	at := EsploraStatus{BlockTime: 1_800_000_000}
	parent := EsploraTx{
		TxID:   parentID,
		Fee:    141,
		Status: at,
		Vin:    []EsploraVin{{TxID: droppedFundingTxid, Vout: 0, Prevout: &EsploraVout{ScriptPubKeyAddress: addr, Value: 200_000}}},
		Vout:   []EsploraVout{{ScriptPubKeyAddress: electrumCancelForeignAddr, Value: 50_000}, {ScriptPubKeyAddress: change, Value: 149_859}},
	}
	child := EsploraTx{
		TxID:   childID,
		Fee:    500,
		Status: at,
		Vin:    []EsploraVin{{TxID: parentID, Vout: 1, Prevout: &EsploraVout{ScriptPubKeyAddress: change, Value: 149_859}}},
		Vout:   []EsploraVout{{ScriptPubKeyAddress: electrumCancelForeignAddr, Value: 149_359}},
	}
	network := p.svc.Network()
	require.NoError(t, p.svc.saveSentTx(ctx, network, w.ID, child, "child-hex"))
	require.NoError(t, p.svc.saveSentTx(ctx, network, w.ID, parent, "parent-hex"))
	return p, fake, w, addr
}

func TestElectrumSendAgainSendsTheDroppedParentFirst(t *testing.T) {
	p, fake, w, _ := parentAndChildSends(t)

	require.NoError(t, p.SendAgain(context.Background(), w.ID, "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"))
	assert.Equal(t, []string{"parent-hex", "child-hex"}, fake.broadcast)
}

func TestElectrumHistoryLeavesOutAChildOfASpentParent(t *testing.T) {
	p, fake, w, addr := parentAndChildSends(t)
	fake.utxos[addr] = nil

	rows, err := p.ListTransactions(context.Background(), w.ID, 0)
	require.NoError(t, err)
	assert.Empty(t, lo.Filter(rows, func(row WalletTransaction, _ int) bool { return row.NotInMempool }))
}

func TestElectrumDroppedSendsKeepTheReplacementOfTheSameSecond(t *testing.T) {
	p, _, w, addr := droppedSendFixture(t)
	ctx := context.Background()
	at := EsploraStatus{BlockTime: 1_800_000_000}
	spend := func(txid string, fee int64) EsploraTx {
		return EsploraTx{
			TxID:   txid,
			Fee:    fee,
			Status: at,
			Vin:    []EsploraVin{{TxID: droppedFundingTxid, Vout: 0, Prevout: &EsploraVout{ScriptPubKeyAddress: addr, Value: 200_000}}},
			Vout:   []EsploraVout{{ScriptPubKeyAddress: electrumCancelForeignAddr, Value: 200_000 - fee}},
		}
	}
	const original = "0000000000000000000000000000000000000000000000000000000000000001"
	const replacement = "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"
	network := p.svc.Network()
	require.NoError(t, p.svc.saveSentTx(ctx, network, w.ID, spend(original, 141), "original-hex"))
	require.NoError(t, p.svc.saveSentTx(ctx, network, w.ID, spend(replacement, 500), "replacement-hex"))
	scan, err := p.scanWallet(ctx, w.ID)
	require.NoError(t, err)

	dropped, err := p.droppedSends(ctx, w.ID, scan, scanTxs(scan))
	require.NoError(t, err)
	require.Len(t, dropped, 1)
	assert.Equal(t, replacement, dropped[0].tx.TxID)
}
