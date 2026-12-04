package wallet

import (
	"encoding/json"
	"errors"
	"testing"

	"connectrpc.com/connect/v2"
	"github.com/samber/lo"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

func TestCoreBackendListTransactionsMarksATxTheMempoolDropped(t *testing.T) {
	backend, fake, coreID := newCoreBackendFixture(t)
	fake.stubEnsureFlow()
	dropped := map[string]any{"txid": "aa", "category": "send", "address": "bcrt1qother", "amount": -1.0, "fee": -0.00000141, "vout": 0, "time": 3000, "confirmations": 0}
	droppedChange := map[string]any{"txid": "aa", "category": "receive", "address": "bcrt1qchange", "amount": 48.99999859, "vout": 1, "time": 3000, "confirmations": 0}
	pending := map[string]any{"txid": "bb", "category": "send", "address": "bcrt1qother", "amount": -0.5, "fee": -0.00000141, "vout": 0, "time": 2000, "confirmations": 0}
	abandoned := map[string]any{"txid": "cc", "category": "send", "address": "bcrt1qother", "amount": -0.2, "vout": 0, "time": 1500, "confirmations": 0, "abandoned": true}
	replaced := map[string]any{"txid": "dd", "category": "send", "address": "bcrt1qother", "amount": -0.3, "vout": 0, "time": 1400, "confirmations": 0, "mempoolconflicts": []string{"ee"}}
	confirmed := map[string]any{"txid": "ff", "category": "receive", "address": "bcrt1qrecv", "amount": 50.0, "vout": 0, "time": 1000, "confirmations": 3}
	all := []map[string]any{confirmed, replaced, abandoned, pending, dropped, droppedChange}
	fake.handle("listtransactions", func(bitcoindCall) (any, string) { return all, "" })
	fake.handle("listsinceblock", func(bitcoindCall) (any, string) { return map[string]any{"transactions": all}, "" })
	fake.handle("getmempoolentry", func(c bitcoindCall) (any, string) {
		var txid string
		require.NoError(t, json.Unmarshal(c.Params[0], &txid))
		if txid == "aa" {
			return &rpcError{Code: coreTxNotFound, Message: "Transaction not in mempool"}, ""
		}
		return map[string]any{"vsize": 141}, ""
	})

	rows, err := backend.ListTransactions(t.Context(), coreID, 100)
	require.NoError(t, err)

	marked := lo.Map(lo.Filter(rows, func(tx WalletTransaction, _ int) bool { return tx.NotInMempool }), func(tx WalletTransaction, _ int) string { return tx.TxID + ":" + tx.Category })
	assert.Equal(t, []string{"aa:send", "aa:receive"}, marked, "only the dropped tx is marked, on each of its rows")
	checked := lo.Map(fake.callsFor("getmempoolentry"), func(c bitcoindCall, _ int) string {
		var txid string
		require.NoError(t, json.Unmarshal(c.Params[0], &txid))
		return txid
	})
	assert.ElementsMatch(t, []string{"aa", "bb"}, checked, "one check per unconfirmed tx that can still confirm")
}

func TestCoreBackendListTransactionsFailsWhenTheMempoolCheckFails(t *testing.T) {
	backend, fake, coreID := newCoreBackendFixture(t)
	fake.stubEnsureFlow()
	pending := map[string]any{"txid": "bb", "category": "send", "address": "bcrt1qother", "amount": -0.5, "vout": 0, "time": 2000, "confirmations": 0}
	fake.handle("listtransactions", func(bitcoindCall) (any, string) { return []map[string]any{pending}, "" })
	fake.handle("listsinceblock", func(bitcoindCall) (any, string) {
		return map[string]any{"transactions": []map[string]any{pending}}, ""
	})
	fake.handle("getmempoolentry", func(bitcoindCall) (any, string) { return nil, "Loading block index…" })

	_, err := backend.ListTransactions(t.Context(), coreID, 100)
	require.ErrorContains(t, err, "check mempool for bb")
}

func TestCoreBackendSendAgainGivesTheWalletTxToTheNode(t *testing.T) {
	backend, fake, coreID := newCoreBackendFixture(t)
	fake.stubEnsureFlow()
	fake.handle("gettransaction", func(bitcoindCall) (any, string) {
		return map[string]any{"hex": "0200beef", "confirmations": 0}, ""
	})
	fake.handle("sendrawtransaction", func(bitcoindCall) (any, string) { return "aa", "" })

	require.NoError(t, backend.SendAgain(t.Context(), coreID, "aa"))

	calls := fake.callsFor("sendrawtransaction")
	require.Len(t, calls, 1)
	assert.JSONEq(t, `"0200beef"`, string(calls[0].Params[0]))
}

func TestCoreBackendSendAgainNamesTheReasonTheNodeRefusedIt(t *testing.T) {
	backend, fake, coreID := newCoreBackendFixture(t)
	fake.stubEnsureFlow()
	fake.handle("gettransaction", func(bitcoindCall) (any, string) {
		return map[string]any{"hex": "0200beef", "confirmations": 0}, ""
	})
	fake.handle("sendrawtransaction", func(bitcoindCall) (any, string) {
		return &rpcError{Code: -26, Message: "min relay fee not met, 141 < 142"}, ""
	})

	err := backend.SendAgain(t.Context(), coreID, "aa")
	var ce *connect.Error
	require.True(t, errors.As(err, &ce))
	assert.Equal(t, connect.CodeFailedPrecondition, ce.Code())
	assert.Equal(t, "could not send it again: min relay fee not met, 141 < 142", ce.Message())
}

func TestCoreBackendSendAgainRefusesATxInABlock(t *testing.T) {
	backend, fake, coreID := newCoreBackendFixture(t)
	fake.stubEnsureFlow()
	fake.handle("gettransaction", func(bitcoindCall) (any, string) {
		return map[string]any{"hex": "0200beef", "confirmations": 2}, ""
	})

	err := backend.SendAgain(t.Context(), coreID, "aa")
	require.ErrorContains(t, err, "is in a block")
	assert.Empty(t, fake.callsFor("sendrawtransaction"))
}
