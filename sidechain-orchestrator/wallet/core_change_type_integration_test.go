//go:build integration

package wallet_test

import (
	"context"
	"testing"
	"time"

	pb "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/walletmanager/v1"
	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/testharness"
	"github.com/stretchr/testify/require"
)

// TestCoreChangeTypeIntegration spends from a Core wallet that holds one address
// type, to an address of another type. The change goes back to the wallet.
func TestCoreChangeTypeIntegration(t *testing.T) {
	h := testharness.New(t, 1)
	defer h.Close()
	node := h.Nodes[0]
	mineTo := node.FundWallet(t)
	node.WaitForBalance(t)

	ctx, cancel := context.WithTimeout(context.Background(), 3*time.Minute)
	defer cancel()
	client := node.WalletClient
	status, err := client.GetWalletStatus(ctx, &pb.GetWalletStatusRequest{})
	require.NoError(t, err)

	for _, scriptType := range []string{"legacy", "nested-segwit"} {
		for _, rate := range []float64{0, 2} {
			t.Run(scriptType, func(t *testing.T) {
				created, err := client.GenerateWallet(ctx, &pb.GenerateWalletRequest{Name: scriptType, ScriptType: scriptType})
				require.NoError(t, err)
				addr, err := client.GetNewAddress(ctx, &pb.GetNewAddressRequest{WalletId: created.WalletId})
				require.NoError(t, err)
				_, err = client.SendTransaction(ctx, &pb.SendTransactionRequest{
					WalletId: status.ActiveWalletId, Destinations: map[string]int64{addr.Address: 900_000}, FeeRateSatPerVbyte: 1,
				})
				require.NoError(t, err)
				require.NoError(t, node.MineToAddress(ctx, 1, mineTo))

				sent, err := client.SendTransaction(ctx, &pb.SendTransactionRequest{
					WalletId: created.WalletId, Destinations: map[string]int64{mineTo: 300_000}, FeeRateSatPerVbyte: rate,
				})
				require.NoError(t, err)
				entry, err := node.CoreRPC.GetMempoolEntry(ctx, sent.Txid)
				require.NoError(t, err)
				fee := int64(entry.Fees.Base*1e8 + 0.5)
				require.NoError(t, node.MineToAddress(ctx, 1, mineTo))
				got, err := client.GetBalance(ctx, &pb.GetBalanceRequest{WalletId: created.WalletId})
				require.NoError(t, err)
				require.EqualValues(t, 900_000-300_000-fee, got.ConfirmedSats)
			})
		}
	}
}
