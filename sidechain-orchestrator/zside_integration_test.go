//go:build integration

package orchestrator_test

import (
	"bytes"
	"context"
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"fmt"
	"io"
	"net/http"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"testing"
	"time"

	"connectrpc.com/connect/v2"
	"connectrpc.com/connect/v2/connecthttp"
	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/config"
	bmmpb "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/bmm/v1"
	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/bmm/v1/bmmv1connect"
	orchpb "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/orchestrator/v1"
	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/orchestrator/v1/orchestratorv1connect"
	wmpb "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/walletmanager/v1"
	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/walletmanager/v1/walletmanagerv1connect"
	zpb "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/zside/v1"
	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/zside/v1/zsidev1connect"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

var (
	zsideRPCPort = 6098 + testPortOffset
	zsideP2PPort = 4098 + testPortOffset
)

const (
	zsideSlot = 98

	// thunder-orchard spends a note only once it is this many checkpoints old.
	zsideAnchorDepth = 3

	// A block template pays its fees back to the wallet, so a transparent
	// balance can move by the fees of the block that confirms it.
	zsideFeeSlack = 10_000
)

// TestZSideWallet drives every zSide wallet flow through drivechaind's
// ZSideService, the Connect API the zSide app calls, against a real
// thunder-orchard node on regtest.
//
// Run: ZSIDE_BIN=... ZSIDE_MAINCHAIN_BITCOIND=... BIP300301_ENFORCER=... \
//
//	go test -tags integration -run TestZSideWallet -v -timeout 20m .
func TestZSideWallet(t *testing.T) {
	ctx, cancel := context.WithTimeout(context.Background(), 18*time.Minute)
	defer cancel()
	stack := startZSideStack(ctx, t, false)
	zside, wallets := stack.zside, stack.wallets
	height := func(t *testing.T) int64 {
		t.Helper()
		count, err := stack.height(ctx)
		require.NoError(t, err)
		return count
	}
	blindMergeMine := func(t *testing.T) {
		t.Helper()
		require.NoError(t, stack.blindMergeMine(ctx))
	}
	balance := func(t *testing.T) *zpb.GetBalanceResponse {
		t.Helper()
		resp, err := zside.GetBalance(ctx, &zpb.GetBalanceRequest{})
		require.NoError(t, err)
		t.Logf("balance: shielded %d, transparent %d", resp.TotalShieldedSats, resp.TotalTransparentSats)
		return resp
	}

	// A transaction no block can take would sit in every later template.
	dropOnFailure := func(t *testing.T, txid string) {
		if !t.Failed() {
			return
		}
		_, err := zside.RemoveFromMempool(ctx, &zpb.RemoveFromMempoolRequest{Txid: txid})
		if err != nil {
			t.Errorf("remove %s from the mempool: %v", txid, err)
		}
	}

	const (
		depositSats  = 50_000_000
		shieldSats   = 10_000_000
		moveSats     = 1_000_000
		unshieldSats = 2_000_000
		withdrawSats = 5_000_000
		feeSats      = 1_000
	)

	var depositTxid string
	var transferTxids []string

	t.Run("bmm", func(t *testing.T) {
		require.Zero(t, height(t), "zSide should start empty")
		for range 3 {
			blindMergeMine(t)
		}
	})

	t.Run("deposit", func(t *testing.T) {
		depositTxid = stack.deposit(t, depositSats)
		blindMergeMine(t)
		require.EqualValues(t, depositSats, balance(t).TotalTransparentSats)
	})

	t.Run("deposit maturity", func(t *testing.T) {
		require.Zero(t, balance(t).AvailableTransparentSats)
		coins, err := zside.GetWalletUtxos(ctx, &zpb.GetWalletUtxosRequest{})
		require.NoError(t, err)
		require.Contains(t, coins.UtxosJson, `"spendable":false`)
		_, err = zside.Shield(ctx, &zpb.ShieldRequest{AmountSats: shieldSats, FeeSats: feeSats})
		require.Error(t, err)
		require.Contains(t, err.Error(), "not enough funds")

		mineMainchain(ctx, t, stack.enforcer, 49, stack.mainAddr)
		waitFor(t, time.Minute, "the mature deposit", func() bool {
			resp, err := zside.GetBalance(ctx, &zpb.GetBalanceRequest{})
			return err == nil && resp.AvailableTransparentSats == depositSats
		})
		coins, err = zside.GetWalletUtxos(ctx, &zpb.GetWalletUtxosRequest{})
		require.NoError(t, err)
		require.Contains(t, coins.UtxosJson, `"spendable":true`)
	})

	// The wallet spends only confirmed coins, so each transfer gets its own block.
	t.Run("transparent transfer", func(t *testing.T) {
		before := balance(t)
		dest, err := zside.GetNewTransparentAddress(ctx, &zpb.GetNewTransparentAddressRequest{})
		require.NoError(t, err)
		transfer, err := zside.TransparentTransfer(ctx, &zpb.TransparentTransferRequest{
			Address: dest.Address, AmountSats: moveSats, FeeSats: feeSats,
		})
		require.NoError(t, err, "transparent transfer")
		defer dropOnFailure(t, transfer.Txid)
		transferTxids = append(transferTxids, transfer.Txid)
		blindMergeMine(t)
		after := balance(t)
		require.InDelta(t, before.TotalTransparentSats-feeSats, after.TotalTransparentSats, zsideFeeSlack)
		require.EqualValues(t, before.AvailableTransparentSats-feeSats, after.AvailableTransparentSats)
		coins, err := zside.GetWalletUtxos(ctx, &zpb.GetWalletUtxosRequest{})
		require.NoError(t, err)
		require.Contains(t, coins.UtxosJson, `"spendable":false`)
	})

	t.Run("transfer", func(t *testing.T) {
		before := balance(t)
		dest, err := zside.GetNewTransparentAddress(ctx, &zpb.GetNewTransparentAddressRequest{})
		require.NoError(t, err)
		transfer, err := zside.Transfer(ctx, &zpb.TransferRequest{
			Address: dest.Address, AmountSats: moveSats, FeeSats: feeSats,
		})
		require.NoError(t, err, "transfer")
		defer dropOnFailure(t, transfer.Txid)
		transferTxids = append(transferTxids, transfer.Txid)
		coins, err := zside.GetWalletUtxos(ctx, &zpb.GetWalletUtxosRequest{})
		require.NoError(t, err, "wallet coins with a transfer in the mempool")
		require.Contains(t, coins.UtxosJson, `"confirmed":false`, "the change of the transfer waits in the mempool")
		history, err := zside.ListWalletTransactions(ctx, &zpb.ListWalletTransactionsRequest{})
		require.NoError(t, err, "wallet history with a transfer in the mempool")
		require.True(t, slices.ContainsFunc(history.Transactions, func(tx *zpb.WalletTransaction) bool {
			return tx.Txid == transfer.Txid && !tx.Confirmed && tx.ValueSats == -feeSats
		}), "the history lists the transfer in the mempool as unconfirmed")
		blindMergeMine(t)
		require.InDelta(t, before.TotalTransparentSats-feeSats, balance(t).TotalTransparentSats, zsideFeeSlack)
	})

	t.Run("history", func(t *testing.T) {
		resp, err := zside.ListWalletTransactions(ctx, &zpb.ListWalletTransactionsRequest{})
		require.NoError(t, err, "list wallet transactions")

		byTxid := map[string]*zpb.WalletTransaction{}
		for _, tx := range resp.Transactions {
			t.Logf("history %s value=%d vout=%d confirmed=%v", tx.Txid, tx.ValueSats, tx.Vout, tx.Confirmed)
			byTxid[tx.Txid] = tx
		}
		require.Contains(t, byTxid, depositTxid, "the deposit")
		require.EqualValues(t, depositSats, byTxid[depositTxid].ValueSats)
		require.Len(t, transferTxids, 2)
		for _, txid := range transferTxids {
			require.Contains(t, byTxid, txid, "a transfer")
			// Each transfer pays the wallet itself, so only the fee left.
			require.EqualValues(t, -feeSats, byTxid[txid].ValueSats)
			require.True(t, byTxid[txid].Confirmed)
		}
	})

	t.Run("withdraw", func(t *testing.T) {
		dest, err := wallets.GetNewAddress(ctx, &wmpb.GetNewAddressRequest{})
		require.NoError(t, err)
		withdrawal, err := zside.Withdraw(ctx, &zpb.WithdrawRequest{
			Address: dest.Address, AmountSats: withdrawSats, SideFeeSats: feeSats, MainFeeSats: 10_000,
		})
		require.NoError(t, err, "withdraw")
		defer dropOnFailure(t, withdrawal.Txid)

		// The node bundles withdrawals only at some heights, so mine until it does.
		for range 12 {
			blindMergeMine(t)
			bundle, err := zside.GetPendingWithdrawalBundle(ctx, &zpb.GetPendingWithdrawalBundleRequest{})
			require.NoError(t, err)
			if bundle.BundleJson != "" && bundle.BundleJson != "null" {
				require.Contains(t, bundle.BundleJson, fmt.Sprintf(`"main_address":%q`, dest.Address))
				require.Contains(t, bundle.BundleJson, fmt.Sprintf(`"value":%d`, withdrawSats))
				t.Logf("pending withdrawal bundle at zSide height %d", height(t))
				return
			}
		}
		t.Fatalf("no pending withdrawal bundle at zSide height %d", height(t))
	})

	t.Run("shield", func(t *testing.T) {
		before := balance(t)
		shield, err := zside.Shield(ctx, &zpb.ShieldRequest{AmountSats: shieldSats, FeeSats: feeSats})
		require.NoError(t, err, "shield")
		defer dropOnFailure(t, shield.Txid)
		blindMergeMine(t)
		after := balance(t)
		require.EqualValues(t, before.TotalShieldedSats+shieldSats, after.TotalShieldedSats)
		require.InDelta(t, before.TotalTransparentSats-shieldSats-feeSats, after.TotalTransparentSats, zsideFeeSlack)
		for range zsideAnchorDepth {
			blindMergeMine(t)
		}
	})

	t.Run("shielded transfer", func(t *testing.T) {
		before := balance(t)
		dest, err := zside.GetNewShieldedAddress(ctx, &zpb.GetNewShieldedAddressRequest{})
		require.NoError(t, err)
		transfer, err := zside.ShieldedTransfer(ctx, &zpb.ShieldedTransferRequest{
			Address: dest.Address, AmountSats: moveSats, FeeSats: feeSats,
		})
		require.NoError(t, err, "shielded transfer")
		defer dropOnFailure(t, transfer.Txid)
		blindMergeMine(t)
		require.EqualValues(t, before.TotalShieldedSats-feeSats, balance(t).TotalShieldedSats)
		for range zsideAnchorDepth {
			blindMergeMine(t)
		}
	})

	t.Run("unshield", func(t *testing.T) {
		before := balance(t)
		unshield, err := zside.Unshield(ctx, &zpb.UnshieldRequest{AmountSats: unshieldSats, FeeSats: feeSats})
		require.NoError(t, err, "unshield")
		defer dropOnFailure(t, unshield.Txid)
		blindMergeMine(t)
		after := balance(t)
		require.EqualValues(t, before.TotalShieldedSats-unshieldSats-feeSats, after.TotalShieldedSats)
		require.InDelta(t, before.TotalTransparentSats+unshieldSats, after.TotalTransparentSats, zsideFeeSlack)
	})
}

// TestZSideStartsAfterChainDataLoss starts zSide again after its data.mdb went
// away while wallet.mdb stayed, as a chain wipe or a network swap leaves it.
// The wallet tip then names a block the node does not hold.
//
// Run: ZSIDE_BIN=... ZSIDE_CLI_BIN=... ZSIDE_MAINCHAIN_BITCOIND=... BIP300301_ENFORCER=... \
//
//	go test -tags integration -run TestZSideStartsAfterChainDataLoss -v -timeout 15m .
func TestZSideStartsAfterChainDataLoss(t *testing.T) {
	ctx, cancel := context.WithTimeout(context.Background(), 12*time.Minute)
	defer cancel()
	stack := startZSideStack(ctx, t, true)
	for range 2 {
		require.NoError(t, stack.blindMergeMine(ctx))
	}
	before, err := stack.zside.GetNewTransparentAddress(ctx, &zpb.GetNewTransparentAddressRequest{})
	require.NoError(t, err)

	stack.stopZSide(ctx, t)
	zsideDir := config.ZSideDirs.DatadirNetwork(config.NetworkRegtest, "")
	require.NoError(t, os.Rename(filepath.Join(zsideDir, "data.mdb"), filepath.Join(zsideDir, "data.mdb.lost")))

	startZSideThroughDrivechaind(ctx, t, stack, os.Getenv("ZSIDE_BIN"))
	require.NoError(t, stack.blindMergeMine(ctx), "the rebuilt wallet follows the new chain")
	waitFor(t, time.Minute, "the address scan", func() bool {
		_, err := os.Stat(filepath.Join(zsideDir, ".address-gap"))
		return os.IsNotExist(err)
	})
	after, err := stack.zside.GetTransparentWalletAddresses(ctx, &zpb.GetTransparentWalletAddressesRequest{})
	require.NoError(t, err)
	require.Contains(t, after.Addresses, before.Address, "the rebuilt wallet has the same seed")

	parked, err := filepath.Glob(filepath.Join(zsideDir, "wallet.mdb.network-*"))
	require.NoError(t, err)
	require.NotEmpty(t, parked, "the old wallet.mdb stays on disk")
}

// TestZSideCreditsADepositSentWithAPayment sends a payment and a deposit in
// one transaction. The enforcer takes the deposit as an M5 and zSide credits it.
//
// Run: ZSIDE_BIN=... ZSIDE_MAINCHAIN_BITCOIND=... BIP300301_ENFORCER=... \
//
//	go test -tags integration -run TestZSideCreditsADepositSentWithAPayment -v -timeout 15m .
func TestZSideCreditsADepositSentWithAPayment(t *testing.T) {
	ctx, cancel := context.WithTimeout(context.Background(), 12*time.Minute)
	defer cancel()
	stack := startZSideStack(ctx, t, false)
	blindMergeMine := func(t *testing.T) {
		t.Helper()
		var err error
		waitFor(t, 3*time.Minute, "a zSide block", func() bool {
			err = stack.blindMergeMine(ctx)
			return err == nil || !strings.Contains(err.Error(), "still syncing") && !strings.Contains(err.Error(), "never connected")
		})
		require.NoError(t, err)
	}
	blindMergeMine(t)

	addr, err := stack.zside.GetNewTransparentAddress(ctx, &zpb.GetNewTransparentAddressRequest{})
	require.NoError(t, err)
	payTo, err := stack.wallets.GetNewAddress(ctx, &wmpb.GetNewAddressRequest{})
	require.NoError(t, err)
	sent, err := stack.wallets.SendTransaction(ctx, &wmpb.SendTransactionRequest{
		Destinations: map[string]int64{payTo.Address: 20_000_000},
		Deposits: []*wmpb.SendDeposit{{
			Slot:        zsideSlot,
			Destination: formatDepositAddress(addr.Address, zsideSlot),
			AmountSats:  100_000_000,
		}},
		FeeRateSatPerVbyte: 2,
	})
	require.NoError(t, err, "send the payment and the deposit")

	var tx struct {
		Vout []struct {
			Value        float64 `json:"value"`
			ScriptPubKey struct {
				Hex     string `json:"hex"`
				Address string `json:"address"`
			} `json:"scriptPubKey"`
		} `json:"vout"`
	}
	require.NoError(t, stack.mainchain.call(ctx, "getrawtransaction", []any{sent.Txid, true}, &tx))
	require.GreaterOrEqual(t, len(tx.Vout), 3)
	assert.EqualValues(t, 1, tx.Vout[0].Value, "the treasury output holds the deposit")
	assert.True(t, strings.HasPrefix(tx.Vout[1].ScriptPubKey.Hex, "6a"), "the address OP_RETURN follows the treasury output")
	assert.Equal(t, payTo.Address, tx.Vout[2].ScriptPubKey.Address)
	assert.EqualValues(t, 0.2, tx.Vout[2].Value)

	mineMainchain(ctx, t, stack.enforcer, 1, stack.mainAddr)
	blindMergeMine(t)
	waitFor(t, time.Minute, "the credited deposit", func() bool {
		resp, err := stack.zside.GetBalance(ctx, &zpb.GetBalanceRequest{})
		return err == nil && resp.TotalTransparentSats == 100_000_000
	})
}

// TestZSideRebuildFindsTransparentCoins rebuilds a zSide wallet over a chain
// that still holds its coins. The address scan finds the transparent coins, also
// one past the first batch of addresses.
//
// Run: ZSIDE_BIN=... ZSIDE_CLI_BIN=... ZSIDE_MAINCHAIN_BITCOIND=... BIP300301_ENFORCER=... \
//
//	go test -tags integration -run TestZSideRebuildFindsTransparentCoins -v -timeout 15m .
func TestZSideRebuildFindsTransparentCoins(t *testing.T) {
	ctx, cancel := context.WithTimeout(context.Background(), 12*time.Minute)
	defer cancel()
	stack := startZSideStack(ctx, t, true)
	// The enforcer refuses a bid while it syncs the blocks the test just mined,
	// and a bid can miss the mainchain block mined right after it.
	blindMergeMine := func(t *testing.T) {
		t.Helper()
		var err error
		waitFor(t, 3*time.Minute, "a zSide block", func() bool {
			err = stack.blindMergeMine(ctx)
			return err == nil || !strings.Contains(err.Error(), "still syncing") && !strings.Contains(err.Error(), "never connected")
		})
		require.NoError(t, err)
	}
	blindMergeMine(t)

	var addrs []string
	for range 31 {
		addr, err := stack.zside.GetNewTransparentAddress(ctx, &zpb.GetNewTransparentAddressRequest{})
		require.NoError(t, err)
		addrs = append(addrs, addr.Address)
	}
	_, err := stack.wallets.CreateDeposit(ctx, &wmpb.CreateDepositRequest{
		Slot:        zsideSlot,
		Destination: formatDepositAddress(addrs[0], zsideSlot),
		AmountSats:  100_000_000,
		FeeSats:     10_000,
	})
	require.NoError(t, err, "create deposit")
	mineMainchain(ctx, t, stack.enforcer, 1, stack.mainAddr)
	blindMergeMine(t)
	mineMainchain(ctx, t, stack.enforcer, 49, stack.mainAddr)
	waitFor(t, time.Minute, "the mature deposit", func() bool {
		resp, err := stack.zside.GetBalance(ctx, &zpb.GetBalanceRequest{})
		return err == nil && resp.AvailableTransparentSats == 100_000_000
	})
	// The wallet spends its smallest coins first, so each transfer spends the
	// change and leaves the coin it made.
	coins := map[int]int64{30: 50_000_000, 3: 25_000_000, 1: 15_000_000, 0: 5_000_000}
	for _, index := range []int{30, 3, 1, 0} {
		_, err := stack.zside.TransparentTransfer(ctx, &zpb.TransparentTransferRequest{
			Address: addrs[index], AmountSats: coins[index], FeeSats: 1_000,
		})
		require.NoError(t, err, "transfer to index %d", index)
		blindMergeMine(t)
	}
	requireCoins := func(t *testing.T) {
		t.Helper()
		resp, err := stack.zside.GetWalletUtxos(ctx, &zpb.GetWalletUtxosRequest{})
		require.NoError(t, err)
		for index, sats := range coins {
			require.Contains(t, resp.UtxosJson, fmt.Sprintf(`"address":%q,"content":{"Value":%d}`, addrs[index], sats), "the coin at index %d", index)
		}
	}
	requireCoins(t)
	before, err := stack.zside.GetBalance(ctx, &zpb.GetBalanceRequest{})
	require.NoError(t, err)

	// An older copy of the chain holds the coins but not the wallet tip.
	stack.stopZSide(ctx, t)
	zsideDir := config.ZSideDirs.DatadirNetwork(config.NetworkRegtest, "")
	chain := filepath.Join(zsideDir, "data.mdb")
	copySparseDir(t, chain, chain+".older")
	startZSideThroughDrivechaind(ctx, t, stack, os.Getenv("ZSIDE_BIN"))
	blindMergeMine(t)
	stack.stopZSide(ctx, t)
	require.NoError(t, os.RemoveAll(chain))
	require.NoError(t, os.Rename(chain+".older", chain))

	startZSideThroughDrivechaind(ctx, t, stack, os.Getenv("ZSIDE_BIN"))
	// The newest committed block went with the newer chain copy, so the scan
	// waits for the next one.
	blindMergeMine(t)
	waitFor(t, time.Minute, "the address scan", func() bool {
		_, err := os.Stat(filepath.Join(zsideDir, ".address-gap"))
		return os.IsNotExist(err)
	})
	// The wallet reads the coins of its addresses on the next block.
	blindMergeMine(t)
	requireCoins(t)
	after, err := stack.zside.GetBalance(ctx, &zpb.GetBalanceRequest{})
	require.NoError(t, err)
	require.InDelta(t, before.TotalTransparentSats, after.TotalTransparentSats, zsideFeeSlack)
}

// copySparseDir copies the files of src into dst and keeps their holes. An LMDB
// map file is far larger than the data it holds.
func copySparseDir(t *testing.T, src, dst string) {
	t.Helper()
	require.NoError(t, os.MkdirAll(dst, 0o755))
	entries, err := os.ReadDir(src)
	require.NoError(t, err)
	chunk := make([]byte, 1<<20)
	for _, entry := range entries {
		in, err := os.Open(filepath.Join(src, entry.Name()))
		require.NoError(t, err)
		out, err := os.Create(filepath.Join(dst, entry.Name()))
		require.NoError(t, err)
		var size int64
		for {
			n, err := io.ReadFull(in, chunk)
			if n > 0 {
				if bytes.Count(chunk[:n], []byte{0}) == n {
					_, err := out.Seek(int64(n), io.SeekCurrent)
					require.NoError(t, err)
				} else {
					_, err := out.Write(chunk[:n])
					require.NoError(t, err)
				}
				size += int64(n)
			}
			if errors.Is(err, io.EOF) || errors.Is(err, io.ErrUnexpectedEOF) {
				break
			}
			require.NoError(t, err)
		}
		require.NoError(t, out.Truncate(size))
		require.NoError(t, out.Close())
		require.NoError(t, in.Close())
	}
}

// stopZSide stops the node through drivechaind and waits for its exit.
func (s *zsideStack) stopZSide(ctx context.Context, t *testing.T) {
	t.Helper()
	orch := orchestratorv1connect.NewOrchestratorServiceClient(connect.NewClient(connecthttp.NewTransport(http.DefaultClient, s.orchURL)))
	_, err := orch.StopBinary(ctx, &orchpb.StopBinaryRequest{Name: "zside", ForceBackend: true})
	require.NoError(t, err, "stop zside")
	waitFor(t, 30*time.Second, "zside to stop", func() bool {
		resp, err := orch.ListBinaries(ctx, &orchpb.ListBinariesRequest{ForceBackend: true})
		if err != nil {
			return false
		}
		for _, b := range resp.Binaries {
			if b.Name == "zside" {
				return !b.Connected && b.GetPid() == 0
			}
		}
		return false
	})
}

// zsideStack is a regtest mainchain, an enforcer with slot 98 active, a
// thunder-orchard node with a seed, and drivechaind with funded wallets.
// With drivechaindStartsNode, drivechaind starts the node from its own bin
// directory with the wallet's sidechain starter, as it does for the app.
type zsideStack struct {
	home      string
	orchURL   string
	enforcer  *jsonClient
	mainchain *coreRPC
	mainAddr  string
	wallets   walletmanagerv1connect.WalletManagerServiceClient
	bmm       bmmv1connect.BMMServiceClient
	zside     zsidev1connect.ZSideServiceClient
}

func startZSideStack(ctx context.Context, t *testing.T, drivechaindStartsNode bool) *zsideStack {
	t.Helper()
	zsideBin := os.Getenv("ZSIDE_BIN")
	bitcoind := os.Getenv("ZSIDE_MAINCHAIN_BITCOIND")
	enforcerBin := os.Getenv("BIP300301_ENFORCER")
	if zsideBin == "" || bitcoind == "" || enforcerBin == "" {
		t.Skip("set ZSIDE_BIN, ZSIDE_MAINCHAIN_BITCOIND and BIP300301_ENFORCER to run")
	}

	requirePortsFree(t, mainchainRPCPort, mainchainZMQPort, enforcerPort,
		zsideRPCPort, zsideP2PPort, orchestratorPort, enforcerRPCPort)

	orchBin := buildDrivechaind(t)

	home := t.TempDir()
	t.Setenv("HOME", home)
	t.Setenv("USERPROFILE", home)

	// The deposit pays an OP_DRIVECHAIN treasury output, which stock Core does
	// not relay as standard.
	mainDir, enforcer := startMainchain(ctx, t, home, bitcoind, enforcerBin, "-acceptnonstdtxn=1")
	activateSlot(ctx, t, enforcer, zsideSlot, "zSide")

	if !drivechaindStartsNode {
		zsideDir := config.ZSideDirs.DatadirNetwork(config.NetworkRegtest, "")
		require.NoError(t, os.MkdirAll(zsideDir, 0o700))
		startProcess(t, "zside", zsideBin,
			"--headless",
			"--network=regtest",
			"--datadir="+zsideDir,
			fmt.Sprintf("--mainchain-grpc-url=http://127.0.0.1:%d", enforcerPort),
			fmt.Sprintf("--rpc-addr=127.0.0.1:%d", zsideRPCPort),
			fmt.Sprintf("--private-rpc-addr=127.0.0.1:%d", zsideRPCPort),
			fmt.Sprintf("--net-addr=127.0.0.1:%d", zsideP2PPort),
		)
	}

	startOrchestrator(t, orchBin, home, mainDir)
	httpClient := &http.Client{Timeout: 120 * time.Second}
	orchURL := fmt.Sprintf("http://127.0.0.1:%d", orchestratorPort)
	client := connect.NewClient(connecthttp.NewTransport(httpClient, orchURL, connecthttp.WithReadMaxBytes(0)))
	stack := &zsideStack{
		home:      home,
		orchURL:   orchURL,
		enforcer:  enforcer,
		mainchain: newCoreRPC(t, filepath.Join(mainDir, "regtest"), mainchainRPCPort),
		wallets:   walletmanagerv1connect.NewWalletManagerServiceClient(client),
		bmm:       bmmv1connect.NewBMMServiceClient(client),
		zside:     zsidev1connect.NewZSideServiceClient(client),
	}
	waitFor(t, 60*time.Second, "drivechaind", func() bool {
		_, err := stack.wallets.GetWalletStatus(ctx, &wmpb.GetWalletStatusRequest{})
		return err == nil
	})
	// Only a Bitcoin Core wallet can build the bare scriptPubKey an M8 needs.
	generateWallet(ctx, t, stack.wallets, "enforcer")
	coreWallet := generateWallet(ctx, t, stack.wallets, "core")
	_, err := stack.wallets.SwitchWallet(ctx, &wmpb.SwitchWalletRequest{WalletId: coreWallet})
	require.NoError(t, err)
	if drivechaindStartsNode {
		startZSideThroughDrivechaind(ctx, t, stack, zsideBin)
	}
	waitFor(t, 90*time.Second, "zside through drivechaind", func() bool {
		_, err := stack.zside.GetBlockCount(ctx, &zpb.GetBlockCountRequest{})
		return err == nil
	})
	if !drivechaindStartsNode {
		mnemonic, err := stack.zside.GenerateMnemonic(ctx, &zpb.GenerateMnemonicRequest{})
		require.NoError(t, err, "generate mnemonic")
		_, err = stack.zside.SetSeedFromMnemonic(ctx, &zpb.SetSeedFromMnemonicRequest{
			Mnemonic: mnemonic.Mnemonic,
		})
		require.NoError(t, err, "set seed")
	}
	mainAddr, err := stack.wallets.GetNewAddress(ctx, &wmpb.GetNewAddressRequest{})
	require.NoError(t, err)
	stack.mainAddr = mainAddr.Address
	mineMainchain(ctx, t, enforcer, 150, stack.mainAddr)
	waitFor(t, 60*time.Second, "bidding funds", func() bool {
		bal, err := stack.wallets.GetBalance(ctx, &wmpb.GetBalanceRequest{})
		return err == nil && bal.ConfirmedSats > 0
	})
	return stack
}

func (s *zsideStack) height(ctx context.Context) (int64, error) {
	resp, err := s.zside.GetBlockCount(ctx, &zpb.GetBlockCountRequest{})
	if err != nil {
		return 0, fmt.Errorf("zside block count: %w", err)
	}
	return resp.Count, nil
}

// blindMergeMine adds one zSide block through a BMM bid in a new mainchain block.
func (s *zsideStack) blindMergeMine(ctx context.Context) error {
	before, err := s.height(ctx)
	if err != nil {
		return err
	}
	bid, err := s.bmm.CreateBid(ctx, &bmmpb.CreateBidRequest{
		Sidechain: orchpb.BinaryType_BINARY_TYPE_ZSIDE,
		BidSats:   1000,
	})
	if err != nil {
		return fmt.Errorf("create bid: %w", err)
	}
	if bid.BmmTxid == "" {
		return fmt.Errorf("bid for %s has no BMM txid", bid.CriticalHash)
	}
	if err := s.enforcer.call(ctx, "MiningService/GenerateToAddress", map[string]any{
		"blocks": 1, "address": s.mainAddr,
	}, nil); err != nil {
		return fmt.Errorf("mine mainchain: %w", err)
	}
	// The node lists no inclusion for a mainchain block it was not given, so
	// the test names it, as the BMM engine does.
	var included string
	if err := s.mainchain.call(ctx, "getbestblockhash", nil, &included); err != nil {
		return err
	}

	deadline := time.Now().Add(60 * time.Second)
	for {
		resp, err := s.bmm.ConnectBid(ctx, &bmmpb.ConnectBidRequest{
			Sidechain:     orchpb.BinaryType_BINARY_TYPE_ZSIDE,
			CriticalHash:  bid.CriticalHash,
			BlockJson:     bid.BlockJson,
			MainBlockHash: included,
		})
		if err != nil {
			return fmt.Errorf("connect bid %s: %w", bid.CriticalHash, err)
		}
		if resp.Connected {
			break
		}
		if time.Now().After(deadline) {
			return fmt.Errorf("bid %s for %s in block %s never connected", bid.BmmTxid, bid.CriticalHash, included)
		}
		time.Sleep(time.Second)
	}
	after, err := s.height(ctx)
	if err != nil {
		return err
	}
	if after != before+1 {
		return fmt.Errorf("the bid must extend the zSide chain: height %d, want %d", after, before+1)
	}
	return nil
}

// deposit pays sats from the Core wallet to a new zSide transparent address
// and mines the mainchain block that holds it.
func (s *zsideStack) deposit(t *testing.T, sats int64) string {
	t.Helper()
	ctx := t.Context()
	addr, err := s.zside.GetNewTransparentAddress(ctx, &zpb.GetNewTransparentAddressRequest{})
	require.NoError(t, err)
	deposit, err := s.wallets.CreateDeposit(ctx, &wmpb.CreateDepositRequest{
		Slot:        zsideSlot,
		Destination: formatDepositAddress(addr.Address, zsideSlot),
		AmountSats:  sats,
		FeeSats:     10_000,
	})
	require.NoError(t, err, "create deposit")
	require.NotEmpty(t, deposit.Txid)
	mineMainchain(ctx, t, s.enforcer, 1, s.mainAddr)
	return deposit.Txid
}

// formatDepositAddress matches formatDepositAddress in sidechain_core/lib/bitcoin.dart.
func formatDepositAddress(address string, slot int) string {
	prefix := fmt.Sprintf("s%d_%s_", slot, address)
	sum := sha256.Sum256([]byte(prefix))
	return prefix + hex.EncodeToString(sum[:3])
}
