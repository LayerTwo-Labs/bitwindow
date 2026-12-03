package engines_test

import (
	"context"
	"testing"
	"time"

	"connectrpc.com/connect"
	corepb "github.com/barebitcoin/btc-buf/gen/bitcoin/bitcoind/v1alpha"
	corerpc "github.com/barebitcoin/btc-buf/gen/bitcoin/bitcoind/v1alpha/bitcoindv1alphaconnect"
	"github.com/btcsuite/btcd/chaincfg"
	"github.com/stretchr/testify/require"
	"go.uber.org/mock/gomock"

	"github.com/LayerTwo-Labs/sidesail/bitwindow/server/database"
	"github.com/LayerTwo-Labs/sidesail/bitwindow/server/engines"
	"github.com/LayerTwo-Labs/sidesail/bitwindow/server/models/deniability"
	"github.com/LayerTwo-Labs/sidesail/bitwindow/server/service"
	"github.com/LayerTwo-Labs/sidesail/bitwindow/server/tests/apitests"
	"github.com/LayerTwo-Labs/sidesail/bitwindow/server/tests/mocks"
	orchpb "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/walletmanager/v1"
)

const deletedWalletID = "0DE1E7ED0DE1E7ED0DE1E7ED0DE1E7ED"

func TestDenialOfDeletedWalletIsCancelled(t *testing.T) {
	t.Parallel()
	ctx := t.Context()
	db := database.Test(t)
	ctrl := gomock.NewController(t)
	core := mocks.NewMockBitcoinServiceClient(ctrl)
	apitests.ExpectCoreWalletSetup(core)
	core.EXPECT().ListUnspent(gomock.Any(), gomock.Any()).AnyTimes().
		Return(connect.NewResponse(&corepb.ListUnspentResponse{Unspent: []*corepb.UnspentOutput{
			{Txid: "kept-tip", Vout: 0, Amount: 0.01},
		}}), nil)
	coreService := service.New("bitcoind", func(context.Context) (corerpc.BitcoinServiceClient, error) { return core, nil })
	engine := engines.NewDeniability(coreService, db, testDenialWalletEngine(t, core, nil))

	kept, err := deniability.Create(ctx, db, denialWalletID, "kept-tip", 0, time.Hour, 3, nil)
	require.NoError(t, err)
	gone, err := deniability.Create(ctx, db, deletedWalletID, "gone-tip", 0, time.Hour, 3, nil)
	require.NoError(t, err)
	pending, err := deniability.Create(ctx, db, deletedWalletID, "pending-tip", 0, time.Hour, 3, nil)
	require.NoError(t, err)
	require.NoError(t, deniability.SavePending(ctx, db, pending.ID, "pending-tip", 0, "sent-hop", map[string]uint64{"bc1qtest": 500_000}))

	_, runnable, err := engine.CleanupDenials(ctx)
	require.NoError(t, err)
	require.Len(t, runnable, 1)
	require.Equal(t, kept.ID, runnable[0].ID)

	for _, id := range []int64{gone.ID, pending.ID} {
		stored, err := deniability.Get(ctx, db, id)
		require.NoError(t, err)
		require.NotNil(t, stored.CancelledAt)
		require.Equal(t, "cancelled because its wallet was deleted", *stored.CancelReason)
		require.Nil(t, stored.Pending)
	}
	stored, err := deniability.Get(ctx, db, kept.ID)
	require.NoError(t, err)
	require.Nil(t, stored.CancelledAt)
}

func TestDenialOfLockedWalletWaits(t *testing.T) {
	t.Parallel()
	ctx := t.Context()
	db := database.Test(t)
	ctrl := gomock.NewController(t)
	core := mocks.NewMockBitcoinServiceClient(ctrl)
	orch := mocks.NewMockWalletManagerServiceClient(ctrl)
	orch.EXPECT().ListWallets(gomock.Any(), gomock.Any()).AnyTimes().Return(&orchpb.ListWalletsResponse{}, nil)
	orch.EXPECT().GetWalletStatus(gomock.Any(), gomock.Any()).AnyTimes().
		Return(&orchpb.GetWalletStatusResponse{State: orchpb.WalletState_WALLET_STATE_LOCKED}, nil)
	coreService := service.New("bitcoind", func(context.Context) (corerpc.BitcoinServiceClient, error) { return core, nil })
	wallet := engines.NewWalletEngine(
		func(context.Context) (corerpc.BitcoinServiceClient, error) { return core, nil },
		orch, &chaincfg.SigNetParams, func(context.Context) ([]string, error) { return nil, nil },
	)
	engine := engines.NewDeniability(coreService, db, wallet)

	denial, err := deniability.Create(ctx, db, denialWalletID, "locked-tip", 0, time.Hour, 3, nil)
	require.NoError(t, err)

	_, runnable, err := engine.CleanupDenials(ctx)
	require.NoError(t, err)
	require.Empty(t, runnable)
	stored, err := deniability.Get(ctx, db, denial.ID)
	require.NoError(t, err)
	require.Nil(t, stored.CancelledAt)
}
