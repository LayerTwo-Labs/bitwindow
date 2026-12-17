package wallet

import (
	"bytes"
	"context"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"net"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"slices"
	"strconv"
	"strings"
	"sync"
	"sync/atomic"
	"testing"
	"time"

	"connectrpc.com/connect/v2"
	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/wallet/bip47"
	"github.com/btcsuite/btcd/btcutil"
	"github.com/btcsuite/btcd/chaincfg"
	"github.com/btcsuite/btcd/chaincfg/chainhash"
	"github.com/btcsuite/btcd/txscript"
	"github.com/btcsuite/btcd/wire"
	"github.com/rs/zerolog"
	"github.com/samber/lo"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

// fakeBitcoind is an httptest JSON-RPC server standing in for bitcoind. It
// records every call (method, wallet path, raw params) and answers from
// per-method handlers, exercising the real CoreRPCClient wire path.
type fakeBitcoind struct {
	srv *httptest.Server

	mu       sync.Mutex
	calls    []bitcoindCall
	handlers map[string]func(c bitcoindCall) (any, string)
}

type bitcoindCall struct {
	Wallet string
	Method string
	Params []json.RawMessage
}

func newFakeBitcoind(t *testing.T) *fakeBitcoind {
	t.Helper()
	f := &fakeBitcoind{handlers: map[string]func(bitcoindCall) (any, string){}}
	f.srv = httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		var req struct {
			Method string            `json:"method"`
			Params []json.RawMessage `json:"params"`
		}
		if err := json.NewDecoder(r.Body).Decode(&req); err != nil {
			http.Error(w, err.Error(), http.StatusBadRequest)
			return
		}
		call := bitcoindCall{
			Wallet: strings.TrimPrefix(r.URL.Path, "/wallet/"),
			Method: req.Method,
			Params: req.Params,
		}
		if call.Wallet == "/" || r.URL.Path == "/" {
			call.Wallet = ""
		}

		f.mu.Lock()
		f.calls = append(f.calls, call)
		handler := f.handlers[req.Method]
		f.mu.Unlock()

		if handler == nil {
			t.Errorf("fake bitcoind: unhandled method %q", req.Method)
			_ = json.NewEncoder(w).Encode(map[string]any{"error": map[string]any{"code": -32601, "message": "unhandled"}})
			return
		}
		result, rpcErrMsg := handler(call)
		if rpcErrMsg != "" {
			_ = json.NewEncoder(w).Encode(map[string]any{"error": map[string]any{"code": -1, "message": rpcErrMsg}})
			return
		}
		if rpcErr, ok := result.(*rpcError); ok {
			if err := json.NewEncoder(w).Encode(rpcResponse{Error: rpcErr}); err != nil {
				t.Errorf("write Core reply: %v", err)
			}
			return
		}
		_ = json.NewEncoder(w).Encode(map[string]any{"result": result})
	}))
	t.Cleanup(f.srv.Close)
	// A parent with no unconfirmed ancestors, on a node with no fee history.
	f.handle("getmempoolancestors", func(bitcoindCall) (any, string) { return map[string]any{}, "" })
	f.handle("estimatesmartfee", func(bitcoindCall) (any, string) {
		return map[string]any{"errors": []string{"Insufficient data or no feerate found"}, "blocks": 0}, ""
	})
	return f
}

func (f *fakeBitcoind) handle(method string, fn func(bitcoindCall) (any, string)) {
	f.mu.Lock()
	defer f.mu.Unlock()
	f.handlers[method] = fn
}

// handlerFor returns the handler a method holds, so a test can wrap it.
func (f *fakeBitcoind) handlerFor(method string) func(bitcoindCall) (any, string) {
	f.mu.Lock()
	defer f.mu.Unlock()
	return f.handlers[method]
}

func (f *fakeBitcoind) callsFor(method string) []bitcoindCall {
	f.mu.Lock()
	defer f.mu.Unlock()
	var out []bitcoindCall
	for _, c := range f.calls {
		if c.Method == method {
			out = append(out, c)
		}
	}
	return out
}

func (f *fakeBitcoind) client(t *testing.T) *CoreRPCClient {
	t.Helper()
	host, portStr, err := net.SplitHostPort(strings.TrimPrefix(f.srv.URL, "http://"))
	require.NoError(t, err)
	port, err := strconv.Atoi(portStr)
	require.NoError(t, err)
	return NewCoreRPCClient(StaticCoreEndpoint(host, port, "user", "pass"))
}

// stubEnsureFlow installs the happy-path handlers for lazy wallet creation.
func (f *fakeBitcoind) stubEnsureFlow() {
	f.handle("listwallets", func(bitcoindCall) (any, string) { return []string{}, "" })
	f.handle("createwallet", func(bitcoindCall) (any, string) { return map[string]any{}, "" })
	f.handle("importdescriptors", func(c bitcoindCall) (any, string) {
		var descs []ImportDescriptor
		_ = json.Unmarshal(c.Params[0], &descs)
		results := make([]map[string]any, len(descs))
		for i := range results {
			results[i] = map[string]any{"success": true}
		}
		return results, ""
	})
	// Serving one receive address costs one getaddressinfo, for its path.
	f.handle("getaddressinfo", func(c bitcoindCall) (any, string) {
		var address string
		_ = json.Unmarshal(c.Params[0], &address)
		return map[string]any{
			"address":     address,
			"hdkeypath":   "m/84h/1h/0h/0/0",
			"ismine":      true,
			"parent_desc": "wpkh([d34db33f/84h/1h/0h]tpub.../0/*)#aaaaaaaa",
		}, ""
	})
}

// newCoreBackendFixture wires a real Service (enforcer + bitcoinCore
// wallets) to a CoreBackend talking to the fake bitcoind on regtest.
func newCoreBackendFixture(t *testing.T) (*CoreBackend, *fakeBitcoind, string) {
	t.Helper()
	svc := newTestService(t)
	_, err := svc.GenerateWallet("Enforcer", "", "", testSlots)
	require.NoError(t, err)
	core, err := svc.GenerateWallet("Core", "", "", testSlots)
	require.NoError(t, err)
	require.Equal(t, WalletTypeBitcoinCore, core.WalletType)

	fake := newFakeBitcoind(t)
	// A node answers nothing here for an output the mempool already spends. A
	// test of a confirmed parent replaces this.
	fake.handle("gettxout", func(bitcoindCall) (any, string) { return nil, "" })
	log := zerolog.New(zerolog.NewTestWriter(t))
	backend := NewCoreBackend(svc, fake.client(t), StaticParams(&chaincfg.RegressionNetParams), log)
	t.Cleanup(backend.bip47Imports.Wait)
	return backend, fake, core.ID
}

func TestCoreBackendEnsureCreatesDescriptorWallet(t *testing.T) {
	backend, fake, coreID := newCoreBackendFixture(t)
	fake.stubEnsureFlow()

	name, err := backend.Ensure(context.Background(), coreID)
	require.NoError(t, err)
	backend.bip47Imports.Wait()
	assert.Equal(t, "wallet_"+coreID[:8], name)

	creates := fake.callsFor("createwallet")
	require.Len(t, creates, 1)
	assert.Equal(t, name, mustString(t, creates[0].Params[0]))

	imports := fake.callsFor("importdescriptors")
	require.Len(t, imports, 2, "BIP84 pair + BIP47 notification descriptor")

	var singleSig []ImportDescriptor
	require.NoError(t, json.Unmarshal(imports[0].Params[0], &singleSig))
	require.Len(t, singleSig, 6, "BIP84 (segwit), BIP86 (taproot) and BIP44 (legacy) pairs")
	// Regtest coin type is 1; external chain /0/*, change chain /1/*.
	assert.Contains(t, singleSig[0].Desc, "wpkh([")
	assert.Contains(t, singleSig[0].Desc, "/84'/1'/0']")
	assert.Contains(t, singleSig[0].Desc, "/0/*")
	assert.False(t, singleSig[0].Internal)
	assert.Equal(t, []int{0, 999}, singleSig[0].Range)
	assert.Contains(t, singleSig[1].Desc, "/1/*")
	assert.True(t, singleSig[1].Internal)
	// BIP86 taproot pair, external + change.
	assert.Contains(t, singleSig[2].Desc, "tr([")
	assert.Contains(t, singleSig[2].Desc, "/86'/1'/0']")
	assert.Contains(t, singleSig[2].Desc, "/0/*")
	assert.False(t, singleSig[2].Internal)
	assert.Equal(t, []int{0, 999}, singleSig[2].Range)
	assert.Contains(t, singleSig[3].Desc, "tr([")
	assert.Contains(t, singleSig[3].Desc, "/1/*")
	assert.True(t, singleSig[3].Internal)
	// BIP44 legacy pair, external + change.
	assert.Contains(t, singleSig[4].Desc, "pkh([")
	assert.Contains(t, singleSig[4].Desc, "/44'/1'/0']")
	assert.Contains(t, singleSig[4].Desc, "/0/*")
	assert.Contains(t, singleSig[5].Desc, "/1/*")
	assert.True(t, singleSig[5].Internal)
	born := backend.svc.GetWalletByID(coreID)
	require.NotNil(t, born)
	for _, d := range singleSig {
		assert.Equal(t, float64(born.CreatedAt.Unix()), asFloat(t, d.Timestamp), "a new wallet scans from its birthday")
	}

	var notif []ImportDescriptor
	require.NoError(t, json.Unmarshal(imports[1].Params[0], &notif))
	require.Len(t, notif, 1)
	assert.True(t, strings.HasPrefix(notif[0].Desc, "pkh("), "bip47 notification key is P2PKH")
	assert.Contains(t, notif[0].Desc, "#", "descriptor carries a checksum")
	assert.Equal(t, float64(born.CreatedAt.Unix()), asFloat(t, notif[0].Timestamp),
		"a generated seed scans from its birthday, not genesis and not the tip")

	// Second Ensure hits the cache — no further RPC traffic.
	before := len(fake.callsFor("listwallets"))
	_, err = backend.Ensure(context.Background(), coreID)
	require.NoError(t, err)
	assert.Equal(t, before, len(fake.callsFor("listwallets")))
}

// A backend constructed without chain params (unrecognized network) must
// fail wallet creation with an error, not panic on the nil deref.
func TestCoreBackendEnsureNilNetworkFailsClosed(t *testing.T) {
	svc := newTestService(t)
	_, err := svc.GenerateWallet("Enforcer", "", "", testSlots)
	require.NoError(t, err)
	core, err := svc.GenerateWallet("Core", "", "", testSlots)
	require.NoError(t, err)

	fake := newFakeBitcoind(t)
	fake.stubEnsureFlow()
	log := zerolog.New(zerolog.NewTestWriter(t))
	backend := NewCoreBackend(svc, fake.client(t), nil, log)
	t.Cleanup(backend.bip47Imports.Wait)

	_, err = backend.Ensure(context.Background(), core.ID)
	require.ErrorContains(t, err, "no chain params")
}

func TestCoreBackendEnsureTransientBackoff(t *testing.T) {
	backend, fake, coreID := newCoreBackendFixture(t)
	fake.handle("listwallets", func(bitcoindCall) (any, string) {
		return nil, "-28: Verifying blocks"
	})
	ctx := context.Background()

	_, err := backend.Ensure(ctx, coreID)
	require.ErrorContains(t, err, "Verifying blocks")
	require.Len(t, fake.callsFor("listwallets"), 1)

	// Within the backoff window the cached error returns without new RPCs.
	_, err = backend.Ensure(ctx, coreID)
	require.ErrorContains(t, err, "Verifying blocks")
	assert.Len(t, fake.callsFor("listwallets"), 1)
}

// A failed BIP47 notification import doesn't break wallet loading, but the
// wallet must not be cached as fully provisioned: later calls retry it.
// notificationImports counts the imports of the BIP47 notification key, which
// is the only single descriptor import that carries a bare pkh().
func notificationImports(t *testing.T, fake *fakeBitcoind) int {
	t.Helper()
	n := 0
	for _, call := range fake.callsFor("importdescriptors") {
		var descs []ImportDescriptor
		require.NoError(t, json.Unmarshal(call.Params[0], &descs))
		if len(descs) == 1 && strings.HasPrefix(descs[0].Desc, "pkh(") {
			n++
		}
	}
	return n
}

// A landed import is what stops the next one, and the wallet file records it.
// A re-import of a restored seed rescans from genesis, which costs hours.
func TestCoreBackendImportsBip47NotificationKeyOnce(t *testing.T) {
	backend, fake, coreID := newCoreBackendFixture(t)
	fake.stubEnsureFlow()
	ctx := context.Background()

	_, err := backend.Ensure(ctx, coreID)
	require.NoError(t, err)
	backend.bip47Imports.Wait()
	require.Equal(t, 1, notificationImports(t, fake))
	require.True(t, backend.svc.GetWalletByID(coreID).Bip47NotificationImported[chaincfg.RegressionNetParams.Name])

	_, err = backend.walletName(ctx, coreID)
	require.NoError(t, err)
	_, err = backend.walletName(ctx, coreID)
	require.NoError(t, err)
	backend.bip47Imports.Wait()
	assert.Equal(t, 1, notificationImports(t, fake))
}

// A restored seed can hold notification history, so its notification key
// imports at timestamp 0 and scans from genesis; a generated seed does not.
func TestCoreBackendImportedSeedBip47NotificationScansGenesis(t *testing.T) {
	const mnemonic = "abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about"
	svc := newTestService(t)
	_, err := svc.GenerateWallet("Enforcer", "", "", testSlots)
	require.NoError(t, err)
	core, err := svc.GenerateWallet("Core", mnemonic, "", testSlots)
	require.NoError(t, err)
	require.True(t, core.Imported)

	fake := newFakeBitcoind(t)
	fake.stubEnsureFlow()
	backend := NewCoreBackend(
		svc, fake.client(t),
		StaticParams(&chaincfg.RegressionNetParams),
		zerolog.New(zerolog.NewTestWriter(t)),
	)
	t.Cleanup(backend.bip47Imports.Wait)

	_, err = backend.Ensure(context.Background(), core.ID)
	require.NoError(t, err)
	backend.bip47Imports.Wait()

	imports := fake.callsFor("importdescriptors")
	require.Len(t, imports, 2, "BIP84 pair + BIP47 notification descriptor")
	var notif []ImportDescriptor
	require.NoError(t, json.Unmarshal(imports[1].Params[0], &notif))
	require.Len(t, notif, 1)
	require.True(t, strings.HasPrefix(notif[0].Desc, "pkh("), "bip47 notification key is P2PKH")
	assert.Equal(t, float64(0), asFloat(t, notif[0].Timestamp), "a restored seed scans from genesis")
}

// A network switch points Core at another datadir, where the new wallet holds
// no notification key. The record in wallet.json must not speak for it.
func TestCoreBackendImportsBip47NotificationKeyPerNetwork(t *testing.T) {
	svc := newTestService(t)
	_, err := svc.GenerateWallet("Enforcer", "", "", testSlots)
	require.NoError(t, err)
	core, err := svc.GenerateWallet("Core", "", "", testSlots)
	require.NoError(t, err)

	fake := newFakeBitcoind(t)
	fake.stubEnsureFlow()
	params := &chaincfg.RegressionNetParams
	backend := NewCoreBackend(
		svc, fake.client(t),
		ParamsFunc(func() *chaincfg.Params { return params }),
		zerolog.New(zerolog.NewTestWriter(t)),
	)
	t.Cleanup(backend.bip47Imports.Wait)
	ctx := context.Background()

	_, err = backend.Ensure(ctx, core.ID)
	require.NoError(t, err)
	backend.bip47Imports.Wait()
	require.Equal(t, 1, notificationImports(t, fake))
	require.True(t, svc.GetWalletByID(core.ID).Bip47NotificationImported[chaincfg.RegressionNetParams.Name])

	params = &chaincfg.SigNetParams
	backend.ResetNetworkState()
	_, err = backend.Ensure(ctx, core.ID)
	require.NoError(t, err)
	backend.bip47Imports.Wait()
	assert.Equal(t, 2, notificationImports(t, fake))
	assert.True(t, svc.GetWalletByID(core.ID).Bip47NotificationImported[chaincfg.SigNetParams.Name])
}

// A wallet file restored onto a fresh Core datadir names an import that this
// Core never took, so Core has the last word.
func TestCoreBackendImportsBip47NotificationKeyCoreLacksIt(t *testing.T) {
	backend, fake, coreID := newCoreBackendFixture(t)
	fake.stubEnsureFlow()
	ctx := context.Background()

	_, err := backend.Ensure(ctx, coreID)
	require.NoError(t, err)
	backend.bip47Imports.Wait()
	require.Equal(t, 1, notificationImports(t, fake))

	// A fresh Core datadir: the wallet exists, and owns none of its addresses.
	fake.handle("getaddressinfo", func(c bitcoindCall) (any, string) {
		var address string
		_ = json.Unmarshal(c.Params[0], &address)
		return map[string]any{"address": address, "hdkeypath": "m/84'/1'/0'/0/0", "ismine": false}, ""
	})
	backend.ResetNetworkState()
	_, err = backend.Ensure(ctx, coreID)
	require.NoError(t, err)
	backend.bip47Imports.Wait()
	assert.Equal(t, 2, notificationImports(t, fake))
}

// Core keeps the descriptor when the import's rescan fails, so it answers
// ismine for an address whose history it never read. Only a repeat import
// reads that history, so the failed import must not count as landed.
func TestCoreBackendRetriesBip47ImportCoreAlreadyOwns(t *testing.T) {
	backend, fake, coreID := newCoreBackendFixture(t)
	fake.stubEnsureFlow()

	var mu sync.Mutex
	failNotif := true
	fake.handle("importdescriptors", func(c bitcoindCall) (any, string) {
		var descs []ImportDescriptor
		_ = json.Unmarshal(c.Params[0], &descs)
		mu.Lock()
		fail := failNotif && len(descs) == 1 && strings.HasPrefix(descs[0].Desc, "pkh(")
		mu.Unlock()
		results := make([]map[string]any, len(descs))
		for i := range results {
			results[i] = map[string]any{"success": !fail}
			if fail {
				results[i]["error"] = map[string]any{"code": -1, "message": "rescan timed out"}
			}
		}
		return results, ""
	})
	ctx := context.Background()

	_, err := backend.Ensure(ctx, coreID)
	require.NoError(t, err)
	backend.bip47Imports.Wait()
	require.Equal(t, 1, notificationImports(t, fake))
	require.False(t, backend.svc.GetWalletByID(coreID).Bip47NotificationImported[chaincfg.RegressionNetParams.Name])

	mu.Lock()
	failNotif = false
	mu.Unlock()
	backend.mu.Lock()
	backend.bip47NotifRetry[coreID] = time.Time{} // backoff elapsed
	backend.mu.Unlock()

	_, err = backend.walletName(ctx, coreID)
	require.NoError(t, err)
	backend.bip47Imports.Wait()
	assert.Equal(t, 2, notificationImports(t, fake))
	assert.True(t, backend.svc.GetWalletByID(coreID).Bip47NotificationImported[chaincfg.RegressionNetParams.Name])
}

func TestCoreBackendRetriesFailedBip47NotificationImport(t *testing.T) {
	backend, fake, coreID := newCoreBackendFixture(t)
	fake.stubEnsureFlow()

	var mu sync.Mutex
	failNotif := true
	fake.handle("importdescriptors", func(c bitcoindCall) (any, string) {
		var descs []ImportDescriptor
		_ = json.Unmarshal(c.Params[0], &descs)
		mu.Lock()
		fail := failNotif && len(descs) == 1 && strings.HasPrefix(descs[0].Desc, "pkh(")
		mu.Unlock()
		results := make([]map[string]any, len(descs))
		for i := range results {
			results[i] = map[string]any{"success": !fail}
			if fail {
				results[i]["error"] = map[string]any{"code": -1, "message": "rescan timed out"}
			}
		}
		return results, ""
	})
	ctx := context.Background()

	_, err := backend.Ensure(ctx, coreID)
	require.NoError(t, err)
	backend.bip47Imports.Wait()
	require.Len(t, fake.callsFor("importdescriptors"), 2)

	// Within the backoff window the failed import isn't hammered.
	_, err = backend.Ensure(ctx, coreID)
	require.NoError(t, err)
	backend.bip47Imports.Wait()
	assert.Len(t, fake.callsFor("importdescriptors"), 2)

	mu.Lock()
	failNotif = false
	mu.Unlock()
	backend.mu.Lock()
	backend.bip47NotifRetry[coreID] = time.Time{} // backoff elapsed
	backend.mu.Unlock()

	// Once the backoff elapses the notification descriptor is imported again.
	_, err = backend.walletName(ctx, coreID)
	require.NoError(t, err)
	backend.bip47Imports.Wait()
	imports := fake.callsFor("importdescriptors")
	require.Len(t, imports, 3)
	var notif []ImportDescriptor
	require.NoError(t, json.Unmarshal(imports[2].Params[0], &notif))
	require.Len(t, notif, 1)
	assert.True(t, strings.HasPrefix(notif[0].Desc, "pkh("))

	// Now that it succeeded, no further imports.
	_, err = backend.Ensure(ctx, coreID)
	require.NoError(t, err)
	backend.bip47Imports.Wait()
	assert.Len(t, fake.callsFor("importdescriptors"), 3)
	assert.Empty(t, backend.bip47NotifRetry)
}

func TestCoreBackendSendSimple(t *testing.T) {
	backend, fake, coreID := newCoreBackendFixture(t)
	fake.stubEnsureFlow()
	fake.handle("sendtoaddress", func(bitcoindCall) (any, string) { return "txid-single", "" })
	fake.handle("sendmany", func(bitcoindCall) (any, string) { return "txid-many", "" })
	ctx := context.Background()

	txid, err := backend.Send(ctx, coreID, SendRequest{
		DestinationsSats:      map[string]int64{"bcrt1qdest": 25_000},
		SubtractFeeFromAmount: true,
	})
	require.NoError(t, err)
	assert.Equal(t, "txid-single", txid)

	sends := fake.callsFor("sendtoaddress")
	require.Len(t, sends, 1)
	assert.Equal(t, "bcrt1qdest", mustString(t, sends[0].Params[0]))
	var amount float64
	require.NoError(t, json.Unmarshal(sends[0].Params[1], &amount))
	assert.Equal(t, 0.00025, amount)
	var subtract bool
	require.NoError(t, json.Unmarshal(sends[0].Params[4], &subtract))
	assert.True(t, subtract)

	txid, err = backend.Send(ctx, coreID, SendRequest{
		DestinationsSats: map[string]int64{"bcrt1qa": 1_000, "bcrt1qb": 2_000},
	})
	require.NoError(t, err)
	assert.Equal(t, "txid-many", txid)
	sends = fake.callsFor("sendmany")
	require.Len(t, sends, 1)
	require.Len(t, sends[0].Params, 2)
	var amounts map[string]float64
	require.NoError(t, json.Unmarshal(sends[0].Params[1], &amounts))
	assert.Equal(t, map[string]float64{"bcrt1qa": 0.00001, "bcrt1qb": 0.00002}, amounts)

	txid, err = backend.Send(ctx, coreID, SendRequest{
		DestinationsSats:      map[string]int64{"bcrt1qa": 1_000, "bcrt1qb": 2_000},
		SubtractFeeFromAmount: true,
	})
	require.NoError(t, err)
	assert.Equal(t, "txid-many", txid)
	sends = fake.callsFor("sendmany")
	require.Len(t, sends, 2)
	require.Len(t, sends[1].Params, 5)
	require.NoError(t, json.Unmarshal(sends[1].Params[1], &amounts))
	assert.Equal(t, map[string]float64{"bcrt1qa": 0.00001, "bcrt1qb": 0.00002}, amounts)
	var addresses []string
	require.NoError(t, json.Unmarshal(sends[1].Params[4], &addresses))
	assert.ElementsMatch(t, []string{"bcrt1qa", "bcrt1qb"}, addresses)
}

func TestCoreBackendSendFeeRatePath(t *testing.T) {
	backend, fake, coreID := newCoreBackendFixture(t)
	fake.stubEnsureFlow()

	const builtHex = "deadbeef00112233"
	fake.handle("createrawtransaction", func(bitcoindCall) (any, string) { return builtHex, "" })
	fake.handle("fundrawtransaction", func(c bitcoindCall) (any, string) {
		return map[string]any{"hex": mustString(t, c.Params[0]) + "ff", "fee": 0.00001, "changepos": 1}, ""
	})
	fake.handle("signrawtransactionwithwallet", func(c bitcoindCall) (any, string) {
		return map[string]any{"hex": mustString(t, c.Params[0]), "complete": true}, ""
	})
	fake.handle("sendrawtransaction", func(bitcoindCall) (any, string) { return "txid-funded", "" })

	net := &chaincfg.RegressionNetParams
	dest := p2wpkhAddr(t, fixedKey(0x77), net)

	txid, err := backend.Send(context.Background(), coreID, SendRequest{
		DestinationsSats: map[string]int64{dest: 30_000},
		FeeRateSatPerVB:  5,
		OpReturnHex:      "cafe",
	})
	require.NoError(t, err)
	assert.Equal(t, "txid-funded", txid)

	// Core builds the unsigned tx: destination + OP_RETURN, no inputs.
	creates := fake.callsFor("createrawtransaction")
	require.Len(t, creates, 1)
	var inputs []RawInput
	require.NoError(t, json.Unmarshal(creates[0].Params[0], &inputs))
	assert.Empty(t, inputs)
	var outputs []map[string]any
	require.NoError(t, json.Unmarshal(creates[0].Params[1], &outputs))
	require.Len(t, outputs, 2)
	assert.Equal(t, 0.0003, outputs[0][dest])
	assert.Equal(t, "cafe", outputs[1]["data"])

	// The built hex flows through fund → sign → broadcast.
	funds := fake.callsFor("fundrawtransaction")
	require.Len(t, funds, 1)
	assert.Equal(t, builtHex, mustString(t, funds[0].Params[0]))
	var opts map[string]any
	require.NoError(t, json.Unmarshal(funds[0].Params[1], &opts))
	assert.NotContains(t, opts, "add_inputs", "absent when Core selects inputs, like master")
	assert.NotContains(t, opts, "changePosition")
	assert.Equal(t, float64(5), opts["fee_rate"])

	signs := fake.callsFor("signrawtransactionwithwallet")
	require.Len(t, signs, 1)
	assert.Equal(t, builtHex+"ff", mustString(t, signs[0].Params[0]))
}

func TestCoreBackendSendFeeRateKeepsRawOutputsFirst(t *testing.T) {
	backend, fake, coreID := newCoreBackendFixture(t)
	fake.stubEnsureFlow()

	fake.handle("fundrawtransaction", func(c bitcoindCall) (any, string) {
		return map[string]any{"hex": mustString(t, c.Params[0]), "fee": 0.00001, "changepos": 1}, ""
	})
	fake.handle("signrawtransactionwithwallet", func(c bitcoindCall) (any, string) {
		return map[string]any{"hex": mustString(t, c.Params[0]), "complete": true}, ""
	})
	fake.handle("sendrawtransaction", func(bitcoindCall) (any, string) { return "txid-bid", "" })

	_, err := backend.Send(context.Background(), coreID, SendRequest{
		RawOutputs:      []TxOutSpec{{RawScriptHex: "6a0100", AmountSats: 0}},
		FeeRateSatPerVB: 5,
	})
	require.NoError(t, err)

	funds := fake.callsFor("fundrawtransaction")
	require.Len(t, funds, 1)
	var opts map[string]any
	require.NoError(t, json.Unmarshal(funds[0].Params[1], &opts))
	assert.Equal(t, float64(1), opts["changePosition"])
}

func TestCoreBackendSendFixedFeeSelectsInputsAndChange(t *testing.T) {
	backend, fake, coreID := newCoreBackendFixture(t)
	fake.stubEnsureFlow()

	net := &chaincfg.RegressionNetParams
	dest := p2wpkhAddr(t, fixedKey(0x88), net)
	change := p2wpkhAddr(t, fixedKey(0x99), net)

	fake.handle("listunspent", func(bitcoindCall) (any, string) {
		return []map[string]any{
			{"txid": strings.Repeat("11", 32), "vout": 0, "amount": 0.0002, "spendable": true, "safe": true},
			{"txid": strings.Repeat("22", 32), "vout": 1, "amount": 0.0004, "spendable": true, "safe": true},
			{"txid": strings.Repeat("33", 32), "vout": 0, "amount": 0.0009, "spendable": false},
		}, ""
	})
	fake.handle("getrawchangeaddress", func(bitcoindCall) (any, string) { return change, "" })
	const builtHex = "deadbeef00112233"
	fake.handle("createrawtransaction", func(bitcoindCall) (any, string) { return builtHex, "" })
	fake.handle("signrawtransactionwithwallet", func(c bitcoindCall) (any, string) {
		return map[string]any{"hex": mustString(t, c.Params[0]), "complete": true}, ""
	})
	fake.handle("sendrawtransaction", func(bitcoindCall) (any, string) { return "txid-fixed", "" })

	txid, err := backend.Send(context.Background(), coreID, SendRequest{
		DestinationsSats: map[string]int64{dest: 50_000},
		FixedFeeSats:     1_000,
	})
	require.NoError(t, err)
	assert.Equal(t, "txid-fixed", txid)

	// Fixed-fee path selects inputs itself and skips fundrawtransaction.
	assert.Empty(t, fake.callsFor("fundrawtransaction"))

	creates := fake.callsFor("createrawtransaction")
	require.Len(t, creates, 1)

	// Largest-first selection skips the unspendable 90k UTXO, picks 40k+20k.
	var inputs []RawInput
	require.NoError(t, json.Unmarshal(creates[0].Params[0], &inputs))
	require.Len(t, inputs, 2)
	assert.Equal(t, strings.Repeat("22", 32), inputs[0].TxID)
	assert.Equal(t, 1, inputs[0].Vout)
	assert.Equal(t, strings.Repeat("11", 32), inputs[1].TxID)

	// Outputs: destination 50k + change 60k-50k-1k = 9k.
	var outputs []map[string]any
	require.NoError(t, json.Unmarshal(creates[0].Params[1], &outputs))
	require.Len(t, outputs, 2)
	assert.Equal(t, 0.0005, outputs[0][dest])
	assert.Equal(t, 0.00009, outputs[1][change])

	signs := fake.callsFor("signrawtransactionwithwallet")
	require.Len(t, signs, 1)
	assert.Equal(t, builtHex, mustString(t, signs[0].Params[0]))
}

func TestCoreBackendSendFixedFeeFromTheAmount(t *testing.T) {
	net := &chaincfg.RegressionNetParams
	dest := p2wpkhAddr(t, fixedKey(0x88), net)
	change := p2wpkhAddr(t, fixedKey(0x99), net)

	newFixture := func(t *testing.T) (*CoreBackend, *fakeBitcoind, string) {
		backend, fake, coreID := newCoreBackendFixture(t)
		fake.stubEnsureFlow()
		fake.handle("listunspent", func(bitcoindCall) (any, string) {
			return []map[string]any{
				{"txid": strings.Repeat("11", 32), "vout": 0, "amount": 1.0, "spendable": true, "safe": true},
			}, ""
		})
		fake.handle("getrawchangeaddress", func(bitcoindCall) (any, string) { return change, "" })
		fake.handle("createrawtransaction", func(bitcoindCall) (any, string) { return "deadbeef", "" })
		fake.handle("signrawtransactionwithwallet", func(c bitcoindCall) (any, string) {
			return map[string]any{"hex": mustString(t, c.Params[0]), "complete": true}, ""
		})
		fake.handle("sendrawtransaction", func(bitcoindCall) (any, string) { return "txid-fixed", "" })
		return backend, fake, coreID
	}

	t.Run("the payment pays the fee", func(t *testing.T) {
		backend, fake, coreID := newFixture(t)

		txid, err := backend.Send(context.Background(), coreID, SendRequest{
			DestinationsSats:      map[string]int64{dest: 25_000_000},
			FixedFeeSats:          226,
			SubtractFeeFromAmount: true,
		})
		require.NoError(t, err)
		assert.Equal(t, "txid-fixed", txid)

		creates := fake.callsFor("createrawtransaction")
		require.Len(t, creates, 1)
		var outputs []map[string]any
		require.NoError(t, json.Unmarshal(creates[0].Params[1], &outputs))
		assert.Equal(t, []map[string]any{{dest: 0.24999774}, {change: 0.75}}, outputs)
	})

	t.Run("refuses a payment below dust", func(t *testing.T) {
		backend, fake, coreID := newFixture(t)

		_, err := backend.Send(context.Background(), coreID, SendRequest{
			DestinationsSats:      map[string]int64{dest: 1_000},
			FixedFeeSats:          900,
			SubtractFeeFromAmount: true,
		})
		require.Error(t, err)
		assert.Equal(t, connect.CodeInvalidArgument, connect.CodeOf(err))
		assert.Empty(t, fake.callsFor("createrawtransaction"))
	})

	t.Run("the named payment pays the fee", func(t *testing.T) {
		backend, fake, coreID := newFixture(t)
		other := p2wpkhAddr(t, fixedKey(0xEE), net)

		_, err := backend.Send(context.Background(), coreID, SendRequest{
			DestinationsSats:      map[string]int64{dest: 25_000_000, other: 10_000_000},
			FixedFeeSats:          226,
			SubtractFeeFromAmount: true,
			SubtractFeeFrom:       other,
		})
		require.NoError(t, err)

		creates := fake.callsFor("createrawtransaction")
		require.Len(t, creates, 1)
		var outputs []map[string]any
		require.NoError(t, json.Unmarshal(creates[0].Params[1], &outputs))
		assert.ElementsMatch(t, []map[string]any{{dest: 0.25}, {other: 0.09999774}, {change: 0.65}}, outputs)
	})

	t.Run("refuses a payer that is no destination", func(t *testing.T) {
		backend, fake, coreID := newFixture(t)

		_, err := backend.Send(context.Background(), coreID, SendRequest{
			DestinationsSats:      map[string]int64{dest: 50_000},
			FixedFeeSats:          226,
			SubtractFeeFromAmount: true,
			SubtractFeeFrom:       change,
		})
		require.Error(t, err)
		assert.Equal(t, connect.CodeInvalidArgument, connect.CodeOf(err))
		assert.Empty(t, fake.callsFor("createrawtransaction"))
	})

	t.Run("refuses more than one destination", func(t *testing.T) {
		backend, fake, coreID := newFixture(t)

		_, err := backend.Send(context.Background(), coreID, SendRequest{
			DestinationsSats:      map[string]int64{dest: 50_000, change: 50_000},
			FixedFeeSats:          226,
			SubtractFeeFromAmount: true,
		})
		require.Error(t, err)
		assert.Equal(t, connect.CodeInvalidArgument, connect.CodeOf(err))
		assert.Empty(t, fake.callsFor("createrawtransaction"))
	})
}

func TestCoreBackendSendFixedFeeResolvesRequiredInputValue(t *testing.T) {
	backend, fake, coreID := newCoreBackendFixture(t)
	fake.stubEnsureFlow()

	net := &chaincfg.RegressionNetParams
	dest := p2wpkhAddr(t, fixedKey(0xCC), net)
	change := p2wpkhAddr(t, fixedKey(0xDD), net)
	pinned := strings.Repeat("55", 32)

	fake.handle("listunspent", func(c bitcoindCall) (any, string) {
		// minconf 0 so a pinned unconfirmed output still resolves.
		var minConf int
		require.NoError(t, json.Unmarshal(c.Params[0], &minConf))
		assert.Equal(t, 0, minConf)
		return []map[string]any{
			{"txid": pinned, "vout": 2, "amount": 0.001, "spendable": true, "safe": true},
		}, ""
	})
	fake.handle("getrawchangeaddress", func(bitcoindCall) (any, string) { return change, "" })
	fake.handle("createrawtransaction", func(bitcoindCall) (any, string) { return "deadbeef", "" })
	fake.handle("signrawtransactionwithwallet", func(c bitcoindCall) (any, string) {
		return map[string]any{"hex": mustString(t, c.Params[0]), "complete": true}, ""
	})
	fake.handle("sendrawtransaction", func(bitcoindCall) (any, string) { return "txid-pinned", "" })

	// AmountSats left at zero, as callers that only know the outpoint send it.
	txid, err := backend.Send(context.Background(), coreID, SendRequest{
		DestinationsSats: map[string]int64{dest: 50_000},
		FixedFeeSats:     1_000,
		RequiredInputs:   []RequiredInput{{TxID: pinned, Vout: 2}},
	})
	require.NoError(t, err)
	assert.Equal(t, "txid-pinned", txid)

	creates := fake.callsFor("createrawtransaction")
	require.Len(t, creates, 1)
	var inputs []RawInput
	require.NoError(t, json.Unmarshal(creates[0].Params[0], &inputs))
	require.Len(t, inputs, 1)
	assert.Equal(t, pinned, inputs[0].TxID)
	assert.Equal(t, 2, inputs[0].Vout)

	// Change is 100k on-chain - 50k dest - 1k fee, not burned by the zero amount.
	var outputs []map[string]any
	require.NoError(t, json.Unmarshal(creates[0].Params[1], &outputs))
	require.Len(t, outputs, 2)
	assert.Equal(t, 0.0005, outputs[0][dest])
	assert.Equal(t, 0.00049, outputs[1][change])
}

func TestCoreBackendSendFixedFeeRejectsForeignRequiredInput(t *testing.T) {
	backend, fake, coreID := newCoreBackendFixture(t)
	fake.stubEnsureFlow()

	net := &chaincfg.RegressionNetParams
	dest := p2wpkhAddr(t, fixedKey(0xCC), net)
	foreign := strings.Repeat("66", 32)

	fake.handle("listunspent", func(bitcoindCall) (any, string) { return []map[string]any{}, "" })
	// Core's reply for an outpoint it does not know.
	fake.handle("getrawtransaction", func(bitcoindCall) (any, string) {
		return nil, "No such mempool or blockchain transaction"
	})

	_, err := backend.Send(context.Background(), coreID, SendRequest{
		DestinationsSats: map[string]int64{dest: 50_000},
		FixedFeeSats:     1_000,
		RequiredInputs:   []RequiredInput{{TxID: foreign, Vout: 0, AmountSats: 1_000_000}},
	})
	require.ErrorContains(t, err, "is not a wallet UTXO")
	assert.Empty(t, fake.callsFor("createrawtransaction"))
}

// A replacement pins the inputs of the transaction it replaces. That
// unconfirmed transaction already spends them, so listunspent does not carry
// them and the value has to come from the previous output.
func TestCoreBackendSendFixedFeeResolvesSpentRequiredInput(t *testing.T) {
	backend, fake, coreID := newCoreBackendFixture(t)
	fake.stubEnsureFlow()

	net := &chaincfg.RegressionNetParams
	dest := p2wpkhAddr(t, fixedKey(0xCC), net)
	prev := strings.Repeat("77", 32)

	fake.handle("listunspent", func(bitcoindCall) (any, string) { return []map[string]any{}, "" })
	fake.handle("getrawtransaction", func(bitcoindCall) (any, string) {
		return map[string]any{
			"txid": prev,
			"vout": []map[string]any{
				{"value": 0.001, "n": 0},
				{"value": 0.01, "n": 1},
			},
		}, ""
	})

	fake.handle("getrawchangeaddress", func(bitcoindCall) (any, string) {
		return p2wpkhAddr(t, fixedKey(0xDD), net), ""
	})
	fake.handle("createrawtransaction", func(bitcoindCall) (any, string) { return "deadbeef", "" })
	fake.handle("signrawtransactionwithwallet", func(c bitcoindCall) (any, string) {
		return map[string]any{"hex": mustString(t, c.Params[0]), "complete": true}, ""
	})
	fake.handle("sendrawtransaction", func(bitcoindCall) (any, string) { return "txid-replacement", "" })

	// No AmountSats: the caller does not know it, so Core must supply it.
	_, err := backend.Send(context.Background(), coreID, SendRequest{
		DestinationsSats: map[string]int64{dest: 50_000},
		FixedFeeSats:     1_000,
		RequiredInputs:   []RequiredInput{{TxID: prev, Vout: 1}},
	})
	require.NoError(t, err)

	created := fake.callsFor("createrawtransaction")
	require.Len(t, created, 1)
	// 1_000_000 in, 50_000 out, 1_000 fee -> 949_000 change.
	require.Contains(t, string(created[0].Params[1]), "0.00949")
}

func TestCoreBackendSendReplayProtect(t *testing.T) {
	for _, network := range replayNetworks {
		t.Run(network.name, func(t *testing.T) {
			useECashReplayLockTime(t, network.lockTime)
			backend, fake, coreID := newCoreBackendFixture(t)
			backend.svc.SetNetwork("ecash")
			fake.stubEnsureFlow()

			net := &chaincfg.RegressionNetParams
			dest := p2wpkhAddr(t, fixedKey(0xAA), net)

			fake.handle("listunspent", func(bitcoindCall) (any, string) {
				return []map[string]any{
					{"txid": strings.Repeat("44", 32), "vout": 0, "amount": 0.001, "spendable": true, "safe": true},
				}, ""
			})
			fake.handle("getrawchangeaddress", func(bitcoindCall) (any, string) {
				return p2wpkhAddr(t, fixedKey(0xBB), net), ""
			})
			fake.handle("createrawtransaction", func(bitcoindCall) (any, string) { return "01000000aabbccdd", "" })
			var signInputHex, broadcastHex string
			fake.handle("signrawtransactionwithwallet", func(c bitcoindCall) (any, string) {
				signInputHex = mustString(t, c.Params[0])
				return map[string]any{"hex": signInputHex, "complete": true}, ""
			})
			fake.handle("sendrawtransaction", func(c bitcoindCall) (any, string) {
				broadcastHex = mustString(t, c.Params[0])
				return "txid-replay", ""
			})

			_, err := backend.Send(context.Background(), coreID, SendRequest{
				DestinationsSats: map[string]int64{dest: 50_000},
				FixedFeeSats:     1_000,
			})
			require.NoError(t, err)

			// Replay protection is applied by passing the magic locktime as
			// createrawtransaction's 3rd argument; Core lowers the input sequences.
			creates := fake.callsFor("createrawtransaction")
			require.Len(t, creates, 1)
			var locktime uint32
			require.NoError(t, json.Unmarshal(creates[0].Params[2], &locktime))
			assert.Equal(t, network.lockTime, locktime)

			// No hex surgery — the built tx is signed and broadcast unchanged.
			assert.Equal(t, "01000000aabbccdd", signInputHex)
			assert.Equal(t, "01000000aabbccdd", broadcastHex)
		})
	}
}

// A switch of the live eCash network moves the replay locktime, and the same
// backend stamps the new value on its next send.
func TestCoreBackendSendFollowsTheNetworkSwitch(t *testing.T) {
	useECashReplayLockTime(t, 499999999)
	backend, fake, coreID := newCoreBackendFixture(t)
	backend.svc.SetNetwork("ecash")
	fake.stubEnsureFlow()

	net := &chaincfg.RegressionNetParams
	dest := p2wpkhAddr(t, fixedKey(0xAA), net)
	fake.handle("listunspent", func(bitcoindCall) (any, string) {
		return []map[string]any{
			{"txid": strings.Repeat("44", 32), "vout": 0, "amount": 0.001, "spendable": true, "safe": true},
		}, ""
	})
	fake.handle("getrawchangeaddress", func(bitcoindCall) (any, string) {
		return p2wpkhAddr(t, fixedKey(0xBB), net), ""
	})
	fake.handle("createrawtransaction", func(bitcoindCall) (any, string) { return "01000000aabbccdd", "" })
	fake.handle("signrawtransactionwithwallet", func(c bitcoindCall) (any, string) {
		return map[string]any{"hex": mustString(t, c.Params[0]), "complete": true}, ""
	})
	fake.handle("sendrawtransaction", func(bitcoindCall) (any, string) { return "txid-replay", "" })

	send := func() uint32 {
		_, err := backend.Send(context.Background(), coreID, SendRequest{
			DestinationsSats: map[string]int64{dest: 50_000},
			FixedFeeSats:     1_000,
		})
		require.NoError(t, err)
		creates := fake.callsFor("createrawtransaction")
		var locktime uint32
		require.NoError(t, json.Unmarshal(creates[len(creates)-1].Params[2], &locktime))
		return locktime
	}

	assert.EqualValues(t, 499999999, send())
	useECashReplayLockTime(t, 499999998)
	assert.EqualValues(t, 499999998, send())
	useECashReplayLockTime(t, 499999999)
	assert.EqualValues(t, 499999999, send())
}

func TestCoreBackendCreateCpfp(t *testing.T) {
	backend, fake, coreID := newCoreBackendFixture(t)
	fake.stubEnsureFlow()

	const (
		parentTxid  = "66666666666666666666666666666666666666666666666666666666666666aa"
		parentValue = int64(200_000)
		parentVsize = int64(150)
		parentFee   = int64(150) // 1 sat/vB parent, too low
		targetRate  = int64(20)
	)
	childAddr := p2wpkhAddr(t, fixedKey(0x77), &chaincfg.RegressionNetParams)
	parentAddr := p2wpkhAddr(t, fixedKey(0x78), &chaincfg.RegressionNetParams)

	fake.handle("listunspent", func(bitcoindCall) (any, string) {
		return []map[string]any{
			{"txid": parentTxid, "vout": 0, "address": parentAddr, "amount": 0.002, "spendable": true, "safe": true, "confirmations": 0, "desc": "wpkh(03a34b99f22c790c4e36b2b3c2c35a36db06226e41c692fc82b8b56ac1c540c5bd)"},
		}, ""
	})
	fake.handle("getmempoolentry", func(bitcoindCall) (any, string) {
		return map[string]any{"vsize": parentVsize, "fees": map[string]any{"base": float64(parentFee) / 1e8}}, ""
	})
	fake.handle("getrawchangeaddress", func(bitcoindCall) (any, string) { return childAddr, "" })
	var builtOutputs []map[string]any
	fake.handle("createrawtransaction", func(c bitcoindCall) (any, string) {
		require.NoError(t, json.Unmarshal(c.Params[1], &builtOutputs))
		return "deadbeefcpfp", ""
	})
	fake.handle("signrawtransactionwithwallet", func(c bitcoindCall) (any, string) {
		return map[string]any{"hex": mustString(t, c.Params[0]), "complete": true}, ""
	})
	fake.handle("sendrawtransaction", func(bitcoindCall) (any, string) { return "child-txid", "" })

	childTxid, err := backend.CreateCpfp(context.Background(), coreID, CpfpRequest{
		ParentTxID: parentTxid,
		ParentVout: 0,
		TargetRate: targetRate,
	})
	require.NoError(t, err)
	assert.Equal(t, "child-txid", childTxid)

	// The child pays the wallet back as change, so a fee bump of the child can
	// take the fee from its output. A receive address leaves it no change.
	require.Len(t, fake.callsFor("getrawchangeaddress"), 1)
	assert.Empty(t, fake.callsFor("getnewaddress"))

	// The parent is unconfirmed: listunspent MUST be called with minconf 0, or
	// the default (1) hides it.
	unspents := fake.callsFor("listunspent")
	require.NotEmpty(t, unspents)
	require.NotEmpty(t, unspents[0].Params, "listunspent must pass minconf")
	var minConf int
	require.NoError(t, json.Unmarshal(unspents[0].Params[0], &minConf))
	assert.Equal(t, 0, minConf, "listunspent minconf must be 0")

	// The child output equals parentValue - childFee, and the package clears the
	// target rate.
	childVsize := int64(11 + inputVsize(ScriptNativeSegwit) + outputVsizeForKind(ScriptNativeSegwit))
	childFee := packageChildFee(targetRate, parentVsize, parentFee, childVsize, 1)
	outputSats := parentValue - childFee
	require.Len(t, builtOutputs, 1, "self-send: single output")
	assert.InDelta(t, btcutil.Amount(outputSats).ToBTC(), builtOutputs[0][childAddr], 1e-12)

	packageRate := float64(parentFee+childFee) / float64(parentVsize+childVsize)
	assert.GreaterOrEqual(t, packageRate, float64(targetRate))
	assert.Positive(t, outputSats)
}

// A 2-of-3 P2WSH coin carries two signatures and the script, so its input is
// larger than a single key input. The child fee covers that size.
func TestCoreBackendPreviewCpfpSizesAMultisigInput(t *testing.T) {
	backend, fake, coreID := newCoreBackendFixture(t)
	fake.stubEnsureFlow()

	const (
		parentTxid  = "66666666666666666666666666666666666666666666666666666666666666a1"
		parentVsize = int64(165)
		parentFee   = int64(165)
		targetRate  = int64(20)
	)
	keys := make([]string, 3)
	for i := range keys {
		keys[i] = hex.EncodeToString(fixedKey(byte(0x51 + i)).PubKey().SerializeCompressed())
	}
	desc := "wsh(sortedmulti(2," + strings.Join(keys, ",") + "))"
	scriptHash := sha256.Sum256([]byte(desc))
	parentAddr, err := btcutil.NewAddressWitnessScriptHash(scriptHash[:], &chaincfg.RegressionNetParams)
	require.NoError(t, err)

	fake.handle("listunspent", func(bitcoindCall) (any, string) {
		return []map[string]any{{
			"txid": parentTxid, "vout": 0, "address": parentAddr.EncodeAddress(), "amount": 0.2,
			"spendable": true, "safe": false, "confirmations": 0, "desc": desc,
		}}, ""
	})
	fake.handle("getmempoolentry", func(bitcoindCall) (any, string) {
		return map[string]any{"vsize": parentVsize, "fees": map[string]any{"base": float64(parentFee) / 1e8}}, ""
	})

	preview, err := backend.PreviewCpfp(context.Background(), coreID, CpfpRequest{ParentTxID: parentTxid, AnyVout: true, TargetRate: targetRate})
	require.NoError(t, err)
	require.Empty(t, preview.Reason)

	// 105 vB for the input: 41 bytes of outpoint, scriptSig and sequence, and a
	// witness of two signatures and the 2-of-3 script.
	assert.Equal(t, int64(11+105+outputVsizeForKind(ScriptNativeSegwit)), preview.ChildVsize)
	assert.Equal(t, packageChildFee(targetRate, parentVsize, parentFee, preview.ChildVsize, 1), preview.ChildFeeSats)
	assert.GreaterOrEqual(t, preview.PackageRate, float64(targetRate))
}

// TestCoreBackendCreateCpfpAddsACoinForADustChild lifts a 5000-sat payment
// to 20 sat/vB. The payment alone leaves a dust output, so the child adds the
// smallest confirmed coin that is not frozen.
func TestCoreBackendCreateCpfpAddsACoinForADustChild(t *testing.T) {
	backend, fake, coreID := newCoreBackendFixture(t)
	fake.stubEnsureFlow()

	const (
		parentTxid  = "66666666666666666666666666666666666666666666666666666666666666ad"
		smallTxid   = "66666666666666666666666666666666666666666666666666666666666666ae"
		coinTxid    = "66666666666666666666666666666666666666666666666666666666666666af"
		frozenTxid  = "66666666666666666666666666666666666666666666666666666666666666b0"
		parentValue = int64(5_000)
		coinValue   = int64(100_000)
		parentVsize = int64(141)
		parentFee   = int64(141)
		targetRate  = int64(20)
	)
	childAddr := p2wpkhAddr(t, fixedKey(0x7b), &chaincfg.RegressionNetParams)
	walletAddr := p2wpkhAddr(t, fixedKey(0x7c), &chaincfg.RegressionNetParams)
	const desc = "wpkh([d34db33f/84h/1h/0h/0/0]03a34b99f22c790c4e36b2b3c2c35a36db06226e41c692fc82b8b56ac1c540c5bd)"
	require.NoError(t, backend.svc.SetHeldCoins([]Outpoint{{TxID: frozenTxid, Vout: 0}}))

	fake.handle("listunspent", func(bitcoindCall) (any, string) {
		return []map[string]any{
			{"txid": parentTxid, "vout": 0, "address": walletAddr, "amount": 0.00005, "spendable": true, "safe": false, "confirmations": 0, "desc": desc},
			{"txid": smallTxid, "vout": 0, "address": walletAddr, "amount": 0.00001, "spendable": true, "safe": true, "confirmations": 3, "desc": desc},
			{"txid": coinTxid, "vout": 1, "address": walletAddr, "amount": 0.001, "spendable": true, "safe": true, "confirmations": 3, "desc": desc},
			{"txid": frozenTxid, "vout": 0, "address": walletAddr, "amount": 0.0002, "spendable": true, "safe": true, "confirmations": 3, "desc": desc},
		}, ""
	})
	fake.handle("getmempoolentry", func(bitcoindCall) (any, string) {
		return map[string]any{"vsize": parentVsize, "fees": map[string]any{"base": float64(parentFee) / 1e8}}, ""
	})
	fake.handle("getrawchangeaddress", func(bitcoindCall) (any, string) { return childAddr, "" })
	var builtInputs []RawInput
	var builtOutputs []map[string]any
	fake.handle("createrawtransaction", func(c bitcoindCall) (any, string) {
		require.NoError(t, json.Unmarshal(c.Params[0], &builtInputs))
		require.NoError(t, json.Unmarshal(c.Params[1], &builtOutputs))
		return "deadbeefcpfp", ""
	})
	fake.handle("signrawtransactionwithwallet", func(c bitcoindCall) (any, string) {
		return map[string]any{"hex": mustString(t, c.Params[0]), "complete": true}, ""
	})
	fake.handle("sendrawtransaction", func(bitcoindCall) (any, string) { return "child-txid", "" })

	preview, err := backend.PreviewCpfp(context.Background(), coreID, CpfpRequest{
		ParentTxID: parentTxid, AnyVout: true, TargetRate: targetRate,
	})
	require.NoError(t, err)
	require.Empty(t, preview.Reason)
	require.NotNil(t, preview.AddedCoin)
	assert.Equal(t, coinTxid, preview.AddedCoin.Outpoint.TxID)
	assert.Equal(t, coinValue, preview.AddedCoin.ValueSats)

	_, err = backend.CreateCpfp(context.Background(), coreID, CpfpRequest{
		ParentTxID: parentTxid, ParentVout: 0, TargetRate: targetRate,
	})
	require.NoError(t, err)
	assert.Equal(t, []RawInput{{TxID: parentTxid, Vout: 0}, {TxID: coinTxid, Vout: 1}}, builtInputs)
	require.Len(t, builtOutputs, 1)

	back := btcToSats(builtOutputs[0][childAddr].(float64))
	childFee := parentValue + coinValue - back
	assert.GreaterOrEqual(t, back, dustThreshold(ScriptNativeSegwit))
	childVsize := int64(11 + 2*inputVsize(ScriptNativeSegwit) + outputVsizeForKind(ScriptNativeSegwit))
	assert.GreaterOrEqual(t, float64(parentFee+childFee)/float64(parentVsize+childVsize), float64(targetRate))
}

// TestCoreBackendCreateCpfpPaysForUnconfirmedAncestors lifts a parent that
// waits on its own unconfirmed parent: the child pays for both.
func TestCoreBackendCreateCpfpPaysForUnconfirmedAncestors(t *testing.T) {
	backend, fake, coreID := newCoreBackendFixture(t)
	fake.stubEnsureFlow()

	const (
		parentTxid  = "66666666666666666666666666666666666666666666666666666666666666ab"
		grandTxid   = "66666666666666666666666666666666666666666666666666666666666666ac"
		parentValue = int64(20_000_000)
		txVsize     = int64(208)
		txFee       = int64(208)
		targetRate  = int64(20)
	)
	childAddr := p2wpkhAddr(t, fixedKey(0x79), &chaincfg.RegressionNetParams)
	parentAddr := p2wpkhAddr(t, fixedKey(0x7a), &chaincfg.RegressionNetParams)

	fake.handle("listunspent", func(bitcoindCall) (any, string) {
		return []map[string]any{
			{"txid": parentTxid, "vout": 1, "address": parentAddr, "amount": 0.2, "spendable": true, "safe": false, "confirmations": 0, "desc": "wpkh(03a34b99f22c790c4e36b2b3c2c35a36db06226e41c692fc82b8b56ac1c540c5bd)"},
		}, ""
	})
	fake.handle("getmempoolentry", func(bitcoindCall) (any, string) {
		return map[string]any{"vsize": txVsize, "fees": map[string]any{"base": float64(txFee) / 1e8}, "depends": []string{grandTxid}}, ""
	})
	fake.handle("getmempoolancestors", func(bitcoindCall) (any, string) {
		return map[string]any{
			grandTxid: map[string]any{"vsize": txVsize, "fees": map[string]any{"base": float64(txFee) / 1e8}, "depends": []string{}},
		}, ""
	})
	fake.handle("getrawchangeaddress", func(bitcoindCall) (any, string) { return childAddr, "" })
	var builtOutputs []map[string]any
	fake.handle("createrawtransaction", func(c bitcoindCall) (any, string) {
		require.NoError(t, json.Unmarshal(c.Params[1], &builtOutputs))
		return "deadbeefcpfp", ""
	})
	fake.handle("signrawtransactionwithwallet", func(c bitcoindCall) (any, string) {
		return map[string]any{"hex": mustString(t, c.Params[0]), "complete": true}, ""
	})
	fake.handle("sendrawtransaction", func(bitcoindCall) (any, string) { return "child-txid", "" })

	preview, err := backend.PreviewCpfp(context.Background(), coreID, CpfpRequest{
		ParentTxID: parentTxid, AnyVout: true, TargetRate: targetRate,
	})
	require.NoError(t, err)
	assert.Empty(t, preview.Reason)
	assert.Equal(t, 1, preview.ParentVout)
	assert.Equal(t, CpfpPaidFor{Count: 2, FeeSats: 2 * txFee, Vsize: 2 * txVsize}, preview.PaidFor)

	_, err = backend.CreateCpfp(context.Background(), coreID, CpfpRequest{
		ParentTxID: parentTxid, ParentVout: 1, TargetRate: targetRate,
	})
	require.NoError(t, err)
	require.Len(t, builtOutputs, 1)

	childVsize := int64(11 + inputVsize(ScriptNativeSegwit) + outputVsizeForKind(ScriptNativeSegwit))
	childFee := parentValue - btcToSats(builtOutputs[0][childAddr].(float64))
	assert.Equal(t, preview.ChildFeeSats, childFee)
	ancestorRate := float64(2*txFee+childFee) / float64(2*txVsize+childVsize)
	assert.GreaterOrEqual(t, ancestorRate, float64(targetRate),
		"the child and both unconfirmed transactions under it must reach %d sat/vB, got %.2f", targetRate, ancestorRate)
}

// TestCoreBackendCreateCpfpBip47Parent sizes the child input from the parent's P2PKH script.
func TestCoreBackendCreateCpfpBip47Parent(t *testing.T) {
	backend, fake, coreID := newCoreBackendFixture(t)
	fake.stubEnsureFlow()
	net := &chaincfg.RegressionNetParams
	require.Equal(t, ScriptNativeSegwit, backend.walletScriptKind(coreID))

	const (
		parentTxid  = "66666666666666666666666666666666666666666666666666666666666666dd"
		parentValue = int64(200_000)
		parentVsize = int64(150)
		parentFee   = int64(150)
		targetRate  = int64(20)
	)
	childAddr := p2wpkhAddr(t, fixedKey(0x77), net)
	parentAddr := p2pkhAddr(t, fixedKey(0x47), net)

	fake.handle("listunspent", func(bitcoindCall) (any, string) {
		return []map[string]any{
			{"txid": parentTxid, "vout": 0, "address": parentAddr, "amount": 0.002, "spendable": true, "safe": true, "confirmations": 0, "desc": "pkh(03a34b99f22c790c4e36b2b3c2c35a36db06226e41c692fc82b8b56ac1c540c5bd)"},
		}, ""
	})
	fake.handle("getmempoolentry", func(bitcoindCall) (any, string) {
		return map[string]any{"vsize": parentVsize, "fees": map[string]any{"base": float64(parentFee) / 1e8}}, ""
	})
	fake.handle("getrawchangeaddress", func(bitcoindCall) (any, string) { return childAddr, "" })
	var builtOutputs []map[string]any
	fake.handle("createrawtransaction", func(c bitcoindCall) (any, string) {
		require.NoError(t, json.Unmarshal(c.Params[1], &builtOutputs))
		return "deadbeefcpfp47", ""
	})
	fake.handle("signrawtransactionwithwallet", func(c bitcoindCall) (any, string) {
		return map[string]any{"hex": mustString(t, c.Params[0]), "complete": true}, ""
	})
	fake.handle("sendrawtransaction", func(bitcoindCall) (any, string) { return "child-bip47", "" })

	childTxid, err := backend.CreateCpfp(context.Background(), coreID, CpfpRequest{
		ParentTxID: parentTxid,
		ParentVout: 0,
		TargetRate: targetRate,
	})
	require.NoError(t, err)
	assert.Equal(t, "child-bip47", childTxid)

	childVsize := int64(11 + inputVsize(ScriptLegacy) + outputVsizeForKind(ScriptNativeSegwit))
	require.Equal(t, int64(190), childVsize)
	childFee := packageChildFee(targetRate, parentVsize, parentFee, childVsize, 1)
	outputSats := parentValue - childFee
	require.Len(t, builtOutputs, 1, "self-send: single output")
	assert.InDelta(t, btcutil.Amount(outputSats).ToBTC(), builtOutputs[0][childAddr], 1e-12)

	assert.GreaterOrEqual(t, float64(parentFee+childFee)/float64(parentVsize+childVsize), float64(targetRate))

	walletSized := int64(11 + inputVsize(ScriptNativeSegwit) + outputVsizeForKind(ScriptNativeSegwit))
	underFee := packageChildFee(targetRate, parentVsize, parentFee, walletSized, 1)
	assert.Less(t, float64(parentFee+underFee)/float64(parentVsize+childVsize), float64(targetRate))
}

// TestCoreBackendCreateCpfpTaproot proves CPFP works for a taproot-only (BIP86)
// Core wallet: the child must be sized as P2TR and a bech32m address requested,
// not the hardcoded native-segwit child that would break a tr()-only wallet.
func TestCoreBackendCreateCpfpTaproot(t *testing.T) {
	svc := newTestService(t)
	_, err := svc.GenerateWallet("Enforcer", "", "", testSlots)
	require.NoError(t, err)
	// Explicit BIP86 path => taproot-only Core wallet (imports only tr()).
	core, err := svc.GenerateWalletWithPath("CoreTaproot", "", "", 0, "m/86'/1'/0'", "", testSlots)
	require.NoError(t, err)
	require.Equal(t, WalletTypeBitcoinCore, core.WalletType)

	fake := newFakeBitcoind(t)
	log := zerolog.New(zerolog.NewTestWriter(t))
	backend := NewCoreBackend(svc, fake.client(t), StaticParams(&chaincfg.RegressionNetParams), log)
	t.Cleanup(backend.bip47Imports.Wait)
	coreID := core.ID

	// The wallet resolves to taproot.
	require.Equal(t, ScriptTaproot, backend.walletScriptKind(coreID))

	fake.stubEnsureFlow()

	const (
		parentTxid  = "66666666666666666666666666666666666666666666666666666666666666bb"
		parentValue = int64(200_000)
		parentVsize = int64(150)
		parentFee   = int64(150)
		targetRate  = int64(20)
	)
	// A P2TR (bech32m) child address — regtest HRP "bcrt" + "1p".
	taprootAddr := p2trAddr(t, fixedKey(0x88), &chaincfg.RegressionNetParams)
	require.True(t, strings.HasPrefix(taprootAddr, "bcrt1p"), "child address must be bech32m taproot")
	parentAddr := p2trAddr(t, fixedKey(0x89), &chaincfg.RegressionNetParams)

	fake.handle("listunspent", func(bitcoindCall) (any, string) {
		return []map[string]any{
			{"txid": parentTxid, "vout": 0, "address": parentAddr, "amount": 0.002, "spendable": true, "safe": true, "confirmations": 0, "desc": "tr(a34b99f22c790c4e36b2b3c2c35a36db06226e41c692fc82b8b56ac1c540c5bd)"},
		}, ""
	})
	fake.handle("getmempoolentry", func(bitcoindCall) (any, string) {
		return map[string]any{"vsize": parentVsize, "fees": map[string]any{"base": float64(parentFee) / 1e8}}, ""
	})
	var requestedAddressType string
	fake.handle("getrawchangeaddress", func(c bitcoindCall) (any, string) {
		requestedAddressType = mustString(t, c.Params[0])
		return taprootAddr, ""
	})
	var builtOutputs []map[string]any
	fake.handle("createrawtransaction", func(c bitcoindCall) (any, string) {
		require.NoError(t, json.Unmarshal(c.Params[1], &builtOutputs))
		return "deadbeefcpfptr", ""
	})
	fake.handle("signrawtransactionwithwallet", func(c bitcoindCall) (any, string) {
		return map[string]any{"hex": mustString(t, c.Params[0]), "complete": true}, ""
	})
	fake.handle("sendrawtransaction", func(bitcoindCall) (any, string) { return "child-txid-tr", "" })

	childTxid, err := backend.CreateCpfp(context.Background(), coreID, CpfpRequest{
		ParentTxID: parentTxid,
		ParentVout: 0,
		TargetRate: targetRate,
	})
	require.NoError(t, err)
	assert.Equal(t, "child-txid-tr", childTxid)
	assert.Equal(t, "bech32m", requestedAddressType, "taproot wallet must request a bech32m child address")

	// The child output is sized with TAPROOT vsize, not native segwit.
	childVsize := int64(11 + inputVsize(ScriptTaproot) + outputVsizeForKind(ScriptTaproot))
	outputSats := parentValue - packageChildFee(targetRate, parentVsize, parentFee, childVsize, 1)
	require.Len(t, builtOutputs, 1)
	assert.InDelta(t, btcutil.Amount(outputSats).ToBTC(), builtOutputs[0][taprootAddr], 1e-12)

	// Taproot sizing differs from native segwit — the fix actually changes the plan.
	nsVsize := int64(11 + inputVsize(ScriptNativeSegwit) + outputVsizeForKind(ScriptNativeSegwit))
	assert.NotEqual(t, nsVsize, childVsize, "taproot child vsize must differ from native segwit")
}

// TestCoreBackendCpfpBase58Kinds proves the Core backend fully supports the
// base58 script kinds that custom derivation (purpose 44'/49') makes reachable:
// a legacy and a nested-segwit Core wallet each generate a kind-correct receive
// address (right addressType, candidate filter matches base58) and complete a
// CPFP sized for that kind.
func TestCoreBackendCpfpBase58Kinds(t *testing.T) {
	net := &chaincfg.RegressionNetParams
	cases := []struct {
		name        string
		path        string
		kind        ScriptKind
		addressType string
		childAddr   func(*testing.T) string
		desc        string
	}{
		{"legacy", "m/44'/1'/0'", ScriptLegacy, "legacy",
			func(t *testing.T) string { return p2pkhAddr(t, fixedKey(0x44), net) }, "pkh(03a34b99f22c790c4e36b2b3c2c35a36db06226e41c692fc82b8b56ac1c540c5bd)"},
		{"nested-segwit", "m/49'/1'/0'", ScriptNestedSegwit, "p2sh-segwit",
			func(t *testing.T) string { return p2shSegwitAddr(t, fixedKey(0x49), net) }, "sh(wpkh(03a34b99f22c790c4e36b2b3c2c35a36db06226e41c692fc82b8b56ac1c540c5bd))"},
	}

	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			svc := newTestService(t)
			_, err := svc.GenerateWallet("Enforcer", "", "", testSlots)
			require.NoError(t, err)
			core, err := svc.GenerateWalletWithPath("Core-"+tc.name, "", "", 0, tc.path, "", testSlots)
			require.NoError(t, err)

			fake := newFakeBitcoind(t)
			backend := NewCoreBackend(svc, fake.client(t), StaticParams(net), zerolog.New(zerolog.NewTestWriter(t)))
			t.Cleanup(backend.bip47Imports.Wait)
			coreID := core.ID
			require.Equal(t, tc.kind, backend.walletScriptKind(coreID))

			fake.stubEnsureFlow()
			childAddr := tc.childAddr(t)

			const (
				parentTxid  = "66666666666666666666666666666666666666666666666666666666666666cc"
				parentValue = int64(200_000)
				parentVsize = int64(150)
				parentFee   = int64(150)
				targetRate  = int64(20)
			)
			fake.handle("listunspent", func(bitcoindCall) (any, string) {
				return []map[string]any{{"txid": parentTxid, "vout": 0, "address": childAddr, "amount": 0.002, "spendable": true, "safe": true, "confirmations": 0, "desc": tc.desc}}, ""
			})
			fake.handle("getmempoolentry", func(bitcoindCall) (any, string) {
				return map[string]any{"vsize": parentVsize, "fees": map[string]any{"base": float64(parentFee) / 1e8}}, ""
			})
			// An unused base58 address of the wallet's kind: the candidate filter
			// must match it (the old witness-prefix filter never would).
			fake.handle("listreceivedbyaddress", func(bitcoindCall) (any, string) {
				return []map[string]any{{"address": childAddr, "amount": 0.0, "txids": []string{}}}, ""
			})
			var calledGetNewAddress bool
			fake.handle("getnewaddress", func(bitcoindCall) (any, string) {
				calledGetNewAddress = true
				return childAddr, ""
			})
			fake.handle("getrawchangeaddress", func(bitcoindCall) (any, string) { return childAddr, "" })
			var builtOutputs []map[string]any
			fake.handle("createrawtransaction", func(c bitcoindCall) (any, string) {
				require.NoError(t, json.Unmarshal(c.Params[1], &builtOutputs))
				return "deadbeefcpfp58", ""
			})
			fake.handle("signrawtransactionwithwallet", func(c bitcoindCall) (any, string) {
				return map[string]any{"hex": mustString(t, c.Params[0]), "complete": true}, ""
			})
			fake.handle("sendrawtransaction", func(bitcoindCall) (any, string) { return "child-58", "" })

			// The reused unused address path must be hit (filter matches base58).
			addr, err := nextAddr(backend, context.Background(), coreID, tc.kind)
			require.NoError(t, err)
			assert.Equal(t, childAddr, addr, "must reuse the matching base58 address")
			assert.False(t, calledGetNewAddress, "an unused kind-matching address should be reused, not minted")

			// addressType mapping is correct for getnewaddress when no reuse exists.
			at, ok := coreAddressType(tc.kind)
			require.True(t, ok)
			assert.Equal(t, tc.addressType, at)

			// CPFP completes and sizes the child for this kind.
			childTxid, err := backend.CreateCpfp(context.Background(), coreID, CpfpRequest{
				ParentTxID: parentTxid, ParentVout: 0, TargetRate: targetRate,
			})
			require.NoError(t, err)
			assert.Equal(t, "child-58", childTxid)

			childVsize := int64(11 + inputVsize(tc.kind) + outputVsizeForKind(tc.kind))
			outputSats := parentValue - packageChildFee(targetRate, parentVsize, parentFee, childVsize, 1)
			require.Len(t, builtOutputs, 1)
			assert.InDelta(t, btcutil.Amount(outputSats).ToBTC(), builtOutputs[0][childAddr], 1e-12)
		})
	}
}

func TestPackageChildFeeMeetsTargetRate(t *testing.T) {
	cases := []struct {
		name                                           string
		targetRate, parentVsize, parentFee, childVsize int64
	}{
		{"parent_underpaid", 20, 150, 150, 110},
		{"parent_zero_fee", 10, 200, 0, 110},
		{"high_target", 100, 250, 500, 110},
		{"parent_already_ok_child_min_relay", 5, 150, 750, 110},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			childFee := packageChildFee(tc.targetRate, tc.parentVsize, tc.parentFee, tc.childVsize, 1)
			packageRate := float64(tc.parentFee+childFee) / float64(tc.parentVsize+tc.childVsize)
			assert.GreaterOrEqual(t, packageRate, float64(tc.targetRate),
				"package rate %.2f must reach target %d", packageRate, tc.targetRate)
			assert.GreaterOrEqual(t, childFee, tc.childVsize, "child fee must clear 1 sat/vB min relay")
		})
	}
}

func TestCoreBackendWatchKeys(t *testing.T) {
	backend, fake, coreID := newCoreBackendFixture(t)
	fake.stubEnsureFlow()
	_, err := backend.Ensure(context.Background(), coreID)
	require.NoError(t, err)
	backend.bip47Imports.Wait()

	err = backend.WatchKeys(context.Background(), coreID, []WatchKey{
		{WIF: "cMahea7zqjxrtgAbB7LSGbcQUr1uX1ojuat9jZodMN8rFTv2sfUK", RescanFrom: 1_700_000_000},
	})
	require.NoError(t, err)

	imports := fake.callsFor("importdescriptors")
	require.Len(t, imports, 3, "BIP84 pair + notification + watch keys")
	var descs []ImportDescriptor
	require.NoError(t, json.Unmarshal(imports[2].Params[0], &descs))
	require.Len(t, descs, 1)
	assert.True(t, strings.HasPrefix(descs[0].Desc, "pkh(cMahea7"))
	assert.Contains(t, descs[0].Desc, "#")
	assert.Equal(t, float64(1_700_000_000), asFloat(t, descs[0].Timestamp))
}

func TestCoreBackendWatchKeysReturnsImportFailure(t *testing.T) {
	backend, fake, coreID := newCoreBackendFixture(t)
	fake.stubEnsureFlow()
	_, err := backend.Ensure(context.Background(), coreID)
	require.NoError(t, err)
	backend.bip47Imports.Wait()

	fake.handle("importdescriptors", func(bitcoindCall) (any, string) {
		return []map[string]any{{"success": false, "error": map[string]any{"code": -4, "message": "wallet is busy"}}}, ""
	})
	err = backend.WatchKeys(context.Background(), coreID, []WatchKey{
		{WIF: "cMahea7zqjxrtgAbB7LSGbcQUr1uX1ojuat9jZodMN8rFTv2sfUK", RescanFrom: 1_700_000_000},
	})
	require.ErrorContains(t, err, "wallet is busy")
}

func TestCoreBackendNextReceiveAddress(t *testing.T) {
	backend, fake, coreID := newCoreBackendFixture(t)
	fake.stubEnsureFlow()
	ctx := context.Background()

	net := &chaincfg.RegressionNetParams
	usedSegwit := p2wpkhAddr(t, fixedKey(0x01), net)
	unusedSegwit := p2wpkhAddr(t, fixedKey(0x02), net)
	unusedLegacy := p2pkhAddr(t, fixedKey(0x03), net)

	// An unused bech32 address is reused instead of minting a new one;
	// used and wrong-kind (P2PKH) entries are skipped.
	fake.handle("listreceivedbyaddress", func(bitcoindCall) (any, string) {
		return []map[string]any{
			{"address": usedSegwit, "amount": 0.5, "txids": []string{"a"}},
			{"address": unusedLegacy, "amount": 0.0, "txids": []string{}},
			{"address": unusedSegwit, "amount": 0.0, "txids": []string{}},
		}, ""
	})
	addr, err := nextAddr(backend, ctx, coreID, ScriptNativeSegwit)
	require.NoError(t, err)
	assert.Equal(t, unusedSegwit, addr)
	assert.Empty(t, fake.callsFor("getnewaddress"))

	// All used → mint with address_type=bech32.
	fake.handle("listreceivedbyaddress", func(bitcoindCall) (any, string) {
		return []map[string]any{{"address": usedSegwit, "amount": 0.5, "txids": []string{"a"}}}, ""
	})
	var mintedType string
	fake.handle("getnewaddress", func(c bitcoindCall) (any, string) {
		if len(c.Params) > 1 {
			mintedType = mustString(t, c.Params[1])
		}
		return unusedSegwit, ""
	})
	addr, err = nextAddr(backend, ctx, coreID, ScriptNativeSegwit)
	require.NoError(t, err)
	assert.Equal(t, unusedSegwit, addr)
	assert.Equal(t, "bech32", mintedType)
}

// TestCoreBackendNextReceiveAddressUnknownSentinel pins the default-sentinel
// behavior: NextReceiveAddress(..., ScriptUnknown) means "the wallet's natural
// kind", which for a default Core wallet is native segwit (bech32). A regression
// here broke the integration test's getnewaddress path.
func TestCoreBackendNextReceiveAddressUnknownSentinel(t *testing.T) {
	backend, fake, coreID := newCoreBackendFixture(t)
	fake.stubEnsureFlow()
	ctx := context.Background()

	net := &chaincfg.RegressionNetParams
	minted := p2wpkhAddr(t, fixedKey(0x21), net)

	// No reusable unused address → mint, and the requested type must be bech32.
	fake.handle("listreceivedbyaddress", func(bitcoindCall) (any, string) { return []map[string]any{}, "" })
	var mintedType string
	fake.handle("getnewaddress", func(c bitcoindCall) (any, string) {
		if len(c.Params) > 1 {
			mintedType = mustString(t, c.Params[1])
		}
		return minted, ""
	})

	addr, err := nextAddr(backend, ctx, coreID, ScriptUnknown)
	require.NoError(t, err)
	assert.Equal(t, minted, addr)
	assert.Equal(t, "bech32", mintedType, "ScriptUnknown must resolve to native segwit for a default wallet")
}

func TestCoreBackendNextReceiveAddressTaproot(t *testing.T) {
	backend, fake, coreID := newCoreBackendFixture(t)
	fake.stubEnsureFlow()
	ctx := context.Background()

	net := &chaincfg.RegressionNetParams
	unusedSegwit := p2wpkhAddr(t, fixedKey(0x11), net)
	unusedTaproot := p2trAddr(t, fixedKey(0x12), net)
	mintedTaproot := p2trAddr(t, fixedKey(0x13), net)

	// A taproot request skips segwit candidates and reuses the unused P2TR one.
	fake.handle("listreceivedbyaddress", func(bitcoindCall) (any, string) {
		return []map[string]any{
			{"address": unusedSegwit, "amount": 0.0, "txids": []string{}},
			{"address": unusedTaproot, "amount": 0.0, "txids": []string{}},
		}, ""
	})
	addr, err := nextAddr(backend, ctx, coreID, ScriptTaproot)
	require.NoError(t, err)
	assert.Equal(t, unusedTaproot, addr)
	assert.Empty(t, fake.callsFor("getnewaddress"))

	// No unused taproot candidate → mint with address_type=bech32m.
	fake.handle("listreceivedbyaddress", func(bitcoindCall) (any, string) {
		return []map[string]any{{"address": unusedSegwit, "amount": 0.0, "txids": []string{}}}, ""
	})
	var mintedType string
	fake.handle("getnewaddress", func(c bitcoindCall) (any, string) {
		if len(c.Params) > 1 {
			mintedType = mustString(t, c.Params[1])
		}
		return mintedTaproot, ""
	})
	addr, err = nextAddr(backend, ctx, coreID, ScriptTaproot)
	require.NoError(t, err)
	assert.Equal(t, mintedTaproot, addr)
	assert.Equal(t, "bech32m", mintedType)
}

// TestCoreBackendNextChangeAddressKind pins change addresses to the wallet's own
// script kind: a tr()-only wallet has no bech32 ScriptPubKeyMan to serve.
func TestCoreBackendNextChangeAddressKind(t *testing.T) {
	net := &chaincfg.RegressionNetParams
	ctx := context.Background()

	t.Run("default wallet stays bech32", func(t *testing.T) {
		backend, fake, coreID := newCoreBackendFixture(t)
		fake.stubEnsureFlow()

		change := p2wpkhAddr(t, fixedKey(0x31), net)
		var requestedType string
		fake.handle("getrawchangeaddress", func(c bitcoindCall) (any, string) {
			if len(c.Params) > 0 {
				requestedType = mustString(t, c.Params[0])
			}
			return change, ""
		})

		addr, err := backend.NextChangeAddress(ctx, coreID)
		require.NoError(t, err)
		assert.Equal(t, change, addr)
		assert.Equal(t, "bech32", requestedType)
	})

	t.Run("taproot wallet requests bech32m", func(t *testing.T) {
		svc := newTestService(t)
		_, err := svc.GenerateWallet("Enforcer", "", "", testSlots)
		require.NoError(t, err)
		core, err := svc.GenerateWalletWithPath("CoreTaproot", "", "", 0, "m/86'/1'/0'", "", testSlots)
		require.NoError(t, err)

		fake := newFakeBitcoind(t)
		backend := NewCoreBackend(svc, fake.client(t), func() *chaincfg.Params { return net }, zerolog.New(zerolog.NewTestWriter(t)))
		t.Cleanup(backend.bip47Imports.Wait)
		coreID := core.ID
		require.Equal(t, ScriptTaproot, backend.walletScriptKind(coreID))

		fake.stubEnsureFlow()

		change := p2trAddr(t, fixedKey(0x32), net)
		var requestedType string
		fake.handle("getrawchangeaddress", func(c bitcoindCall) (any, string) {
			if len(c.Params) > 0 {
				requestedType = mustString(t, c.Params[0])
			}
			return change, ""
		})

		addr, err := backend.NextChangeAddress(ctx, coreID)
		require.NoError(t, err)
		assert.Equal(t, change, addr)
		assert.Equal(t, "bech32m", requestedType)
	})
}

func mustString(t *testing.T, raw json.RawMessage) string {
	t.Helper()
	var s string
	require.NoError(t, json.Unmarshal(raw, &s))
	return s
}

func asFloat(t *testing.T, v any) float64 {
	t.Helper()
	f, ok := v.(float64)
	require.True(t, ok, "expected numeric value, got %T", v)
	return f
}

// A BIP300 M5 deposit needs both halves that only Core lacked: a bare
// OP_DRIVECHAIN scriptPubKey, and the CTIP spent as an unsigned external input.
func TestCoreBackendSendM5Deposit(t *testing.T) {
	backend, fake, coreID := newCoreBackendFixture(t)
	fake.stubEnsureFlow()

	const (
		ctipTxid      = "77777777777777777777777777777777777777777777777777777777777777aa"
		walletTxid    = "1111111111111111111111111111111111111111111111111111111111111111"
		oldTreasury   = int64(500_000)
		depositSats   = int64(120_000)
		feeSats       = int64(2_000)
		walletFunds   = int64(300_000)
		sidechainSlot = 1
	)
	treasury := []byte{0xb7, 0x01, sidechainSlot, 0x51}
	net := &chaincfg.RegressionNetParams

	fake.handle("listunspent", func(bitcoindCall) (any, string) {
		return []map[string]any{
			{"txid": walletTxid, "vout": 0, "amount": float64(walletFunds) / 1e8, "spendable": true, "safe": true},
		}, ""
	})
	fake.handle("getrawchangeaddress", func(bitcoindCall) (any, string) {
		return p2wpkhAddr(t, fixedKey(0xBB), net), ""
	})
	var signedHex string
	// Core can never sign the anyone-can-spend CTIP, so it reports incomplete.
	fake.handle("signrawtransactionwithwallet", func(c bitcoindCall) (any, string) {
		signedHex = mustString(t, c.Params[0])
		return map[string]any{"hex": signedHex, "complete": false}, ""
	})
	fake.handle("sendrawtransaction", func(bitcoindCall) (any, string) { return "m5-txid", "" })

	txid, err := backend.Send(context.Background(), coreID, SendRequest{
		RawOutputs: []TxOutSpec{
			{RawScriptHex: hex.EncodeToString(treasury), AmountSats: oldTreasury + depositSats},
		},
		OpReturnHex:  hex.EncodeToString([]byte("s1_depositaddress")),
		FixedFeeSats: feeSats,
		ExternalInputs: []ExternalInput{{
			TxID: ctipTxid, Vout: 0, AmountSats: oldTreasury,
			ScriptPubKeyHex: hex.EncodeToString(treasury),
		}},
	})
	require.NoError(t, err, "an unsigned external input must not fail the send")
	assert.Equal(t, "m5-txid", txid)
	assert.Empty(t, fake.callsFor("createrawtransaction"),
		"createrawtransaction cannot express a bare scriptPubKey")

	raw, err := hex.DecodeString(signedHex)
	require.NoError(t, err)
	var tx wire.MsgTx
	require.NoError(t, tx.Deserialize(bytes.NewReader(raw)))

	require.Len(t, tx.TxIn, 2)
	assert.Equal(t, ctipTxid, tx.TxIn[0].PreviousOutPoint.Hash.String(), "CTIP holds input 0")
	assert.Empty(t, tx.TxIn[0].SignatureScript, "the CTIP is spent with an empty scriptSig")
	assert.Equal(t, walletTxid, tx.TxIn[1].PreviousOutPoint.Hash.String())

	require.Len(t, tx.TxOut, 3)
	assert.Equal(t, treasury, tx.TxOut[0].PkScript, "treasury script is emitted verbatim")
	assert.Equal(t, oldTreasury+depositSats, tx.TxOut[0].Value, "treasury grows by the deposit")
	assert.Equal(t, byte(txscript.OP_RETURN), tx.TxOut[1].PkScript[0])
	assert.Equal(t, walletFunds-depositSats-feeSats, tx.TxOut[2].Value,
		"only the deposit and fee leave the wallet; the CTIP passes through")
}

// A wallet restored from someone's existing seed has history older than the
// import, so Core has to rescan from genesis to find its coins.
func TestImportTimestampRescansRestoredSeeds(t *testing.T) {
	if got := importTimestamp(&WalletData{Imported: true}); got != int64(0) {
		t.Errorf("importTimestamp(imported) = %v, want int64(0) — a rescan from genesis", got)
	}
	born := time.Date(2026, 8, 8, 21, 14, 27, 0, time.UTC)
	if got := importTimestamp(&WalletData{CreatedAt: born}); got != born.Unix() {
		t.Errorf("importTimestamp(generated) = %v, want its birth %d", got, born.Unix())
	}
	if got := importTimestamp(&WalletData{}); got != int64(0) {
		t.Errorf("importTimestamp(no birth) = %v, want int64(0)", got)
	}
}

// The flag is what tells the two apart, and it is set at generation time.
func TestGenerateFullWalletMarksImportedSeeds(t *testing.T) {
	const mnemonic = "abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about"

	restored, err := GenerateFullWallet("restored", mnemonic, "", nil, WalletTypeBitcoinCore)
	if err != nil {
		t.Fatalf("GenerateFullWallet(custom): %v", err)
	}
	if !restored.Imported {
		t.Error("a wallet built from a supplied mnemonic must be marked imported")
	}

	fresh, err := GenerateFullWallet("fresh", "", "", nil, WalletTypeBitcoinCore)
	if err != nil {
		t.Fatalf("GenerateFullWallet(generated): %v", err)
	}
	if fresh.Imported {
		t.Error("a generated wallet has no history and must not be marked imported")
	}
}

// createwallet succeeding before a failing descriptor import leaves the wallet
// listed but empty. The retry must re-import it, not treat listwallets
// membership as proof the descriptors landed.
func TestCoreBackendRetryReimportsDescriptorsAfterPartialCreate(t *testing.T) {
	backend, fake, coreID := newCoreBackendFixture(t)
	fake.stubEnsureFlow()

	var mu sync.Mutex
	created := false
	failSingleSig := true
	fake.handle("listwallets", func(bitcoindCall) (any, string) {
		mu.Lock()
		defer mu.Unlock()
		if created {
			return []string{"wallet_" + coreID[:8]}, ""
		}
		return []string{}, ""
	})
	fake.handle("createwallet", func(bitcoindCall) (any, string) {
		mu.Lock()
		created = true
		mu.Unlock()
		return map[string]any{}, ""
	})
	// The first import failed, so the wallet holds no active descriptor. That
	// is exactly what must not be read as "already imported".
	fake.handle("listdescriptors", func(bitcoindCall) (any, string) {
		return map[string]any{"descriptors": []map[string]any{}}, ""
	})
	fake.handle("importdescriptors", func(c bitcoindCall) (any, string) {
		var descs []ImportDescriptor
		_ = json.Unmarshal(c.Params[0], &descs)
		mu.Lock()
		fail := failSingleSig && len(descs) == 6
		mu.Unlock()
		results := make([]map[string]any, len(descs))
		for i := range results {
			results[i] = map[string]any{"success": !fail}
			if fail {
				results[i]["error"] = map[string]any{"code": -5, "message": "Missing checksum"}
			}
		}
		return results, ""
	})
	ctx := context.Background()

	_, err := backend.Ensure(ctx, coreID)
	require.ErrorContains(t, err, "descriptor 0 import failed")
	require.Len(t, fake.callsFor("createwallet"), 1)

	mu.Lock()
	failSingleSig = false
	mu.Unlock()

	// The wallet is now in listwallets, so createwallet is skipped — but the
	// descriptors still have to be imported.
	name, err := backend.Ensure(ctx, coreID)
	require.NoError(t, err)
	assert.Equal(t, "wallet_"+coreID[:8], name)
	assert.Len(t, fake.callsFor("createwallet"), 1)

	imports := fake.callsFor("importdescriptors")
	require.GreaterOrEqual(t, len(imports), 2, "failed single-sig import, then its retry")
	var singleSig []ImportDescriptor
	require.NoError(t, json.Unmarshal(imports[1].Params[0], &singleSig))
	require.Len(t, singleSig, 6)
	assert.Contains(t, singleSig[0].Desc, "/84'/1'/0']")
}

// Core hands out no address it holds no descriptor for, so it imports exactly
// the kinds the wallet advertises. A legacy wallet advertises legacy alone.
func TestCoreBackendImportsTheWalletScriptTypeWithoutAPath(t *testing.T) {
	svc := newTestService(t)
	_, err := svc.GenerateWallet("Enforcer", "", "", testSlots)
	require.NoError(t, err)
	core, err := svc.GenerateWalletWithPath("CoreLegacy", "", "", 0, "", "legacy", testSlots)
	require.NoError(t, err)
	require.Empty(t, core.DerivationPath, "no path may travel with the wallet")
	require.Equal(t, "legacy", core.ScriptType)

	fake := newFakeBitcoind(t)
	backend := NewCoreBackend(svc, fake.client(t), StaticParams(&chaincfg.RegressionNetParams), zerolog.New(zerolog.NewTestWriter(t)))
	t.Cleanup(backend.bip47Imports.Wait)
	fake.stubEnsureFlow()

	_, err = backend.Ensure(context.Background(), core.ID)
	require.NoError(t, err)

	imports := fake.callsFor("importdescriptors")
	require.NotEmpty(t, imports)
	var singleSig []ImportDescriptor
	require.NoError(t, json.Unmarshal(imports[0].Params[0], &singleSig))
	require.Len(t, singleSig, 2, "the legacy pair alone, external + change")
	assert.Contains(t, singleSig[0].Desc, "pkh([")
	assert.Contains(t, singleSig[0].Desc, "/44'/1'/0']")

	// Address requests, change and CPFP sizing all read this. A different kind
	// here asks Core for a family it holds no descriptor for.
	assert.Equal(t, ScriptLegacy, backend.walletScriptKind(core.ID))
	assert.Equal(t, []ScriptKind{ScriptLegacy}, ReceiveKinds(core, false))
}

// A taproot wallet advertises taproot and native segwit, so Core imports both
// pairs. Importing the taproot pair alone would break the segwit Receive tab.
func TestCoreBackendImportsEveryKindTheWalletAdvertises(t *testing.T) {
	svc := newTestService(t)
	_, err := svc.GenerateWallet("Enforcer", "", "", testSlots)
	require.NoError(t, err)
	core, err := svc.GenerateWalletWithPath("CoreTaproot", "", "", 0, "", "taproot", testSlots)
	require.NoError(t, err)
	require.Equal(t, []ScriptKind{ScriptTaproot, ScriptNativeSegwit, ScriptLegacy}, ReceiveKinds(core, false))

	fake := newFakeBitcoind(t)
	backend := NewCoreBackend(svc, fake.client(t), StaticParams(&chaincfg.RegressionNetParams), zerolog.New(zerolog.NewTestWriter(t)))
	t.Cleanup(backend.bip47Imports.Wait)
	fake.stubEnsureFlow()

	_, err = backend.Ensure(context.Background(), core.ID)
	require.NoError(t, err)

	var singleSig []ImportDescriptor
	require.NoError(t, json.Unmarshal(fake.callsFor("importdescriptors")[0].Params[0], &singleSig))
	require.Len(t, singleSig, 6, "the taproot, segwit and legacy pairs")
	assert.Contains(t, singleSig[0].Desc, "tr([")
	assert.Contains(t, singleSig[2].Desc, "wpkh([")
	assert.Contains(t, singleSig[4].Desc, "pkh([")
}

// A Core wallet on a standard taproot path that holds only the taproot pair
// gets the segwit pair on the next load.
func TestCoreBackendAddsSegwitToStandardTaprootPath(t *testing.T) {
	svc := newTestService(t)
	_, err := svc.GenerateWallet("Enforcer", "", "", testSlots)
	require.NoError(t, err)
	core, err := svc.GenerateWalletWithPath("CoreTaproot", "", "", 0, "m/86'/1'/0'", "taproot", testSlots)
	require.NoError(t, err)

	fake := newFakeBitcoind(t)
	backend := NewCoreBackend(svc, fake.client(t), StaticParams(&chaincfg.RegressionNetParams), zerolog.New(zerolog.NewTestWriter(t)))
	t.Cleanup(backend.bip47Imports.Wait)
	fake.stubEnsureFlow()
	walletName := "wallet_" + core.ID[:8]
	fake.handle("listwallets", func(bitcoindCall) (any, string) { return []string{walletName}, "" })
	fake.handle("listdescriptors", func(bitcoindCall) (any, string) {
		return heldDescriptors(t, backend, core.ID, "tr("), ""
	})

	_, err = backend.Ensure(context.Background(), core.ID)
	require.NoError(t, err)

	imports := fake.callsFor("importdescriptors")
	require.NotEmpty(t, imports)
	var singleSig []ImportDescriptor
	require.NoError(t, json.Unmarshal(imports[0].Params[0], &singleSig))
	require.Len(t, singleSig, 4, "the segwit and legacy pairs, not the taproot pair Core holds")
	assert.Contains(t, singleSig[0].Desc, "wpkh([")
	assert.Contains(t, singleSig[0].Desc, "/84'/1'/0']")
	assert.Contains(t, singleSig[2].Desc, "pkh([")
	assert.Equal(t, ScriptTaproot, backend.walletScriptKind(core.ID))
}

// heldDescriptors answers listdescriptors as Core does for a wallet that holds
// the active pair of each script.
func heldDescriptors(t *testing.T, backend *CoreBackend, walletID string, scripts ...string) map[string]any {
	t.Helper()
	d, err := DescriptorFor(backend.svc.GetWalletByID(walletID), ScriptNativeSegwit, &chaincfg.RegressionNetParams)
	require.NoError(t, err)
	fingerprint := FingerprintOf("[" + d.Keys[0].Origin)
	var descs []map[string]any
	for _, script := range scripts {
		for _, internal := range []bool{false, true} {
			descs = append(descs, map[string]any{
				"desc": script + "[" + fingerprint + "/84h/1h/0h]tpub/0/*)#x", "active": true, "internal": internal, "range": []int{0, 1005},
			})
		}
	}
	return map[string]any{"descriptors": descs}
}

var singleSigScripts = []string{"tr(", "wpkh(", "pkh("}

// A Core wallet made before legacy receive holds the segwit and taproot pairs,
// and gets the legacy pair on the next load. Core refuses the used pairs again.
func TestCoreBackendAddsLegacyToAnExistingWallet(t *testing.T) {
	backend, fake, coreID := newCoreBackendFixture(t)
	fake.stubEnsureFlow()
	walletName := "wallet_" + coreID[:8]
	fake.handle("listwallets", func(bitcoindCall) (any, string) { return []string{walletName}, "" })
	fake.handle("listdescriptors", func(bitcoindCall) (any, string) { return heldDescriptors(t, backend, coreID, "tr(", "wpkh("), "" })
	fake.handle("importdescriptors", func(c bitcoindCall) (any, string) {
		var descs []ImportDescriptor
		_ = json.Unmarshal(c.Params[0], &descs)
		results := make([]map[string]any, len(descs))
		for i, d := range descs {
			results[i] = map[string]any{"success": true}
			if !strings.HasPrefix(d.Desc, "pkh(") {
				results[i] = map[string]any{"success": false, "error": map[string]any{
					"code": -4, "message": "new range must include current range = [0,1005]",
				}}
			}
		}
		return results, ""
	})

	_, err := backend.Ensure(context.Background(), coreID)
	require.NoError(t, err)

	imports := fake.callsFor("importdescriptors")
	require.NotEmpty(t, imports)
	var singleSig []ImportDescriptor
	require.NoError(t, json.Unmarshal(imports[0].Params[0], &singleSig))
	require.Len(t, singleSig, 2, "the legacy pair alone")
	for _, d := range singleSig {
		assert.Contains(t, d.Desc, "pkh([")
		assert.Contains(t, d.Desc, "/44'/1'/0']")
		assert.Equal(t, "now", d.Timestamp, "no coin waits on a legacy address the app never gave out")
	}
	assert.False(t, singleSig[0].Internal)
	assert.True(t, singleSig[1].Internal)
}

// A wallet that holds every pair gets no import, and so no rescan.
func TestCoreBackendImportsNothingIntoACompleteWallet(t *testing.T) {
	backend, fake, coreID := newCoreBackendFixture(t)
	fake.stubEnsureFlow()
	walletName := "wallet_" + coreID[:8]
	fake.handle("listwallets", func(bitcoindCall) (any, string) { return []string{walletName}, "" })
	fake.handle("listdescriptors", func(bitcoindCall) (any, string) { return heldDescriptors(t, backend, coreID, singleSigScripts...), "" })

	_, err := backend.Ensure(context.Background(), coreID)
	require.NoError(t, err)

	for _, c := range fake.callsFor("importdescriptors") {
		var descs []ImportDescriptor
		require.NoError(t, json.Unmarshal(c.Params[0], &descs))
		for _, d := range descs {
			assert.False(t, strings.HasPrefix(d.Desc, "tr(") || strings.HasPrefix(d.Desc, "wpkh(") || strings.HasPrefix(d.Desc, "pkh("),
				"Core holds %s already", d.Desc)
		}
	}
}

// A Legacy wallet on the same seed and account holds the legacy chain, so Core
// imports the segwit and taproot pairs only, and nothing more once it holds them.
func TestCoreBackendLeavesTheLegacyChainToALegacyTwin(t *testing.T) {
	backend, fake, coreID := newCoreBackendFixture(t)
	core := backend.svc.GetWalletByID(coreID)
	require.NotNil(t, core)
	_, err := backend.svc.GenerateWalletWithPath("Legacy", core.Master.Mnemonic, "", 0, "", "legacy", nil)
	require.NoError(t, err)
	fake.stubEnsureFlow()

	_, err = backend.Ensure(context.Background(), coreID)
	require.NoError(t, err)
	var singleSig []ImportDescriptor
	require.NoError(t, json.Unmarshal(fake.callsFor("importdescriptors")[0].Params[0], &singleSig))
	require.Len(t, singleSig, 4, "the segwit and taproot pairs")
	for _, d := range singleSig {
		assert.NotContains(t, d.Desc, "/44'/")
	}

	held := lo.Map(singleSig, func(d ImportDescriptor, _ int) map[string]any {
		return map[string]any{"desc": d.Desc, "active": true, "internal": d.Internal}
	})
	again := newFakeBitcoind(t)
	again.stubEnsureFlow()
	again.handle("listwallets", func(bitcoindCall) (any, string) { return []string{"wallet_" + coreID[:8]}, "" })
	again.handle("listdescriptors", func(bitcoindCall) (any, string) { return map[string]any{"descriptors": held}, "" })
	reloaded := NewCoreBackend(backend.svc, again.client(t), StaticParams(&chaincfg.RegressionNetParams), zerolog.New(zerolog.NewTestWriter(t)))
	t.Cleanup(reloaded.bip47Imports.Wait)

	_, err = reloaded.Ensure(context.Background(), coreID)
	require.NoError(t, err)
	reloaded.bip47Imports.Wait()
	for _, c := range again.callsFor("importdescriptors") {
		var descs []ImportDescriptor
		require.NoError(t, json.Unmarshal(c.Params[0], &descs))
		for _, d := range descs {
			assert.NotRegexp(t, `/(44|84|86)'/1'/0'\]`, d.Desc, "Core holds every chain of the wallet")
		}
	}
}

// A Core wallet that holds the legacy pair from before its Legacy twin came
// shows, counts and spends none of the twin's coins.
func TestCoreBackendHidesTheCoinsOfALegacyTwin(t *testing.T) {
	backend, fake, coreID := newCoreBackendFixture(t)
	core := backend.svc.GetWalletByID(coreID)
	require.NotNil(t, core)
	_, err := backend.svc.GenerateWalletWithPath("Legacy", core.Master.Mnemonic, "", 0, "", "legacy", nil)
	require.NoError(t, err)
	fake.stubEnsureFlow()
	paths := map[string]string{"segwit": "m/84h/1h/0h/0/0", "legacy": "m/44h/1h/0h/0/0"}
	fake.handle("getaddressinfo", func(c bitcoindCall) (any, string) {
		var address string
		_ = json.Unmarshal(c.Params[0], &address)
		return map[string]any{
			"address": address, "ismine": true, "hdkeypath": paths[address],
			"parent_desc": "pkh([d34db33f/44h/1h/0h]tpub.../0/*)#aaaaaaaa",
		}, ""
	})
	fake.handle("listunspent", func(bitcoindCall) (any, string) {
		return []map[string]any{
			{"txid": strings.Repeat("11", 32), "vout": 0, "address": "segwit", "amount": 1.0, "confirmations": 3, "spendable": true, "safe": true},
			{"txid": strings.Repeat("22", 32), "vout": 1, "address": "legacy", "amount": 2.0, "confirmations": 3, "spendable": true, "safe": true},
		}, ""
	})
	fake.handle("getbalances", func(bitcoindCall) (any, string) {
		return map[string]any{"mine": map[string]any{"trusted": 3.0, "untrusted_pending": 0.0, "immature": 0.0}}, ""
	})
	fake.handle("listlockunspent", func(bitcoindCall) (any, string) { return []map[string]any{}, "" })
	var locked []RawInput
	fake.handle("lockunspent", func(c bitcoindCall) (any, string) {
		var unlock bool
		require.NoError(t, json.Unmarshal(c.Params[0], &unlock))
		if !unlock {
			require.NoError(t, json.Unmarshal(c.Params[1], &locked))
		}
		return true, ""
	})
	ctx := context.Background()

	utxos, err := backend.ListUnspent(ctx, coreID)
	require.NoError(t, err)
	require.Len(t, utxos, 1)
	assert.Equal(t, "segwit", utxos[0].Address)

	trusted, _, _, err := backend.Balance(ctx, coreID)
	require.NoError(t, err)
	assert.InDelta(t, 1.0, trusted, 1e-9)

	unlock, err := backend.lockFrozenCoins(ctx, coreID, "wallet_"+coreID[:8])
	require.NoError(t, err)
	unlock()
	assert.Equal(t, []RawInput{{TxID: strings.Repeat("22", 32), Vout: 1}}, locked, "Core selection never spends a coin of the twin")
}

// A send locks the twin's coins, and listunspent then hides them. The balance
// still leaves them out.
func TestCoreBackendBalanceLeavesOutALockedCoinOfALegacyTwin(t *testing.T) {
	backend, fake, coreID := newCoreBackendFixture(t)
	core := backend.svc.GetWalletByID(coreID)
	require.NotNil(t, core)
	_, err := backend.svc.GenerateWalletWithPath("Legacy", core.Master.Mnemonic, "", 0, "", "legacy", nil)
	require.NoError(t, err)
	fake.stubEnsureFlow()
	fake.handle("getaddressinfo", func(c bitcoindCall) (any, string) {
		var address string
		_ = json.Unmarshal(c.Params[0], &address)
		return map[string]any{
			"address": address, "ismine": true, "hdkeypath": "m/44h/1h/0h/0/0",
			"parent_desc": "pkh([d34db33f/44h/1h/0h]tpub.../0/*)#aaaaaaaa",
		}, ""
	})
	fake.handle("listunspent", func(bitcoindCall) (any, string) { return []map[string]any{}, "" })
	legacyTxID := strings.Repeat("22", 32)
	fake.handle("listlockunspent", func(bitcoindCall) (any, string) {
		return []map[string]any{{"txid": legacyTxID, "vout": 1}}, ""
	})
	fake.handle("gettransaction", func(bitcoindCall) (any, string) {
		return map[string]any{"txid": legacyTxID, "confirmations": 3, "details": []map[string]any{
			{"address": "legacy", "category": "receive", "amount": 2.0, "vout": 1},
		}}, ""
	})
	fake.handle("getbalances", func(bitcoindCall) (any, string) {
		return map[string]any{"mine": map[string]any{"trusted": 3.0, "untrusted_pending": 0.0, "immature": 0.0}}, ""
	})

	trusted, _, _, err := backend.Balance(context.Background(), coreID)
	require.NoError(t, err)
	assert.InDelta(t, 1.0, trusted, 1e-9)
}

// The twin's coinbase coins that cannot be spent yet count in the twin only.
func TestCoreBackendBalanceLeavesOutTheImmatureCoinsOfALegacyTwin(t *testing.T) {
	backend, fake, coreID := newCoreBackendFixture(t)
	core := backend.svc.GetWalletByID(coreID)
	require.NotNil(t, core)
	_, err := backend.svc.GenerateWalletWithPath("Legacy", core.Master.Mnemonic, "", 0, "", "legacy", nil)
	require.NoError(t, err)
	fake.stubEnsureFlow()
	paths := map[string]string{"segwit": "m/84h/1h/0h/0/0", "legacy": "m/44h/1h/0h/0/0"}
	fake.handle("getaddressinfo", func(c bitcoindCall) (any, string) {
		var address string
		_ = json.Unmarshal(c.Params[0], &address)
		return map[string]any{
			"address": address, "ismine": true, "hdkeypath": paths[address],
			"parent_desc": "pkh([d34db33f/44h/1h/0h]tpub.../0/*)#aaaaaaaa",
		}, ""
	})
	coinbase := func(tag byte) *wire.MsgTx {
		tx := wire.NewMsgTx(2)
		tx.AddTxIn(wire.NewTxIn(wire.NewOutPoint(&chainhash.Hash{}, wire.MaxPrevOutIndex), []byte{tag, tag}, nil))
		tx.AddTxOut(wire.NewTxOut(50e8, []byte{txscript.OP_TRUE}))
		return tx
	}
	payment := wire.NewMsgTx(2)
	payment.AddTxIn(wire.NewTxIn(&wire.OutPoint{Hash: chainhash.Hash{9}}, nil, nil))
	payment.AddTxOut(wire.NewTxOut(1e8, []byte{txscript.OP_TRUE}))
	legacyReward, segwitReward := coinbase(1), coinbase(2)
	txs := map[string]*wire.MsgTx{}
	for _, tx := range []*wire.MsgTx{legacyReward, segwitReward, payment} {
		txs[tx.TxHash().String()] = tx
	}
	fake.handle("gettransaction", func(c bitcoindCall) (any, string) {
		var txid string
		_ = json.Unmarshal(c.Params[0], &txid)
		var buf bytes.Buffer
		require.NoError(t, txs[txid].Serialize(&buf))
		return map[string]any{"txid": txid, "hex": hex.EncodeToString(buf.Bytes()), "time": 1000}, ""
	})
	spendable := []map[string]any{
		{"txid": strings.Repeat("11", 32), "vout": 0, "address": "segwit", "amount": 1.0, "confirmations": 3, "safe": true},
	}
	immature := []map[string]any{
		{"txid": legacyReward.TxHash().String(), "vout": 0, "address": "legacy", "amount": 50.0, "confirmations": 5, "safe": true},
		{"txid": segwitReward.TxHash().String(), "vout": 0, "address": "segwit", "amount": 50.0, "confirmations": 9, "safe": true},
		{"txid": payment.TxHash().String(), "vout": 0, "address": "legacy", "amount": 1.0, "confirmations": 1, "safe": true},
	}
	fake.handle("listunspent", func(c bitcoindCall) (any, string) {
		if len(c.Params) == 5 {
			return append(slices.Clone(spendable), immature...), ""
		}
		return spendable, ""
	})
	fake.handle("listlockunspent", func(bitcoindCall) (any, string) { return []map[string]any{}, "" })
	fake.handle("getbalances", func(bitcoindCall) (any, string) {
		return map[string]any{"mine": map[string]any{"trusted": 1.0, "untrusted_pending": 0.0, "immature": 100.0}}, ""
	})

	trusted, _, maturing, err := backend.Balance(context.Background(), coreID)
	require.NoError(t, err)
	assert.InDelta(t, 1.0, trusted, 1e-9)
	assert.InDelta(t, 50.0, maturing, 1e-9, "a payment that came after the first list is no coinbase")
}

// A send of the twin spends only coins of the legacy chain, so the wallet
// beside it shows no row and no fee for it.
func TestCoreBackendHistoryLeavesOutTheSendsOfALegacyTwin(t *testing.T) {
	backend, fake, coreID := newCoreBackendFixture(t)
	core := backend.svc.GetWalletByID(coreID)
	require.NotNil(t, core)
	_, err := backend.svc.GenerateWalletWithPath("Legacy", core.Master.Mnemonic, "", 0, "", "legacy", nil)
	require.NoError(t, err)
	fake.stubEnsureFlow()
	net := &chaincfg.RegressionNetParams
	legacy, err := btcutil.NewAddressPubKeyHash(bytes.Repeat([]byte{1}, 20), net)
	require.NoError(t, err)
	segwit, err := btcutil.NewAddressWitnessPubKeyHash(bytes.Repeat([]byte{2}, 20), net)
	require.NoError(t, err)
	paths := map[string]string{legacy.EncodeAddress(): "m/44h/1h/0h/0/0", segwit.EncodeAddress(): "m/84h/1h/0h/0/0"}
	fake.handle("getaddressinfo", func(c bitcoindCall) (any, string) {
		var address string
		_ = json.Unmarshal(c.Params[0], &address)
		return map[string]any{
			"address": address, "ismine": true, "hdkeypath": paths[address],
			"parent_desc": "pkh([d34db33f/44h/1h/0h]tpub.../0/*)#aaaaaaaa",
		}, ""
	})

	pay := func(to btcutil.Address) []byte {
		script, err := txscript.PayToAddrScript(to)
		require.NoError(t, err)
		return script
	}
	parent := wire.NewMsgTx(2)
	parent.AddTxIn(wire.NewTxIn(&wire.OutPoint{Index: 0}, nil, nil))
	parent.AddTxOut(wire.NewTxOut(2e8, pay(legacy)))
	parent.AddTxOut(wire.NewTxOut(3e8, pay(segwit)))
	spend := func(vout uint32) *wire.MsgTx {
		tx := wire.NewMsgTx(2)
		tx.AddTxIn(wire.NewTxIn(&wire.OutPoint{Hash: parent.TxHash(), Index: vout}, nil, nil))
		tx.AddTxOut(wire.NewTxOut(1e8, pay(segwit)))
		return tx
	}
	byTwin, byWallet := spend(0), spend(1)
	txs := map[string]*wire.MsgTx{parent.TxHash().String(): parent, byTwin.TxHash().String(): byTwin, byWallet.TxHash().String(): byWallet}
	fake.handle("gettransaction", func(c bitcoindCall) (any, string) {
		var txid string
		_ = json.Unmarshal(c.Params[0], &txid)
		tx := txs[txid]
		var buf bytes.Buffer
		require.NoError(t, tx.Serialize(&buf))
		out := map[string]any{"txid": txid, "hex": hex.EncodeToString(buf.Bytes()), "time": 1000}
		if tx != parent {
			out["fee"] = -0.00001
		}
		return out, ""
	})
	rows := []map[string]any{
		{"txid": byTwin.TxHash().String(), "category": "send", "address": "bcrt1qother", "amount": -1.0, "fee": -0.00001, "vout": 0, "time": 2000},
		{"txid": byWallet.TxHash().String(), "category": "send", "address": "bcrt1qother", "amount": -1.0, "fee": -0.00001, "vout": 0, "time": 3000},
	}
	fake.handle("listtransactions", func(bitcoindCall) (any, string) { return rows, "" })
	fake.handle("listsinceblock", func(bitcoindCall) (any, string) { return map[string]any{"transactions": rows}, "" })
	fake.handle("getmempoolentry", func(bitcoindCall) (any, string) { return map[string]any{"vsize": 141}, "" })

	got, err := backend.ListTransactions(context.Background(), coreID, 100)
	require.NoError(t, err)
	assert.Equal(t, []string{byWallet.TxHash().String()}, lo.Map(got, func(tx WalletTransaction, _ int) string { return tx.TxID }))
}

// A page of the history counts only the rows the wallet shows, so a reader
// that pages until a short page reads every row.
func TestCoreBackendHistoryPagesCountTheRowsALegacyTwinLeaves(t *testing.T) {
	backend, fake, coreID := newCoreBackendFixture(t)
	core := backend.svc.GetWalletByID(coreID)
	require.NotNil(t, core)
	_, err := backend.svc.GenerateWalletWithPath("Legacy", core.Master.Mnemonic, "", 0, "", "legacy", nil)
	require.NoError(t, err)
	fake.stubEnsureFlow()
	fake.handle("getaddressinfo", func(c bitcoindCall) (any, string) {
		var address string
		_ = json.Unmarshal(c.Params[0], &address)
		path := "m/84h/1h/0h/0/0"
		if strings.HasPrefix(address, "legacy") {
			path = "m/44h/1h/0h/0/0"
		}
		return map[string]any{
			"address": address, "ismine": true, "hdkeypath": path,
			"parent_desc": "pkh([d34db33f/44h/1h/0h]tpub.../0/*)#aaaaaaaa",
		}, ""
	})
	// Oldest first: r0 to r5, where r1 and r4 pay the twin.
	var history []map[string]any
	for i := range 6 {
		address := fmt.Sprintf("segwit%d", i)
		if i == 1 || i == 4 {
			address = fmt.Sprintf("legacy%d", i)
		}
		history = append(history, map[string]any{"txid": fmt.Sprintf("r%d", i), "category": "receive", "address": address, "amount": 1.0, "vout": 0, "time": 1000 + i})
	}
	fake.handle("listtransactions", func(c bitcoindCall) (any, string) {
		var count, skip int
		require.NoError(t, json.Unmarshal(c.Params[1], &count))
		require.NoError(t, json.Unmarshal(c.Params[2], &skip))
		end := max(len(history)-skip, 0)
		return history[max(end-count, 0):end], ""
	})

	var read []string
	for skip := 0; ; {
		page, err := backend.ListTransactionsRange(context.Background(), coreID, 2, skip)
		require.NoError(t, err)
		read = append(lo.Map(page, func(tx WalletTransaction, _ int) string { return tx.TxID }), read...)
		skip += len(page)
		if len(page) < 2 {
			break
		}
	}
	assert.Equal(t, []string{"r0", "r2", "r3", "r5"}, read)
}

// A Core wallet that a legacy twin left without the legacy pair imports it
// once the twin goes.
func TestCoreBackendImportsTheLegacyPairWhenTheTwinGoes(t *testing.T) {
	backend, fake, coreID := newCoreBackendFixture(t)
	core := backend.svc.GetWalletByID(coreID)
	require.NotNil(t, core)
	legacy, err := backend.svc.GenerateWalletWithPath("Legacy", core.Master.Mnemonic, "", 0, "", "legacy", nil)
	require.NoError(t, err)
	fake.stubEnsureFlow()
	ctx := context.Background()

	_, err = backend.Ensure(ctx, coreID)
	require.NoError(t, err)
	require.NoError(t, backend.svc.DeleteWallet(legacy.ID))
	fake.handle("listwallets", func(bitcoindCall) (any, string) { return []string{"wallet_" + coreID[:8]}, "" })
	fake.handle("listdescriptors", func(bitcoindCall) (any, string) { return heldDescriptors(t, backend, coreID, "tr(", "wpkh("), "" })
	_, err = backend.Ensure(ctx, coreID)
	require.NoError(t, err)

	singleSig := lo.Filter(fake.callsFor("importdescriptors"), func(c bitcoindCall, _ int) bool {
		var descs []ImportDescriptor
		require.NoError(t, json.Unmarshal(c.Params[0], &descs))
		return len(descs) > 1
	})
	require.Len(t, singleSig, 2)
	var again []ImportDescriptor
	require.NoError(t, json.Unmarshal(singleSig[1].Params[0], &again))
	legacyPair := lo.Filter(again, func(d ImportDescriptor, _ int) bool { return strings.Contains(d.Desc, "/44'/1'/0']") })
	require.NotEmpty(t, legacyPair)
	for _, d := range legacyPair {
		assert.Equal(t, float64(RescanFrom(core)), asFloat(t, d.Timestamp), "the twin gave out legacy addresses, so Core scans for their coins")
	}
}

// coreBumpFeeFixture stubs an unconfirmed wallet transaction that pays a
// stranger and returns change, so a fee bump has both kinds of output.
func coreBumpFeeFixture(t *testing.T) (*CoreBackend, *fakeBitcoind, string, string, string) {
	t.Helper()
	backend, fake, coreID := newCoreBackendFixture(t)
	fake.stubEnsureFlow()

	paymentAddr := p2wpkhAddr(t, fixedKey(0x88), &chaincfg.RegressionNetParams)
	changeAddr := p2wpkhAddr(t, fixedKey(0x99), &chaincfg.RegressionNetParams)

	fake.handle("getmempoolentry", func(c bitcoindCall) (any, string) {
		var txid string
		_ = json.Unmarshal(c.Params[0], &txid)
		if txid != coreBumpTxid {
			// Core picks its own size and fee for the replacement, and they
			// differ from what the plan predicted.
			return map[string]any{"vsize": 162, "fees": map[string]any{"base": float64(1620) / 1e8}, "descendantcount": 1}, ""
		}
		return map[string]any{"vsize": 150, "fees": map[string]any{"base": float64(150) / 1e8}, "descendantcount": 1}, ""
	})
	fake.handle("estimatesmartfee", func(bitcoindCall) (any, string) {
		return map[string]any{"feerate": 0.00002, "blocks": 3}, ""
	})
	fake.handle("gettransaction", func(bitcoindCall) (any, string) {
		return map[string]any{"txid": coreBumpTxid, "fee": -0.00000150}, ""
	})
	// Core carries no prevout for a transaction that waits in the mempool, so
	// the funding transaction answers who owns each input.
	fake.handle("getrawtransaction", func(c bitcoindCall) (any, string) {
		if mustString(t, c.Params[0]) == coreBumpFundingTxid {
			return map[string]any{
				"txid": coreBumpFundingTxid,
				"vout": []map[string]any{
					{"value": 0.002, "n": 0, "scriptPubKey": map[string]any{"address": changeAddr, "type": "witness_v0_keyhash"}},
				},
			}, ""
		}
		return map[string]any{
			"txid":     coreBumpTxid,
			"vsize":    150,
			"locktime": 0,
			"vin":      []map[string]any{{"txid": coreBumpFundingTxid, "vout": 0, "sequence": 4294967293}},
			"vout": []map[string]any{
				{"value": 0.001, "n": 0, "scriptPubKey": map[string]any{"address": paymentAddr, "type": "witness_v0_keyhash"}},
				{"value": 0.0009985, "n": 1, "scriptPubKey": map[string]any{"address": changeAddr, "type": "witness_v0_keyhash"}},
			},
		}, ""
	})
	fake.handle("getaddressinfo", func(c bitcoindCall) (any, string) {
		var address string
		_ = json.Unmarshal(c.Params[0], &address)
		return map[string]any{
			"address":   address,
			"hdkeypath": "m/84'/1'/0'/1/0",
			"ismine":    address == changeAddr,
			"ischange":  address == changeAddr,
		}, ""
	})
	return backend, fake, coreID, paymentAddr, changeAddr
}

// serveReplacement teaches the fake to answer getrawtransaction for the
// transaction a bump broadcasts, the way Core answers for its own replacement.
func (f *fakeBitcoind) serveReplacement(t *testing.T, txid, paymentAddr string, paymentBTC float64, changeAddr string, changeBTC float64) {
	t.Helper()
	previous := f.handlers["getrawtransaction"]
	f.handle("getrawtransaction", func(c bitcoindCall) (any, string) {
		if mustString(t, c.Params[0]) == txid {
			return map[string]any{
				"txid": txid,
				"vout": []map[string]any{
					{"value": paymentBTC, "n": 0, "scriptPubKey": map[string]any{"address": paymentAddr}},
					{"value": changeBTC, "n": 1, "scriptPubKey": map[string]any{"address": changeAddr}},
				},
			}, ""
		}
		return previous(c)
	})
}

const (
	coreBumpTxid        = "77777777777777777777777777777777777777777777777777777777777777aa"
	coreBumpFundingTxid = "88888888888888888888888888888888888888888888888888888888888888bb"
)

func TestCoreBackendBumpFeeTakesItFromChange(t *testing.T) {
	backend, fake, coreID, paymentAddr, changeAddr := coreBumpFeeFixture(t)
	fake.handle("bumpfee", func(bitcoindCall) (any, string) {
		return map[string]any{"txid": "replacement-txid"}, ""
	})
	fake.serveReplacement(t, "replacement-txid", paymentAddr, 0.001, changeAddr, 0.0009838)

	result, err := backend.BumpFee(context.Background(), coreID, BumpFeeRequest{TxID: coreBumpTxid, NewFeeRate: 10})
	require.NoError(t, err)
	assert.Equal(t, "replacement-txid", result.NewTxID)
	assert.False(t, result.Plan.ReducesPayment)
	assert.Equal(t, 1, result.Plan.FeeFromVout, "the change output pays")
	assert.Equal(t, int64(1620), result.Plan.NewFeeSats, "the plan reports what the replacement really pays, not what it planned")
	assert.Equal(t, int64(1470), result.Plan.ExtraFeeSats)
	assert.InDelta(t, 10.0, result.Plan.NewFeeRate, 0.001, "the rate follows the size Core chose")
	assert.Equal(t, int64(98_380), result.Plan.AmountAfter, "the plan reports what the change output really holds")

	calls := fake.callsFor("bumpfee")
	require.Len(t, calls, 1)
	require.Len(t, calls[0].Params, 2, "bumpfee must carry the fee rate")
	var options map[string]any
	require.NoError(t, json.Unmarshal(calls[0].Params[1], &options))
	assert.Equal(t, float64(10), options["fee_rate"])
	assert.Empty(t, fake.callsFor("sendrawtransaction"), "Core builds the replacement itself")
}

func TestCoreBackendBumpFeeTakesItFromAPayment(t *testing.T) {
	backend, fake, coreID, paymentAddr, changeAddr := coreBumpFeeFixture(t)
	fake.serveReplacement(t, "rebuilt-txid", paymentAddr, 0.0009865, changeAddr, 0.0009985)
	var signedHex string
	fake.handle("signrawtransactionwithwallet", func(c bitcoindCall) (any, string) {
		signedHex = mustString(t, c.Params[0])
		return map[string]any{"hex": signedHex, "complete": true}, ""
	})
	fake.handle("sendrawtransaction", func(bitcoindCall) (any, string) { return "rebuilt-txid", "" })

	vout := 0
	result, err := backend.BumpFee(context.Background(), coreID, BumpFeeRequest{
		TxID: coreBumpTxid, NewFeeRate: 10, FeeFromVout: &vout,
	})
	require.NoError(t, err)
	assert.Equal(t, "rebuilt-txid", result.NewTxID)
	assert.True(t, result.Plan.ReducesPayment)
	assert.Equal(t, int64(98_650), result.Plan.AmountAfter)
	assert.Empty(t, fake.callsFor("bumpfee"), "Core's bumpfee refuses to touch a payment")

	raw, err := hex.DecodeString(signedHex)
	require.NoError(t, err)
	var tx wire.MsgTx
	require.NoError(t, tx.Deserialize(bytes.NewReader(raw)))
	require.Len(t, tx.TxIn, 1, "the replacement spends the same input")
	assert.Equal(t, coreBumpFundingTxid, tx.TxIn[0].PreviousOutPoint.Hash.String())
	assert.Equal(t, bip125Sequence, tx.TxIn[0].Sequence, "the replacement stays replaceable")
	require.Len(t, tx.TxOut, 2)
	assert.Equal(t, int64(98_650), tx.TxOut[0].Value, "the recipient pays the higher fee")
	assert.Equal(t, int64(99_850), tx.TxOut[1].Value, "the change keeps its amount")
}

// A cancel and a CPFP child pay only change. Core's bumpfee adds an output to
// such a transaction, so the wallet builds the replacement the plan shows.
func TestCoreBackendBumpFeeBuildsAChangeOnlyReplacement(t *testing.T) {
	backend, fake, coreID, paymentAddr, changeAddr := coreBumpFeeFixture(t)
	fake.handle("getaddressinfo", func(c bitcoindCall) (any, string) {
		return map[string]any{"address": mustString(t, c.Params[0]), "ismine": true, "ischange": true}, ""
	})
	fake.serveReplacement(t, "rebuilt-txid", paymentAddr, 0.0009865, changeAddr, 0.0009985)
	var signedHex string
	fake.handle("signrawtransactionwithwallet", func(c bitcoindCall) (any, string) {
		signedHex = mustString(t, c.Params[0])
		return map[string]any{"hex": signedHex, "complete": true}, ""
	})
	fake.handle("sendrawtransaction", func(bitcoindCall) (any, string) { return "rebuilt-txid", "" })

	preview, err := backend.PreviewBumpFee(context.Background(), coreID, BumpFeeRequest{TxID: coreBumpTxid, NewFeeRate: 10})
	require.NoError(t, err)
	require.NotNil(t, preview.Plan)

	result, err := backend.BumpFee(context.Background(), coreID, BumpFeeRequest{TxID: coreBumpTxid, NewFeeRate: 10})
	require.NoError(t, err)
	assert.Equal(t, "rebuilt-txid", result.NewTxID)
	assert.Empty(t, fake.callsFor("bumpfee"))

	raw, err := hex.DecodeString(signedHex)
	require.NoError(t, err)
	var tx wire.MsgTx
	require.NoError(t, tx.Deserialize(bytes.NewReader(raw)))
	require.Len(t, tx.TxOut, 2, "the replacement adds no output")
	require.Equal(t, 0, preview.Plan.FeeFromVout)
	assert.Equal(t, preview.Plan.AmountAfter, tx.TxOut[0].Value, "the replacement holds what the plan showed")
	assert.Equal(t, int64(99_850), tx.TxOut[1].Value)
}

// serveDeposit teaches the fake to answer for a BIP300 deposit: the treasury
// output, the address in an OP_RETURN, then change.
func (f *fakeBitcoind) serveDeposit(t *testing.T, changeAddr string, changeBTC float64) {
	t.Helper()
	previous := f.handlers["getrawtransaction"]
	f.handle("getrawtransaction", func(c bitcoindCall) (any, string) {
		if mustString(t, c.Params[0]) != coreBumpTxid {
			return previous(c)
		}
		return map[string]any{
			"txid":     coreBumpTxid,
			"vsize":    150,
			"locktime": 0,
			"vin":      []map[string]any{{"txid": coreBumpFundingTxid, "vout": 0, "sequence": 4294967293}},
			"vout": []map[string]any{
				{"value": 0.001, "n": 0, "scriptPubKey": map[string]any{"hex": "b4010951", "type": "drivechain"}},
				{"value": 0, "n": 1, "scriptPubKey": map[string]any{"hex": "6a03516131", "type": "nulldata"}},
				{"value": changeBTC, "n": 2, "scriptPubKey": map[string]any{"address": changeAddr, "type": "witness_v0_keyhash"}},
			},
		}, ""
	})
}

// A deposit's address must stay right after the treasury output, and Core's
// bumpfee can move the change in between, so the wallet builds the replacement.
func TestCoreBackendBumpFeeKeepsTheOutputsOfADeposit(t *testing.T) {
	backend, fake, coreID, _, changeAddr := coreBumpFeeFixture(t)
	fake.serveDeposit(t, changeAddr, 0.0009985)
	var signedHex string
	fake.handle("signrawtransactionwithwallet", func(c bitcoindCall) (any, string) {
		signedHex = mustString(t, c.Params[0])
		return map[string]any{"hex": signedHex, "complete": true}, ""
	})
	fake.handle("sendrawtransaction", func(bitcoindCall) (any, string) { return "rebuilt-txid", "" })

	result, err := backend.BumpFee(context.Background(), coreID, BumpFeeRequest{TxID: coreBumpTxid, NewFeeRate: 10})
	require.NoError(t, err)
	assert.Equal(t, "rebuilt-txid", result.NewTxID)
	assert.Empty(t, fake.callsFor("bumpfee"))

	raw, err := hex.DecodeString(signedHex)
	require.NoError(t, err)
	var tx wire.MsgTx
	require.NoError(t, tx.Deserialize(bytes.NewReader(raw)))
	require.Len(t, tx.TxOut, 3)
	assert.Equal(t, "b4010951", hex.EncodeToString(tx.TxOut[0].PkScript))
	assert.Equal(t, int64(100_000), tx.TxOut[0].Value, "the deposit keeps its amount")
	assert.Equal(t, "6a03516131", hex.EncodeToString(tx.TxOut[1].PkScript), "the address stays at output 1")
	assert.Equal(t, int64(98_500), tx.TxOut[2].Value, "the change pays the higher fee")
}

// A coin Core adds would come with its own outputs, so a deposit whose change
// cannot pay the higher fee has no replacement.
func TestCoreBackendBumpFeeAddsNoCoinToADeposit(t *testing.T) {
	backend, fake, coreID, _, changeAddr := coreBumpFeeFixture(t)
	fake.serveDeposit(t, changeAddr, 0.00001)

	preview, err := backend.PreviewBumpFee(context.Background(), coreID, BumpFeeRequest{TxID: coreBumpTxid, NewFeeRate: 10})
	require.NoError(t, err)
	assert.Nil(t, preview.Plan)
	assert.False(t, preview.AddsInputs)
	assert.NotEmpty(t, preview.Reason)

	_, err = backend.BumpFee(context.Background(), coreID, BumpFeeRequest{TxID: coreBumpTxid, NewFeeRate: 10})
	require.Error(t, err)
	assert.Empty(t, fake.callsFor("bumpfee"))
}

func TestCoreBackendPreviewBumpFeeReportsTheOutputs(t *testing.T) {
	backend, _, coreID, paymentAddr, changeAddr := coreBumpFeeFixture(t)

	preview, err := backend.PreviewBumpFee(context.Background(), coreID, BumpFeeRequest{TxID: coreBumpTxid, NewFeeRate: 10})
	require.NoError(t, err)
	assert.Equal(t, int64(150), preview.OldFeeSats)
	assert.Equal(t, int64(150), preview.VsizeVBytes)
	assert.Equal(t, 1, preview.InputCount)
	require.Len(t, preview.Outputs, 2)
	assert.Equal(t, paymentAddr, preview.Outputs[0].Address)
	assert.False(t, preview.Outputs[0].IsChange)
	assert.Equal(t, changeAddr, preview.Outputs[1].Address)
	assert.True(t, preview.Outputs[1].IsChange)
	require.NotNil(t, preview.Plan)
	assert.Equal(t, int64(1350), preview.Plan.ExtraFeeSats)
}

// Core's bumpfee pays the fee an unconfirmed parent lacks, so the plan pays it
// too: 10 sat/vB over the 150 vB parent at 1 sat/vB adds 1350 sats.
func TestCoreBackendPreviewBumpFeePaysTheGapOfAnUnconfirmedParent(t *testing.T) {
	backend, fake, coreID, _, _ := coreBumpFeeFixture(t)
	fake.handle("getmempoolentry", func(bitcoindCall) (any, string) {
		return map[string]any{
			"vsize": 150, "fees": map[string]any{"base": float64(150) / 1e8},
			"descendantcount": 1, "depends": []string{coreBumpFundingTxid},
		}, ""
	})
	fake.handle("getmempoolancestors", func(bitcoindCall) (any, string) {
		return map[string]any{
			coreBumpFundingTxid: map[string]any{"vsize": 150, "fees": map[string]any{"base": float64(150) / 1e8}},
		}, ""
	})

	preview, err := backend.PreviewBumpFee(context.Background(), coreID, BumpFeeRequest{TxID: coreBumpTxid, NewFeeRate: 10})
	require.NoError(t, err)
	require.NotNil(t, preview.Plan)
	assert.Equal(t, int64(10*300-150), preview.Plan.NewFeeSats)
	assert.Equal(t, int64(10*300-150-150), preview.Plan.ExtraFeeSats)
	assert.Equal(t, int64(99_850-(10*300-150-150)), preview.Plan.AmountAfter)
}

// A transaction this wallet does not fund has no replacement to build: Core
// reports no fee for it, and the rebuild could never sign its inputs.
func TestCoreBackendPreviewBumpFeeMempoolErrors(t *testing.T) {
	t.Run("Core stops", func(t *testing.T) {
		backend, fake, walletID, _, _ := coreBumpFeeFixture(t)
		_, err := backend.Ensure(t.Context(), walletID)
		require.NoError(t, err)
		fake.srv.Close()

		_, err = backend.PreviewBumpFee(t.Context(), walletID, BumpFeeRequest{TxID: coreBumpTxid})
		require.Equal(t, connect.CodeUnavailable, connect.CodeOf(err))
		require.ErrorContains(t, err, "could not read the mempool")
	})
}

func TestCoreBackendPreviewBumpFeeRefusesForeignInputs(t *testing.T) {
	backend, fake, coreID, _, _ := coreBumpFeeFixture(t)
	fake.handle("gettransaction", func(bitcoindCall) (any, string) {
		return map[string]any{"txid": coreBumpTxid}, ""
	})

	preview, err := backend.PreviewBumpFee(context.Background(), coreID, BumpFeeRequest{TxID: coreBumpTxid, NewFeeRate: 10})
	require.NoError(t, err)
	assert.Nil(t, preview.Plan)
	assert.Contains(t, preview.Reason, "signs none of the inputs")

	vout := 0
	_, err = backend.BumpFee(context.Background(), coreID, BumpFeeRequest{TxID: coreBumpTxid, NewFeeRate: 10, FeeFromVout: &vout})
	require.Error(t, err, "a replacement it cannot sign must not reach the node")
	assert.Empty(t, fake.callsFor("sendrawtransaction"))
}

// A rebuild signs every input again. A transaction with an input this wallet
// cannot sign — a sidechain CTIP, or a collaborative send — has no rebuild.
func TestCoreBackendPreviewBumpFeeRefusesAPartlyOwnedTransaction(t *testing.T) {
	backend, fake, coreID, _, _ := coreBumpFeeFixture(t)
	// Core counts only the wallet's own debit, so its fee falls short of the
	// fee the mempool reports when a foreign input helps fund the transaction.
	fake.handle("gettransaction", func(bitcoindCall) (any, string) {
		return map[string]any{"txid": coreBumpTxid, "fee": -0.00000100}, ""
	})

	for _, req := range []BumpFeeRequest{
		{TxID: coreBumpTxid, NewFeeRate: 10},
		{TxID: coreBumpTxid, NewFeeRate: 10, FeeFromVout: intPtr(0)},
	} {
		preview, err := backend.PreviewBumpFee(context.Background(), coreID, req)
		require.NoError(t, err)
		assert.Nil(t, preview.Plan)
		assert.False(t, preview.CanReplace, "neither Core's bumpfee nor a rebuild can sign it")
		assert.Contains(t, preview.Reason, "only part of the inputs")
	}
}

// A transaction that already carries a child has no replacement: it must outpay
// the child too, and Core's own bumpfee refuses such a parent.
func TestCoreBackendPreviewBumpFeeRefusesAParentWithAChild(t *testing.T) {
	backend, fake, coreID, _, _ := coreBumpFeeFixture(t)
	fake.handle("getmempoolentry", func(bitcoindCall) (any, string) {
		return map[string]any{"vsize": 150, "fees": map[string]any{"base": float64(150) / 1e8}, "descendantcount": 2}, ""
	})

	preview, err := backend.PreviewBumpFee(context.Background(), coreID, BumpFeeRequest{TxID: coreBumpTxid, NewFeeRate: 10})
	require.NoError(t, err)
	assert.Nil(t, preview.Plan)
	assert.False(t, preview.CanReplace)
	assert.True(t, preview.HasChild, "a child transaction cannot speed this one up either")
	assert.Contains(t, preview.Reason, "already spends this one")
	change := preview.Outputs[1]
	assert.True(t, change.IsMine)
	assert.True(t, change.Spent, "the child of this wallet spends the change")
}

// A recipient that spends the payment leaves the change unspent, so a child of
// this wallet can still lift the transaction.
func TestCoreBackendPreviewBumpFeeKeepsTheChangeWhenTheRecipientSpends(t *testing.T) {
	backend, fake, coreID, _, _ := coreBumpFeeFixture(t)
	fake.handle("getmempoolentry", func(bitcoindCall) (any, string) {
		return map[string]any{"vsize": 150, "fees": map[string]any{"base": float64(150) / 1e8}, "descendantcount": 2}, ""
	})
	fake.handle("gettxout", func(c bitcoindCall) (any, string) {
		var txid string
		var vout int
		_ = json.Unmarshal(c.Params[0], &txid)
		_ = json.Unmarshal(c.Params[1], &vout)
		require.Equal(t, coreBumpTxid, txid)
		require.Equal(t, 1, vout, "only an output of this wallet needs a read")
		return map[string]any{"value": 0.0009985, "confirmations": 0}, ""
	})

	preview, err := backend.PreviewBumpFee(context.Background(), coreID, BumpFeeRequest{TxID: coreBumpTxid, NewFeeRate: 10})
	require.NoError(t, err)
	assert.Nil(t, preview.Plan)
	assert.True(t, preview.HasChild)
	assert.Equal(t, "the recipient already spends this payment, so it has no replacement", preview.Reason)
	assert.False(t, preview.Outputs[0].Spent, "the payment is not an output of this wallet")
	assert.True(t, preview.Outputs[1].IsMine)
	assert.False(t, preview.Outputs[1].Spent, "a child can still spend the change")
}

// A node that cannot read an output fails the preview, so the dialog never
// offers a child it could not check.
func TestCoreBackendPreviewBumpFeeReturnsAFailedOutputRead(t *testing.T) {
	backend, fake, coreID, _, _ := coreBumpFeeFixture(t)
	fake.handle("getmempoolentry", func(bitcoindCall) (any, string) {
		return map[string]any{"vsize": 150, "fees": map[string]any{"base": float64(150) / 1e8}, "descendantcount": 2}, ""
	})
	fake.handle("gettxout", func(bitcoindCall) (any, string) { return nil, "node is warming up" })

	_, err := backend.PreviewBumpFee(context.Background(), coreID, BumpFeeRequest{TxID: coreBumpTxid, NewFeeRate: 10})
	require.Error(t, err)
	assert.Contains(t, err.Error(), "node is warming up")
}

func intPtr(v int) *int { return &v }

// A send that asks to stay replaceable must carry BIP125 sequences, so a fee
// bump can follow it. createrawtransaction cannot set them.
func TestCoreBackendReplaceableSendSignalsBip125(t *testing.T) {
	for _, tc := range []struct {
		name string
		req  func(dest string) SendRequest
	}{
		{name: "replaceable", req: func(dest string) SendRequest {
			return SendRequest{DestinationsSats: map[string]int64{dest: 500_000}, FixedFeeSats: 1_000, Replaceable: true}
		}},
		{name: "deposit", req: func(string) SendRequest {
			return SendRequest{
				RawOutputs:   []TxOutSpec{{RawScriptHex: "b4010951", AmountSats: 500_000}},
				OpReturnHex:  hex.EncodeToString([]byte("QaDeposit")),
				FixedFeeSats: 1_000,
			}
		}},
	} {
		t.Run(tc.name, func(t *testing.T) { testCoreSendSignalsBip125(t, tc.req) })
	}
}

func testCoreSendSignalsBip125(t *testing.T, req func(dest string) SendRequest) {
	backend, fake, coreID := newCoreBackendFixture(t)
	fake.stubEnsureFlow()
	dest := p2wpkhAddr(t, fixedKey(0x21), &chaincfg.RegressionNetParams)

	fake.handle("listunspent", func(bitcoindCall) (any, string) {
		return []map[string]any{
			{"txid": coreBumpFundingTxid, "vout": 0, "amount": 0.01, "spendable": true, "safe": true, "confirmations": 3},
		}, ""
	})
	fake.handle("getrawchangeaddress", func(bitcoindCall) (any, string) {
		return p2wpkhAddr(t, fixedKey(0x22), &chaincfg.RegressionNetParams), ""
	})
	var signedHex string
	fake.handle("signrawtransactionwithwallet", func(c bitcoindCall) (any, string) {
		signedHex = mustString(t, c.Params[0])
		return map[string]any{"hex": signedHex, "complete": true}, ""
	})
	fake.handle("sendrawtransaction", func(bitcoindCall) (any, string) { return "sent-txid", "" })

	_, err := backend.Send(context.Background(), coreID, req(dest))
	require.NoError(t, err)

	assert.Empty(t, fake.callsFor("createrawtransaction"),
		"createrawtransaction cannot signal BIP125, so the send builds the transaction itself")
	raw, err := hex.DecodeString(signedHex)
	require.NoError(t, err)
	var tx wire.MsgTx
	require.NoError(t, tx.Deserialize(bytes.NewReader(raw)))
	require.NotEmpty(t, tx.TxIn)
	for i, in := range tx.TxIn {
		assert.Equal(t, bip125Sequence, in.Sequence, "input %d does not signal BIP125", i)
	}
}

// The node replaces a transaction that does not signal BIP125, so the preview
// plans a bump of one.
func TestCoreBackendPreviewBumpFeePlansAFinalTransaction(t *testing.T) {
	backend, fake, coreID, paymentAddr, changeAddr := coreBumpFeeFixture(t)
	fake.handle("getrawtransaction", func(c bitcoindCall) (any, string) {
		if mustString(t, c.Params[0]) == coreBumpFundingTxid {
			return map[string]any{
				"txid": coreBumpFundingTxid,
				"vout": []map[string]any{{"value": 0.002, "n": 0, "scriptPubKey": map[string]any{"address": changeAddr}}},
			}, ""
		}
		return map[string]any{
			"txid":     coreBumpTxid,
			"vsize":    150,
			"locktime": 0,
			"vin":      []map[string]any{{"txid": coreBumpFundingTxid, "vout": 0, "sequence": 4294967295}},
			"vout": []map[string]any{
				{"value": 0.001, "n": 0, "scriptPubKey": map[string]any{"address": paymentAddr}},
				{"value": 0.0009985, "n": 1, "scriptPubKey": map[string]any{"address": changeAddr}},
			},
		}, ""
	})

	preview, err := backend.PreviewBumpFee(context.Background(), coreID, BumpFeeRequest{TxID: coreBumpTxid, NewFeeRate: 10})
	require.NoError(t, err)
	assert.True(t, preview.CanReplace)
	assert.Empty(t, preview.Reason)
	require.NotNil(t, preview.Plan)
	assert.Equal(t, int64(1500), preview.Plan.NewFeeSats)
}

// Core adds a coin when the change cannot pay the higher fee, so the change
// path holds even when the planner finds no room in that output.
func TestCoreBackendBumpFeeRefusesARateUnderTheFloor(t *testing.T) {
	for _, tc := range []struct {
		name     string
		noChange bool
	}{
		{name: "change"},
		{name: "no change", noChange: true},
	} {
		t.Run(tc.name, func(t *testing.T) {
			backend, fake, coreID, _, _ := coreBumpFeeFixture(t)
			if tc.noChange {
				previous := fake.handlers["getrawtransaction"]
				fake.handle("getrawtransaction", func(c bitcoindCall) (any, string) {
					result, err := previous(c)
					if mustString(t, c.Params[0]) == coreBumpTxid {
						tx := result.(map[string]any)
						tx["vout"] = tx["vout"].([]map[string]any)[:1]
					}
					return result, err
				})
			}
			req := BumpFeeRequest{TxID: coreBumpTxid, NewFeeRate: 1}

			preview, err := backend.PreviewBumpFee(context.Background(), coreID, req)
			require.NoError(t, err)
			assert.True(t, preview.CanReplace)
			assert.False(t, preview.AddsInputs)
			assert.Nil(t, preview.Plan)
			assert.Contains(t, preview.Reason, "use 3 sat/vB or more")

			_, err = backend.BumpFee(context.Background(), coreID, req)
			require.Error(t, err)
			assert.Equal(t, connect.CodeFailedPrecondition, connect.CodeOf(err))
			assert.Empty(t, fake.callsFor("bumpfee"))
			assert.Empty(t, fake.callsFor("sendrawtransaction"))
		})
	}
}

func TestCoreBackendPreviewBumpFeeAddsInputsForTheChangePath(t *testing.T) {
	for _, tc := range []struct {
		name       string
		vout       *int
		noChange   bool
		addsInputs bool
	}{
		{name: "change", addsInputs: true},
		{name: "selected change", vout: intPtr(1), addsInputs: true},
		{name: "no change", noChange: true, addsInputs: true},
		{name: "payment", vout: intPtr(0)},
		{name: "absent output", vout: intPtr(2)},
	} {
		t.Run(tc.name, func(t *testing.T) {
			backend, fake, coreID, paymentAddr, changeAddr := coreBumpFeeFixture(t)
			if tc.noChange {
				previous := fake.handlers["getrawtransaction"]
				fake.handle("getrawtransaction", func(c bitcoindCall) (any, string) {
					result, err := previous(c)
					if mustString(t, c.Params[0]) == coreBumpTxid {
						tx := result.(map[string]any)
						outputs := tx["vout"].([]map[string]any)
						outputs[0]["value"] = 0.0019985
						tx["vout"] = outputs[:1]
					}
					return result, err
				})
			}
			fake.handle("bumpfee", func(bitcoindCall) (any, string) {
				return map[string]any{"txid": "replacement-txid"}, ""
			})
			previous := fake.handlers["getmempoolentry"]
			fake.handle("getmempoolentry", func(c bitcoindCall) (any, string) {
				if mustString(t, c.Params[0]) == "replacement-txid" {
					return map[string]any{"vsize": 230, "fees": map[string]any{"base": 0.0023}}, ""
				}
				return previous(c)
			})
			fake.serveReplacement(t, "replacement-txid", paymentAddr, 0.001, changeAddr, 0.0007)
			req := BumpFeeRequest{TxID: coreBumpTxid, NewFeeRate: 1000, FeeFromVout: tc.vout}

			preview, err := backend.PreviewBumpFee(context.Background(), coreID, req)
			require.NoError(t, err)
			assert.Equal(t, tc.addsInputs, preview.AddsInputs)
			assert.Nil(t, preview.Plan)

			result, err := backend.BumpFee(context.Background(), coreID, req)
			if !tc.addsInputs {
				require.Error(t, err)
				assert.Empty(t, fake.callsFor("bumpfee"))
				assert.Empty(t, fake.callsFor("sendrawtransaction"))
				return
			}
			require.NoError(t, err)
			assert.Equal(t, "replacement-txid", result.NewTxID)
			assert.False(t, result.Plan.ReducesPayment)
			assert.Equal(t, int64(150), result.Plan.OldFeeSats)
			assert.Equal(t, int64(230_000), result.Plan.NewFeeSats)
			assert.Equal(t, int64(229_850), result.Plan.ExtraFeeSats)
			assert.InDelta(t, 1000.0, result.Plan.NewFeeRate, 0.001)
			if !tc.noChange {
				assert.Equal(t, 1, result.Plan.FeeFromVout)
				assert.Equal(t, int64(99_850), result.Plan.AmountBefore)
				assert.Equal(t, int64(70_000), result.Plan.AmountAfter)
			}
			calls := fake.callsFor("bumpfee")
			require.Len(t, calls, 1)
			var options map[string]any
			require.NoError(t, json.Unmarshal(calls[0].Params[1], &options))
			assert.Equal(t, float64(1000), options["fee_rate"])
			assert.Empty(t, fake.callsFor("sendrawtransaction"))
		})
	}
}

// A marker that reaches no disk still stops the next import, and the import
// after a restart then rescans from genesis again.
func TestMarkBip47NotificationImportedRollsBackOnSaveFailure(t *testing.T) {
	svc := newTestService(t)
	w, err := svc.GenerateWallet("Core", "", "", testSlots)
	require.NoError(t, err)

	// A directory at the wallet file's path fails the write on every platform.
	path := svc.walletFilePath()
	require.NoError(t, os.Remove(path))
	require.NoError(t, os.Mkdir(path, 0o755))

	err = svc.MarkBip47NotificationImported(w.ID, chaincfg.RegressionNetParams.Name)
	require.Error(t, err)
	assert.False(t, svc.GetWalletByID(w.ID).Bip47NotificationImported[chaincfg.RegressionNetParams.Name])
}

// stubEnsureFlowBip47Unloaded serves the wallet creation, then answers every
// call that reaches the wallet itself the way Core does while it still loads it.
func (f *fakeBitcoind) stubEnsureFlowBip47Unloaded() {
	f.stubEnsureFlow()
	const notLoaded = "Requested wallet does not exist or is not loaded"
	f.handle("getaddressinfo", func(bitcoindCall) (any, string) { return nil, notLoaded })
	f.handle("importdescriptors", func(c bitcoindCall) (any, string) {
		var descs []ImportDescriptor
		_ = json.Unmarshal(c.Params[0], &descs)
		// The notification import carries one descriptor; the single-sig batch
		// carries the BIP84 and BIP86 pairs.
		if len(descs) == 1 {
			return nil, notLoaded
		}
		results := make([]map[string]any, len(descs))
		for i := range results {
			results[i] = map[string]any{"success": true}
		}
		return results, ""
	})
}

// Core lists a wallet before it finishes loading it, so the BIP47 import can
// answer "not loaded" for a wallet that just reported created. Caching the name
// then points every later balance and history call at a wallet Core does not
// hold, which is how one slow start turns into a permanent -18 loop.
func TestEnsureDoesNotCacheAWalletCoreDoesNotHold(t *testing.T) {
	backend, fake, coreID := newCoreBackendFixture(t)
	fake.stubEnsureFlowBip47Unloaded()

	_, err := backend.Ensure(context.Background(), coreID)
	require.Error(t, err)
	assert.Contains(t, err.Error(), "does not exist or is not loaded")

	_, cached := backend.coreWallets[coreID]
	assert.False(t, cached, "a wallet Core does not hold must not be cached")
}

// A wallet that goes away after it was cached leaves a name no call can use.
// The next Ensure loads it again rather than handing the stale name back.
func TestEnsureReloadsAfterTheCachedWalletGoesAway(t *testing.T) {
	backend, fake, coreID := newCoreBackendFixture(t)
	fake.stubEnsureFlow()

	name, err := backend.Ensure(context.Background(), coreID)
	require.NoError(t, err)
	backend.bip47Imports.Wait()

	// Core drops the wallet, and the pending BIP47 retry comes due.
	fake.stubEnsureFlowBip47Unloaded()
	backend.bip47NotifRetry[coreID] = time.Now().Add(-time.Second)

	_, err = backend.Ensure(context.Background(), coreID)
	require.Error(t, err, "the stale name must not come back as a success")

	_, cached := backend.coreWallets[coreID]
	assert.False(t, cached, "the stale entry must be dropped")
	assert.Equal(t, "wallet_"+coreID[:8], name)
}

// Balance reads the wallet through the same cache, so a name Core stopped
// holding must not reach getbalance. This is the path that produced the
// repeating "balance failed: getbalance RPC error -18" on a slow Core start.
func TestBalanceReloadsRatherThanReadAStaleWallet(t *testing.T) {
	backend, fake, coreID := newCoreBackendFixture(t)
	fake.stubEnsureFlow()

	_, err := backend.Ensure(context.Background(), coreID)
	require.NoError(t, err)
	backend.bip47Imports.Wait()

	// Core drops the wallet, and the pending BIP47 retry comes due.
	fake.stubEnsureFlowBip47Unloaded()
	backend.bip47NotifRetry[coreID] = time.Now().Add(-time.Second)

	_, _, _, err = backend.Balance(context.Background(), coreID)
	require.Error(t, err, "a stale name must not reach getbalances")

	assert.Empty(t, fake.callsFor("getbalances"), "no balance call may go to a wallet Core does not hold")
	_, cached := backend.coreWallets[coreID]
	assert.False(t, cached, "the stale entry must be dropped")
}

// A rescanning wallet is loaded and it keeps serving. Core refuses a new import
// while it rescans, and that can run for hours, so refusing the wallet over it
// would take balances away for the whole rescan. A live server answers
// exactly this during a Core start.
func TestARescanningWalletKeepsServing(t *testing.T) {
	backend, fake, coreID := newCoreBackendFixture(t)
	fake.stubEnsureFlow()
	fake.handle("importdescriptors", func(c bitcoindCall) (any, string) {
		var descs []ImportDescriptor
		_ = json.Unmarshal(c.Params[0], &descs)
		if len(descs) == 1 {
			return nil, "Wallet is currently rescanning. Abort existing rescan or wait."
		}
		results := make([]map[string]any, len(descs))
		for i := range results {
			results[i] = map[string]any{"success": true}
		}
		return results, ""
	})

	name, err := backend.Ensure(context.Background(), coreID)
	require.NoError(t, err, "a rescan must not take the wallet away")
	backend.bip47Imports.Wait()
	assert.Equal(t, "wallet_"+coreID[:8], name)

	cached, ok := backend.coreWallets[coreID]
	assert.True(t, ok, "a loaded wallet stays cached through a rescan")
	assert.Equal(t, name, cached)
	_, pending := backend.bip47NotifRetry[coreID]
	assert.True(t, pending, "the notification import retries once the rescan ends")
}

// switchFixture serves a Core whose first notification import rescans until
// endRescan, then answers lateErr, or success when lateErr is empty.
type switchFixture struct {
	backend   *CoreBackend
	fake      *fakeBitcoind
	coreID    string
	params    atomic.Pointer[chaincfg.Params]
	endRescan func()
}

func newSwitchFixture(t *testing.T, lateErr string) *switchFixture {
	t.Helper()
	svc := newTestService(t)
	_, err := svc.GenerateWallet("Enforcer", "", "", testSlots)
	require.NoError(t, err)
	core, err := svc.GenerateWallet("Core", "", "", testSlots)
	require.NoError(t, err)

	f := &switchFixture{fake: newFakeBitcoind(t), coreID: core.ID}
	f.fake.stubEnsureFlow()
	rescan := make(chan struct{})
	var once sync.Once
	f.endRescan = func() { once.Do(func() { close(rescan) }) }
	var mu sync.Mutex
	first := true
	f.fake.handle("importdescriptors", func(c bitcoindCall) (any, string) {
		var descs []ImportDescriptor
		_ = json.Unmarshal(c.Params[0], &descs)
		if len(descs) == 1 {
			mu.Lock()
			late := first
			first = false
			mu.Unlock()
			if late {
				<-rescan
				if lateErr != "" {
					return nil, lateErr
				}
			}
		}
		results := make([]map[string]any, len(descs))
		for i := range results {
			results[i] = map[string]any{"success": true}
		}
		return results, ""
	})
	f.params.Store(&chaincfg.RegressionNetParams)
	f.backend = NewCoreBackend(svc, f.fake.client(t), ParamsFunc(f.params.Load), zerolog.New(zerolog.NewTestWriter(t)))
	t.Cleanup(f.backend.bip47Imports.Wait)
	t.Cleanup(f.endRescan)

	_, err = f.backend.Ensure(context.Background(), core.ID)
	require.NoError(t, err)
	require.Eventually(t, func() bool { return len(f.fake.callsFor("importdescriptors")) == 2 }, 5*time.Second, 10*time.Millisecond)
	return f
}

func (f *switchFixture) switchTo(net *chaincfg.Params) {
	f.params.Store(net)
	f.backend.ResetNetworkState()
}

func (f *switchFixture) imported(net string) bool {
	f.backend.mu.Lock()
	defer f.backend.mu.Unlock()
	return f.backend.svc.GetWalletByID(f.coreID).Bip47NotificationImported[net]
}

// A network switch can land while an import still rescans. The new network's
// wallet imports its own key, and the old import's outcome leaves it alone.
func TestANetworkSwitchDuringAnImportImportsForTheNewNetwork(t *testing.T) {
	f := newSwitchFixture(t, "")

	f.switchTo(&chaincfg.SigNetParams)
	_, err := f.backend.Ensure(context.Background(), f.coreID)
	require.NoError(t, err)
	require.Eventually(t, func() bool { return f.imported(chaincfg.SigNetParams.Name) }, 5*time.Second, 10*time.Millisecond,
		"the new network imports its key while the old import still rescans")

	f.endRescan()
	f.backend.bip47Imports.Wait()
	assert.True(t, f.imported(chaincfg.RegressionNetParams.Name))
	assert.Equal(t, 2, notificationImports(t, f.fake))
}

// A switch away and back can land while the first import still rescans. Its
// late answer belongs to an older generation and leaves the new state alone.
func TestALateImportAnswerLeavesTheSameNetworkAlone(t *testing.T) {
	f := newSwitchFixture(t, "Requested wallet does not exist or is not loaded")

	f.switchTo(&chaincfg.SigNetParams)
	f.switchTo(&chaincfg.RegressionNetParams)
	_, err := f.backend.Ensure(context.Background(), f.coreID)
	require.NoError(t, err)
	require.Eventually(t, func() bool { return f.imported(chaincfg.RegressionNetParams.Name) }, 5*time.Second, 10*time.Millisecond)

	f.endRescan()
	f.backend.bip47Imports.Wait()
	_, cached := f.backend.coreWallets[f.coreID]
	assert.True(t, cached, "a late answer must not evict the wallet")
	assert.Empty(t, f.backend.bip47NotifRetry, "a late answer must not schedule a retry")
}

// ownNotificationKey is the key the BIP47 engine gives EnsureNotificationWatched.
func ownNotificationKey(t *testing.T, w *WalletData) WatchKey {
	t.Helper()
	net := &chaincfg.RegressionNetParams
	priv, _, err := bip47.DeriveOwnNotificationKey(w.Master.SeedHex, net)
	require.NoError(t, err)
	wif, err := btcutil.NewWIF(priv, net, true)
	require.NoError(t, err)
	return WatchKey{WIF: wif.String(), RescanFrom: RescanFrom(w)}
}

type lockedLog struct {
	mu  sync.Mutex
	buf bytes.Buffer
}

func (l *lockedLog) Write(p []byte) (int, error) {
	l.mu.Lock()
	defer l.mu.Unlock()
	return l.buf.Write(p)
}

func (l *lockedLog) String() string {
	l.mu.Lock()
	defer l.mu.Unlock()
	return l.buf.String()
}

// Core rescans from the key's timestamp on every import, so a key it holds gets
// no second import from the engine tick or from the next start.
func TestEnsureNotificationWatchedLeavesAnImportedKeyAlone(t *testing.T) {
	backend, fake, coreID := newCoreBackendFixture(t)
	fake.stubEnsureFlow()
	ctx := context.Background()

	_, err := backend.Ensure(ctx, coreID)
	require.NoError(t, err)
	backend.bip47Imports.Wait()
	require.Equal(t, 1, notificationImports(t, fake))

	restarted := NewCoreBackend(backend.svc, fake.client(t), StaticParams(&chaincfg.RegressionNetParams), zerolog.New(zerolog.NewTestWriter(t)))
	t.Cleanup(restarted.bip47Imports.Wait)
	key := ownNotificationKey(t, backend.svc.GetWalletByID(coreID))
	for _, b := range []*CoreBackend{backend, restarted} {
		for range 3 {
			require.NoError(t, b.EnsureNotificationWatched(ctx, coreID, key))
		}
		b.bip47Imports.Wait()
	}
	assert.Equal(t, 1, notificationImports(t, fake))
}

// Core refuses an import while a rescan holds the wallet. That is a wait: the
// ticks send no import of their own, and the backend logs no warning.
func TestARescanningWalletGetsNoImportPerTick(t *testing.T) {
	backend, fake, coreID := newCoreBackendFixture(t)
	fake.stubEnsureFlow()
	var logs lockedLog
	backend.log = zerolog.New(&logs)
	fake.handle("importdescriptors", func(c bitcoindCall) (any, string) {
		var descs []ImportDescriptor
		_ = json.Unmarshal(c.Params[0], &descs)
		if len(descs) == 1 {
			return nil, "Wallet is currently rescanning. Abort existing rescan or wait."
		}
		results := make([]map[string]any, len(descs))
		for i := range results {
			results[i] = map[string]any{"success": true}
		}
		return results, ""
	})
	ctx := context.Background()
	key := ownNotificationKey(t, backend.svc.GetWalletByID(coreID))

	_, err := backend.Ensure(ctx, coreID)
	require.NoError(t, err)
	backend.bip47Imports.Wait()
	for range 10 {
		require.NoError(t, backend.EnsureNotificationWatched(ctx, coreID, key))
	}
	backend.bip47Imports.Wait()
	assert.Equal(t, 1, notificationImports(t, fake), "the ticks inside one backoff send no import")

	for range 5 {
		backend.mu.Lock()
		backend.bip47NotifRetry[coreID] = time.Time{}
		backend.mu.Unlock()
		require.NoError(t, backend.EnsureNotificationWatched(ctx, coreID, key))
		backend.bip47Imports.Wait()
	}
	assert.Equal(t, 6, notificationImports(t, fake), "one refused import for each backoff")
	assert.NotContains(t, logs.String(), `"level":"warn"`)
	assert.Equal(t, 1, strings.Count(logs.String(), "bip47 notification import waits"))
	assert.False(t, backend.svc.GetWalletByID(coreID).Bip47NotificationImported[chaincfg.RegressionNetParams.Name])
}

// A fresh wallet imports its notification key one time, from its birthday. The
// rescan outlasts any client timeout, so the backend waits for Core's answer and
// sends no second import while the rescan runs.
func TestAFreshWalletImportsItsNotificationKeyOnce(t *testing.T) {
	backend, fake, coreID := newCoreBackendFixture(t)
	fake.stubEnsureFlow()
	var mu sync.Mutex
	landed := false
	rescan := make(chan struct{})
	var once sync.Once
	endRescan := func() { once.Do(func() { close(rescan) }) }
	t.Cleanup(endRescan)
	fake.handle("getaddressinfo", func(c bitcoindCall) (any, string) {
		var address string
		_ = json.Unmarshal(c.Params[0], &address)
		mu.Lock()
		defer mu.Unlock()
		return map[string]any{"address": address, "ismine": landed}, ""
	})
	fake.handle("importdescriptors", func(c bitcoindCall) (any, string) {
		var descs []ImportDescriptor
		_ = json.Unmarshal(c.Params[0], &descs)
		if len(descs) == 1 {
			<-rescan
			mu.Lock()
			landed = true
			mu.Unlock()
		}
		results := make([]map[string]any, len(descs))
		for i := range results {
			results[i] = map[string]any{"success": true}
		}
		return results, ""
	})
	ctx := context.Background()
	imported := func() bool {
		return backend.svc.GetWalletByID(coreID).Bip47NotificationImported[chaincfg.RegressionNetParams.Name]
	}

	_, err := backend.Ensure(ctx, coreID)
	require.NoError(t, err, "the load does not wait for the rescan")
	require.Eventually(t, func() bool { return len(fake.callsFor("importdescriptors")) == 2 }, 5*time.Second, 10*time.Millisecond)

	key := ownNotificationKey(t, backend.svc.GetWalletByID(coreID))
	for range 5 {
		require.NoError(t, backend.EnsureNotificationWatched(ctx, coreID, key))
	}
	assert.Equal(t, 1, notificationImports(t, fake), "no second import while the rescan runs")
	assert.False(t, imported())

	endRescan()
	backend.bip47Imports.Wait()
	require.True(t, imported())
	for range 5 {
		require.NoError(t, backend.EnsureNotificationWatched(ctx, coreID, key))
	}
	backend.bip47Imports.Wait()
	require.Equal(t, 1, notificationImports(t, fake))

	var notif []ImportDescriptor
	require.NoError(t, json.Unmarshal(fake.callsFor("importdescriptors")[1].Params[0], &notif))
	require.Len(t, notif, 1)
	assert.Equal(t, float64(backend.svc.GetWalletByID(coreID).CreatedAt.Unix()), asFloat(t, notif[0].Timestamp))
}

// Core lists a wallet it no longer holds, so this path skips the load and every
// wallet call answers -18. A retry asks the same question, so the backend loads
// the wallet instead.
func TestEnsureLoadsAWalletCoreListsButDoesNotHold(t *testing.T) {
	backend, fake, coreID := newCoreBackendFixture(t)
	name := "wallet_" + coreID[:8]
	fake.stubEnsureFlow()

	// listwallets names it, so the create is skipped.
	fake.handle("listwallets", func(bitcoindCall) (any, string) { return []string{name}, "" })
	// Core holds it only after a load.
	held := false
	fake.handle("loadwallet", func(bitcoindCall) (any, string) {
		held = true
		return map[string]any{"name": name}, ""
	})
	fake.handle("listdescriptors", func(bitcoindCall) (any, string) {
		if !held {
			return nil, "Requested wallet does not exist or is not loaded"
		}
		return heldDescriptors(t, backend, coreID, singleSigScripts...), ""
	})

	got, err := backend.Ensure(context.Background(), coreID)
	require.NoError(t, err)
	assert.Equal(t, name, got)

	loads := fake.callsFor("loadwallet")
	require.Len(t, loads, 1, "the backend loads the wallet Core listed but did not hold")
	assert.Equal(t, name, mustString(t, loads[0].Params[0]))
}

// Core answers "already loaded" when it holds the wallet, which is the outcome
// a load asks for. That is a success, not a boot failure.
func TestAnAlreadyLoadedWalletIsNotAFailure(t *testing.T) {
	backend, fake, coreID := newCoreBackendFixture(t)
	name := "wallet_" + coreID[:8]
	fake.stubEnsureFlow()
	fake.handle("listwallets", func(bitcoindCall) (any, string) { return []string{name}, "" })
	fake.handle("loadwallet", func(bitcoindCall) (any, string) {
		return nil, "Wallet \"" + name + "\" is already loaded."
	})
	first := true
	fake.handle("listdescriptors", func(bitcoindCall) (any, string) {
		if first {
			first = false
			return nil, "Requested wallet does not exist or is not loaded"
		}
		return heldDescriptors(t, backend, coreID, singleSigScripts...), ""
	})

	_, err := backend.Ensure(context.Background(), coreID)
	require.NoError(t, err, "already loaded is the outcome the load asked for")
}

// A wallet on disk that Core did not load at start already holds its
// descriptors. A re-import makes Core rescan from the birthday, which takes
// hours and blocks every balance call.
func TestLoadingAWalletFromDiskDoesNotReimportIt(t *testing.T) {
	backend, fake, coreID := newCoreBackendFixture(t)
	name := "wallet_" + coreID[:8]
	fake.stubEnsureFlow()
	fake.handle("createwallet", func(bitcoindCall) (any, string) {
		return nil, "Wallet file verification failed. Failed to create database path '/x/" + name + "'. Database already exists."
	})
	fake.handle("loadwallet", func(bitcoindCall) (any, string) {
		return map[string]any{"name": name}, ""
	})
	fake.handle("listdescriptors", func(bitcoindCall) (any, string) {
		return heldDescriptors(t, backend, coreID, singleSigScripts...), ""
	})

	got, err := backend.Ensure(context.Background(), coreID)
	require.NoError(t, err)
	assert.Equal(t, name, got)
	require.Len(t, fake.callsFor("loadwallet"), 1)

	for _, c := range fake.callsFor("importdescriptors") {
		var descs []ImportDescriptor
		require.NoError(t, json.Unmarshal(c.Params[0], &descs))
		assert.NotEqual(t, 4, len(descs), "the wallet descriptors must not be imported again")
	}
}

// Core drops a wallet on restart unless its settings name it, and then the next
// call answers -18. Both the create and the load ask Core to keep it.
func TestCoreKeepsTheWalletAcrossItsOwnRestart(t *testing.T) {
	const loadOnStartupArg = 6 // createwallet: name, disable_private_keys, blank, passphrase, avoid_reuse, descriptors, load_on_startup

	t.Run("createwallet", func(t *testing.T) {
		backend, fake, coreID := newCoreBackendFixture(t)
		fake.stubEnsureFlow()

		_, err := backend.Ensure(context.Background(), coreID)
		require.NoError(t, err)

		creates := fake.callsFor("createwallet")
		require.Len(t, creates, 1)
		require.Len(t, creates[0].Params, loadOnStartupArg+1, "createwallet must reach load_on_startup")
		assert.JSONEq(t, "true", string(creates[0].Params[loadOnStartupArg]),
			"Core forgets the wallet on restart without this")
		assert.JSONEq(t, "true", string(creates[0].Params[5]), "descriptor wallet, stated rather than defaulted")
	})

	t.Run("loadwallet", func(t *testing.T) {
		backend, fake, coreID := newCoreBackendFixture(t)
		name := "wallet_" + coreID[:8]
		fake.stubEnsureFlow()
		fake.handle("listwallets", func(bitcoindCall) (any, string) { return []string{name}, "" })
		held := false
		fake.handle("loadwallet", func(bitcoindCall) (any, string) {
			held = true
			return map[string]any{"name": name}, ""
		})
		fake.handle("listdescriptors", func(bitcoindCall) (any, string) {
			if !held {
				return nil, "Requested wallet does not exist or is not loaded"
			}
			return heldDescriptors(t, backend, coreID, singleSigScripts...), ""
		})

		_, err := backend.Ensure(context.Background(), coreID)
		require.NoError(t, err)

		loads := fake.callsFor("loadwallet")
		require.Len(t, loads, 1)
		require.Len(t, loads[0].Params, 2, "loadwallet must reach load_on_startup")
		assert.JSONEq(t, "true", string(loads[0].Params[1]))
	})
}

// Core can unload a wallet at any time, and then no BIP47 retry is pending to
// notice. Any wallet call that meets "not loaded" drops the cached name, so the
// next call loads the wallet rather than repeating -18 for good.
func TestAnyWalletCallDropsAWalletCoreUnloaded(t *testing.T) {
	backend, fake, coreID := newCoreBackendFixture(t)
	name := "wallet_" + coreID[:8]
	fake.stubEnsureFlow()

	_, err := backend.Ensure(context.Background(), coreID)
	require.NoError(t, err)
	backend.bip47Imports.Wait()
	require.Empty(t, backend.bip47NotifRetry, "the happy path leaves no retry to hang the eviction on")

	// Core unloads the wallet, so the next balance read meets -18.
	fake.handle("getbalances", func(bitcoindCall) (any, string) {
		return nil, "Requested wallet does not exist or is not loaded"
	})
	_, _, _, err = backend.Balance(context.Background(), coreID)
	require.Error(t, err)

	// Core holds it again. The next call must load it rather than read the
	// cached name and meet -18 for good.
	fake.stubEnsureFlow()
	before := len(fake.callsFor("createwallet"))

	got, err := backend.Ensure(context.Background(), coreID)
	require.NoError(t, err)
	assert.Equal(t, name, got)
	assert.Greater(t, len(fake.callsFor("createwallet")), before,
		"the cached name was used, and Core no longer holds that wallet")
}

func TestCoreBackendOwnedAddressesReadsEachAddressOnce(t *testing.T) {
	backend, fake, coreID := newCoreBackendFixture(t)
	fake.stubEnsureFlow()
	fake.handle("getaddressinfo", func(c bitcoindCall) (any, string) {
		address := mustString(t, c.Params[0])
		return map[string]any{
			"address":  address,
			"ismine":   address != "stranger",
			"ischange": address == "change",
		}, ""
	})

	_, err := backend.Ensure(context.Background(), coreID)
	require.NoError(t, err)
	backend.bip47Imports.Wait()
	before := len(fake.callsFor("getaddressinfo"))

	owned, err := backend.OwnedAddresses(context.Background(), coreID,
		[]string{"stranger", "", "change", "change", "receive"})
	require.NoError(t, err)

	assert.Equal(t, map[string]bool{"change": true, "receive": false}, owned)
	assert.Len(t, fake.callsFor("getaddressinfo"), before+3, "an empty address and a repeat cost no call")
}

func TestCoreBackendOwnedAddressesFailsOnACoreError(t *testing.T) {
	backend, fake, coreID := newCoreBackendFixture(t)
	fake.stubEnsureFlow()
	fake.handle("getaddressinfo", func(bitcoindCall) (any, string) { return nil, "Invalid address" })

	_, err := backend.OwnedAddresses(context.Background(), coreID, []string{"change"})
	require.ErrorContains(t, err, "get address info for change")
}

// A send spends the whole coin and returns the rest as unconfirmed change. At
// Core's default minconf the coin list reads empty until that change confirms.
func TestCoreBackendListUnspentShowsAMempoolCoin(t *testing.T) {
	backend, fake, coreID := newCoreBackendFixture(t)
	fake.stubEnsureFlow()
	fake.handle("listunspent", func(c bitcoindCall) (any, string) {
		var minConf int
		require.NoError(t, json.Unmarshal(c.Params[0], &minConf))
		if minConf > 0 {
			return []map[string]any{}, ""
		}
		return []map[string]any{
			{"txid": "change", "vout": 1, "address": "bcrt1qchange", "amount": 8.32, "confirmations": 0, "spendable": true, "safe": true},
		}, ""
	})

	utxos, err := backend.ListUnspent(context.Background(), coreID)
	require.NoError(t, err)

	require.Len(t, utxos, 1, "the pending change belongs to the wallet")
	assert.Equal(t, 0, utxos[0].Confirmations)
}

// Core's listunspent gives no BIP32 path, so the coin list reads it per address.
func TestCoreBackendListUnspentGivesEachCoinItsPath(t *testing.T) {
	backend, fake, coreID := newCoreBackendFixture(t)
	fake.stubEnsureFlow()
	fake.handle("listunspent", func(bitcoindCall) (any, string) {
		return []map[string]any{
			{"txid": "a", "vout": 0, "address": "bcrt1qfirst", "amount": 1.0, "confirmations": 3, "spendable": true, "safe": true},
			{"txid": "b", "vout": 1, "address": "bcrt1qfirst", "amount": 2.0, "confirmations": 2, "spendable": true, "safe": true},
			{"txid": "c", "vout": 0, "address": "bcrt1qsecond", "amount": 3.0, "confirmations": 1, "spendable": true, "safe": true},
		}, ""
	})
	paths := map[string]string{"bcrt1qfirst": "m/84h/1h/0h/0/4", "bcrt1qsecond": "m/84h/1h/0h/1/7"}
	reads := map[string]int{}
	fake.handle("getaddressinfo", func(c bitcoindCall) (any, string) {
		var address string
		require.NoError(t, json.Unmarshal(c.Params[0], &address))
		reads[address]++
		return map[string]any{"address": address, "hdkeypath": paths[address], "ismine": true, "parent_desc": rangedParentDesc}, ""
	})

	for range 2 {
		utxos, err := backend.ListUnspent(context.Background(), coreID)
		require.NoError(t, err)
		require.Len(t, utxos, 3)
		for _, u := range utxos {
			assert.Equal(t, apostropheHardened(paths[u.Address]), u.HDPath, u.TxID)
		}
	}
	assert.Equal(t, 1, reads["bcrt1qfirst"], "a path never changes")
	assert.Equal(t, 1, reads["bcrt1qsecond"], "a path never changes")
}

func TestCoreBackendListUnspentMarksChangeCoins(t *testing.T) {
	backend, fake, coreID := newCoreBackendFixture(t)
	fake.stubEnsureFlow()
	fake.handle("listunspent", func(bitcoindCall) (any, string) {
		return []map[string]any{
			{"txid": "a", "vout": 0, "address": "bcrt1qreceive", "amount": 1.0, "confirmations": 1, "spendable": true, "safe": true},
			{"txid": "a", "vout": 1, "address": "bcrt1qchange", "amount": 2.0, "confirmations": 0, "spendable": true, "safe": true},
		}, ""
	})
	fake.handle("getaddressinfo", func(c bitcoindCall) (any, string) {
		var address string
		require.NoError(t, json.Unmarshal(c.Params[0], &address))
		return map[string]any{"address": address, "ismine": true, "ischange": address == "bcrt1qchange", "parent_desc": rangedParentDesc}, ""
	})

	utxos, err := backend.ListUnspent(context.Background(), coreID)
	require.NoError(t, err)
	change := lo.SliceToMap(utxos, func(u UTXO) (string, bool) { return u.Address, u.Change })
	assert.Equal(t, map[string]bool{"bcrt1qreceive": false, "bcrt1qchange": true}, change)
}

// A path that Core cannot read fails the coin list, not a blank column.
func TestCoreBackendListUnspentReturnsAPathError(t *testing.T) {
	backend, fake, coreID := newCoreBackendFixture(t)
	fake.stubEnsureFlow()
	fake.handle("listunspent", func(bitcoindCall) (any, string) {
		return []map[string]any{{"txid": "a", "vout": 0, "address": "bcrt1qfirst", "amount": 1.0, "confirmations": 3}}, ""
	})
	fake.handle("getaddressinfo", func(bitcoindCall) (any, string) { return nil, "Invalid address" })

	_, err := backend.ListUnspent(context.Background(), coreID)
	require.ErrorContains(t, err, "read path of bcrt1qfirst")
}

// Core's listreceivedbyaddress reports gross lifetime receipts, so a spent
// address read as if it kept the coins. The Balance column carries what an
// address still holds, while Amount keeps the receipts the BIP47 import window
// and the unused-address pick both read.
func TestCoreReceiveListReportsCurrentBalance(t *testing.T) {
	const (
		spent  = "bc1qyqqf4r7cqpae3jg78mvd936048jakqcr2p6uuw"
		funded = "bc1qvr65a480qf05d88ufyvpc57lqwvpe2zqv0ygnx"
		unused = "bc1qucvvwyfrgfv5lslc2tan8zjpd4l5nlwsfcm599"
	)
	received := []ReceivedByAddress{
		{Address: spent, Amount: 833.00983800, Confirmations: 9, Label: "letter", TxIDs: []string{"a"}, HDPath: "m/84h/0h/0h/0/14"},
		{Address: funded, Amount: 0.01, Confirmations: 4, TxIDs: []string{"b"}},
		{Address: unused, Amount: 0},
	}
	const change = "bc1pxd3ae9ctl0cdune3qdqnawp8dzxse5ry6s644k8mcamxh0vpuf0qm8hg19"
	utxos := []UTXO{
		{Address: spent, Amount: 0.01, Confirmations: 2, Descriptor: "wpkh([abcd1234/84h/0h/0h]xpub6.../0/14)#aaaaaaaa"},
		{Address: funded, Amount: 0.01, Confirmations: 4},
		{Address: change, Amount: 832.99983637, Confirmations: 2, Label: "back", TxID: "7f9e76", Descriptor: "tr([abcd1234/86h/0h/0h/1/3]02ab)#bbbbbbbb"},
		{Address: "", Amount: 5},
	}

	out := coreReceiveList(received, utxos, nil)

	require.Len(t, out, 4, "an address Core never listed still appears when it holds a coin")
	require.Equal(t, spent, out[0].Address)
	require.EqualValues(t, 1_000_000, out[0].BalanceSats, "a spent address holds only what is left")
	require.InDelta(t, 833.00983800, out[0].Amount, 1e-9, "Amount keeps the receipts")
	require.Equal(t, "letter", out[0].Label)
	require.Equal(t, "m/84h/0h/0h/0/14", out[0].HDPath)
	require.EqualValues(t, 1_000_000, out[1].BalanceSats)
	require.EqualValues(t, 0, out[2].BalanceSats, "an unused address holds nothing")

	require.Equal(t, change, out[3].Address)
	require.EqualValues(t, 83_299_983_637, out[3].BalanceSats)
	require.Equal(t, "back", out[3].Label)
	require.Equal(t, 2, out[3].Confirmations)
	require.Equal(t, []string{"7f9e76"}, out[3].TxIDs, "the row carries its transactions, so TxCount is not zero")
}

// A fully spent address holds nothing. This is the rule the electrum list
// already holds; see TestElectrumListReceivedReportsCurrentBalance.
func TestCoreReceiveListZerosAFullySpentAddress(t *testing.T) {
	const addr = "bc1qyqqf4r7cqpae3jg78mvd936048jakqcr2p6uuw"
	out := coreReceiveList([]ReceivedByAddress{{Address: addr, Amount: 12.5, TxIDs: []string{"a"}}}, nil, nil)
	require.Len(t, out, 1)
	require.EqualValues(t, 0, out[0].BalanceSats, "fully spent address must report zero balance, not gross received")
	require.InDelta(t, 12.5, out[0].Amount, 1e-9, "the BIP47 window still sees the address as used")
}

// Two coins on one address add up, and the sum goes through satoshis so the
// float amounts do not drift.
func TestCoreReceiveListAddsEveryCoinOnAnAddress(t *testing.T) {
	const addr = "bc1qvr65a480qf05d88ufyvpc57lqwvpe2zqv0ygnx"
	utxos := []UTXO{
		{Address: addr, Amount: 0.00000001},
		{Address: addr, Amount: 0.00000002},
	}
	out := coreReceiveList([]ReceivedByAddress{{Address: addr}}, utxos, nil)
	require.Len(t, out, 1)
	require.EqualValues(t, 3, out[0].BalanceSats)
}

// Core's receive list names only the address book, so a change address that
// spent its coin must come from the history.
func TestCoreReceiveListKeepsASpentChangeAddress(t *testing.T) {
	const (
		book    = "bc1qvr65a480qf05d88ufyvpc57lqwvpe2zqv0ygnx"
		spent   = "bc1qyqqf4r7cqpae3jg78mvd936048jakqcr2p6uuw"
		holding = "bc1qucvvwyfrgfv5lslc2tan8zjpd4l5nlwsfcm599"
		dropped = "bc1qw0vpvx08d5xuzyas4muavm8jg2nfuqfdkcs3at"
	)
	received := []ReceivedByAddress{{Address: book, Amount: 50, TxIDs: []string{"cb"}}}
	utxos := []UTXO{{Address: holding, TxID: "c2", Amount: 0.25, Confirmations: 0}}
	history := []WalletTransaction{
		{Address: book, Category: "generate", Amount: 50, TxID: "cb", Confirmations: 101},
		{Address: spent, Category: "receive", Amount: 48.99999718, TxID: "c1", Vout: 1, Confirmations: 2},
		{Address: spent, Category: "send", Amount: -48.99999718, TxID: "c1", Vout: 1, Confirmations: 2},
		{Address: spent, Category: "receive", Amount: 48.99999718, TxID: "c1", Vout: 1, Confirmations: 2},
		{Address: holding, Category: "receive", Amount: 0.25, TxID: "c2", Confirmations: 0},
		{Address: holding, Category: "receive", Amount: 0.5, TxID: "c0", Confirmations: 3},
		{Address: dropped, Category: "receive", Amount: 1, TxID: "x1", Confirmations: -1},
		{Address: dropped, Category: "orphan", Amount: 50, TxID: "x2", Confirmations: 0},
	}

	out := coreReceiveList(received, utxos, history)

	rows := lo.SliceToMap(out, func(r ReceivedByAddress) (string, ReceivedByAddress) { return r.Address, r })
	require.Len(t, out, 3, "a conflicted receipt and an orphan coinbase make no row")
	require.Equal(t, book, out[0].Address)
	require.InDelta(t, 50, rows[book].Amount, 1e-9, "the address book row keeps Core's receipts")

	require.Contains(t, rows, spent, "a change address shows after it spent its coin")
	require.EqualValues(t, 0, rows[spent].BalanceSats)
	require.InDelta(t, 48.99999718, rows[spent].Amount, 1e-9, "one output counts one time")
	require.Equal(t, []string{"c1"}, rows[spent].TxIDs)
	require.Equal(t, 2, rows[spent].Confirmations)

	require.EqualValues(t, 25_000_000, rows[holding].BalanceSats)
	require.InDelta(t, 0.75, rows[holding].Amount, 1e-9, "Amount counts the spent coin too")
	require.ElementsMatch(t, []string{"c2", "c0"}, rows[holding].TxIDs)
}

// The chain of a row comes from Core's address info, so a spent change address
// still reads as change.
func TestCoreBackendListReceivedListsSpentChange(t *testing.T) {
	backend, fake, coreID := newCoreBackendFixture(t)
	fake.stubEnsureFlow()
	net := &chaincfg.RegressionNetParams
	receiveAddr := p2wpkhAddr(t, fixedKey(0x65), net)
	changeAddr := p2wpkhAddr(t, fixedKey(0x66), net)
	fake.handle("getaddressinfo", func(c bitcoindCall) (any, string) {
		var address string
		require.NoError(t, json.Unmarshal(c.Params[0], &address))
		if address == changeAddr {
			return map[string]any{"address": address, "hdkeypath": "m/84h/1h/0h/1/0", "ismine": true, "ischange": true, "parent_desc": rangedParentDesc}, ""
		}
		return map[string]any{"address": address, "hdkeypath": "m/84h/1h/0h/0/0", "ismine": true, "parent_desc": rangedParentDesc}, ""
	})
	fake.handle("listreceivedbyaddress", func(bitcoindCall) (any, string) {
		return []map[string]any{{"address": receiveAddr, "amount": 50, "txids": []string{"cb"}}}, ""
	})
	fake.handle("listunspent", func(bitcoindCall) (any, string) { return []map[string]any{}, "" })
	fake.handle("listsinceblock", func(c bitcoindCall) (any, string) {
		var includeChange bool
		require.Len(t, c.Params, 5)
		require.NoError(t, json.Unmarshal(c.Params[4], &includeChange))
		require.True(t, includeChange, "Core lists a change output only on request")
		return map[string]any{"transactions": []map[string]any{
			{"address": changeAddr, "category": "receive", "amount": 48.99999718, "txid": "c1", "vout": 1, "confirmations": 2, "time": 1700000100},
		}}, ""
	})

	recv, err := backend.ListReceivedByAddress(context.Background(), coreID)
	require.NoError(t, err)
	rows := lo.SliceToMap(recv, func(r ReceivedByAddress) (string, ReceivedByAddress) { return r.Address, r })
	require.Len(t, recv, 2)
	assert.False(t, rows[receiveAddr].Change)
	require.Contains(t, rows, changeAddr)
	assert.True(t, rows[changeAddr].Change)
	assert.Equal(t, "m/84'/1'/0'/1/0", rows[changeAddr].HDPath)
	assert.Equal(t, []string{"c1"}, rows[changeAddr].TxIDs)
	assert.EqualValues(t, 0, rows[changeAddr].BalanceSats)
}

func TestCoreBackendListReceivedReportsHDPath(t *testing.T) {
	backend, fake, coreID := newCoreBackendFixture(t)
	fake.stubEnsureFlow()
	net := &chaincfg.RegressionNetParams
	usedAddr := p2wpkhAddr(t, fixedKey(0x61), net)
	freshAddr := p2wpkhAddr(t, fixedKey(0x62), net)
	paths := map[string]string{usedAddr: "m/84h/1h/0h/0/0", freshAddr: "m/84h/1h/0h/0/1"}

	fake.handle("getaddressinfo", func(c bitcoindCall) (any, string) {
		var address string
		require.NoError(t, json.Unmarshal(c.Params[0], &address))
		return map[string]any{"address": address, "hdkeypath": paths[address], "ismine": true, "parent_desc": rangedParentDesc}, ""
	})
	fake.handle("listreceivedbyaddress", func(bitcoindCall) (any, string) {
		return []map[string]any{
			{"address": usedAddr, "amount": 0.001, "txids": []string{}},
			{"address": freshAddr, "amount": 0, "txids": []string{}},
		}, ""
	})
	fake.handle("listsinceblock", func(bitcoindCall) (any, string) { return map[string]any{"transactions": []any{}}, "" })
	fake.handle("listunspent", func(bitcoindCall) (any, string) { return []map[string]any{}, "" })
	fake.handle("listtransactions", func(bitcoindCall) (any, string) { return []map[string]any{}, "" })

	for range 2 {
		recv, err := backend.ListReceivedByAddress(context.Background(), coreID)
		require.NoError(t, err)
		require.Len(t, recv, 2)
		for _, r := range recv {
			assert.Equal(t, apostropheHardened(paths[r.Address]), r.HDPath)
		}
	}
	reads := map[string]int{}
	for _, c := range fake.callsFor("getaddressinfo") {
		var address string
		require.NoError(t, json.Unmarshal(c.Params[0], &address))
		reads[address]++
	}
	assert.Equal(t, 1, reads[usedAddr], "each address reads its path one time")
	assert.Equal(t, 1, reads[freshAddr], "each address reads its path one time")
}

const rangedParentDesc = "wpkh([5106b071/84h/1h/0h]tpubDC/0/*)#qwerty12"

// Core gives a key that the wallet imported alone, such as the BIP47
// notification key, the path "m". That is no path from the wallet seed.
func TestCoreBackendImportedKeyHasNoSeedPath(t *testing.T) {
	backend, fake, coreID := newCoreBackendFixture(t)
	fake.stubEnsureFlow()
	net := &chaincfg.RegressionNetParams
	seedAddr := p2wpkhAddr(t, fixedKey(0x71), net)
	emptyKey := p2pkhAddr(t, fixedKey(0x72), net)
	fundedKey := p2pkhAddr(t, fixedKey(0x73), net)

	fake.handle("getaddressinfo", func(c bitcoindCall) (any, string) {
		var address string
		require.NoError(t, json.Unmarshal(c.Params[0], &address))
		if address == seedAddr {
			return map[string]any{"address": address, "hdkeypath": "m/84h/1h/0h/0/0", "ismine": true, "parent_desc": rangedParentDesc}, ""
		}
		return map[string]any{"address": address, "hdkeypath": "m", "ismine": true, "parent_desc": "pkh(0229167b)#0pgs7ms4"}, ""
	})
	fake.handle("listreceivedbyaddress", func(bitcoindCall) (any, string) {
		return []map[string]any{
			{"address": seedAddr, "amount": 0, "txids": []string{}},
			{"address": emptyKey, "amount": 0, "txids": []string{}},
			{"address": fundedKey, "amount": 0.0002, "txids": []string{"f1"}},
		}, ""
	})
	fake.handle("listsinceblock", func(bitcoindCall) (any, string) { return map[string]any{"transactions": []any{}}, "" })
	fake.handle("listunspent", func(bitcoindCall) (any, string) { return []map[string]any{}, "" })
	fake.handle("listtransactions", func(bitcoindCall) (any, string) { return []map[string]any{}, "" })

	recv, err := backend.ListReceivedByAddress(context.Background(), coreID)
	require.NoError(t, err)
	paths := lo.SliceToMap(recv, func(r ReceivedByAddress) (string, string) { return r.Address, r.HDPath })
	assert.Equal(t, map[string]string{seedAddr: "m/84'/1'/0'/0/0", fundedKey: ""}, paths,
		"an imported key shows only after it received, and with no path")

	fake.handle("listunspent", func(bitcoindCall) (any, string) {
		return []map[string]any{
			{"txid": "f1", "vout": 1, "address": fundedKey, "amount": 0.0002, "confirmations": 1, "spendable": true, "safe": true},
		}, ""
	})
	fake.handle("gettransaction", func(bitcoindCall) (any, string) {
		return map[string]any{"txid": "f1", "timereceived": 1700000000}, ""
	})
	utxos, err := backend.ListUnspent(context.Background(), coreID)
	require.NoError(t, err)
	require.Len(t, utxos, 1)
	assert.Empty(t, utxos[0].HDPath)

	path, err := backend.AddressHDPath(context.Background(), coreID, fundedKey)
	require.NoError(t, err)
	assert.Empty(t, path, "the master key of the seed must not sign for an imported key")
}

func TestCoreBackendListReceivedCountsImmatureCoinbase(t *testing.T) {
	backend, fake, coreID := newCoreBackendFixture(t)
	fake.stubEnsureFlow()
	addr := p2wpkhAddr(t, fixedKey(0x64), &chaincfg.RegressionNetParams)
	fake.handle("getaddressinfo", func(bitcoindCall) (any, string) {
		return map[string]any{"address": addr, "hdkeypath": "m/84h/1h/0h/0/0", "ismine": true}, ""
	})
	fake.handle("listreceivedbyaddress", func(c bitcoindCall) (any, string) {
		var immature bool
		if len(c.Params) > 4 {
			require.NoError(t, json.Unmarshal(c.Params[4], &immature))
		}
		if !immature {
			return []map[string]any{{"address": addr, "amount": 0, "txids": []string{}}}, ""
		}
		return []map[string]any{{"address": addr, "amount": 50, "txids": []string{"coinbase"}}}, ""
	})
	fake.handle("listsinceblock", func(bitcoindCall) (any, string) { return map[string]any{"transactions": []any{}}, "" })
	fake.handle("listunspent", func(bitcoindCall) (any, string) { return []map[string]any{}, "" })
	fake.handle("listtransactions", func(bitcoindCall) (any, string) { return []map[string]any{}, "" })

	recv, err := backend.ListReceivedByAddress(context.Background(), coreID)
	require.NoError(t, err)
	require.Len(t, recv, 1)
	assert.Equal(t, []string{"coinbase"}, recv[0].TxIDs, "a mined key is used before its coinbase matures")
}

func TestCoreBackendListReceivedReturnsPathError(t *testing.T) {
	backend, fake, coreID := newCoreBackendFixture(t)
	fake.stubEnsureFlow()
	addr := p2wpkhAddr(t, fixedKey(0x63), &chaincfg.RegressionNetParams)
	fake.handle("getaddressinfo", func(bitcoindCall) (any, string) { return nil, "Invalid address" })
	fake.handle("listreceivedbyaddress", func(bitcoindCall) (any, string) {
		return []map[string]any{{"address": addr, "amount": 0, "txids": []string{}}}, ""
	})
	fake.handle("listsinceblock", func(bitcoindCall) (any, string) { return map[string]any{"transactions": []any{}}, "" })
	fake.handle("listunspent", func(bitcoindCall) (any, string) { return []map[string]any{}, "" })
	fake.handle("listtransactions", func(bitcoindCall) (any, string) { return []map[string]any{}, "" })

	_, err := backend.ListReceivedByAddress(context.Background(), coreID)
	require.ErrorContains(t, err, "Invalid address")
}

func TestCoreBackendListReceivedReportsLastUsed(t *testing.T) {
	backend, fake, coreID := newCoreBackendFixture(t)
	fake.stubEnsureFlow()
	net := &chaincfg.RegressionNetParams
	spentAddr := p2wpkhAddr(t, fixedKey(0x51), net)
	selfAddr := p2wpkhAddr(t, fixedKey(0x52), net)
	mergedAddr := p2wpkhAddr(t, fixedKey(0x53), net)
	changeAddr := p2wpkhAddr(t, fixedKey(0x54), net)
	freshAddr := p2wpkhAddr(t, fixedKey(0x55), net)
	finalAddr := p2wpkhAddr(t, fixedKey(0x56), net)

	type walletTx struct {
		hex    string
		time   int64
		fromMe bool
	}
	txs := map[string]walletTx{}
	addTx := func(prev *wire.OutPoint, to string, time int64, fromMe bool) *wire.OutPoint {
		tx := wire.NewMsgTx(2)
		tx.AddTxIn(wire.NewTxIn(prev, nil, nil))
		addr, err := btcutil.DecodeAddress(to, net)
		require.NoError(t, err)
		script, err := txscript.PayToAddrScript(addr)
		require.NoError(t, err)
		tx.AddTxOut(wire.NewTxOut(100_000, script))
		var buf bytes.Buffer
		require.NoError(t, tx.Serialize(&buf))
		hash := tx.TxHash()
		txs[hash.String()] = walletTx{hex: hex.EncodeToString(buf.Bytes()), time: time, fromMe: fromMe}
		return wire.NewOutPoint(&hash, 0)
	}
	foreign := wire.NewOutPoint(&chainhash.Hash{0x01}, 0)
	fund := addTx(foreign, spentAddr, 1000, false)
	// A self-payment: Core lists its receive row before its send row. Its fee is
	// zero, as a node may accept.
	self := addTx(fund, selfAddr, 2000, true)
	merged := addTx(&wire.OutPoint{Hash: chainhash.Hash{0x02}}, mergedAddr, 1100, false)
	// A consolidation pays only change, so listtransactions leaves it out.
	consolidation := addTx(merged, changeAddr, 3000, true)
	// A second consolidation spends the change of the first.
	second := addTx(consolidation, finalAddr, 3500, true)
	// A plain receive that still holds its coin.
	fresh := addTx(&wire.OutPoint{Hash: chainhash.Hash{0x03}}, freshAddr, 4000, false)

	fake.handle("listreceivedbyaddress", func(bitcoindCall) (any, string) {
		return []map[string]any{
			{"address": spentAddr, "amount": 0.001, "txids": []string{fund.Hash.String()}},
			{"address": selfAddr, "amount": 0.001, "txids": []string{self.Hash.String()}},
			{"address": mergedAddr, "amount": 0.001, "txids": []string{merged.Hash.String()}},
			{"address": freshAddr, "amount": 0.001, "txids": []string{fresh.Hash.String()}},
		}, ""
	})
	fake.handle("listunspent", func(bitcoindCall) (any, string) {
		return []map[string]any{
			{"txid": self.Hash.String(), "vout": 0, "address": selfAddr, "amount": 0.001},
			{"txid": second.Hash.String(), "vout": 0, "address": finalAddr, "amount": 0.001},
			{"txid": fresh.Hash.String(), "vout": 0, "address": freshAddr, "amount": 0.001},
		}, ""
	})
	// With include_change, Core lists a change output as a send and a receive.
	fake.handle("listsinceblock", func(bitcoindCall) (any, string) {
		return map[string]any{"transactions": []map[string]any{
			{"txid": fund.Hash.String(), "category": "receive", "address": spentAddr, "amount": 0.001, "time": 1000},
			{"txid": merged.Hash.String(), "category": "receive", "address": mergedAddr, "amount": 0.001, "time": 1100},
			{"txid": self.Hash.String(), "category": "receive", "address": selfAddr, "amount": 0.001, "time": 2000},
			{"txid": self.Hash.String(), "category": "send", "address": selfAddr, "amount": -0.001, "time": 2000},
			{"txid": consolidation.Hash.String(), "category": "send", "address": changeAddr, "amount": -0.001, "time": 3000},
			{"txid": consolidation.Hash.String(), "category": "receive", "address": changeAddr, "amount": 0.001, "time": 3000},
			{"txid": second.Hash.String(), "category": "send", "address": finalAddr, "amount": -0.001, "time": 3500},
			{"txid": second.Hash.String(), "category": "receive", "address": finalAddr, "amount": 0.001, "time": 3500},
			{"txid": fresh.Hash.String(), "category": "receive", "address": freshAddr, "amount": 0.001, "time": 4000},
		}}, ""
	})
	fake.handle("gettransaction", func(c bitcoindCall) (any, string) {
		var txid string
		require.NoError(t, json.Unmarshal(c.Params[0], &txid))
		tx, ok := txs[txid]
		if !ok {
			return nil, "Invalid or non-wallet transaction id"
		}
		out := map[string]any{"txid": txid, "hex": tx.hex, "time": tx.time}
		if tx.fromMe {
			out["fee"] = 0.0
		}
		return out, ""
	})

	for range 2 {
		recv, err := backend.ListReceivedByAddress(context.Background(), coreID)
		require.NoError(t, err)
		lastUsed := map[string]int64{}
		for _, r := range recv {
			lastUsed[r.Address] = r.LastUsedAt
		}
		assert.EqualValues(t, 2000, lastUsed[spentAddr], "a send from the address is its newest use")
		assert.EqualValues(t, 2000, lastUsed[selfAddr], "a self-payment counts")
		assert.EqualValues(t, 3000, lastUsed[mergedAddr], "a consolidation counts for the coins it merges")
		assert.EqualValues(t, 3500, lastUsed[changeAddr], "a spent change address counts its spend")
		assert.EqualValues(t, 3500, lastUsed[finalAddr], "change from a consolidation counts")
		assert.EqualValues(t, 4000, lastUsed[freshAddr], "a receive counts")
	}
	assert.Len(t, fake.callsFor("gettransaction"), 5, "each wallet tx reads one time, and a listed receive never")

	backend.ResetNetworkState()
	_, err := backend.ListReceivedByAddress(context.Background(), coreID)
	require.NoError(t, err)
	assert.Len(t, fake.callsFor("gettransaction"), 10, "a network switch reads each tx again")
}

// Core reads more policies than the parser. An old watch-only wallet that holds
// one imports it as the user gave it, and scans from genesis.
func TestCoreBackendImportsAPolicyTheParserRejectsAsStored(t *testing.T) {
	net := &chaincfg.RegressionNetParams
	first := accountXpub(t, hex.EncodeToString(MnemonicToSeed(testMnemonic, "")), net)
	second := accountXpub(t, hex.EncodeToString(MnemonicToSeed(testMnemonic, "second")), net)
	multi := "wsh(multi(1," + first + "/0/*," + second + "/0/*))"
	_, err := ParseDescriptor(multi)
	require.Error(t, err)
	summed, err := AddDescriptorChecksum(multi)
	require.NoError(t, err)

	dir := t.TempDir()
	body, err := json.Marshal(map[string]any{
		"wallets": []map[string]any{
			{"id": "WATCHBARE", "name": "Bare", "wallet_type": "bitcoinCore", "watch_only": map[string]string{"descriptor": multi}},
			{"id": "WATCHSUMMED", "name": "Summed", "wallet_type": "bitcoinCore", "watch_only": map[string]string{"descriptor": summed}},
		},
		"activeWalletId": "WATCHBARE",
	})
	require.NoError(t, err)
	require.NoError(t, os.WriteFile(filepath.Join(dir, "wallet.json"), body, 0o600))
	svc := NewService(dir, zerolog.New(zerolog.NewTestWriter(t)))
	require.NoError(t, svc.Init())
	t.Cleanup(svc.Close)

	fake := newFakeBitcoind(t)
	fake.stubEnsureFlow()
	backend := NewCoreBackend(svc, fake.client(t), StaticParams(net), zerolog.New(zerolog.NewTestWriter(t)))
	for _, id := range []string{"WATCHBARE", "WATCHSUMMED"} {
		_, err := backend.Ensure(context.Background(), id)
		require.NoError(t, err, id)

		creates := fake.callsFor("createwallet")
		var disablePrivateKeys bool
		require.NoError(t, json.Unmarshal(creates[len(creates)-1].Params[1], &disablePrivateKeys))
		assert.True(t, disablePrivateKeys, id)

		calls := fake.callsFor("importdescriptors")
		var imports []ImportDescriptor
		require.NoError(t, json.Unmarshal(calls[len(calls)-1].Params[0], &imports))
		require.Len(t, imports, 1, id)
		assert.Equal(t, summed, imports[0].Desc, id)
		assert.True(t, imports[0].Active, id)
		assert.False(t, imports[0].Internal, id)
		assert.Equal(t, float64(0), asFloat(t, imports[0].Timestamp), id)
	}
}

// A watch-only Core wallet imports both branches of its key with no private
// keys. The key can hold history of any age, so Core scans from genesis.
func TestCoreBackendImportsAWatchOnlyKeyOnBothBranches(t *testing.T) {
	net := &chaincfg.RegressionNetParams
	svc := newTestService(t)
	seedHex := hex.EncodeToString(MnemonicToSeed(testMnemonic, ""))
	zpub := reencodeVersion(t, accountXpub(t, seedHex, &chaincfg.MainNetParams), 0x04B24746)
	require.NoError(t, svc.CreateWatchOnlyWallet("Watch", zpub, `{"background_svg":""}`))
	w := svc.GetWalletByID(svc.ActiveWalletID())
	require.NotNil(t, w)
	assert.True(t, w.Imported)
	assert.Equal(t, ScriptNativeSegwit, w.scriptKind())

	fake := newFakeBitcoind(t)
	fake.stubEnsureFlow()
	backend := NewCoreBackend(svc, fake.client(t), StaticParams(net), zerolog.New(zerolog.NewTestWriter(t)))
	_, err := backend.Ensure(context.Background(), w.ID)
	require.NoError(t, err)

	creates := fake.callsFor("createwallet")
	require.Len(t, creates, 1)
	var disablePrivateKeys bool
	require.NoError(t, json.Unmarshal(creates[0].Params[1], &disablePrivateKeys))
	assert.True(t, disablePrivateKeys)

	var imports []ImportDescriptor
	require.NoError(t, json.Unmarshal(fake.callsFor("importdescriptors")[0].Params[0], &imports))
	require.Len(t, imports, 2)
	assert.True(t, strings.HasPrefix(imports[0].Desc, "wpkh(tpub"), imports[0].Desc)
	assert.Contains(t, imports[0].Desc, "/0/*)#")
	assert.False(t, imports[0].Internal)
	assert.Contains(t, imports[1].Desc, "/1/*)#")
	assert.True(t, imports[1].Internal)
	assert.Equal(t, float64(0), asFloat(t, imports[0].Timestamp))

	receive, err := ParseDescriptor(imports[0].Desc)
	require.NoError(t, err)
	ds, _, err := receive.DeriveScript(false, 0, net)
	require.NoError(t, err)
	// The key hash of the BIP84 test vector, in the regtest encoding.
	assert.Equal(t, "bcrt1qcr8te4kr609gcawutmrza0j4xv80jy8zeqchgx", ds.address.EncodeAddress())
}

// Core holds the BIP47 notification key as a single key. Its P2PKH address is
// unused, but a legacy receive request must not hand it out.
func TestCoreBackendLegacyReceiveSkipsTheBip47Key(t *testing.T) {
	backend, fake, coreID := newCoreBackendFixture(t)
	fake.stubEnsureFlow()
	ctx := context.Background()

	net := &chaincfg.RegressionNetParams
	notification := p2pkhAddr(t, fixedKey(0x47), net)
	minted := p2pkhAddr(t, fixedKey(0x44), net)
	fake.handle("listreceivedbyaddress", func(bitcoindCall) (any, string) {
		return []map[string]any{{"address": notification, "amount": 0.0, "txids": []string{}}}, ""
	})
	stubbed := fake.handlerFor("getaddressinfo")
	fake.handle("getaddressinfo", func(c bitcoindCall) (any, string) {
		if mustString(t, c.Params[0]) != notification {
			return stubbed(c)
		}
		return map[string]any{
			"address":     notification,
			"hdkeypath":   "m",
			"ismine":      true,
			"parent_desc": "pkh([2bd5a2f9]02ab...)#bbbbbbbb",
		}, ""
	})
	var mintedType string
	fake.handle("getnewaddress", func(c bitcoindCall) (any, string) {
		mintedType = mustString(t, c.Params[1])
		return minted, ""
	})

	addr, err := nextAddr(backend, ctx, coreID, ScriptLegacy)
	require.NoError(t, err)
	assert.Equal(t, minted, addr)
	assert.Equal(t, "legacy", mintedType)
}

func TestCoreBalanceSplitsImmatureCoinbase(t *testing.T) {
	backend, fake, coreID := newCoreBackendFixture(t)
	fake.stubEnsureFlow()
	fake.handle("getbalances", func(bitcoindCall) (any, string) {
		return map[string]any{"mine": map[string]any{
			"trusted":           1.5,
			"untrusted_pending": 0.25,
			"immature":          6.25,
		}}, ""
	})

	confirmed, unconfirmed, immature, err := backend.Balance(context.Background(), coreID)
	require.NoError(t, err)
	assert.Equal(t, 1.5, confirmed)
	assert.Equal(t, 0.25, unconfirmed)
	assert.Equal(t, 6.25, immature)
}

// A watch-only wallet holds its coins under watchonly, not mine.
func TestCoreBalanceCountsWatchOnlyCoins(t *testing.T) {
	backend, fake, coreID := newCoreBackendFixture(t)
	fake.stubEnsureFlow()
	fake.handle("getbalances", func(bitcoindCall) (any, string) {
		return map[string]any{
			"mine": map[string]any{"trusted": 0.0, "untrusted_pending": 0.0, "immature": 0.0},
			"watchonly": map[string]any{
				"trusted":           2.0,
				"untrusted_pending": 0.5,
				"immature":          3.125,
			},
		}, ""
	})

	confirmed, unconfirmed, immature, err := backend.Balance(context.Background(), coreID)
	require.NoError(t, err)
	assert.Equal(t, 2.0, confirmed)
	assert.Equal(t, 0.5, unconfirmed)
	assert.Equal(t, 3.125, immature)
}

// Core 32.1 keeps a coin in trusted while a send that left the mempool spends
// it, and reports that coin as a negative nonmempool.
func TestCoreBalanceDropsCoinsSpentOutsideTheMempool(t *testing.T) {
	backend, fake, coreID := newCoreBackendFixture(t)
	fake.stubEnsureFlow()
	fake.handle("getbalances", func(bitcoindCall) (any, string) {
		return map[string]any{
			"mine": map[string]any{
				"trusted":           5050.0,
				"untrusted_pending": 0.0,
				"immature":          0.0,
				"nonmempool":        -50.0,
			},
			"watchonly": map[string]any{
				"trusted":           2.0,
				"untrusted_pending": 0.0,
				"immature":          0.0,
				"nonmempool":        -0.5,
			},
		}, ""
	})

	confirmed, unconfirmed, immature, err := backend.Balance(context.Background(), coreID)
	require.NoError(t, err)
	assert.Equal(t, 5001.5, confirmed)
	assert.Equal(t, 0.0, unconfirmed)
	assert.Equal(t, 0.0, immature)
}

// A send outside the mempool can spend an incoming coin that waits in it.
func TestCoreBalanceDropsPendingCoinsSpentOutsideTheMempool(t *testing.T) {
	backend, fake, coreID := newCoreBackendFixture(t)
	fake.stubEnsureFlow()
	fake.handle("getbalances", func(bitcoindCall) (any, string) {
		return map[string]any{"mine": map[string]any{
			"trusted":           0.25,
			"untrusted_pending": 1.0,
			"immature":          0.0,
			"nonmempool":        -0.75,
		}}, ""
	})

	confirmed, unconfirmed, _, err := backend.Balance(context.Background(), coreID)
	require.NoError(t, err)
	assert.Equal(t, 0.0, confirmed)
	assert.Equal(t, 0.5, unconfirmed)
}

func TestCoreBackendEnsureAllReturnsEachFailure(t *testing.T) {
	backend, fake, badID := newCoreBackendFixture(t)
	fake.stubEnsureFlow()
	badName := "wallet_" + badID[:8]
	fake.handle("createwallet", func(c bitcoindCall) (any, string) {
		var name string
		_ = json.Unmarshal(c.Params[0], &name)
		if name == badName {
			return nil, "disk full"
		}
		return map[string]any{}, ""
	})

	synced, err := backend.EnsureAll(t.Context())

	assert.Equal(t, 1, synced)
	require.ErrorContains(t, err, "ensure core wallet "+badID)
	assert.Len(t, fake.callsFor("createwallet"), 2)
}

func TestCoreBackendReceivedTxIDsAsksForOneAddress(t *testing.T) {
	backend, fake, coreID := newCoreBackendFixture(t)
	fake.stubEnsureFlow()
	fake.handle("listreceivedbyaddress", func(c bitcoindCall) (any, string) {
		var params []any
		for _, p := range c.Params {
			var v any
			require.NoError(t, json.Unmarshal(p, &v))
			params = append(params, v)
		}
		require.Equal(t, []any{0.0, false, true, "bcrt1qnotif"}, params)
		return []map[string]any{{"address": "bcrt1qnotif", "txids": []string{"a", "b"}}}, ""
	})

	txids, err := backend.ReceivedTxIDs(context.Background(), coreID, "bcrt1qnotif")
	require.NoError(t, err)
	require.Equal(t, []string{"a", "b"}, txids)
}

func TestCoreBackendListUnspentReadsManyCoinTimesFromTheHistory(t *testing.T) {
	backend, fake, coreID := newCoreBackendFixture(t)
	fake.stubEnsureFlow()
	var coins, history []map[string]any
	for i := range 20 {
		txid := fmt.Sprintf("%064x", i)
		coins = append(coins, map[string]any{"txid": txid, "vout": 0, "amount": 0.001})
		if i > 0 {
			history = append(history, map[string]any{"txid": txid, "category": "receive", "timereceived": 1_600_000_000 + i})
		}
	}
	fake.handle("listunspent", func(bitcoindCall) (any, string) { return coins, "" })
	fake.handle("listtransactions", func(bitcoindCall) (any, string) { return history, "" })

	for range 2 {
		utxos, err := backend.ListUnspent(context.Background(), coreID)
		require.NoError(t, err)
		require.Len(t, utxos, 20)
		assert.Zero(t, utxos[0].ReceivedAt, "a coin missing from the history keeps no time")
		for i, u := range utxos[1:] {
			assert.EqualValues(t, 1_600_000_001+i, u.ReceivedAt)
		}
	}
	assert.Len(t, fake.callsFor("listtransactions"), 1, "the second read takes the times from memory")

	var unlisted []map[string]any
	for i := range 20 {
		unlisted = append(unlisted, map[string]any{"txid": fmt.Sprintf("%064x", 200+i), "vout": 0, "amount": 0.001})
	}
	coins = unlisted
	for range 2 {
		_, err := backend.ListUnspent(context.Background(), coreID)
		require.NoError(t, err)
	}
	assert.Len(t, fake.callsFor("listtransactions"), 2, "coins the history leaves out cost one walk, not one per read")
}

func TestCoreBackendListTransactionsHoldsChangeOnlyTxs(t *testing.T) {
	backend, fake, coreID := newCoreBackendFixture(t)
	fake.stubEnsureFlow()
	receive := map[string]any{"txid": "aa", "category": "receive", "address": "bcrt1qrecv", "amount": 1.0, "vout": 0, "time": 1000}
	send := map[string]any{"txid": "cc", "category": "send", "address": "bcrt1qother", "amount": -0.2, "fee": -0.00001, "vout": 0, "time": 3000}
	cancelSend := map[string]any{"txid": "bb", "category": "send", "address": "bcrt1qchange", "amount": -0.5, "fee": -0.00000282, "vout": 0, "time": 2000}
	cancelReceive := map[string]any{"txid": "bb", "category": "receive", "address": "bcrt1qchange", "amount": 0.5, "vout": 0, "time": 2000}
	fake.handle("listtransactions", func(bitcoindCall) (any, string) {
		return []map[string]any{receive, send}, ""
	})
	fake.handle("listsinceblock", func(bitcoindCall) (any, string) {
		return map[string]any{"transactions": []map[string]any{receive, cancelSend, cancelReceive, send}}, ""
	})
	fake.handle("getmempoolentry", func(bitcoindCall) (any, string) { return map[string]any{"vsize": 141}, "" })

	rows, err := backend.ListTransactions(context.Background(), coreID, 100)
	require.NoError(t, err)

	got := lo.Map(rows, func(tx WalletTransaction, _ int) string { return tx.TxID + ":" + tx.Category })
	assert.Equal(t, []string{"aa:receive", "bb:send", "bb:receive", "cc:send"}, got, "a tx with only change keeps its place in time")
	assert.InDelta(t, -0.00000282, rows[1].Fee, 1e-12)
	calls := fake.callsFor("listsinceblock")
	require.Len(t, calls, 1)
	assert.Equal(t, "true", string(calls[0].Params[4]), "the read asks Core for the change outputs")
}

func TestCoreBackendListTransactionsNamesTheMaturityOfACoinbase(t *testing.T) {
	backend, fake, coreID := newCoreBackendFixture(t)
	fake.stubEnsureFlow()
	immature := map[string]any{"txid": "aa", "category": "immature", "address": "bcrt1qmine", "amount": 50.0, "vout": 0, "time": 1000, "confirmations": 100}
	mature := map[string]any{"txid": "bb", "category": "generate", "address": "bcrt1qmine", "amount": 50.0, "vout": 0, "time": 900, "confirmations": 101}
	fake.handle("listtransactions", func(bitcoindCall) (any, string) {
		return []map[string]any{mature}, ""
	})
	fake.handle("listsinceblock", func(bitcoindCall) (any, string) {
		return map[string]any{"transactions": []map[string]any{mature, immature}}, ""
	})

	rows, err := backend.ListTransactions(t.Context(), coreID, 100)
	require.NoError(t, err)
	got := lo.SliceToMap(rows, func(tx WalletTransaction) (string, int) { return tx.TxID, tx.MaturityConfirmations })
	assert.Equal(t, map[string]int{"aa": 101, "bb": 0}, got)
}

func TestWithChangeOnlyTxsKeepsAFullPageInItsTimeWindow(t *testing.T) {
	listed := []WalletTransaction{{TxID: "b", Time: 200}, {TxID: "d", Time: 400}}
	all := []WalletTransaction{
		{TxID: "a", Time: 100},
		{TxID: "b", Time: 200},
		{TxID: "c", Time: 300},
		{TxID: "d", Time: 400},
		{TxID: "e", Time: 500},
	}
	ids := func(rows []WalletTransaction) []string {
		return lo.Map(rows, func(tx WalletTransaction, _ int) string { return tx.TxID })
	}

	assert.Equal(t, []string{"b", "c", "d", "e"}, ids(withChangeOnlyTxs(listed, all, 2)), "a row older than the page stays out")
	assert.Equal(t, []string{"a", "b", "c", "d", "e"}, ids(withChangeOnlyTxs(listed, all, 100)))
	assert.Equal(t, []string{"b", "d"}, ids(withChangeOnlyTxs(listed, listed, 100)))
}

// A legacy or nested segwit wallet states its change type, because Core's own
// choice names a type the wallet does not hold.
func TestCoreBackendChangeTypeOfAWalletWithNoSegwit(t *testing.T) {
	backend, _, coreID := newCoreBackendFixture(t)
	assert.Empty(t, backend.changeType(coreID), "Core picks between segwit and taproot")
	assert.Empty(t, backend.changeType("absent"))

	for scriptType, want := range map[string]string{"legacy": "legacy", "nested-segwit": "p2sh-segwit"} {
		w, err := backend.svc.GenerateWalletWithPath(scriptType, "", "", 0, "", scriptType, testSlots)
		require.NoError(t, err)
		assert.Equal(t, want, backend.changeType(w.ID))
	}
	net := &chaincfg.RegressionNetParams
	for scriptType, want := range map[string]string{"wsh": "", "sh-wsh": "p2sh-segwit", "sh": "legacy"} {
		w, err := backend.svc.CreateMultisig(WalletTypeBitcoinCore, scriptType, nil, 1, 2, scriptType, []MultisigCosigner{
			multisigTestCosigner(t, net, 0, true), multisigTestCosigner(t, net, 1, false),
		})
		require.NoError(t, err)
		assert.Equal(t, want, backend.changeType(w.ID))
	}
	_, err := backend.svc.CreateMultisig(WalletTypeBitcoinCore, "tr", nil, 1, 2, "tr", []MultisigCosigner{
		multisigTestCosigner(t, net, 0, true), multisigTestCosigner(t, net, 1, false),
	})
	require.ErrorContains(t, err, "needs the Electrum provider")
}

// Core holds every key of a multisig wallet, so a wallet under its quorum must
// refuse each action that signs in one step.
func TestCoreBackendMultisigUnderQuorumSignsNothingAlone(t *testing.T) {
	backend, fake, _ := newCoreBackendFixture(t)
	fake.stubEnsureFlow()
	net := &chaincfg.RegressionNetParams
	w, err := backend.svc.CreateMultisig(WalletTypeBitcoinCore, "under", nil, 2, 2, "wsh", []MultisigCosigner{
		multisigTestCosigner(t, net, 0, true), multisigTestCosigner(t, net, 1, false),
	})
	require.NoError(t, err)
	fake.handle("getmempoolentry", func(bitcoindCall) (any, string) {
		return map[string]any{"vsize": 200, "fees": map[string]any{"base": 0.00000200, "descendant": 0.00000200}}, ""
	})

	preview, err := backend.PreviewCancel(context.Background(), w.ID, "tx")
	require.NoError(t, err)
	assert.Nil(t, preview.Plan)
	assert.Contains(t, preview.Reason, "fewer keys")
	_, err = backend.CreateCpfp(context.Background(), w.ID, CpfpRequest{ParentTxID: "tx", TargetRate: 5})
	require.ErrorContains(t, err, "fewer keys")

	imports := fake.callsFor("importdescriptors")
	require.Len(t, imports, 1, "no BIP47 key without a seed")
	creates := fake.callsFor("createwallet")
	require.Len(t, creates, 1)
	assert.JSONEq(t, "false", string(creates[0].Params[1]), "a held cosigner key stays in Core")
}

// Rows of one tx with inputs of two wallets, as Core lists them: this wallet
// spent 50 and got 30 back, so its balance dropped by 20.
func TestCoreBackendListTransactionsFoldsAForeignInputFee(t *testing.T) {
	backend, fake, coreID := newCoreBackendFixture(t)
	fake.stubEnsureFlow()
	rows := []map[string]any{
		{"address": "own", "category": "receive", "amount": 30.0, "vout": 0, "txid": "mix", "confirmations": 1, "time": 100},
		{"address": "other", "category": "send", "amount": -69.9999, "vout": 1, "fee": 49.9999, "txid": "mix", "confirmations": 1, "time": 100},
		{"address": "own", "category": "send", "amount": -30.0, "vout": 0, "fee": 49.9999, "txid": "mix", "confirmations": 1, "time": 100},
		{"address": "payee", "category": "send", "amount": -1.0, "vout": 0, "fee": -0.00000141, "txid": "pay", "confirmations": 1, "time": 200},
	}
	fake.handle("listtransactions", func(bitcoindCall) (any, string) { return rows, "" })
	fake.handle("listsinceblock", func(bitcoindCall) (any, string) { return map[string]any{"transactions": rows}, "" })

	txs, err := backend.ListTransactions(context.Background(), coreID, 100)
	require.NoError(t, err)

	sats := func(txid string) (net, fee int64) {
		for _, tx := range txs {
			if tx.TxID == txid {
				net += btcToSats(tx.Amount)
				fee += btcToSats(tx.Fee)
			}
		}
		return net, fee
	}
	net, fee := sats("mix")
	assert.EqualValues(t, -20_00000000, net)
	assert.Zero(t, fee, "Core knows the fee only from inputs of this wallet")
	other := lo.Filter(txs, func(tx WalletTransaction, _ int) bool { return tx.Address == "other" })
	require.Len(t, other, 1)
	assert.InDelta(t, -20.0, other[0].Amount, 1e-9)

	net, fee = sats("pay")
	assert.EqualValues(t, -1_00000000, net)
	assert.EqualValues(t, -141, fee, "a fee of this wallet stays")
}

// A tx with inputs of another wallet that pays this wallet more than it spent.
func TestWithForeignInputFeesKeepsAGain(t *testing.T) {
	rows := withForeignInputFees([]WalletTransaction{
		{TxID: "mix", Category: "receive", Address: "own", Amount: 60},
		{TxID: "mix", Category: "send", Address: "other", Vout: 1, Amount: -39.9999, Fee: 49.9999},
		{TxID: "mix", Category: "send", Address: "own", Amount: -60, Fee: 49.9999},
	})
	var net int64
	for _, row := range rows {
		net += btcToSats(row.Amount)
		assert.Zero(t, row.Fee)
	}
	assert.EqualValues(t, 10_00000000, net)
}

// A Core wallet and an Electrum wallet write the same path in the same form.
func TestCoreSeedPathMatchesElectrumForm(t *testing.T) {
	core := AddressInfo{HDKeyPath: "m/84h/1h/0h/0/6", ParentDesc: rangedParentDesc}
	electrum := descriptorHDPath(&Descriptor{Kind: ScriptNativeSegwit}, &chaincfg.RegressionNetParams, false, 6)
	assert.Equal(t, electrum, core.SeedPath())
	assert.Equal(t, "m/48'/1'/0'/2'/1/0", apostropheHardened("m/48H/1h/0'/2h/1/0"))
}

// Core lists the outputs of a watch-only wallet as its own and spendable, but
// the wallet holds no key. Every action that signs must refuse before it plans.
func TestCoreBackendWatchOnlySignsNothing(t *testing.T) {
	backend, fake, _, _, changeAddr := coreBumpFeeFixture(t)
	seedHex := hex.EncodeToString(MnemonicToSeed(testMnemonic, ""))
	zpub := reencodeVersion(t, accountXpub(t, seedHex, &chaincfg.MainNetParams), 0x04B24746)
	require.NoError(t, backend.svc.CreateWatchOnlyWallet("Watch", zpub, `{"background_svg":""}`))
	watch := backend.svc.GetWalletByID(backend.svc.ActiveWalletID())
	require.True(t, watch.IsWatchOnly())
	fake.handle("getaddressinfo", func(c bitcoindCall) (any, string) {
		address := mustString(t, c.Params[0])
		return map[string]any{"address": address, "ismine": address == changeAddr, "ischange": address == changeAddr}, ""
	})
	fake.handle("listunspent", func(bitcoindCall) (any, string) {
		return []map[string]any{{
			"txid": coreBumpTxid, "vout": 1, "address": changeAddr, "amount": 0.0009985,
			"spendable": true, "safe": false, "confirmations": 0,
			"desc": "wpkh([d34db33f/84h/1h/0h/1/0]03a34b99f22c790c4e36b2b3c2c35a36db06226e41c692fc82b8b56ac1c540c5bd)",
		}}, ""
	})

	preview, err := backend.PreviewBumpFee(context.Background(), watch.ID, BumpFeeRequest{TxID: coreBumpTxid, NewFeeRate: 10})
	require.NoError(t, err)
	assert.False(t, preview.CanReplace)
	assert.Nil(t, preview.Plan)
	assert.Equal(t, signReplacement.noKey, preview.Reason)
	assert.Equal(t, signChild.noKey, preview.ChildReason)
	assert.True(t, lo.SomeBy(preview.Outputs, func(o BumpFeeOutput) bool { return o.IsMine }),
		"the wallet still owns its change output")
	_, err = backend.BumpFee(context.Background(), watch.ID, BumpFeeRequest{TxID: coreBumpTxid, NewFeeRate: 10})
	require.ErrorContains(t, err, signReplacement.noKey)

	cancel, err := backend.PreviewCancel(context.Background(), watch.ID, coreBumpTxid)
	require.NoError(t, err)
	assert.Nil(t, cancel.Plan)
	assert.Equal(t, signCancel.noKey, cancel.Reason)

	cpfp, err := backend.PreviewCpfp(context.Background(), watch.ID, CpfpRequest{ParentTxID: coreBumpTxid, AnyVout: true, TargetRate: 20})
	require.NoError(t, err)
	assert.Equal(t, signChild.noKey, cpfp.Reason)
	_, err = backend.CreateCpfp(context.Background(), watch.ID, CpfpRequest{ParentTxID: coreBumpTxid, ParentVout: 1, TargetRate: 20})
	require.ErrorContains(t, err, signChild.noKey)

	for _, method := range []string{"bumpfee", "psbtbumpfee", "createrawtransaction", "signrawtransactionwithwallet", "sendrawtransaction"} {
		assert.Empty(t, fake.callsFor(method), method)
	}
}

// Core quotes a refused descriptor in full. The error goes to the log and the
// screen, so it must not hold the account private key.
func TestARefusedImportHidesThePrivateKey(t *testing.T) {
	backend, fake, coreID := newCoreBackendFixture(t)
	fake.stubEnsureFlow()
	fake.handle("importdescriptors", func(c bitcoindCall) (any, string) {
		var descs []ImportDescriptor
		_ = json.Unmarshal(c.Params[0], &descs)
		results := make([]map[string]any, len(descs))
		for i, d := range descs {
			results[i] = map[string]any{"success": false, "error": map[string]any{
				"code": -4, "message": "Could not add descriptor '" + d.Desc + "': new range must include current range = [0,1005]",
			}}
		}
		return results, ""
	})

	_, err := backend.Ensure(context.Background(), coreID)
	require.Error(t, err)

	assert.NotContains(t, err.Error(), "tprv")
	assert.Contains(t, err.Error(), "Could not add descriptor")
	assert.Contains(t, err.Error(), "<private key>")
}

// A Core wallet of the same name that another seed made gets no key of this one.
func TestCoreBackendImportsNoKeyIntoAWalletOfAnotherSeed(t *testing.T) {
	backend, fake, coreID := newCoreBackendFixture(t)
	fake.stubEnsureFlow()
	fake.handle("listwallets", func(bitcoindCall) (any, string) { return []string{"wallet_" + coreID[:8]}, "" })
	fake.handle("listdescriptors", func(bitcoindCall) (any, string) {
		d := map[string]any{"desc": "wpkh([0badf00d/84h/1h/0h]tpub/0/*)#x", "active": true}
		return map[string]any{"descriptors": []any{d}}, ""
	})

	_, err := backend.Ensure(context.Background(), coreID)
	require.ErrorIs(t, err, ErrCoreWalletOtherSeed)

	for _, c := range fake.callsFor("importdescriptors") {
		var descs []ImportDescriptor
		require.NoError(t, json.Unmarshal(c.Params[0], &descs))
		for _, d := range descs {
			assert.False(t, d.Active, "an account key went into a wallet of another seed: %s", d.Desc)
		}
	}
}

// Core lists an origin fingerprint in lowercase. A typed descriptor with an
// uppercase fingerprint is the same seed.
func TestCoreBackendMatchesAnUppercaseFingerprint(t *testing.T) {
	net := &chaincfg.RegressionNetParams
	svc := newTestService(t)
	seedHex := hex.EncodeToString(MnemonicToSeed(testMnemonic, ""))
	desc := "wpkh([D34DB33F/84h/1h/0h]" + accountXpub(t, seedHex, net) + "/0/*)"
	require.NoError(t, svc.CreateWatchOnlyWallet("Watch", desc, `{"background_svg":""}`))
	w := svc.GetWalletByID(svc.ActiveWalletID())
	require.NotNil(t, w)

	fake := newFakeBitcoind(t)
	fake.stubEnsureFlow()
	backend := NewCoreBackend(svc, fake.client(t), StaticParams(net), zerolog.New(zerolog.NewTestWriter(t)))
	_, err := backend.Ensure(context.Background(), w.ID)
	require.NoError(t, err)

	var imports []ImportDescriptor
	require.NoError(t, json.Unmarshal(fake.callsFor("importdescriptors")[0].Params[0], &imports))
	require.Contains(t, imports[0].Desc, "[D34DB33F/")
	fake.handle("listwallets", func(bitcoindCall) (any, string) { return []string{"wallet_" + w.ID[:8]}, "" })
	fake.handle("listdescriptors", func(bitcoindCall) (any, string) {
		descs := lo.Map(imports, func(d ImportDescriptor, _ int) map[string]any {
			return map[string]any{"desc": strings.Replace(d.Desc, "D34DB33F", "d34db33f", 1), "active": true, "internal": d.Internal}
		})
		return map[string]any{"descriptors": descs}, ""
	})

	backend = NewCoreBackend(svc, fake.client(t), StaticParams(net), zerolog.New(zerolog.NewTestWriter(t)))
	_, err = backend.Ensure(context.Background(), w.ID)
	require.NoError(t, err)
}
