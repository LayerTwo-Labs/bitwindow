package wallet_test

import (
	"context"
	"testing"
	"time"

	"github.com/stretchr/testify/require"

	"github.com/LayerTwo-Labs/sidesail/bitwindow/server/database"
	walletv1 "github.com/LayerTwo-Labs/sidesail/bitwindow/server/gen/wallet/v1"
	walletv1connect "github.com/LayerTwo-Labs/sidesail/bitwindow/server/gen/wallet/v1/walletv1connect"
	"github.com/LayerTwo-Labs/sidesail/bitwindow/server/models/deniability"
	"github.com/LayerTwo-Labs/sidesail/bitwindow/server/tests/apitests"
	orchpb "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/walletmanager/v1"
)

// unspentOrchestrator lists fixed coins for the electrum test wallet.
type unspentOrchestrator struct {
	fakeOrchestrator

	unspent []*orchpb.UnspentOutput
}

func (f *unspentOrchestrator) ListUnspent(
	context.Context, *orchpb.ListUnspentRequest,
) (*orchpb.ListUnspentResponse, error) {
	return &orchpb.ListUnspentResponse{Utxos: f.unspent}, nil
}

func TestListUnspent_ElectrumCoinsCarryTheirDenial(t *testing.T) {
	t.Parallel()
	db := database.Test(t)
	const denied = "aa00000000000000000000000000000000000000000000000000000000000001"
	const plain = "bb00000000000000000000000000000000000000000000000000000000000002"
	cli := walletv1connect.NewWalletServiceClient(apitests.RPC(t, db, apitests.WithOrchestrator(&unspentOrchestrator{
		unspent: []*orchpb.UnspentOutput{
			{Txid: denied, Vout: 1, AmountSats: 500_000, Address: "tb1qdenied"},
			{Txid: plain, Vout: 0, AmountSats: 700_000, Address: "tb1qplain"},
		},
	})))
	denial, err := deniability.Create(t.Context(), db, testWalletID, denied, 1, time.Hour, 3, nil)
	require.NoError(t, err)

	resp, err := cli.ListUnspent(t.Context(), &walletv1.ListUnspentRequest{WalletId: testWalletID})
	require.NoError(t, err)
	require.Len(t, resp.Utxos, 2)
	byOutput := map[string]*walletv1.UnspentOutput{}
	for _, u := range resp.Utxos {
		byOutput[u.Output] = u
	}
	info := byOutput[denied+":1"].GetDenialInfo()
	require.NotNil(t, info)
	require.Equal(t, denial.ID, info.Id)
	require.Equal(t, int32(3), info.NumHops)
	require.NotNil(t, info.NextExecutionTime)
	require.Nil(t, byOutput[plain+":0"].GetDenialInfo())
}
