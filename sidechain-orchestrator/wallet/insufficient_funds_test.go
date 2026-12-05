package wallet

import (
	"context"
	"errors"
	"testing"

	"connectrpc.com/connect/v2"
	"github.com/btcsuite/btcd/chaincfg"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

func requireInsufficientFunds(t *testing.T, err error, want InsufficientFundsError, text string) {
	t.Helper()
	require.Error(t, err)
	var got *InsufficientFundsError
	require.True(t, errors.As(err, &got), "want an InsufficientFundsError, got %v", err)
	assert.Equal(t, want, *got)
	assert.Equal(t, connect.CodeFailedPrecondition, connect.CodeOf(err))
	var connectErr *connect.Error
	require.True(t, errors.As(err, &connectErr))
	assert.Equal(t, text, connectErr.Message())
}

func TestCoreBackendPreviewSendNamesTheSpendableCoinsWhenCoreFindsTooFew(t *testing.T) {
	backend, fake, coreID := newCoreBackendFixture(t)
	fake.stubEnsureFlow()
	net := &chaincfg.RegressionNetParams
	_, utxos := fundedCoreTx(t, 3, net)
	utxos[2]["safe"] = false
	fake.handle("listunspent", func(bitcoindCall) (any, string) { return utxos, "" })
	fake.handle("createrawtransaction", func(bitcoindCall) (any, string) { return "deadbeef", "" })
	fake.handle("fundrawtransaction", func(bitcoindCall) (any, string) {
		return &rpcError{Code: -4, Message: "Insufficient funds"}, ""
	})

	_, err := backend.PreviewSend(context.Background(), coreID, SendRequest{
		DestinationsSats: map[string]int64{p2wpkhAddr(t, fixedKey(0x88), net): 50_000},
		FeeRateSatPerVB:  2,
	})

	requireInsufficientFunds(t, err, InsufficientFundsError{HaveSats: 10_000},
		"not enough coins. The send and its fee cost more than the 10000 sats that the wallet can spend.")
}

func TestCoreBackendPreviewSendNamesThePinnedCoinsWhenCoreMayAddNoOther(t *testing.T) {
	backend, fake, coreID := newCoreBackendFixture(t)
	fake.stubEnsureFlow()
	net := &chaincfg.RegressionNetParams
	_, utxos := fundedCoreTx(t, 3, net)
	fake.handle("listunspent", func(bitcoindCall) (any, string) { return utxos, "" })
	fake.handle("createrawtransaction", func(bitcoindCall) (any, string) { return "deadbeef", "" })
	fake.handle("fundrawtransaction", func(bitcoindCall) (any, string) {
		return &rpcError{Code: -4, Message: "Insufficient funds"}, ""
	})

	_, err := backend.PreviewSend(context.Background(), coreID, SendRequest{
		DestinationsSats: map[string]int64{p2wpkhAddr(t, fixedKey(0x88), net): 9_000},
		FeeRateSatPerVB:  2,
		RequiredInputs:   []RequiredInput{{TxID: utxos[0]["txid"].(string), Vout: 1, AmountSats: 5_000}},
	})

	requireInsufficientFunds(t, err, InsufficientFundsError{HaveSats: 5_000, SelectedCoins: true},
		"not enough coins. The send and its fee cost more than the 5000 sats that the selected coins hold.")
}

func TestCoreBackendSendNamesTheSpendableCoinsWhenCoreFindsTooFew(t *testing.T) {
	backend, fake, coreID := newCoreBackendFixture(t)
	fake.stubEnsureFlow()
	net := &chaincfg.RegressionNetParams
	_, utxos := fundedCoreTx(t, 2, net)
	fake.handle("listunspent", func(bitcoindCall) (any, string) { return utxos, "" })
	fake.handle("sendtoaddress", func(bitcoindCall) (any, string) {
		return &rpcError{Code: -6, Message: "Insufficient funds"}, ""
	})

	_, err := backend.Send(context.Background(), coreID, SendRequest{
		DestinationsSats: map[string]int64{p2wpkhAddr(t, fixedKey(0x88), net): 50_000},
	})

	requireInsufficientFunds(t, err, InsufficientFundsError{HaveSats: 10_000},
		"not enough coins. The send and its fee cost more than the 10000 sats that the wallet can spend.")
}

func TestCoreBackendKeepsOtherFundErrors(t *testing.T) {
	backend, fake, coreID := newCoreBackendFixture(t)
	fake.stubEnsureFlow()
	net := &chaincfg.RegressionNetParams
	fake.handle("createrawtransaction", func(bitcoindCall) (any, string) { return "deadbeef", "" })
	fake.handle("fundrawtransaction", func(bitcoindCall) (any, string) {
		return &rpcError{Code: -4, Message: "Fee exceeds maximum configured by user"}, ""
	})

	_, err := backend.PreviewSend(context.Background(), coreID, SendRequest{
		DestinationsSats: map[string]int64{p2wpkhAddr(t, fixedKey(0x88), net): 50_000},
		FeeRateSatPerVB:  2,
	})

	require.ErrorContains(t, err, "fund raw transaction: ")
	require.ErrorContains(t, err, "Fee exceeds maximum configured by user")
	var funds *InsufficientFundsError
	assert.False(t, errors.As(err, &funds))
	assert.Empty(t, fake.callsFor("listunspent"))
}

func TestInsufficientFundsErrorOfSelectedCoins(t *testing.T) {
	requireInsufficientFunds(t, selectedCoinsTooFew(3_000, 2_000),
		InsufficientFundsError{NeedSats: 3_000, HaveSats: 2_000, SelectedCoins: true},
		"not enough coins. The send costs 3000 sats, and the selected coins hold 2000 sats.")
}
