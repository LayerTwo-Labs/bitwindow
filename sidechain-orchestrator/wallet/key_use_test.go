package wallet

import (
	"context"
	"errors"
	"testing"

	"github.com/btcsuite/btcd/chaincfg"
	"github.com/stretchr/testify/require"
)

func TestCoreKeyUseNamesTheKeysItWatches(t *testing.T) {
	backend, fake, coreID := newCoreBackendFixture(t)
	fake.stubEnsureFlow()
	net := &chaincfg.RegressionNetParams
	paid := p2wpkhAddr(t, fixedKey(1), net)
	unused := p2wpkhAddr(t, fixedKey(2), net)
	far := p2wpkhAddr(t, fixedKey(3), net)
	fake.handle("listreceivedbyaddress", func(bitcoindCall) (any, string) {
		return []map[string]any{{"address": paid, "amount": 0.5, "txids": []string{"aa"}}}, ""
	})
	fake.handle("listunspent", func(bitcoindCall) (any, string) {
		return []map[string]any{{"address": paid, "amount": 0.5, "txid": "aa"}}, ""
	})
	fake.handle("listsinceblock", func(bitcoindCall) (any, string) { return map[string]any{"transactions": []any{}}, "" })
	fake.handle("getaddressinfo", func(c bitcoindCall) (any, string) {
		address := mustString(t, c.Params[0])
		if address == far {
			return map[string]any{"address": address, "ismine": false}, ""
		}
		return map[string]any{
			"address":     address,
			"hdkeypath":   "m/84h/1h/0h/0/0",
			"ismine":      true,
			"parent_desc": "wpkh([d34db33f/84h/1h/0h]tpub.../0/*)#aaaaaaaa",
		}, ""
	})

	uses, err := backend.KeyUse(context.Background(), coreID, []string{paid, unused, far})

	require.NoError(t, err)
	require.Equal(t, map[string]KeyUse{paid: {Used: true, BalanceSats: 50_000_000}, unused: {}}, uses)
}

func TestElectrumKeyUseReadsKeysPastTheGap(t *testing.T) {
	p, fake, w, first := newElectrumFixture(t)
	addrs, err := DeriveBIP84Addresses(w.Master.SeedHex, &chaincfg.SigNetParams, 0, 60)
	require.NoError(t, err)
	far := addrs[50]
	fake.stats[first] = EsploraAddressStats{ChainStats: EsploraTxoStats{
		FundedTxoCount: 1, FundedTxoSum: 9_000, SpentTxoCount: 1, SpentTxoSum: 9_000, TxCount: 2,
	}}
	fake.stats[far] = EsploraAddressStats{MempoolStats: EsploraTxoStats{FundedTxoCount: 1, FundedTxoSum: 5_000, TxCount: 1}}

	uses, err := p.KeyUse(context.Background(), w.ID, []string{first, far, addrs[59]})

	require.NoError(t, err)
	require.Equal(t, map[string]KeyUse{first: {Used: true}, far: {Used: true, BalanceSats: 5_000}, addrs[59]: {}}, uses)

	fake.tipErr = errors.New("tip unavailable")
	_, err = p.KeyUse(context.Background(), w.ID, []string{first})
	require.ErrorContains(t, err, "tip unavailable")
	fake.tipErr = nil

	fake.statsErr[far] = errors.New("server gone")
	_, err = p.KeyUse(context.Background(), w.ID, []string{far})
	require.ErrorContains(t, err, "server gone")
}

func TestElectrumKeyUseBalanceMatchesTheCoins(t *testing.T) {
	p, fake, w, first := newElectrumFixture(t)
	fundWithCoinbase(fake, first)

	uses, err := p.KeyUse(context.Background(), w.ID, []string{first})

	require.NoError(t, err)
	require.Equal(t, map[string]KeyUse{first: {Used: true, BalanceSats: 300_000}}, uses)
}
