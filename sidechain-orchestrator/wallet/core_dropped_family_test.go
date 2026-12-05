package wallet

import (
	"bytes"
	"encoding/hex"
	"encoding/json"
	"testing"

	"github.com/btcsuite/btcd/chaincfg"
	"github.com/btcsuite/btcd/wire"
	"github.com/samber/lo"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

const (
	coreDroppedChildTxid      = "66666666666666666666666666666666666666666666666666666666666666dd"
	coreDroppedGrandchildTxid = "55555555555555555555555555555555555555555555555555555555555555ee"
)

// droppedFamilyFixture is the dropped bump fixture with a child that spends
// the change of the dropped tx, and a grandchild that spends the child. The
// node holds none of them in its mempool.
func droppedFamilyFixture(t *testing.T) (*CoreBackend, *fakeBitcoind, string) {
	t.Helper()
	otherAddr := p2wpkhAddr(t, fixedKey(0x55), &chaincfg.RegressionNetParams)
	childChangeAddr := p2wpkhAddr(t, fixedKey(0x44), &chaincfg.RegressionNetParams)
	child := map[string]any{
		"txid": coreDroppedChildTxid, "hex": "hex-child", "amount": -0.0005, "fee": -0.0000011, "confirmations": 0, "details": []any{},
		"decoded": map[string]any{
			"txid":  coreDroppedChildTxid,
			"vsize": 110,
			"vin":   []map[string]any{{"txid": coreBumpTxid, "vout": 1, "sequence": 4294967293}},
			"vout": []map[string]any{
				{"value": 0.0005, "n": 0, "scriptPubKey": map[string]any{"address": otherAddr}},
				{"value": 0.0004974, "n": 1, "scriptPubKey": map[string]any{"address": childChangeAddr}},
			},
		},
	}
	grandchild := map[string]any{
		"txid": coreDroppedGrandchildTxid, "hex": "hex-grandchild", "amount": -0.0001, "fee": -0.000001, "confirmations": 0, "details": []any{},
		"decoded": map[string]any{
			"txid": coreDroppedGrandchildTxid,
			"vin":  []map[string]any{{"txid": coreDroppedChildTxid, "vout": 1, "sequence": 4294967293}},
		},
	}
	backend, fake, coreID := droppedBumpFixture(t, child, grandchild)
	walletTx := fake.handlerFor("gettransaction")
	fake.handle("gettransaction", func(c bitcoindCall) (any, string) {
		tx, msg := walletTx(c)
		if m, ok := tx.(map[string]any); ok && m["txid"] == coreBumpTxid {
			m["hex"] = "hex-parent"
		}
		return tx, msg
	})
	fake.handle("getmempoolentry", func(bitcoindCall) (any, string) {
		return &rpcError{Code: coreTxNotFound, Message: "Transaction not in mempool"}, ""
	})
	fake.handle("getaddressinfo", func(c bitcoindCall) (any, string) {
		address := mustString(t, c.Params[0])
		mine := address != otherAddr && address != p2wpkhAddr(t, fixedKey(0x88), &chaincfg.RegressionNetParams)
		return map[string]any{"address": address, "ismine": mine, "ischange": mine}, ""
	})
	fake.handle("sendrawtransaction", func(c bitcoindCall) (any, string) { return mustString(t, c.Params[0]), "" })
	return backend, fake, coreID
}

// sentAndCalled lists the calls to methods in the order the node got them.
func sentAndCalled(fake *fakeBitcoind, methods ...string) []string {
	fake.mu.Lock()
	defer fake.mu.Unlock()
	var out []string
	for _, c := range fake.calls {
		if !lo.Contains(methods, c.Method) {
			continue
		}
		if c.Method == "sendrawtransaction" {
			var rawHex string
			_ = json.Unmarshal(c.Params[0], &rawHex)
			out = append(out, "send "+rawHex)
			continue
		}
		out = append(out, c.Method)
	}
	return out
}

func TestCoreBackendSendAgainGivesTheDroppedParentsFirst(t *testing.T) {
	backend, fake, coreID := droppedFamilyFixture(t)

	require.NoError(t, backend.SendAgain(t.Context(), coreID, coreDroppedGrandchildTxid))

	assert.Equal(t, []string{"send hex-parent", "send hex-child", "send hex-grandchild"}, sentAndCalled(fake, "sendrawtransaction"))
}

func TestCoreBackendSendAgainNamesTheParentTheNodeRefused(t *testing.T) {
	backend, fake, coreID := droppedFamilyFixture(t)
	fake.handle("sendrawtransaction", func(bitcoindCall) (any, string) {
		return &rpcError{Code: -26, Message: "min relay fee not met"}, ""
	})

	err := backend.SendAgain(t.Context(), coreID, coreDroppedChildTxid)
	require.EqualError(t, err, "send the parent "+coreBumpTxid+" again: failed_precondition: could not send it again: min relay fee not met")
	assert.Len(t, fake.callsFor("sendrawtransaction"), 1, "the child waits for its parent")
}

func TestCoreBackendSendAgainSkipsAParentTheNodeHolds(t *testing.T) {
	backend, fake, coreID := droppedFamilyFixture(t)
	fake.handle("gettxout", func(c bitcoindCall) (any, string) {
		return map[string]any{"value": 0.0009985}, ""
	})

	require.NoError(t, backend.SendAgain(t.Context(), coreID, coreDroppedChildTxid))

	assert.Equal(t, []string{"send hex-child"}, sentAndCalled(fake, "sendrawtransaction"))
}

func TestCoreBackendBumpFeeOfADroppedChildGivesItsParentFirst(t *testing.T) {
	backend, fake, coreID := droppedFamilyFixture(t)
	fake.handle("bumpfee", func(bitcoindCall) (any, string) {
		return map[string]any{"txid": "replacement", "origfee": 0.0000011, "fee": 0.0000055}, ""
	})

	fake.handle("listsinceblock", func(bitcoindCall) (any, string) {
		return map[string]any{"transactions": []map[string]any{
			{"txid": coreBumpTxid, "category": "send", "amount": -0.001, "confirmations": 0},
			{"txid": coreDroppedChildTxid, "category": "send", "amount": -0.0005, "confirmations": 0},
		}}, ""
	})
	result, err := backend.BumpFee(t.Context(), coreID, BumpFeeRequest{TxID: coreDroppedChildTxid, NewFeeRate: 5})
	require.NoError(t, err)
	assert.Equal(t, "replacement", result.NewTxID)
	assert.Equal(t, []string{"send hex-parent", "bumpfee"}, sentAndCalled(fake, "sendrawtransaction", "bumpfee"))
}

func TestCoreBackendPreviewCancelOfADroppedTxListsItsDroppedDescendants(t *testing.T) {
	backend, fake, coreID := droppedFamilyFixture(t)

	preview, err := backend.PreviewCancel(t.Context(), coreID, coreBumpTxid)
	require.NoError(t, err)
	require.NotNil(t, preview.Plan, preview.Reason)
	assert.Equal(t, []CancelledTx{
		{TxID: coreDroppedChildTxid, InWallet: true, NetSats: -50_110},
		{TxID: coreDroppedGrandchildTxid, InWallet: true, NetSats: -10_100},
	}, preview.Plan.AlsoCancels)
	assert.Empty(t, fake.callsFor("getmempooldescendants"), "the mempool holds none of them")
}

func TestCoreBackendCancelOfADroppedChildGivesItsParentFirst(t *testing.T) {
	backend, fake, coreID := droppedFamilyFixture(t)
	fake.handle("listsinceblock", func(bitcoindCall) (any, string) {
		return map[string]any{"transactions": []map[string]any{
			{"txid": coreBumpTxid, "category": "send", "amount": -0.001, "confirmations": 0},
			{"txid": coreDroppedChildTxid, "category": "send", "amount": -0.0005, "confirmations": 0},
		}}, ""
	})
	fake.handle("listunspent", func(bitcoindCall) (any, string) { return []map[string]any{}, "" })
	fake.handle("getrawchangeaddress", func(bitcoindCall) (any, string) {
		return p2wpkhAddr(t, fixedKey(0x33), &chaincfg.RegressionNetParams), ""
	})
	var signedHex string
	fake.handle("signrawtransactionwithwallet", func(c bitcoindCall) (any, string) {
		signedHex = mustString(t, c.Params[0])
		return map[string]any{"hex": signedHex, "complete": true}, ""
	})

	preview, err := backend.PreviewCancel(t.Context(), coreID, coreDroppedChildTxid)
	require.NoError(t, err)
	require.NotNil(t, preview.Plan, preview.Reason)
	require.Len(t, preview.Plan.Inputs, 1)
	assert.Equal(t, int64(99_850), preview.Plan.Inputs[0].AmountSats, "the change of the dropped parent, read from the wallet")

	_, err = backend.CancelTransaction(t.Context(), coreID, coreDroppedChildTxid, preview.Plan.FeeSats)
	require.NoError(t, err)
	sent := sentAndCalled(fake, "sendrawtransaction")
	require.Len(t, sent, 2)
	assert.Equal(t, "send hex-parent", sent[0], "the parent goes to the node before the cancel that spends its output")

	raw, err := hex.DecodeString(signedHex)
	require.NoError(t, err)
	var tx wire.MsgTx
	require.NoError(t, tx.Deserialize(bytes.NewReader(raw)))
	require.Len(t, tx.TxIn, 1)
	assert.Equal(t, coreBumpTxid, tx.TxIn[0].PreviousOutPoint.Hash.String())
	assert.Equal(t, uint32(1), tx.TxIn[0].PreviousOutPoint.Index)
}
