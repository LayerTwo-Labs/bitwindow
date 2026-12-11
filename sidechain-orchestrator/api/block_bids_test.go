package api

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"testing"

	"github.com/btcsuite/btcd/wire"
	"github.com/stretchr/testify/require"

	orchestrator "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator"
	bmmpb "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/bmm/v1"
)

type fakeBlockSource struct {
	raw  []byte
	fees map[string]int64
}

func (f fakeBlockSource) rawBlock(context.Context, string) ([]byte, error) { return f.raw, nil }

func (f fakeBlockSource) txFee(_ context.Context, txid, _ string) (int64, error) {
	fee, ok := f.fees[txid]
	if !ok {
		return 0, errors.New("unknown transaction")
	}
	return fee, nil
}

func TestBlockBids(t *testing.T) {
	m8, err := orchestrator.M8BmmRequestScript(9, liveSidechainHash, liveParentHash)
	require.NoError(t, err)
	bid := wire.NewMsgTx(2)
	bid.AddTxIn(&wire.TxIn{})
	bid.AddTxOut(wire.NewTxOut(0, m8))
	coinbase := wire.NewMsgTx(2)
	coinbase.AddTxIn(&wire.TxIn{PreviousOutPoint: wire.OutPoint{Index: 1}})
	coinbase.AddTxOut(wire.NewTxOut(312_500_000, []byte{0x51}))
	var raw bytes.Buffer
	require.NoError(t, (&wire.MsgBlock{Transactions: []*wire.MsgTx{coinbase, bid}}).Serialize(&raw))

	txid := bid.TxHash().String()
	got, err := blockBids(context.Background(), fakeBlockSource{raw: raw.Bytes(), fees: map[string]int64{txid: 2012}}, "00ab")
	require.NoError(t, err)
	require.Len(t, got, 1)
	require.Equal(t, uint32(9), got[0].GetSlot())
	require.Equal(t, liveSidechainHash, got[0].GetCriticalHash())
	require.Equal(t, txid, got[0].GetTxid())
	require.Equal(t, int64(2012), got[0].GetBidSats())

	_, err = blockBids(context.Background(), fakeBlockSource{raw: raw.Bytes()}, "00ab")
	require.ErrorContains(t, err, "read the fee of "+txid)
}

func TestParseCoreTxFee(t *testing.T) {
	fee, err := parseCoreTxFee(json.RawMessage(`{"txid":"t","fee":0.00002012}`))
	require.NoError(t, err)
	require.Equal(t, int64(2012), fee)

	_, err = parseCoreTxFee(json.RawMessage(`{"txid":"t"}`))
	require.ErrorContains(t, err, "no fee")
}

func TestListBlockBidsRejectsABadHash(t *testing.T) {
	_, err := NewBMMHandler(nil, nil).ListBlockBids(context.Background(), &bmmpb.ListBlockBidsRequest{BlockHash: "00ab"})
	require.ErrorContains(t, err, "not 32 bytes")
}
