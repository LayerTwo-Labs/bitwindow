package bitwindowd_test

import (
	"context"
	"errors"
	"testing"

	connectv1 "connectrpc.com/connect"
	"connectrpc.com/connect/v2"
	corepb "github.com/barebitcoin/btc-buf/gen/bitcoin/bitcoind/v1alpha"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
	"go.uber.org/mock/gomock"

	"github.com/LayerTwo-Labs/sidesail/bitwindow/server/database"
	v1 "github.com/LayerTwo-Labs/sidesail/bitwindow/server/gen/bitwindowd/v1"
	v1connect "github.com/LayerTwo-Labs/sidesail/bitwindow/server/gen/bitwindowd/v1/bitwindowdv1connect"
	"github.com/LayerTwo-Labs/sidesail/bitwindow/server/tests/apitests"
	"github.com/LayerTwo-Labs/sidesail/bitwindow/server/tests/mocks"
	mempoolpb "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/mempool/v1"
	mempoolrpc "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/mempool/v1/mempoolv1connect"
	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/wallet"
)

var coreDownText = (&wallet.CoreUnreachableError{}).Error()

type failingMempool struct {
	mempoolrpc.UnimplementedMempoolServiceHandler
	err error
}

func (f *failingMempool) ListTransactions(context.Context, *mempoolpb.ListTransactionsRequest) (*mempoolpb.ListTransactionsResponse, error) {
	return nil, connect.NewError(connect.CodeUnavailable, f.err.Error()).WithCause(f.err)
}

func chainClient(t *testing.T, infoErr error, mempoolErr error) v1connect.BitwindowdServiceClient {
	t.Helper()
	mockBitcoind := mocks.NewMockBitcoinServiceClient(gomock.NewController(t))
	apitests.ExpectCoreWalletSetup(mockBitcoind)
	mockBitcoind.EXPECT().ListWallets(gomock.Any(), gomock.Any()).
		Return(connectv1.NewResponse(&corepb.ListWalletsResponse{}), nil).AnyTimes()
	mockBitcoind.EXPECT().GetBlockchainInfo(gomock.Any(), gomock.Any()).
		Return(nil, connectv1.NewError(connectv1.CodeUnknown, infoErr)).AnyTimes()
	var mempool mempoolrpc.MempoolServiceHandler = &fakeMempool{}
	if mempoolErr != nil {
		mempool = &failingMempool{err: mempoolErr}
	}
	return v1connect.NewBitwindowdServiceClient(apitests.RPC(t, database.Test(t), apitests.WithBitcoind(mockBitcoind), apitests.WithMempool(mempool)))
}

func requireCoreDown(t *testing.T, err error) {
	t.Helper()
	assert.Equal(t, connect.CodeUnavailable, connect.CodeOf(err))
	var connectErr *connect.Error
	require.ErrorAs(t, err, &connectErr)
	assert.Equal(t, coreDownText, connectErr.Message())
}

func TestChainReadsWhileCoreIsDown(t *testing.T) {
	t.Parallel()

	missingCookie := errors.New("stat /home/u/Ecash/regtest/.cookie: no such file or directory")
	noAnswer := errors.New("getrawmempool: " + coreDownText)

	t.Run("list blocks with no cookie", func(t *testing.T) {
		t.Parallel()
		_, err := chainClient(t, missingCookie, nil).ListBlocks(t.Context(), &v1.ListBlocksRequest{})
		requireCoreDown(t, err)
	})

	t.Run("recent transactions with no cookie for the mempool", func(t *testing.T) {
		t.Parallel()
		_, err := chainClient(t, missingCookie, noAnswer).ListRecentTransactions(t.Context(), &v1.ListRecentTransactionsRequest{Count: 20})
		requireCoreDown(t, err)
	})

	t.Run("another Core failure keeps its text", func(t *testing.T) {
		t.Parallel()
		_, err := chainClient(t, errors.New("-1: internal bug"), nil).ListBlocks(t.Context(), &v1.ListBlocksRequest{})
		require.ErrorContains(t, err, "-1: internal bug")
		assert.NotContains(t, err.Error(), coreDownText)
	})
}
