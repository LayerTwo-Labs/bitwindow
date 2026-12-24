package wallet

import (
	"context"
	"testing"

	"github.com/btcsuite/btcd/chaincfg"
	"github.com/rs/zerolog"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

const (
	senderCoinTxid = "5555555555555555555555555555555555555555555555555555555555555555"
	paymentTxid    = "0000000000000000000000000000000000000000000000000000000000000001"
	bumpedTxid     = "0000000000000000000000000000000000000000000000000000000000000002"
)

// showIncoming makes the index list txid, an unconfirmed or confirmed
// payment of 40 000 sats to addr that spends a coin of another wallet.
func showIncoming(p *ElectrumBackend, fake *fakeEsplora, w *WalletData, addr, txid string, status EsploraStatus) {
	tx := EsploraTx{
		TxID:   txid,
		Status: status,
		Vin:    []EsploraVin{{TxID: senderCoinTxid, Vout: 3, Prevout: &EsploraVout{ScriptPubKeyAddress: electrumCancelForeignAddr, Value: 90_000}}},
		Vout:   []EsploraVout{{ScriptPubKeyAddress: addr, Value: 40_000}, {ScriptPubKeyAddress: electrumCancelForeignAddr, Value: 49_000}},
	}
	stats := EsploraTxoStats{FundedTxoCount: 1, FundedTxoSum: 40_000, TxCount: 1}
	fake.stats[addr] = EsploraAddressStats{Address: addr, MempoolStats: stats}
	if status.Confirmed {
		fake.stats[addr] = EsploraAddressStats{Address: addr, ChainStats: stats}
	}
	fake.txs[addr] = []EsploraTx{tx}
	fake.utxos[addr] = []EsploraUTXO{{TxID: txid, Vout: 0, Value: 40_000, Status: status}}
	p.invalidate(w.ID)
}

func TestElectrumHistoryNamesThePaymentItsSenderReplaced(t *testing.T) {
	p, fake, w, addr := newElectrumFixture(t)
	ctx := context.Background()
	fake.tip = 110
	showIncoming(p, fake, w, addr, paymentTxid, EsploraStatus{})
	rows, err := p.ListTransactions(ctx, w.ID, 0)
	require.NoError(t, err)
	require.Len(t, rowsOf(rows, paymentTxid), 1)
	assert.Empty(t, rowsOf(rows, paymentTxid)[0].Replaces())

	showIncoming(p, fake, w, addr, bumpedTxid, EsploraStatus{})
	rows, err = p.ListTransactions(ctx, w.ID, 0)
	require.NoError(t, err)
	assert.Empty(t, rowsOf(rows, paymentTxid))
	bumped := rowsOf(rows, bumpedTxid)
	require.Len(t, bumped, 1)
	assert.Equal(t, []string{paymentTxid}, bumped[0].Replaces())

	fake.tip = 111
	showIncoming(p, fake, w, addr, bumpedTxid, EsploraStatus{Confirmed: true, BlockHeight: 111, BlockTime: 1_800_000_000})
	rows, err = p.ListTransactions(ctx, w.ID, 0)
	require.NoError(t, err)
	bumped = rowsOf(rows, bumpedTxid)
	require.Len(t, bumped, 1)
	assert.Equal(t, 1, bumped[0].Confirmations)
	assert.Equal(t, []string{paymentTxid}, bumped[0].Replaces())

	restarted := NewElectrumBackend(p.svc, fake, StaticParams(&chaincfg.SigNetParams), zerolog.Nop())
	rows, err = restarted.ListTransactions(ctx, w.ID, 0)
	require.NoError(t, err)
	bumped = rowsOf(rows, bumpedTxid)
	require.Len(t, bumped, 1)
	assert.Equal(t, []string{paymentTxid}, bumped[0].Replaces())
}

func TestElectrumHistoryNamesTheSendThatAnotherToolReplaced(t *testing.T) {
	p, fake, w, addr := droppedSendFixture(t)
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
	require.NoError(t, p.svc.saveSentTx(ctx, p.svc.Network(), w.ID, spend(paymentTxid, 141), "original-hex"))
	fake.stats[addr] = EsploraAddressStats{
		Address:      addr,
		ChainStats:   EsploraTxoStats{FundedTxoCount: 1, FundedTxoSum: 200_000, TxCount: 1},
		MempoolStats: EsploraTxoStats{SpentTxoCount: 1, SpentTxoSum: 200_000, TxCount: 1},
	}
	fake.txs[addr] = []EsploraTx{spend(bumpedTxid, 500)}
	fake.utxos[addr] = nil
	p.invalidate(w.ID)

	rows, err := p.ListTransactions(ctx, w.ID, 0)
	require.NoError(t, err)
	assert.Empty(t, rowsOf(rows, paymentTxid))
	bumped := rowsOf(rows, bumpedTxid)
	require.Len(t, bumped, 1)
	assert.Equal(t, []string{paymentTxid}, bumped[0].Replaces())
}

func TestElectrumHistoryNamesNoSendThatNoNodeTook(t *testing.T) {
	p, _, w, addr := droppedSendFixture(t)
	ctx := context.Background()
	network := p.svc.Network()
	refused := EsploraTx{
		TxID: paymentTxid,
		Vin:  []EsploraVin{{TxID: droppedFundingTxid, Vout: 0, Prevout: &EsploraVout{ScriptPubKeyAddress: addr, Value: 200_000}}},
		Vout: []EsploraVout{{ScriptPubKeyAddress: electrumCancelForeignAddr, Value: 199_859}},
	}
	require.NoError(t, p.svc.saveSentTx(ctx, network, w.ID, refused, "refused-hex"))
	require.NoError(t, p.svc.deleteSentTx(ctx, network, w.ID, paymentTxid))
	sent := refused
	sent.TxID = bumpedTxid

	replaced, err := p.svc.replacedTxs(ctx, network, w.ID, map[string]EsploraTx{bumpedTxid: sent})
	require.NoError(t, err)
	assert.Empty(t, replaced)
}

func TestElectrumWalletDeleteDropsItsSpends(t *testing.T) {
	p, _, w, addr := droppedSendFixture(t)
	ctx := context.Background()
	network := p.svc.Network()
	tx := EsploraTx{
		TxID: paymentTxid,
		Vin:  []EsploraVin{{TxID: droppedFundingTxid, Vout: 0, Prevout: &EsploraVout{ScriptPubKeyAddress: addr, Value: 200_000}}},
	}
	require.NoError(t, p.svc.saveSpends(ctx, network, w.ID, []EsploraTx{tx}))
	p.svc.deleteElectrumScan(w.ID)

	var count int
	require.NoError(t, p.svc.db().QueryRowContext(ctx, `SELECT COUNT(*) FROM electrum_spends`).Scan(&count))
	assert.Zero(t, count)
}
