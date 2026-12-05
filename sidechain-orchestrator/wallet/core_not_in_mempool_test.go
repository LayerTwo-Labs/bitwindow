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

// droppedBumpFixture is the bump fee fixture with a tx that the node dropped:
// no mempool entry, no txindex, and the wallet holds its only copy.
func droppedBumpFixture(t *testing.T, walletTxs ...map[string]any) (*CoreBackend, *fakeBitcoind, string) {
	t.Helper()
	backend, fake, coreID, paymentAddr, changeAddr := coreBumpFeeFixture(t)
	decoded := map[string]any{
		"txid":     coreBumpTxid,
		"vsize":    150,
		"locktime": 0,
		"vin":      []map[string]any{{"txid": coreBumpFundingTxid, "vout": 0, "sequence": 4294967293}},
		"vout": []map[string]any{
			{"value": 0.001, "n": 0, "scriptPubKey": map[string]any{"address": paymentAddr}},
			{"value": 0.0009985, "n": 1, "scriptPubKey": map[string]any{"address": changeAddr}},
		},
	}
	byTxid := map[string]map[string]any{
		coreBumpTxid: {"txid": coreBumpTxid, "fee": -0.0000015, "confirmations": 0, "details": []any{}, "decoded": decoded},
	}
	rows := []map[string]any{{"txid": coreBumpTxid, "category": "send", "amount": -0.001, "confirmations": 0}}
	for _, tx := range walletTxs {
		byTxid[tx["txid"].(string)] = tx
		rows = append(rows, map[string]any{"txid": tx["txid"], "category": "send", "amount": -0.0001, "confirmations": tx["confirmations"]})
	}
	fake.handle("getmempoolentry", func(c bitcoindCall) (any, string) {
		if mustString(t, c.Params[0]) == coreBumpTxid {
			return &rpcError{Code: coreTxNotFound, Message: "Transaction not in mempool"}, ""
		}
		return map[string]any{"vsize": 162, "fees": map[string]any{"base": float64(1620) / 1e8}, "descendantcount": 1}, ""
	})
	fake.handle("getrawtransaction", func(c bitcoindCall) (any, string) {
		if mustString(t, c.Params[0]) == coreBumpFundingTxid {
			return map[string]any{
				"txid": coreBumpFundingTxid,
				"vout": []map[string]any{{"value": 0.002, "n": 0, "scriptPubKey": map[string]any{"address": changeAddr}}},
			}, ""
		}
		return &rpcError{Code: coreTxNotFound, Message: "No such mempool transaction. Use -txindex"}, ""
	})
	fake.handle("gettxout", func(c bitcoindCall) (any, string) {
		if mustString(t, c.Params[0]) == coreBumpFundingTxid {
			return map[string]any{"value": 0.002, "scriptPubKey": map[string]any{"address": changeAddr}}, ""
		}
		return nil, ""
	})
	fake.handle("gettransaction", func(c bitcoindCall) (any, string) {
		tx, ok := byTxid[mustString(t, c.Params[0])]
		if !ok {
			return &rpcError{Code: coreTxNotFound, Message: "Invalid or non-wallet transaction id"}, ""
		}
		return tx, ""
	})
	fake.handle("listsinceblock", func(bitcoindCall) (any, string) {
		return map[string]any{"transactions": rows}, ""
	})
	fake.handle("getnetworkinfo", func(bitcoindCall) (any, string) {
		return map[string]any{"incrementalfee": 0.00001}, ""
	})
	return backend, fake, coreID
}

func TestCoreBackendPreviewBumpFeeOfATxTheNodeDropped(t *testing.T) {
	backend, _, coreID := droppedBumpFixture(t)

	preview, err := backend.PreviewBumpFee(t.Context(), coreID, BumpFeeRequest{TxID: coreBumpTxid, NewFeeRate: 10})
	require.NoError(t, err)
	require.True(t, preview.CanReplace, preview.Reason)
	assert.True(t, preview.NotInMempool)
	assert.Equal(t, int64(150), preview.OldFeeSats, "inputs less outputs")
	assert.Equal(t, int64(150), preview.VsizeVBytes)
	require.Len(t, preview.Outputs, 2)
	assert.True(t, preview.Outputs[1].IsChange)
	require.NotNil(t, preview.Plan)
	assert.Equal(t, int64(1350), preview.Plan.ExtraFeeSats)
}

func TestCoreBackendBumpFeeOfATxTheNodeDropped(t *testing.T) {
	backend, fake, coreID := droppedBumpFixture(t)
	fake.handle("bumpfee", func(bitcoindCall) (any, string) {
		return map[string]any{"txid": "replacement", "origfee": 0.0000015, "fee": 0.0000162}, ""
	})

	result, err := backend.BumpFee(t.Context(), coreID, BumpFeeRequest{TxID: coreBumpTxid, NewFeeRate: 10})
	require.NoError(t, err)
	assert.Equal(t, "replacement", result.NewTxID)
	require.Len(t, fake.callsFor("bumpfee"), 1)
}

func TestCoreBackendPreviewBumpFeeOfADroppedTxWithADroppedChild(t *testing.T) {
	child := map[string]any{
		"txid": "cc", "fee": -0.000002, "confirmations": 0, "details": []any{},
		"decoded": map[string]any{"txid": "cc", "vsize": 110, "vin": []map[string]any{{"txid": coreBumpTxid, "vout": 1}}},
	}
	backend, _, coreID := droppedBumpFixture(t, child)

	preview, err := backend.PreviewBumpFee(t.Context(), coreID, BumpFeeRequest{TxID: coreBumpTxid, NewFeeRate: 10})
	require.NoError(t, err)
	assert.True(t, preview.HasChild)
	assert.False(t, preview.CanReplace)
}

func TestCoreBackendPreviewCancelOfATxTheNodeDropped(t *testing.T) {
	backend, _, coreID := droppedBumpFixture(t)

	preview, err := backend.PreviewCancel(t.Context(), coreID, coreBumpTxid)
	require.NoError(t, err)
	require.NotNil(t, preview.Plan, preview.Reason)
	assert.Equal(t, int64(200_000)-preview.Plan.FeeSats, preview.Plan.RecoveredSats)
	assert.Greater(t, preview.Plan.FeeSats, int64(150), "the cancel outpays the dropped tx")
}

func TestCoreBackendPreviewBumpFeeOfATxInABlock(t *testing.T) {
	backend, fake, coreID := droppedBumpFixture(t)
	fake.handle("gettransaction", func(bitcoindCall) (any, string) {
		return map[string]any{"txid": coreBumpTxid, "fee": -0.0000015, "confirmations": 2, "details": []any{}, "decoded": map[string]any{"txid": coreBumpTxid}}, ""
	})

	_, err := backend.PreviewBumpFee(t.Context(), coreID, BumpFeeRequest{TxID: coreBumpTxid})
	require.Equal(t, connect.CodeFailedPrecondition, connect.CodeOf(err))
	require.ErrorContains(t, err, "is not in the mempool")
}

func TestCoreBackendPreviewCpfpOfATxTheNodeDropped(t *testing.T) {
	backend, fake, coreID := droppedBumpFixture(t)
	// Core lists no output of a tx in no mempool.
	fake.handle("listunspent", func(bitcoindCall) (any, string) { return []map[string]any{}, "" })

	_, err := backend.PreviewCpfp(t.Context(), coreID, CpfpRequest{ParentTxID: coreBumpTxid, AnyVout: true})
	require.Equal(t, connect.CodeFailedPrecondition, connect.CodeOf(err))
	var ce *connect.Error
	require.True(t, errors.As(err, &ce))
	assert.Equal(t, "the node dropped "+coreBumpTxid+" from its mempool, so no child can spend it. Send it again first", ce.Message())
}

func TestCoreBackendPreviewCpfpOfAMempoolTxWithNoWalletOutput(t *testing.T) {
	backend, fake, coreID := droppedBumpFixture(t)
	fake.handle("listunspent", func(bitcoindCall) (any, string) { return []map[string]any{}, "" })
	fake.handle("getmempoolentry", func(bitcoindCall) (any, string) {
		return map[string]any{"vsize": 150, "fees": map[string]any{"base": 0.0000015}, "descendantcount": 1}, ""
	})

	_, err := backend.PreviewCpfp(t.Context(), coreID, CpfpRequest{ParentTxID: coreBumpTxid, AnyVout: true})
	require.ErrorContains(t, err, "this wallet owns no unconfirmed output of "+coreBumpTxid)
}
