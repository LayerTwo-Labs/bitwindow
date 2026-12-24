package wallet

import (
	"context"
	"encoding/json"
	"fmt"
	"sync"
	"testing"

	"github.com/btcsuite/btcd/chaincfg"
	"github.com/stretchr/testify/require"
)

// lockingCore serves listunspent as Core does: a locked coin leaves the list.
func lockingCore(t *testing.T, fake *fakeBitcoind, utxos []map[string]any) {
	t.Helper()
	var mu sync.Mutex
	locked := map[string]bool{}
	fake.handle("lockunspent", func(c bitcoindCall) (any, string) {
		var unlock bool
		require.NoError(t, json.Unmarshal(c.Params[0], &unlock))
		var outputs []RawInput
		require.NoError(t, json.Unmarshal(c.Params[1], &outputs))
		mu.Lock()
		defer mu.Unlock()
		for _, o := range outputs {
			locked[fmt.Sprintf("%s:%d", o.TxID, o.Vout)] = !unlock
		}
		return true, ""
	})
	fake.handle("listunspent", func(bitcoindCall) (any, string) {
		mu.Lock()
		defer mu.Unlock()
		var listed []map[string]any
		for _, u := range utxos {
			if !locked[fmt.Sprintf("%s:%v", u["txid"], u["vout"])] {
				listed = append(listed, u)
			}
		}
		return listed, ""
	})
}

func TestRouterShortfallNamesTheHeldAndThePendingCoins(t *testing.T) {
	backend, fake, coreID := newCoreBackendFixture(t)
	fake.stubEnsureFlow()
	net := &chaincfg.RegressionNetParams
	_, utxos := fundedCoreTx(t, 4, net)
	utxos[3]["safe"] = false
	lockingCore(t, fake, utxos)
	backend.svc.SetDraftCoins([]Outpoint{{TxID: utxos[1]["txid"].(string), Vout: 1}})
	require.NoError(t, backend.svc.SetHeldCoins([]Outpoint{{TxID: utxos[2]["txid"].(string), Vout: 1}}))
	fake.handle("createrawtransaction", func(bitcoindCall) (any, string) { return "deadbeef", "" })
	fake.handle("fundrawtransaction", func(bitcoindCall) (any, string) {
		return &rpcError{Code: -4, Message: "Insufficient funds"}, ""
	})
	fake.handle("sendtoaddress", func(bitcoindCall) (any, string) {
		return &rpcError{Code: -6, Message: "Insufficient funds"}, ""
	})
	fake.handle("walletcreatefundedpsbt", func(bitcoindCall) (any, string) {
		return &rpcError{Code: -4, Message: "Insufficient funds"}, ""
	})
	router := NewBackendRouter(backend.svc, backend, nil)
	engine := NewWalletEngine(backend.svc, router, StaticParams(net), backend.log)
	req := SendRequest{
		DestinationsSats: map[string]int64{p2wpkhAddr(t, fixedKey(0x88), net): 15_000},
		FeeRateSatPerVB:  2,
	}
	want := InsufficientFundsError{HaveSats: 5_000, HeldSats: 10_000, PendingSats: 5_000}
	text := "not enough coins. The send and its fee cost more than the 5000 sats that the wallet can spend. " +
		"Saved transactions and frozen coins hold 10000 sats. 5000 sats wait for 1 confirmation."

	_, err := router.PreviewSend(context.Background(), coreID, req)
	requireInsufficientFunds(t, err, want, text)

	_, err = router.Send(context.Background(), coreID, SendRequest{DestinationsSats: req.DestinationsSats})
	requireInsufficientFunds(t, err, want, text)

	_, err = engine.CreatePSBT(context.Background(), coreID, req)
	requireInsufficientFunds(t, err, want, text)
}

func TestRouterShortfallOfSelectedCoinsStaysAsItIs(t *testing.T) {
	backend, fake, coreID := newCoreBackendFixture(t)
	fake.stubEnsureFlow()
	net := &chaincfg.RegressionNetParams
	_, utxos := fundedCoreTx(t, 3, net)
	utxos[2]["safe"] = false
	lockingCore(t, fake, utxos)
	fake.handle("createrawtransaction", func(bitcoindCall) (any, string) { return "deadbeef", "" })
	fake.handle("fundrawtransaction", func(bitcoindCall) (any, string) {
		return &rpcError{Code: -4, Message: "Insufficient funds"}, ""
	})
	router := NewBackendRouter(backend.svc, backend, nil)

	_, err := router.PreviewSend(context.Background(), coreID, SendRequest{
		DestinationsSats: map[string]int64{p2wpkhAddr(t, fixedKey(0x88), net): 9_000},
		FeeRateSatPerVB:  2,
		RequiredInputs:   []RequiredInput{{TxID: utxos[0]["txid"].(string), Vout: 1, AmountSats: 5_000}},
	})

	requireInsufficientFunds(t, err, InsufficientFundsError{HaveSats: 5_000, SelectedCoins: true},
		"not enough coins. The send and its fee cost more than the 5000 sats that the selected coins hold.")
}

func TestRouterShortfallWithNothingHeldKeepsItsText(t *testing.T) {
	backend, fake, coreID := newCoreBackendFixture(t)
	fake.stubEnsureFlow()
	net := &chaincfg.RegressionNetParams
	_, utxos := fundedCoreTx(t, 2, net)
	lockingCore(t, fake, utxos)
	fake.handle("sendtoaddress", func(bitcoindCall) (any, string) {
		return &rpcError{Code: -6, Message: "Insufficient funds"}, ""
	})
	router := NewBackendRouter(backend.svc, backend, nil)

	_, err := router.Send(context.Background(), coreID, SendRequest{
		DestinationsSats: map[string]int64{p2wpkhAddr(t, fixedKey(0x88), net): 50_000},
	})

	requireInsufficientFunds(t, err, InsufficientFundsError{HaveSats: 10_000},
		"not enough coins. The send and its fee cost more than the 10000 sats that the wallet can spend.")
}

type listOnlyBackend struct {
	Backend
	utxos []UTXO
}

func (b listOnlyBackend) ListUnspent(context.Context, string) ([]UTXO, error) { return b.utxos, nil }

func TestExplainShortfallCountsWatchOnlyCoinsAndSkipsPinnedOnes(t *testing.T) {
	svc := newTestService(t)
	held := UTXO{TxID: "aa", Vout: 0, Amount: 0.0001, Solvable: true, Safe: true}
	pinned := UTXO{TxID: "bb", Vout: 1, Amount: 0.0002, Spendable: true, Solvable: true, Safe: true}
	pending := UTXO{TxID: "cc", Vout: 2, Amount: 0.0004, Solvable: true}
	foreign := UTXO{TxID: "dd", Vout: 3, Amount: 0.0008}
	require.NoError(t, svc.SetHeldCoins([]Outpoint{{TxID: "aa"}, {TxID: "bb", Vout: 1}}))
	backend := listOnlyBackend{utxos: []UTXO{held, pinned, pending, foreign}}

	err := svc.ExplainShortfall(context.Background(), backend, "w",
		[]RequiredInput{{TxID: "bb", Vout: 1, AmountSats: 20_000}}, NewInsufficientFundsError(90_000, 20_000))

	requireInsufficientFunds(t, err, InsufficientFundsError{NeedSats: 90_000, HaveSats: 20_000, HeldSats: 10_000, PendingSats: 40_000},
		"not enough coins. The send costs 90000 sats, and the wallet can spend 20000 sats. "+
			"Saved transactions and frozen coins hold 10000 sats. 40000 sats wait for 1 confirmation.")
}
