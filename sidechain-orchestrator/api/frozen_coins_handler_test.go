package api

import (
	"context"
	"testing"

	"github.com/rs/zerolog"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	pb "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/walletmanager/v1"
	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/wallet"
)

func TestListFrozenCoinsReadsTheSetsTheFrontendSet(t *testing.T) {
	svc := wallet.NewService(t.TempDir(), zerolog.New(zerolog.NewTestWriter(t)))
	require.NoError(t, svc.Init())
	t.Cleanup(svc.Close)
	h := NewWalletHandler(svc)
	ctx := context.Background()

	_, err := h.SetFrozenCoins(ctx, &pb.SetFrozenCoinsRequest{Outpoints: []*pb.FrozenOutpoint{
		{Txid: "BB", Vout: 1},
		{Txid: "aa", Vout: 12},
	}})
	require.NoError(t, err)
	_, err = h.SetDraftCoins(ctx, &pb.SetDraftCoinsRequest{Outpoints: []*pb.FrozenOutpoint{{Txid: "cc", Vout: 0}}})
	require.NoError(t, err)

	res, err := h.ListFrozenCoins(ctx, &pb.ListFrozenCoinsRequest{})
	require.NoError(t, err)
	assert.Equal(t, []string{"aa:12", "bb:1"}, outpointKeys(res.Frozen))
	assert.Equal(t, []string{"cc:0"}, outpointKeys(res.Drafts))

	_, err = h.SetFrozenCoins(ctx, &pb.SetFrozenCoinsRequest{})
	require.NoError(t, err)
	res, err = h.ListFrozenCoins(ctx, &pb.ListFrozenCoinsRequest{})
	require.NoError(t, err)
	assert.Empty(t, res.Frozen, "an empty set frees every coin")
}

func outpointKeys(coins []*pb.FrozenOutpoint) []string {
	keys := make([]string, 0, len(coins))
	for _, coin := range coins {
		keys = append(keys, wallet.Outpoint{TxID: coin.Txid, Vout: int(coin.Vout)}.Key())
	}
	return keys
}
