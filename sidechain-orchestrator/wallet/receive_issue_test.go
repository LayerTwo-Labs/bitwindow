package wallet

import (
	"context"
	"fmt"
	"sync"
	"testing"
	"time"

	"connectrpc.com/connect/v2"
	"github.com/btcsuite/btcd/chaincfg"
	"github.com/rs/zerolog"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

func TestCoreIssueReceiveAddress(t *testing.T) {
	backend, fake, coreID := newCoreBackendFixture(t)
	fake.stubEnsureFlow()
	ctx := context.Background()
	net := &chaincfg.RegressionNetParams

	index := map[string]int{}
	var addrs []string
	for i := range 40 {
		address := p2wpkhAddr(t, fixedKey(byte(i+1)), net)
		addrs = append(addrs, address)
		index[address] = i
	}
	fake.handle("getaddressinfo", func(c bitcoindCall) (any, string) {
		return map[string]any{
			"hdkeypath":   fmt.Sprintf("m/84h/1h/0h/0/%d", index[mustString(t, c.Params[0])]),
			"ismine":      true,
			"parent_desc": "wpkh([d34db33f/84h/1h/0h]tpub.../0/*)#aaaaaaaa",
		}, ""
	})
	used := map[int]bool{0: true}
	issued := 2
	// Core sorts the list by address, not by index.
	fake.handle("listreceivedbyaddress", func(bitcoindCall) (any, string) {
		var rows []map[string]any
		for i := range issued {
			row := map[string]any{"address": addrs[i], "amount": 0.0, "txids": []string{}}
			if used[i] {
				row["amount"], row["txids"] = 0.5, []string{"a"}
			}
			rows = append(rows, row)
		}
		return rows, ""
	})
	fake.handle("getnewaddress", func(bitcoindCall) (any, string) {
		issued++
		return addrs[issued-1], ""
	})

	current, err := backend.NextReceiveAddress(ctx, coreID, ScriptNativeSegwit)
	require.NoError(t, err)
	require.Equal(t, addrs[1], current.Address)

	next, err := backend.IssueReceiveAddress(ctx, coreID, ScriptNativeSegwit)
	require.NoError(t, err)
	require.Equal(t, addrs[2], next.Address)
	require.Equal(t, "m/84'/1'/0'/0/2", next.HDPath)

	current, err = backend.NextReceiveAddress(ctx, coreID, ScriptNativeSegwit)
	require.NoError(t, err)
	require.Equal(t, addrs[2], current.Address, "a poll keeps the issued address")

	used[2] = true
	current, err = backend.NextReceiveAddress(ctx, coreID, ScriptNativeSegwit)
	require.NoError(t, err)
	require.Equal(t, addrs[3], current.Address, "a paid address never falls back to an older one")

	for issued < 23 {
		_, err = backend.IssueReceiveAddress(ctx, coreID, ScriptNativeSegwit)
		require.NoError(t, err)
	}
	_, err = backend.IssueReceiveAddress(ctx, coreID, ScriptNativeSegwit)
	require.Equal(t, connect.CodeFailedPrecondition, connect.CodeOf(err))
	require.Equal(t, 23, issued, "a refused issue mints nothing")

	used[22] = true
	next, err = backend.IssueReceiveAddress(ctx, coreID, ScriptNativeSegwit)
	require.NoError(t, err)
	require.Equal(t, addrs[23], next.Address)
}

func TestAddressInfoIndex(t *testing.T) {
	ranged := "wsh(sortedmulti(2,[73c5da0a/48h/1h/0h/2h]tpubA/0/*,[b8688df1/48h/1h/0h/2h]tpubB/0/*))#aaaaaaaa"
	for name, tc := range map[string]struct {
		info AddressInfo
		want int32
		ok   bool
	}{
		"single key path": {AddressInfo{HDKeyPath: "m/84h/1h/0h/0/7", ParentDesc: ranged}, 7, true},
		"multisig":        {AddressInfo{Desc: "wsh(multi(2,[73c5da0a/48h/1h/0h/2h/0/12]02aa,[b8688df1/48h/1h/0h/2h/0/12]03bb))#cccccccc", ParentDesc: ranged}, 12, true},
		"imported key":    {AddressInfo{HDKeyPath: "m", ParentDesc: "pkh([d34db33f]02aa)#aaaaaaaa"}, 0, false},
	} {
		t.Run(name, func(t *testing.T) {
			index, ok := tc.info.Index()
			require.Equal(t, tc.ok, ok)
			require.Equal(t, tc.want, index)
		})
	}
}

func TestElectrumIssueReceiveAddress(t *testing.T) {
	p, fake, w, _ := newElectrumFixture(t)
	ctx := context.Background()
	addrs, err := DeriveBIP84Addresses(w.Master.SeedHex, &chaincfg.SigNetParams, 0, 45)
	require.NoError(t, err)
	receive := func(index int) {
		fake.stats[addrs[index]] = EsploraAddressStats{
			Address:    addrs[index],
			ChainStats: EsploraTxoStats{FundedTxoCount: 1, FundedTxoSum: 70_000, TxCount: 1},
		}
		p.invalidate(w.ID)
		_, _, _, err := p.Balance(ctx, w.ID)
		require.NoError(t, err)
	}
	receive(0)

	for want := 2; want <= 20; want++ {
		next, err := p.IssueReceiveAddress(ctx, w.ID, ScriptUnknown)
		require.NoError(t, err)
		require.Equal(t, addrs[want], next.Address)
		require.Equal(t, fmt.Sprintf("m/84'/1'/0'/0/%d", want), next.HDPath)
	}
	_, err = p.IssueReceiveAddress(ctx, w.ID, ScriptUnknown)
	require.Equal(t, connect.CodeFailedPrecondition, connect.CodeOf(err))

	// A restart keeps the issued address, and a second kind has its own.
	restarted := NewElectrumBackend(p.svc, fake, StaticParams(&chaincfg.SigNetParams), zerolog.New(zerolog.NewTestWriter(t)))
	current, err := restarted.NextReceiveAddress(ctx, w.ID, ScriptUnknown)
	require.NoError(t, err)
	require.Equal(t, addrs[20], current.Address)

	rows, err := p.ListReceivedByAddress(ctx, w.ID)
	require.NoError(t, err)
	listed := map[string]bool{}
	for _, row := range rows {
		listed[row.Address] = true
	}
	for i := range 21 {
		require.True(t, listed[addrs[i]], "address %d", i)
	}

	// The walk reaches an issued address past the refresh lookahead.
	p.mu.Lock()
	p.liveScanned[w.ID] = true
	p.mu.Unlock()
	receive(20)
	confirmed, _, _, err := p.Balance(ctx, w.ID)
	require.NoError(t, err)
	require.InDelta(t, 0.0014, confirmed, 1e-9)

	current, err = p.NextReceiveAddress(ctx, w.ID, ScriptUnknown)
	require.NoError(t, err)
	require.Equal(t, addrs[21], current.Address, "a paid address never falls back to an older one")
}

func TestElectrumIssuedIndexLivesWithTheWallet(t *testing.T) {
	svc := newScanCacheService(t, t.TempDir())
	ctx := context.Background()
	const walletID = "wallet-1"
	issued := func(network string) uint32 {
		idx, err := svc.issuedIndex(ctx, network, walletID, ScriptNativeSegwit)
		require.NoError(t, err)
		return idx
	}
	require.NoError(t, svc.saveIssuedIndex(ctx, "signet", walletID, ScriptNativeSegwit, 7))
	require.NoError(t, svc.saveElectrumScan("signet", walletID, scanWithAddress(walletID, "tb1q", 1), 900))
	require.EqualValues(t, 7, issued("signet"), "a scan keeps the issued index")
	require.Zero(t, issued("ecash"))

	svc.deleteElectrumScan(walletID)
	require.Zero(t, issued("signet"))
}

func TestCoreNextReceiveAddressMintsOnceForConcurrentReads(t *testing.T) {
	backend, fake, coreID := newCoreBackendFixture(t)
	fake.stubEnsureFlow()
	ctx := context.Background()
	net := &chaincfg.RegressionNetParams
	_, err := backend.Ensure(ctx, coreID)
	require.NoError(t, err)
	backend.bip47Imports.Wait()

	var mu sync.Mutex
	var issued []string
	fake.handle("listreceivedbyaddress", func(bitcoindCall) (any, string) {
		mu.Lock()
		defer mu.Unlock()
		rows := []map[string]any{}
		for _, a := range issued {
			rows = append(rows, map[string]any{"address": a, "amount": 0.0, "txids": []string{}})
		}
		return rows, ""
	})
	fake.handle("getnewaddress", func(bitcoindCall) (any, string) {
		time.Sleep(50 * time.Millisecond)
		mu.Lock()
		defer mu.Unlock()
		issued = append(issued, p2wpkhAddr(t, fixedKey(byte(len(issued)+1)), net))
		return issued[len(issued)-1], ""
	})

	got := make([]string, 4)
	var wg sync.WaitGroup
	for i := range got {
		wg.Go(func() {
			addr, err := backend.NextReceiveAddress(ctx, coreID, ScriptNativeSegwit)
			assert.NoError(t, err)
			got[i] = addr.Address
		})
	}
	wg.Wait()

	require.Len(t, issued, 1, "reads at the same time skip no address")
	for _, a := range got {
		assert.Equal(t, issued[0], a)
	}
}

func TestCoreMultisigReceiveAddressHasAPath(t *testing.T) {
	backend, fake, _ := newCoreBackendFixture(t)
	fake.stubEnsureFlow()
	ctx := context.Background()
	w, err := backend.svc.CreateMultisig(WalletTypeBitcoinCore, "Vault", nil, 2, 2, "wsh", []MultisigCosigner{
		watchTestCosigner(t, "legal winner thank year wave sausage worth useful legal winner thank yellow", 0, true),
		watchTestCosigner(t, "abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about", 0, false),
	})
	require.NoError(t, err)

	const unused = "bcrt1qj24hq96stfqr8pqht7ddjh6mn048xp893xvc0uvllh5amn2euw3s952c6c"
	fake.handle("getaddressinfo", func(c bitcoindCall) (any, string) {
		return map[string]any{
			"address":     mustString(t, c.Params[0]),
			"ismine":      true,
			"desc":        "wsh(sortedmulti(2,[73c5da0a/48h/1h/0h/2h/0/3]02aa,[b8688df1/48h/1h/0h/2h/0/3]03bb))#cccccccc",
			"parent_desc": "wsh(sortedmulti(2,[73c5da0a/48h/1h/0h/2h]tpubA/0/*,[b8688df1/48h/1h/0h/2h]tpubB/0/*))#aaaaaaaa",
		}, ""
	})
	fake.handle("listreceivedbyaddress", func(bitcoindCall) (any, string) {
		return []map[string]any{{"address": unused, "amount": 0.0, "txids": []string{}}}, ""
	})
	fake.handle("listunspent", func(bitcoindCall) (any, string) { return []map[string]any{}, "" })
	fake.handle("listsinceblock", func(bitcoindCall) (any, string) {
		return map[string]any{"transactions": []map[string]any{}}, ""
	})

	const path = "m/48'/1'/0'/2'/0/3"
	next, err := backend.NextReceiveAddress(ctx, w.ID, ScriptUnknown)
	require.NoError(t, err)
	require.Equal(t, unused, next.Address)
	require.Equal(t, path, next.HDPath)

	rows, err := backend.ListReceivedByAddress(ctx, w.ID)
	require.NoError(t, err)
	require.Len(t, rows, 1, "the issued address shows before it receives")
	require.Equal(t, path, rows[0].HDPath)
}
