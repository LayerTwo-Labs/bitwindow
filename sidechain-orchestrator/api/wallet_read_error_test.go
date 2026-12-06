package api

import (
	"context"
	"errors"
	"fmt"
	"testing"

	"connectrpc.com/connect/v2"
	"github.com/btcsuite/btcd/chaincfg"
	"github.com/rs/zerolog"
	"github.com/stretchr/testify/require"

	pb "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/walletmanager/v1"
	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/wallet"
)

const coreDownReason = "Bitcoin Core does not answer. Make sure it runs, then try again."

// coreDownBackend fails each wallet read as a stopped Core node does.
type coreDownBackend struct {
	wallet.Backend
	err error
}

func (b *coreDownBackend) ListReceivedByAddress(context.Context, string) ([]wallet.ReceivedByAddress, error) {
	return nil, b.err
}

func (b *coreDownBackend) ListTransactions(context.Context, string, int) ([]wallet.WalletTransaction, error) {
	return nil, b.err
}

func (b *coreDownBackend) ListUnspent(context.Context, string) ([]wallet.UTXO, error) {
	return nil, b.err
}

func (b *coreDownBackend) GetWalletTransaction(context.Context, string, string) (*wallet.WalletTx, error) {
	return nil, b.err
}

func TestWalletReadsKeepTheCodeAndMessageOfAStoppedNode(t *testing.T) {
	log := zerolog.New(zerolog.NewTestWriter(t))
	svc := wallet.NewService(t.TempDir(), log)
	require.NoError(t, svc.Init())
	t.Cleanup(func() { svc.Close() })
	h := NewWalletHandler(svc)
	down := fmt.Errorf("list wallets: %w", connect.NewError(connect.CodeUnavailable, coreDownReason))
	backend := &coreDownBackend{err: down}
	h.SetEngine(wallet.NewWalletEngine(svc, wallet.NewBackendRouter(svc, backend, nil), wallet.StaticParams(&chaincfg.RegressionNetParams), log))
	w, err := svc.GenerateWalletWithPath("one", seedHandlerMnemonic, "", 0, "", "", nil)
	require.NoError(t, err)

	ctx := context.Background()
	reads := map[string]func() error{
		"ListReceiveAddresses": func() error {
			_, err := h.ListReceiveAddresses(ctx, &pb.ListReceiveAddressesRequest{WalletId: w.ID})
			return err
		},
		"ListTransactions": func() error {
			_, err := h.ListTransactions(ctx, &pb.ListTransactionsRequest{WalletId: w.ID})
			return err
		},
		"ListUnspent": func() error {
			_, err := h.ListUnspent(ctx, &pb.ListUnspentRequest{WalletId: w.ID})
			return err
		},
		"GetTransactionDetails": func() error {
			_, err := h.GetTransactionDetails(ctx, &pb.GetTransactionDetailsRequest{WalletId: w.ID, Txid: "00"})
			return err
		},
	}
	for name, read := range reads {
		t.Run(name, func(t *testing.T) {
			err := read()
			require.Equal(t, connect.CodeUnavailable, connect.CodeOf(err))
			var ce *connect.Error
			require.True(t, errors.As(err, &ce))
			require.Equal(t, coreDownReason, ce.Message())
		})
	}
}

func TestGetTransactionDetailsSaysNotFoundForATransactionTheChainLacks(t *testing.T) {
	log := zerolog.New(zerolog.NewTestWriter(t))
	svc := wallet.NewService(t.TempDir(), log)
	require.NoError(t, svc.Init())
	t.Cleanup(func() { svc.Close() })
	h := NewWalletHandler(svc)
	gone := fmt.Errorf("%w: 00", wallet.ErrTxNotFound)
	backend := &coreDownBackend{err: gone}
	h.SetEngine(wallet.NewWalletEngine(svc, wallet.NewBackendRouter(svc, backend, nil), wallet.StaticParams(&chaincfg.RegressionNetParams), log))
	w, err := svc.GenerateWalletWithPath("one", seedHandlerMnemonic, "", 0, "", "", nil)
	require.NoError(t, err)

	_, err = h.GetTransactionDetails(context.Background(), &pb.GetTransactionDetailsRequest{WalletId: w.ID, Txid: "00"})
	require.Equal(t, connect.CodeNotFound, connect.CodeOf(err))
}
