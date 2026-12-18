package bitnames

import (
	"context"
	"strconv"
	"testing"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/sidechain"
	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/sidechain/sidechaintest"
)

const walletCoins = `[
	{"outpoint":{"Deposit":"dd:0"},"output":{"address":"mine","content":{"BitcoinSats":100000},"memo":""}},
	{"outpoint":{"Regular":{"txid":"aa","vout":0}},"output":{"address":"mine","content":{"BitcoinSats":30000},"memo":""}},
	{"outpoint":{"Regular":{"txid":"aa","vout":1}},"output":{"address":"mine","content":{"BitcoinWithdrawal":{"value_sats":7000,"main_fee_sats":1000,"main_address":"main"}},"memo":""}}]`

func TestWalletBalanceLeavesOutImmatureDeposits(t *testing.T) {
	for _, test := range []struct {
		name          string
		nodeAvailable int64
	}{
		{name: "node counts immature deposits", nodeAvailable: 130000},
		{name: "node leaves out immature deposits", nodeAvailable: 30000},
	} {
		t.Run(test.name, func(t *testing.T) {
			proxy, _ := sendMethodNode(t, map[string]string{
				"balance":          `{"total_sats":138000,"available_sats":` + strconv.FormatInt(test.nodeAvailable, 10) + `}`,
				"get_wallet_utxos": walletCoins,
			})
			mainchain := &sidechaintest.Mainchain{Slot: 2, Tip: 149, Deposits: map[string]uint32{"dd:0": 100}}
			handler := NewHandler(proxy, mainchain.DepositMaturity(sidechain.DepositMaturityBlocks))

			total, available, err := handler.WalletBalance(context.Background())
			require.NoError(t, err)
			assert.Equal(t, int64(138_000), total)
			assert.Equal(t, int64(30_000), available)
		})
	}
}

func TestWalletBalanceCountsAMatureDeposit(t *testing.T) {
	proxy, _ := sendMethodNode(t, map[string]string{
		"balance":          `{"total_sats":138000,"available_sats":130000}`,
		"get_wallet_utxos": walletCoins,
	})
	mainchain := &sidechaintest.Mainchain{Slot: 2, Tip: 150, Deposits: map[string]uint32{"dd:0": 100}}
	handler := NewHandler(proxy, mainchain.DepositMaturity(sidechain.DepositMaturityBlocks))

	total, available, err := handler.WalletBalance(context.Background())
	require.NoError(t, err)
	assert.Equal(t, int64(138_000), total)
	assert.Equal(t, int64(130_000), available)
}
