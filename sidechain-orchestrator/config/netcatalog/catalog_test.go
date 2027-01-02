package netcatalog

import (
	"encoding/json"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"github.com/stretchr/testify/require"
)

func TestEmbeddedCatalogParses(t *testing.T) {
	var ids []string
	for _, n := range Embedded().Networks {
		ids = append(ids, n.ID)
	}
	require.Equal(t, []string{"bitcoin", "signet", ECashID}, ids)
}

// eCash has no DNS seeds, so the embedded document must carry the peer.
func TestEmbeddedECashPublishesItsPeer(t *testing.T) {
	n := EmbeddedECash()
	require.Equal(t, "seed.ecash.ninja:8533", n.P2P.Address)
	port, err := n.P2PPort()
	require.NoError(t, err)
	require.Equal(t, 8533, port)
}

func TestEmbeddedECashPublishesEndpoints(t *testing.T) {
	n := EmbeddedECash()
	require.Equal(t, ECashID, n.ID)
	require.Equal(t, "https://esplora.ecash.ninja", n.BackendURL(KindEsplora))
	require.Equal(t, "ssl://fulcrum.ecash.ninja:50002", n.ElectrumURL())
	require.Equal(t, "explorer.ecash.ninja", n.ExplorerHost())
	require.Equal(t, "https://seed.ecash.eu.com", n.Services.CoinNews.URL)
}

// An older build kept the document on disk. Those files decide nothing now, so
// a start deletes them rather than leaving a stale document to read.
func TestRemoveLegacyFilesClearsBothCopies(t *testing.T) {
	dir := t.TempDir()
	for _, name := range []string{cacheFilename, pendingFilename} {
		require.NoError(t, os.WriteFile(filepath.Join(dir, name), []byte("{}"), 0o644))
	}

	RemoveLegacyFiles(dir)

	for _, name := range []string{cacheFilename, pendingFilename} {
		_, err := os.Stat(filepath.Join(dir, name))
		require.True(t, os.IsNotExist(err), name)
	}
}

// The picker lists every entry and the endpoints come from their backends, so a
// refresh that adds a network or moves a host must not read as unchanged.
func TestSameAsSeesEveryEntry(t *testing.T) {
	base := Catalog{SchemaVersion: 1, Networks: []Network{
		{ID: ECashID, Family: "ecash"},
	}}
	require.True(t, base.SameAs(base))

	added := Catalog{SchemaVersion: 1, Networks: []Network{
		{ID: ECashID, Family: "ecash"},
		{ID: "signet", Family: "ecash"},
	}}
	require.False(t, base.SameAs(added))

	moved := Catalog{SchemaVersion: 1, Networks: []Network{
		{ID: ECashID, Family: "ecash", Backends: []Backend{{Kind: KindEsplora, URL: "https://new.example"}}},
	}}
	require.False(t, base.SameAs(moved))
}

func TestParseRejectsUnusableDocuments(t *testing.T) {
	for name, raw := range map[string]string{
		"not json":          "{",
		"no schema_version": `{"networks":[{"id":"a","family":"b"}]}`,
		"no networks":       `{"schema_version":1,"networks":[]}`,
		"missing family":    `{"schema_version":1,"networks":[{"id":"a"}]}`,
	} {
		_, err := parse([]byte(raw))
		require.Error(t, err, name)
	}
}

func TestBackendURLPicksLowestPriority(t *testing.T) {
	n := Network{Backends: []Backend{
		{Kind: KindEsplora, URL: "second", Priority: 2},
		{Kind: KindEsplora, URL: "first", Priority: 1},
		{Kind: KindElectrum, URL: "electrum", Priority: 1},
	}}
	require.Equal(t, "first", n.BackendURL(KindEsplora))
	require.Equal(t, "electrum", n.BackendURL(KindElectrum))
	require.Empty(t, n.BackendURL("nope"))
}

// A published document can drop fork_parent_hash from an entry, so the
// compiled-in value fills the gap.
func TestFillForkParentHashTakesTheEmbeddedValue(t *testing.T) {
	embedded := Catalog{Networks: []Network{
		{ID: ECashID, Family: "ecash", ForkParentHash: "aa"},
		{ID: "signet", Family: "ecash"},
	}}
	fetched := Catalog{Networks: []Network{
		{ID: ECashID, Family: "ecash"},
		{ID: "signet", Family: "ecash"},
		{ID: "gammanet", Family: "ecash"},
	}}

	filled := mustFill(t, fetched, embedded)
	for id, want := range map[string]string{ECashID: "aa", "signet": "", "gammanet": ""} {
		entry, ok := filled.ByID(id)
		require.True(t, ok, id)
		require.Equal(t, want, entry.ForkParentHash, id)
	}
}

func TestFillFromEmbeddedKeepsThePublishedForkParentHash(t *testing.T) {
	embedded := Catalog{Networks: []Network{{ID: ECashID, Family: "ecash", ForkParentHash: "aa"}}}
	fetched := Catalog{Networks: []Network{{ID: ECashID, Family: "ecash", ForkParentHash: "bb"}}}

	entry, _ := mustFill(t, fetched, embedded).ByID(ECashID)
	require.Equal(t, "bb", entry.ForkParentHash)
	require.Equal(t, "aa", embedded.Networks[0].ForkParentHash, "fillFromEmbedded wrote through to the source catalog")
}

// The published document can lack the Solana sidechain, so the compiled-in one
// fills the gap, and a published one wins.
func TestFillFromEmbeddedFillsTheSolanaSidechain(t *testing.T) {
	embedded := Catalog{Networks: []Network{{ID: ECashID, Family: "ecash"}}}
	embedded.Networks[0].Services.Solana = Solana{RPCURL: "https://a/sol/", SiteURL: "https://a/dex/"}

	blank := Catalog{Networks: []Network{{ID: ECashID, Family: "ecash"}}}
	entry, _ := mustFill(t, blank, embedded).ByID(ECashID)
	require.Equal(t, embedded.Networks[0].Services.Solana, entry.Services.Solana)

	published := Catalog{Networks: []Network{{ID: ECashID, Family: "ecash"}}}
	published.Networks[0].Services.Solana = Solana{RPCURL: "https://b/sol/", SiteURL: "https://b/dex/"}
	entry, _ = mustFill(t, published, embedded).ByID(ECashID)
	require.Equal(t, "https://b/sol/", entry.Services.Solana.RPCURL)
}

func TestEmbeddedECashPublishesTheSolanaSidechain(t *testing.T) {
	solana := EmbeddedECash().Services.Solana
	require.NotEmpty(t, solana.RPCURL)
	require.NotEmpty(t, solana.SiteURL)
}

// The blocks on disk name the chain, so a magic reads back its network.
func TestByMagicNamesTheNetwork(t *testing.T) {
	c := Embedded()
	for _, want := range []string{ECashID, "signet", "bitcoin"} {
		entry, ok := c.ByID(want)
		require.True(t, ok, want)
		got, ok := c.ByMagic(entry.NetworkMagic)
		require.True(t, ok, want)
		require.Equal(t, want, got.ID)
		upper, ok := c.ByMagic(strings.ToUpper(entry.NetworkMagic))
		require.True(t, ok, want)
		require.Equal(t, want, upper.ID)
	}
	_, ok := c.ByMagic("00000000")
	require.False(t, ok)
	_, ok = c.ByMagic("")
	require.False(t, ok)
}

func catalogWith(t *testing.T, id, address string) []byte {
	raw, err := json.Marshal(map[string]any{
		"schema_version": 1,
		"networks": []map[string]any{{
			"id":     id,
			"family": "ecash",
			"p2p":    map[string]any{"address": address},
		}},
	})
	require.NoError(t, err)
	return raw
}

func TestParseValidatesEntries(t *testing.T) {
	for name, id := range map[string]string{
		"parent path id":  "../x",
		"slash id":        "a/b",
		"upper case id":   "A",
		"newline id":      "alpha\nrpcbind=0.0.0.0",
		"empty id":        "",
		"33 character id": strings.Repeat("a", 33),
	} {
		t.Run(name, func(t *testing.T) {
			_, err := parse(catalogWith(t, id, ""))
			require.ErrorContains(t, err, "parse catalog: network")
		})
	}
	for name, address := range map[string]string{
		"newline address": "1.2.3.4:8301\nrpcallowip=0.0.0.0/0",
		"hash address":    "host #x",
		"equals address":  "a=b",
		"no port":         "seed.example.com",
		"zero port":       "seed.example.com:0",
		"large port":      "seed.example.com:65536",
		"named port":      "seed.example.com:p2p",
	} {
		t.Run(name, func(t *testing.T) {
			_, err := parse(catalogWith(t, ECashID, address))
			require.ErrorContains(t, err, "p2p address")
		})
	}
	t.Run("published shape", func(t *testing.T) {
		c, err := parse(catalogWith(t, ECashID, "seed.example.com:8533"))
		require.NoError(t, err)
		port, err := c.Networks[0].P2PPort()
		require.NoError(t, err)
		require.Equal(t, 8533, port)
	})
}

func TestP2PPortRejectsBadAddress(t *testing.T) {
	for _, address := range []string{"", "seed.example.com", "seed.example.com:0", "seed.example.com:65536", "[::1]:x"} {
		_, err := Network{ID: ECashID, P2P: struct {
			Address string `json:"address"`
		}{Address: address}}.P2PPort()
		require.Error(t, err, address)
	}
}

func TestParseReadsTheReplayLockTime(t *testing.T) {
	c, err := parse([]byte(`{"schema_version":1,"networks":[
		{"id":"ecash","family":"ecash","replay_lock_time":499999998},
		{"id":"gammanet","family":"ecash"}
	]}`))
	require.NoError(t, err)
	require.EqualValues(t, 499999998, c.Networks[0].ReplayLockTimeOrDefault())
	require.EqualValues(t, 499999999, c.Networks[1].ReplayLockTimeOrDefault())
}

func TestEmbeddedECashPublishesTheReplayLockTime(t *testing.T) {
	n := EmbeddedECash()
	require.EqualValues(t, 499999998, n.ReplayLockTime, "the eCash v1 node takes 499999998")
	require.Equal(t, "mainnet", n.ReleaseChannel)
}

func publishedCatalog(t *testing.T) Catalog {
	t.Helper()
	raw, err := os.ReadFile(filepath.Join("testdata", "published.json"))
	require.NoError(t, err)
	c, err := parse(raw)
	require.NoError(t, err)
	return c
}

// The published document omits the replay locktime of ecash. Without the
// compiled-in value a send would take 499999999, which the eCash v1 node holds
// non-final.
func TestPublishedCatalogTakesECashWithItsCompiledInValues(t *testing.T) {
	c := publishedCatalog(t)
	published, ok := c.ByID(ECashID)
	require.True(t, ok)
	require.Zero(t, published.ReplayLockTime)

	live, ok := mustFill(t, c, Embedded()).ByID(ECashID)
	require.True(t, ok)
	require.EqualValues(t, 499999998, live.ReplayLockTimeOrDefault())
}

func TestPublishedCatalogReadsTheECashRow(t *testing.T) {
	n, ok := publishedCatalog(t).ForNetwork("ecash")
	require.True(t, ok)
	require.Equal(t, ECashID, n.ID)
	require.Equal(t, "main", n.Chain)
	require.Equal(t, "eca5dcb7", n.NetworkMagic)
	require.Equal(t, 973728, n.ForkHeight)
	require.Equal(t, "seed.ecash.ninja:8533", n.P2P.Address)
	port, err := n.P2PPort()
	require.NoError(t, err)
	require.Equal(t, 8533, port)
	require.Equal(t, "https://esplora.ecash.ninja", n.BackendURL(KindEsplora))
	require.Equal(t, "ssl://fulcrum.ecash.ninja:50002", n.ElectrumURL())
	require.Equal(t, "https://seed.ecash.eu.com/enforcer", n.Services.Enforcer.URL())
	require.NotNil(t, n.AssumeUTXO)
	require.EqualValues(t, 965000, n.AssumeUTXO.Height)
}

// eCash takes the catalog row with id ecash. Another eCash-family row on the
// main chain is not the eCash network, whatever its position in the document.
func TestForNetworkTakesTheECashRowByID(t *testing.T) {
	c := Catalog{Networks: []Network{
		{ID: ECashID, Family: "ecash", Chain: "main"},
		{ID: "gammanet", Family: "ecash", Chain: "main"},
		{ID: "signet", Family: "ecash", Chain: "signet"},
	}}
	n, ok := c.ForNetwork("ecash")
	require.True(t, ok)
	require.Equal(t, ECashID, n.ID)

	_, ok = Catalog{Networks: []Network{{ID: "gammanet", Family: "ecash", Chain: "main"}}}.ForNetwork("ecash")
	require.False(t, ok)
}

func TestTheECashRowLeavesBitcoinAlone(t *testing.T) {
	btc, ok := publishedCatalog(t).ForNetwork("mainnet")
	require.True(t, ok)
	require.Equal(t, "bitcoin", btc.ID)
	require.Zero(t, btc.ForkHeight)
}

func mustFill(t *testing.T, c, from Catalog) Catalog {
	t.Helper()
	filled, err := fillFromEmbedded(c, from)
	require.NoError(t, err)
	return filled
}

func TestFillFromEmbeddedKeepsTheCompiledInLockTime(t *testing.T) {
	for _, published := range []uint32{0, 1, 499999997, 499999999, 500000000, 1<<32 - 1} {
		fetched := Catalog{Networks: []Network{{ID: ECashID, Family: "ecash", ReplayLockTime: published}}}
		entry, ok := mustFill(t, fetched, Embedded()).ByID(ECashID)
		require.True(t, ok)
		require.EqualValues(t, 499999998, entry.ReplayLockTimeOrDefault(), published)
	}
}

func TestFillFromEmbeddedTakesTheDefaultForAKnownRowWithout(t *testing.T) {
	embedded := Catalog{Networks: []Network{{ID: "gammanet", Family: "ecash"}}}
	fetched := Catalog{Networks: []Network{{ID: "gammanet", Family: "ecash", ReplayLockTime: 499999998}}}

	entry, _ := mustFill(t, fetched, embedded).ByID("gammanet")
	require.EqualValues(t, DefaultReplayLockTime, entry.ReplayLockTimeOrDefault())
}

func TestFillFromEmbeddedAcceptsAKnownLockTimeForANewNetwork(t *testing.T) {
	for published, want := range map[uint32]uint32{0: 499999999, 499999998: 499999998, 499999999: 499999999} {
		fetched := Catalog{Networks: []Network{{ID: "gammanet", Family: "ecash", ReplayLockTime: published}}}
		entry, ok := mustFill(t, fetched, Embedded()).ByID("gammanet")
		require.True(t, ok)
		require.EqualValues(t, want, entry.ReplayLockTimeOrDefault(), published)
	}
}

func TestFillFromEmbeddedRejectsAnUnknownLockTimeForANewNetwork(t *testing.T) {
	for _, published := range []uint32{1, 499999997, 500000000, 1<<32 - 1} {
		fetched := Catalog{Networks: []Network{
			{ID: ECashID, Family: "ecash"},
			{ID: "gammanet", Family: "ecash", ReplayLockTime: published},
		}}
		_, err := fillFromEmbedded(fetched, Embedded())
		require.Error(t, err, published)
	}
}

func TestReleaseChannelOrIDFallsBackToTheID(t *testing.T) {
	require.Equal(t, "mainnet", Network{ID: ECashID, ReleaseChannel: "mainnet"}.ReleaseChannelOrID())
	require.Equal(t, "gammanet", Network{ID: "gammanet"}.ReleaseChannelOrID())
}

func TestPublishedCatalogReadsTheEnforcerList(t *testing.T) {
	c := publishedCatalog(t)
	signet, ok := c.ByID("signet")
	require.True(t, ok)
	require.Equal(t, "https://enforcer.signet.drivechain.info", signet.Services.Enforcer.URL())
	bitcoin, ok := c.ByID("bitcoin")
	require.True(t, ok)
	require.Empty(t, bitcoin.Services.Enforcer.URL())
}

func TestEndpointsReadBothForms(t *testing.T) {
	for _, tt := range []struct {
		raw  string
		want string
	}{
		{`[{"url": "https://a.example"}, {"url": "https://b.example"}]`, "https://a.example"},
		{`[{"url": ""}, {"url": "https://b.example"}]`, "https://b.example"},
		{`[]`, ""},
		{`null`, ""},
		{`{"url": "https://a.example"}`, "https://a.example"},
		{`{"url": null}`, ""},
	} {
		var e Endpoints
		require.NoError(t, json.Unmarshal([]byte(tt.raw), &e), tt.raw)
		require.Equal(t, tt.want, e.URL(), tt.raw)
	}
	var e Endpoints
	require.Error(t, json.Unmarshal([]byte(`"https://a.example"`), &e))
}

// The challenge becomes a conf value, so only hex passes.
func TestParseRejectsABadSignetChallenge(t *testing.T) {
	for _, challenge := range []string{"zz", "0014\nrpcbind=0.0.0.0", "001"} {
		doc, err := json.Marshal(map[string]any{
			"schema_version": 1,
			"networks": []map[string]any{
				{"id": "signet", "family": "ecash", "chain": "signet", "signet_challenge": challenge},
			},
		})
		require.NoError(t, err)
		_, err = parse(doc)
		require.ErrorContains(t, err, "signet challenge", challenge)
	}
}

// The compiled-in signet entry is the fallback, so it must name the same chain
// as the published one.
func TestEmbeddedSignetMatchesThePublishedDocument(t *testing.T) {
	want, ok := publishedCatalog(t).ByID("signet")
	require.True(t, ok)

	got, ok := Embedded().ByID("signet")
	require.True(t, ok)
	require.Equal(t, want.Family, got.Family)
	require.Equal(t, want.Chain, got.Chain)
	require.Equal(t, want.SignetChallenge, got.SignetChallenge)
	require.Equal(t, want.NetworkMagic, got.NetworkMagic)
	require.Equal(t, want.P2P.Address, got.P2P.Address)
}

// The compiled-in eCash entry is the fallback, so its peer and backends must
// match the published ones.
func TestEmbeddedECashMatchesThePublishedDocument(t *testing.T) {
	want, ok := publishedCatalog(t).ByID(ECashID)
	require.True(t, ok)

	got := EmbeddedECash()
	require.Equal(t, want.NetworkMagic, got.NetworkMagic)
	require.Equal(t, want.ForkHeight, got.ForkHeight)
	require.Equal(t, want.P2P.Address, got.P2P.Address)
	require.Equal(t, want.Backends, got.Backends)
	require.Equal(t, want.AssumeUTXO, got.AssumeUTXO)
}
