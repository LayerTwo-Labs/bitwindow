//go:build integration

package wallet_test

import (
	"context"
	"encoding/hex"
	"testing"
	"time"

	pb "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/walletmanager/v1"
	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/testharness"
	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/wallet"
	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/wallet/bip47"
	"github.com/btcsuite/btcd/btcec/v2/schnorr"
	"github.com/btcsuite/btcd/btcutil"
	"github.com/btcsuite/btcd/chaincfg"
	"github.com/stretchr/testify/require"
)

func TestCoreChangeAddressSigningKey(t *testing.T) {
	h := testharness.New(t, 1)
	node := h.Nodes[0]
	node.FundWallet(t)
	ctx := t.Context()
	status, err := node.WalletClient.GetWalletStatus(ctx, &pb.GetWalletStatusRequest{})
	require.NoError(t, err)
	walletID := status.ActiveWalletId
	seed, err := node.WalletClient.GetWalletSeed(ctx, &pb.GetWalletSeedRequest{WalletId: walletID})
	require.NoError(t, err)
	w := &wallet.WalletData{Master: wallet.MasterWallet{SeedHex: seed.SeedHex}}
	params := &chaincfg.RegressionNetParams
	for _, kind := range []string{"bech32", "bech32m"} {
		t.Run(kind, func(t *testing.T) {
			address, err := node.CoreRPC.GetRawChangeAddress(ctx, "wallet_"+walletID[:8], kind)
			require.NoError(t, err)
			info, err := node.CoreRPC.GetAddressInfo(ctx, "wallet_"+walletID[:8], address)
			require.NoError(t, err)
			require.True(t, info.IsMine)
			require.True(t, info.IsChange)
			key, err := wallet.SigningKey(w, params, address, info.HDKeyPath)
			require.NoError(t, err)
			var derived btcutil.Address
			if kind == "bech32m" {
				derived, err = btcutil.NewAddressTaproot(schnorr.SerializePubKey(key.PubKey()), params)
			} else {
				derived, err = btcutil.NewAddressWitnessPubKeyHash(btcutil.Hash160(key.PubKey().SerializeCompressed()), params)
			}
			require.NoError(t, err)
			require.Equal(t, address, derived.EncodeAddress())
		})
	}
}

// The receive table reads the Balance column off this RPC, and the coin list
// reads listunspent. A user read the two side by side and found every row
// disagreed, because Core reports gross lifetime receipts. This drives a real
// Core wallet and holds the two together.
func TestCoreReceiveBalancesMatchTheCoins(t *testing.T) {
	h := testharness.New(t, 1)
	defer h.Close()
	node := h.Nodes[0]
	node.FundWallet(t)
	node.WaitForBalance(t)

	ctx, cancel := context.WithTimeout(context.Background(), 3*time.Minute)
	defer cancel()
	client := node.WalletClient

	status, err := client.GetWalletStatus(ctx, &pb.GetWalletStatusRequest{})
	require.NoError(t, err)
	walletID := status.ActiveWalletId
	requireCoreWallet(t, ctx, client, walletID)

	checkAgrees := func(t *testing.T, stage string) {
		t.Helper()
		unspent, err := client.ListUnspent(ctx, &pb.ListUnspentRequest{WalletId: walletID})
		require.NoError(t, err)
		receive, err := client.ListReceiveAddresses(ctx, &pb.ListReceiveAddressesRequest{WalletId: walletID})
		require.NoError(t, err)

		coins := map[string]int64{}
		for _, u := range unspent.Utxos {
			coins[u.Address] += u.AmountSats
		}
		listed := map[string]bool{}
		for _, a := range receive.Addresses {
			listed[a.Address] = true
			require.Equal(t, coins[a.Address], a.AmountSats,
				"%s: address %s holds %d satoshis in the coin list", stage, a.Address, coins[a.Address])
		}
		for address, sats := range coins {
			require.True(t, listed[address],
				"%s: address %s holds %d satoshis but the receive list drops it", stage, address, sats)
		}
	}

	checkAgrees(t, "after the wallet is funded")

	// The spent and change states are unit-tested in
	// TestCoreReceiveListReportsCurrentBalance and
	// TestCoreReceiveListKeepsASpentChangeAddress. A send here adds no coverage
	// and costs a broadcast, which outruns the RPC client on a loaded runner.
}

// Core holds the BIP47 notification key as a single key, and lists its unused
// address beside the receive addresses. A legacy receive request must never
// hand it out.
func TestCoreLegacyReceiveSkipsTheBip47Key(t *testing.T) {
	h := testharness.New(t, 1)
	defer h.Close()
	node := h.Nodes[0]

	ctx, cancel := context.WithTimeout(context.Background(), 3*time.Minute)
	defer cancel()
	client := node.WalletClient

	const mnemonic = "abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about"
	gen, err := client.GenerateWallet(ctx, &pb.GenerateWalletRequest{
		Name:           "Legacy",
		CustomMnemonic: mnemonic,
		ScriptType:     "legacy",
	})
	require.NoError(t, err)
	walletID := gen.WalletId
	requireCoreWallet(t, ctx, client, walletID)
	coreName := "wallet_" + walletID[:8]

	_, notification, err := bip47.DeriveOwnNotificationKey(
		hex.EncodeToString(wallet.MnemonicToSeed(mnemonic, "")), &chaincfg.RegressionNetParams)
	require.NoError(t, err)

	// The first read loads the Core wallet, and the backend imports the
	// notification key in the background. Its address is then the only
	// unused one Core lists.
	_, err = client.GetBalance(ctx, &pb.GetBalanceRequest{WalletId: walletID})
	require.NoError(t, err)
	require.Eventually(t, func() bool {
		info, err := node.CoreRPC.GetAddressInfo(ctx, coreName, notification.EncodeAddress())
		return err == nil && info.IsMine
	}, 2*time.Minute, time.Second)
	info, err := node.CoreRPC.GetAddressInfo(ctx, coreName, notification.EncodeAddress())
	require.NoError(t, err)
	require.NotContains(t, info.ParentDesc, "*")

	for range 3 {
		resp, err := client.GetNewAddress(ctx, &pb.GetNewAddressRequest{WalletId: walletID})
		require.NoError(t, err)
		require.NotEqual(t, notification.EncodeAddress(), resp.Address)
		info, err := node.CoreRPC.GetAddressInfo(ctx, coreName, resp.Address)
		require.NoError(t, err)
		require.Contains(t, info.ParentDesc, "*", resp.Address)
	}
}

func TestCoreReceiveSkipsImmatureCoinbaseAddress(t *testing.T) {
	node := testharness.New(t, 1).Nodes[0]
	ctx := t.Context()
	client := node.WalletClient
	_, err := client.GenerateWallet(ctx, &pb.GenerateWalletRequest{Name: "Master"})
	require.NoError(t, err)
	created, err := client.GenerateWallet(ctx, &pb.GenerateWalletRequest{Name: "Miner"})
	require.NoError(t, err)
	request := &pb.GetNewAddressRequest{WalletId: created.WalletId}

	first, err := client.GetNewAddress(ctx, request)
	require.NoError(t, err)
	reused, err := client.GetNewAddress(ctx, request)
	require.NoError(t, err)
	require.Equal(t, first.Address, reused.Address)

	require.NoError(t, node.MineToAddress(ctx, 1, first.Address))
	balances, err := node.CoreRPC.GetBalances(ctx, "wallet_"+created.WalletId[:8])
	require.NoError(t, err)
	require.Equal(t, float64(50), balances.Immature)

	next, err := client.GetNewAddress(ctx, request)
	require.NoError(t, err)
	require.NotEqual(t, first.Address, next.Address)
}

func requireCoreWallet(t *testing.T, ctx context.Context, client interface {
	ListWallets(context.Context, *pb.ListWalletsRequest) (*pb.ListWalletsResponse, error)
}, walletID string) {
	t.Helper()
	wallets, err := client.ListWallets(ctx, &pb.ListWalletsRequest{})
	require.NoError(t, err)
	for _, w := range wallets.Wallets {
		if w.Id == walletID {
			require.Equal(t, pb.WalletType_WALLET_TYPE_BITCOIN_CORE, w.WalletType)
			return
		}
	}
	t.Fatalf("wallet %s is absent", walletID)
}
