package sidechain_test

import (
	"context"
	"encoding/json"
	"testing"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/sidechain"
	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/sidechain/sidechaintest"
)

func TestWalletCoinsSplitsImmatureDeposits(t *testing.T) {
	coins := json.RawMessage(`[
		{"outpoint":{"Deposit":"young:0"},"output":{"content":{"Value":100000}}},
		{"outpoint":{"Deposit":"old:1"},"output":{"content":{"BitcoinSats":30000}}},
		{"outpoint":{"Regular":{"txid":"aa","vout":0}},"output":{"content":{"Value":5000}}},
		{"outpoint":{"Regular":{"txid":"aa","vout":1}},"output":{"content":{"Withdrawal":{"value":7000,"main_fee":1000}}}}]`)
	mainchain := &sidechaintest.Mainchain{Slot: 2, Tip: 149, Deposits: map[string]uint32{"young:0": 100, "old:1": 99}}
	maturity := mainchain.DepositMaturity(sidechain.DepositMaturityBlocks)

	spendable, immature, err := maturity.WalletCoins(context.Background(), coins)
	require.NoError(t, err)
	assert.Equal(t, int64(35_000), spendable)
	assert.Equal(t, int64(100_000), immature)

	mainchain.Tip = 150
	spendable, immature, err = maturity.WalletCoins(context.Background(), coins)
	require.NoError(t, err)
	assert.Equal(t, int64(135_000), spendable)
	assert.Zero(t, immature)
}

func TestWalletCoinsUsesTheMaturityOfTheNetwork(t *testing.T) {
	coins := json.RawMessage(`[{"outpoint":{"Deposit":"dd:0"},"output":{"content":{"Value":100000}}}]`)
	mainchain := &sidechaintest.Mainchain{Slot: 13, Tip: 100, Deposits: map[string]uint32{"dd:0": 100}}
	maturity := mainchain.DepositMaturity(1)

	_, immature, err := maturity.WalletCoins(context.Background(), coins)
	require.NoError(t, err)
	assert.Equal(t, int64(100_000), immature)

	mainchain.Tip = 101
	_, immature, err = maturity.WalletCoins(context.Background(), coins)
	require.NoError(t, err)
	assert.Zero(t, immature)
}

func TestWalletCoinsWithNoDepositNeedsNoValidator(t *testing.T) {
	var maturity *sidechain.DepositMaturity
	spendable, immature, err := maturity.WalletCoins(context.Background(),
		json.RawMessage(`[{"outpoint":{"Regular":{"txid":"aa","vout":0}},"output":{"content":{"Value":5000}}}]`))
	require.NoError(t, err)
	assert.Equal(t, int64(5_000), spendable)
	assert.Zero(t, immature)
}

func TestWalletCoinsWithADepositNeedsAValidator(t *testing.T) {
	var maturity *sidechain.DepositMaturity
	_, _, err := maturity.WalletCoins(context.Background(),
		json.RawMessage(`[{"outpoint":{"Deposit":"dd:0"},"output":{"content":{"Value":5000}}}]`))
	require.ErrorContains(t, err, "no validator")
}
