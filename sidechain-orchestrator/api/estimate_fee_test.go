package api

import (
	"context"
	"errors"
	"testing"

	"connectrpc.com/connect/v2"
	"github.com/btcsuite/btcd/chaincfg"
	"github.com/rs/zerolog"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	pb "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/walletmanager/v1"
	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/wallet"
)

func newEstimateFeeHandler(t *testing.T) (*WalletHandler, *bip47TestChain, string) {
	t.Helper()
	log := zerolog.New(zerolog.NewTestWriter(t))
	svc := wallet.NewService(t.TempDir(), log)
	svc.SetNetwork("signet")
	require.NoError(t, svc.Init())
	t.Cleanup(func() { svc.Close() })

	w, err := svc.CreateElectrumWallet("E", nil, nil, "", "", "", "", 0, "")
	require.NoError(t, err)
	net := &chaincfg.SigNetParams
	addrs, err := wallet.DeriveBIP84Addresses(w.Master.SeedHex, net, 0, 1)
	require.NoError(t, err)

	chain := newBip47TestChain(t, addrs[0], 500_000, 3)
	eb := wallet.NewElectrumBackend(svc, chain, wallet.StaticParams(net), log)
	h := NewWalletHandler(svc)
	h.SetEngine(wallet.NewWalletEngine(svc, wallet.NewBackendRouter(svc, nil, eb), wallet.StaticParams(net), log))
	return h, chain, w.ID
}

func TestEstimateFeeKeepsTheCodeAndTextOfABackendError(t *testing.T) {
	h, chain, walletID := newEstimateFeeHandler(t)
	const reason = "Bitcoin Core does not answer. Make sure it runs, then try again."
	chain.feeErr = connect.NewError(connect.CodeUnavailable, reason)

	_, err := h.EstimateFee(context.Background(), &pb.EstimateFeeRequest{WalletId: walletID, ConfTarget: 1})

	var ce *connect.Error
	require.ErrorAs(t, err, &ce)
	assert.Equal(t, connect.CodeUnavailable, ce.Code())
	assert.Equal(t, reason, ce.Message())
}

func TestEstimateFeeGivesAPlainBackendErrorTheUnavailableCode(t *testing.T) {
	h, chain, walletID := newEstimateFeeHandler(t)
	chain.feeErr = errors.New("esplora: connection refused")

	_, err := h.EstimateFee(context.Background(), &pb.EstimateFeeRequest{WalletId: walletID, ConfTarget: 1})

	var ce *connect.Error
	require.ErrorAs(t, err, &ce)
	assert.Equal(t, connect.CodeUnavailable, ce.Code())
	assert.Contains(t, ce.Message(), "esplora: connection refused")
}
