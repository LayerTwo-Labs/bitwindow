//go:build integration

package wallet_test

import (
	"context"
	"encoding/hex"
	"fmt"
	"testing"
	"time"

	"connectrpc.com/connect/v2"

	pb "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/walletmanager/v1"
	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/testharness"
	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/wallet"
	"github.com/btcsuite/btcd/chaincfg"
	"github.com/stretchr/testify/require"
)

// TestCoreMultisigIntegration creates a 2-of-3 wallet on Bitcoin Core for each
// script type. It receives a coin, signs a spend with one cosigner at a time,
// and broadcasts it.
func TestCoreMultisigIntegration(t *testing.T) {
	h := testharness.New(t, 1)
	defer h.Close()
	node := h.Nodes[0]
	mineTo := node.FundWallet(t)
	node.WaitForBalance(t)

	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Minute)
	defer cancel()
	client := node.WalletClient
	status, err := client.GetWalletStatus(ctx, &pb.GetWalletStatusRequest{})
	require.NoError(t, err)
	fundedID := status.ActiveWalletId

	fund := func(t *testing.T, walletID string, sats int64) string {
		t.Helper()
		addr, err := client.GetNewAddress(ctx, &pb.GetNewAddressRequest{WalletId: walletID})
		require.NoError(t, err)
		_, err = client.SendTransaction(ctx, &pb.SendTransactionRequest{
			WalletId: fundedID, Destinations: map[string]int64{addr.Address: sats}, FeeRateSatPerVbyte: 1,
		})
		require.NoError(t, err)
		require.NoError(t, node.MineToAddress(ctx, 1, mineTo))
		return addr.Address
	}
	balance := func(t *testing.T, walletID string) int64 {
		t.Helper()
		got, err := client.GetBalance(ctx, &pb.GetBalanceRequest{WalletId: walletID})
		require.NoError(t, err)
		return int64(got.ConfirmedSats)
	}

	for _, tc := range []struct{ scriptType, path string }{
		{"wsh", "48'/1'/0'/2'"},
		{"sh-wsh", "48'/1'/0'/1'"},
		{"sh", "45'/1'/0'/0'"},
	} {
		t.Run(tc.scriptType, func(t *testing.T) {
			cosigners := coreMultisigCosigners(t, tc.path, 2)
			created, err := client.CreateMultisigWallet(ctx, &pb.CreateMultisigWalletRequest{
				Name: "ms-" + tc.scriptType, M: 2, N: 3, ScriptType: tc.scriptType,
				Cosigners: cosigners, WalletType: pb.WalletType_WALLET_TYPE_BITCOIN_CORE,
			})
			require.NoError(t, err)

			first := fund(t, created.WalletId, 1_000_000)
			require.EqualValues(t, 1_000_000, balance(t, created.WalletId))
			next, err := client.GetNewAddress(ctx, &pb.GetNewAddressRequest{WalletId: created.WalletId})
			require.NoError(t, err)
			require.NotEqual(t, first, next.Address, "a paid address is not handed out again")
			again, err := client.GetNewAddress(ctx, &pb.GetNewAddressRequest{WalletId: created.WalletId})
			require.NoError(t, err)
			require.Equal(t, next.Address, again.Address, "an unused address is handed out again")
			issued, err := client.GetNewAddress(ctx, &pb.GetNewAddressRequest{WalletId: created.WalletId, Fresh: true})
			require.NoError(t, err)
			require.NotEqual(t, next.Address, issued.Address, "a fresh request issues the next address")
			again, err = client.GetNewAddress(ctx, &pb.GetNewAddressRequest{WalletId: created.WalletId})
			require.NoError(t, err)
			require.Equal(t, issued.Address, again.Address, "the issued address stays")

			packet, err := client.CreatePsbt(ctx, &pb.CreatePsbtRequest{
				WalletId: created.WalletId, Destinations: map[string]int64{mineTo: 400_000}, FeeRateSatPerVbyte: 2,
			})
			require.NoError(t, err)
			preview, err := client.PreviewSend(ctx, &pb.PreviewSendRequest{
				WalletId: created.WalletId, Destinations: map[string]int64{mineTo: 400_000}, FeeRateSatPerVbyte: 2,
			})
			require.NoError(t, err)
			before, err := client.DecodeTransaction(ctx, &pb.DecodeTransactionRequest{
				WalletId: created.WalletId, Input: packet.PsbtBase64,
			})
			require.NoError(t, err)

			psbt := packet.PsbtBase64
			for i := range 2 {
				signed, err := client.SignPsbtWithCosigner(ctx, &pb.SignPsbtWithCosignerRequest{
					WalletId: created.WalletId, PsbtBase64: psbt, CosignerXpub: cosigners[i].Xpub,
				})
				require.NoError(t, err)
				psbt = signed.PsbtBase64
				state, err := client.MultisigPsbtStatus(ctx, &pb.MultisigPsbtStatusRequest{
					WalletId: created.WalletId, PsbtBase64: psbt,
				})
				require.NoError(t, err)
				require.EqualValues(t, i+1, state.Signatures)
				require.Equal(t, i == 1, state.Finalizable)
				require.Equal(t, []bool{true, i == 1, false}, state.CosignerSigned)
			}

			final, err := client.FinalizePsbt(ctx, &pb.FinalizePsbtRequest{PsbtBase64: psbt})
			require.NoError(t, err)
			sent, err := client.BroadcastTransaction(ctx, &pb.BroadcastTransactionRequest{
				WalletId: created.WalletId, TxHex: final.RawTxHex,
			})
			require.NoError(t, err)
			entry, err := node.CoreRPC.GetMempoolEntry(ctx, sent.Txid)
			require.NoError(t, err)
			require.Equal(t, before.FeeSats, preview.FeeSats)
			require.InEpsilon(t, 2*entry.Vsize, before.FeeSats, 0.02, "the spend pays the rate it names")
			require.InEpsilon(t, entry.Vsize, preview.VsizeVbytes, 0.02)
			require.NoError(t, node.MineToAddress(ctx, 1, mineTo))
			require.Equal(t, 1_000_000-400_000-before.FeeSats, balance(t, created.WalletId))
		})
	}

	t.Run("OldHistoryOfTheKeysIsFound", func(t *testing.T) {
		cosigners := coreMultisigCosigners(t, "48'/1'/7'/2'", 2)
		request := &pb.CreateMultisigWalletRequest{
			Name: "first", M: 2, N: 3, ScriptType: "wsh",
			Cosigners: cosigners, WalletType: pb.WalletType_WALLET_TYPE_BITCOIN_CORE,
		}
		first, err := client.CreateMultisigWallet(ctx, request)
		require.NoError(t, err)
		fund(t, first.WalletId, 700_000)

		_, err = client.CreateMultisigWallet(ctx, request)
		require.Equal(t, connect.CodeAlreadyExists, connect.CodeOf(err))
		_, err = client.DeleteWallet(ctx, &pb.DeleteWalletRequest{WalletId: first.WalletId})
		require.NoError(t, err)
		second, err := client.CreateMultisigWallet(ctx, request)
		require.NoError(t, err)
		require.EqualValues(t, 700_000, balance(t, second.WalletId))
	})

	t.Run("AllCosignersElsewhere", func(t *testing.T) {
		held := coreMultisigCosigners(t, "48'/1'/8'/2'", 3)
		external := coreMultisigCosigners(t, "48'/1'/8'/2'", 0)
		created, err := client.CreateMultisigWallet(ctx, &pb.CreateMultisigWalletRequest{
			Name: "external", M: 2, N: 3, ScriptType: "wsh",
			Cosigners: external, WalletType: pb.WalletType_WALLET_TYPE_BITCOIN_CORE,
		})
		require.NoError(t, err)
		fund(t, created.WalletId, 500_000)
		packet, err := client.CreatePsbt(ctx, &pb.CreatePsbtRequest{
			WalletId: created.WalletId, Destinations: map[string]int64{mineTo: 100_000}, FeeRateSatPerVbyte: 2,
		})
		require.NoError(t, err)

		signer, err := client.CreateMultisigWallet(ctx, &pb.CreateMultisigWalletRequest{
			Name: "signer", M: 2, N: 3, ScriptType: "wsh",
			Cosigners: held, WalletType: pb.WalletType_WALLET_TYPE_BITCOIN_CORE,
		})
		require.NoError(t, err)
		signed, err := client.SignPsbt(ctx, &pb.SignPsbtRequest{WalletId: signer.WalletId, PsbtBase64: packet.PsbtBase64})
		require.NoError(t, err)
		final, err := client.FinalizePsbt(ctx, &pb.FinalizePsbtRequest{PsbtBase64: signed.PsbtBase64})
		require.NoError(t, err)
		_, err = client.BroadcastTransaction(ctx, &pb.BroadcastTransactionRequest{
			WalletId: created.WalletId, TxHex: final.RawTxHex,
		})
		require.NoError(t, err)
	})

	t.Run("PrivateDescriptor", func(t *testing.T) {
		net := &chaincfg.RegressionNetParams
		seed := hex.EncodeToString(wallet.MnemonicToSeed(coreMultisigMnemonics[0], "descriptor"))
		xprv, _, err := wallet.DeriveAccountXprv(seed, "m/84'/1'/0'", net)
		require.NoError(t, err)
		created, err := client.GenerateWallet(ctx, &pb.GenerateWalletRequest{
			Name: "descriptor", PrivateDescriptor: fmt.Sprintf("wpkh(%s/0/*)", xprv),
		})
		require.NoError(t, err)
		require.Empty(t, created.Mnemonic)
		fund(t, created.WalletId, 900_000)

		sent, err := client.SendTransaction(ctx, &pb.SendTransactionRequest{
			WalletId: created.WalletId, Destinations: map[string]int64{mineTo: 300_000}, FeeRateSatPerVbyte: 2,
		})
		require.NoError(t, err)
		entry, err := node.CoreRPC.GetMempoolEntry(ctx, sent.Txid)
		require.NoError(t, err)
		fee := int64(entry.Fees.Base*1e8 + 0.5)
		require.NoError(t, node.MineToAddress(ctx, 1, mineTo))
		require.Equal(t, 900_000-300_000-fee, balance(t, created.WalletId))
	})
}

var coreMultisigMnemonics = []string{
	"abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about",
	"legal winner thank year wave sausage worth useful legal winner thank yellow",
	"letter advice cage absurd amount doctor acoustic avoid letter advice cage above",
}

// coreMultisigCosigners derives three cosigners at path. The wallet holds the
// seeds of the first held ones.
func coreMultisigCosigners(t *testing.T, path string, held int) []*pb.MultisigCosignerInput {
	t.Helper()
	fingerprints := []string{"73c5da0a", "b8688df1", "ac67b2a9"}
	out := make([]*pb.MultisigCosignerInput, 0, len(coreMultisigMnemonics))
	for i, mnemonic := range coreMultisigMnemonics {
		seed := hex.EncodeToString(wallet.MnemonicToSeed(mnemonic, ""))
		_, xpub, err := wallet.DeriveAccountXprv(seed, "m/"+path, &chaincfg.RegressionNetParams)
		require.NoError(t, err)
		c := &pb.MultisigCosignerInput{Xpub: xpub, OriginPath: path, Fingerprint: fingerprints[i]}
		if i < held {
			c.Mnemonic = mnemonic
		}
		out = append(out, c)
	}
	return out
}
