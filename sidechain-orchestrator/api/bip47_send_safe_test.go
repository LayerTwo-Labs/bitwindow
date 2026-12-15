package api

import (
	"context"
	"strings"
	"testing"

	"github.com/btcsuite/btcd/chaincfg"
	"github.com/rs/zerolog"
	"github.com/samber/lo"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	pb "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/walletmanager/v1"
	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/wallet"
	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/wallet/bip47"
	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/wallet/bip47state"
)

// unsafeCoinBackend reports the coins of the listed transactions as unsafe,
// as Core does for an unconfirmed coin that another wallet sent.
type unsafeCoinBackend struct {
	*wallet.ElectrumBackend
	unsafeTxIDs map[string]bool
}

func (b unsafeCoinBackend) ListUnspent(ctx context.Context, walletID string) ([]wallet.UTXO, error) {
	utxos, err := b.ElectrumBackend.ListUnspent(ctx, walletID)
	for i := range utxos {
		if b.unsafeTxIDs[utxos[i].TxID] {
			utxos[i].Safe = false
		}
	}
	return utxos, err
}

// newBip47UnsafeCoinHandler funds a wallet with a safe 500 000 sat coin and an
// unsafe 300 000 sat coin. The unsafe coin is the smaller one, so a pick that
// does not skip it takes it for the notification.
func newBip47UnsafeCoinHandler(t *testing.T) (*WalletHandler, *wallet.WalletData, *bip47TestChain, string) {
	t.Helper()
	log := zerolog.New(zerolog.NewTestWriter(t))
	svc := wallet.NewService(t.TempDir(), log)
	svc.SetNetwork("signet")
	require.NoError(t, svc.Init())
	t.Cleanup(func() { svc.Close() })

	w, err := svc.CreateElectrumWallet("Sender", nil, nil, "", "", "", "", 0, "")
	require.NoError(t, err)
	net := &chaincfg.SigNetParams
	addrs, err := wallet.DeriveBIP84Addresses(w.Master.SeedHex, net, 0, 1)
	require.NoError(t, err)
	chain := newBip47TestChain(t, addrs[0], 500_000, 5)
	chain.addCoin(t, 300_000)
	unsafeTxID := chain.coinList[1].txid

	backend := unsafeCoinBackend{
		ElectrumBackend: wallet.NewElectrumBackend(svc, chain, wallet.StaticParams(net), log),
		unsafeTxIDs:     map[string]bool{unsafeTxID: true},
	}
	h := NewWalletHandler(svc)
	h.SetEngine(wallet.NewWalletEngine(svc, wallet.NewBackendRouter(svc, nil, backend), wallet.StaticParams(net), log))
	h.SetBip47StateStore(bip47state.NewStore(t.TempDir()))
	return h, w, chain, unsafeTxID
}

func bip47TestPaymentCode(t *testing.T) string {
	t.Helper()
	recipient, err := bip47.PaymentCodeFromSeed(strings.Repeat("ab", 32), &chaincfg.SigNetParams)
	require.NoError(t, err)
	return recipient.Base58()
}

// A notification that spends an unconfirmed coin of another wallet leaves the
// chain when that wallet replaces its transaction. The sender keeps the
// notification as sent, so no later payment to the recipient sends it again.
func TestBip47NotificationSkipsUnsafeCoins(t *testing.T) {
	h, w, _, unsafeTxID := newBip47UnsafeCoinHandler(t)
	ctx := context.Background()

	coin, _, err := h.bip47NotificationCoin(ctx, w.ID, 5, nil, nil)
	require.NoError(t, err)
	assert.NotEqual(t, unsafeTxID, coin.TxID, "the notification spends the safe coin")
	assert.Equal(t, 0.005, coin.Amount)

	resp, err := h.PreviewSend(ctx, &pb.PreviewSendRequest{
		WalletId:           w.ID,
		Destinations:       map[string]int64{bip47TestPaymentCode(t): 50_000},
		FeeRateSatPerVbyte: 5,
	})
	require.NoError(t, err)
	assert.True(t, resp.FeeIsEstimate, "one safe coin pays the payment from the notification change")
	assert.Nil(t, resp.NotificationInput)
	for _, in := range resp.Inputs {
		assert.NotEqual(t, unsafeTxID, in.Txid, "the payment spends no unsafe coin")
	}

	// The user may pick the unsafe coin for the payment. The notification then
	// spends the safe coin, and the preview stays exact.
	coins, err := h.ListUnspent(ctx, &pb.ListUnspentRequest{WalletId: w.ID})
	require.NoError(t, err)
	picked, ok := lo.Find(coins.Utxos, func(u *pb.UnspentOutput) bool { return u.Txid == unsafeTxID })
	require.True(t, ok)
	resp, err = h.PreviewSend(ctx, &pb.PreviewSendRequest{
		WalletId:           w.ID,
		Destinations:       map[string]int64{bip47TestPaymentCode(t): 50_000},
		FeeRateSatPerVbyte: 5,
		RequiredInputs:     []*pb.UnspentOutput{picked},
	})
	require.NoError(t, err)
	assert.False(t, resp.FeeIsEstimate, "a payment with picked coins is exact")
	require.NotNil(t, resp.NotificationInput)
	assert.Equal(t, coin.TxID, resp.NotificationInput.Txid)
	require.Len(t, resp.Inputs, 1)
	assert.Equal(t, unsafeTxID, resp.Inputs[0].Txid)
}

// The fixed-fee check runs before the notification goes out. A check that
// counts the unsafe coin lets the notification spend a coin while the payment
// cannot be paid.
func TestSendTransactionBip47FixedFeeCountsOnlySafeCoins(t *testing.T) {
	h, w, chain, _ := newBip47UnsafeCoinHandler(t)

	_, err := h.SendTransaction(context.Background(), &pb.SendTransactionRequest{
		WalletId:     w.ID,
		Destinations: map[string]int64{bip47TestPaymentCode(t): 600_000},
		FixedFeeSats: 1_000,
	})
	require.ErrorContains(t, err, "not enough coins")
	assert.ErrorContains(t, err, "300000 sats wait for 1 confirmation.")
	assert.Empty(t, chain.broadcast, "a payment the safe coins cannot pay sends nothing")

	_, err = h.PreviewSend(context.Background(), &pb.PreviewSendRequest{
		WalletId:     w.ID,
		Destinations: map[string]int64{bip47TestPaymentCode(t): 600_000},
		FixedFeeSats: 1_000,
	})
	require.ErrorContains(t, err, "not enough coins")
	assert.ErrorContains(t, err, "300000 sats wait for 1 confirmation.")
}
