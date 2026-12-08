package config

import (
	"fmt"
	"os"
	"path/filepath"
	"testing"
	"time"

	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/config/netcatalog"
	"github.com/stretchr/testify/require"
)

const retiredSignetChallenge = "00148835832e28c816b7acd8fdb19772ab2199603a56"

func publishSignet(t *testing.T, n netcatalog.Network) {
	t.Helper()
	previous := PublishedEndpoints(NetworkSignet)
	SetNetworkEndpoints(NetworkSignet, n)
	t.Cleanup(func() { SetNetworkEndpoints(NetworkSignet, previous) })
}

func eCashSignet() netcatalog.Network {
	n := netcatalog.Network{
		ID:              "signet",
		Family:          netcatalog.FamilyECash,
		Chain:           "signet",
		SignetChallenge: "001442016c7be29dcc0f977f93e70fb5acccbb90bd2c",
		NetworkMagic:    "855620c3",
	}
	n.P2P.Address = "node.signet.drivechain.info:38333"
	return n
}

func TestNetworkForCatalogEntryPutsECashSignetInTheSignetSlot(t *testing.T) {
	slot, ok := NetworkForCatalogEntry(eCashSignet())
	require.True(t, ok)
	require.Equal(t, NetworkSignet, slot)

	slot, ok = NetworkForCatalogEntry(netcatalog.Network{ID: "ecash", Family: netcatalog.FamilyECash, Chain: "main"})
	require.True(t, ok)
	require.Equal(t, NetworkECash, slot)
}

func TestDefaultConfWritesThePublishedSignetValues(t *testing.T) {
	published := eCashSignet()
	published.SignetChallenge = "0014aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
	published.P2P.Address = "seed.example:38333"
	publishSignet(t, published)

	conf := ParseBitcoinConfig((&BitcoinConfManager{Network: NetworkSignet}).GetDefaultConfig())
	require.Equal(t, published.SignetChallenge, conf.GetSetting("signetchallenge", "signet"))
	require.Equal(t, "seed.example:38333", conf.GetSetting("addnode", "signet"))
}

func TestSignetTakesTheEmbeddedValuesTheCatalogLeavesOut(t *testing.T) {
	publishSignet(t, netcatalog.Network{ID: "signet", Family: netcatalog.FamilyECash, Chain: "signet"})

	embedded, ok := netcatalog.Embedded().ByID("signet")
	require.True(t, ok)
	require.NotEmpty(t, embedded.SignetChallenge)
	require.Equal(t, embedded.SignetChallenge, SignetChallenge())
	require.Equal(t, embedded.P2P.Address, SignetPeer())
}

func seedSignetChain(t *testing.T) (blocks, wallet string) {
	t.Helper()
	dir := BitcoinCoreDirs.DatadirNetwork(NetworkSignet, "")
	blocks = filepath.Join(dir, "blocks")
	wallet = filepath.Join(dir, "wallets", "wallet.dat")
	for _, p := range []string{filepath.Join(blocks, "blk00000.dat"), wallet} {
		require.NoError(t, os.MkdirAll(filepath.Dir(p), 0o755))
		require.NoError(t, os.WriteFile(p, []byte("stub"), 0o644))
	}
	return blocks, wallet
}

func requireGone(t *testing.T, path string) {
	t.Helper()
	require.Eventually(t, func() bool {
		_, err := os.Stat(path)
		return os.IsNotExist(err)
	}, 5*time.Second, 20*time.Millisecond)
}

func TestMigrationMovesSignetToTheCatalogChallenge(t *testing.T) {
	home := t.TempDir()
	t.Setenv("HOME", home)
	t.Setenv("USERPROFILE", home)
	blocks, wallet := seedSignetChain(t)

	m := newTestConfManager(t)
	conf := fmt.Sprintf("# bitwindow-bitcoin-conf-version=14\n\nchain=signet\n\n[signet]\naddnode=172.105.148.135:38333\nsignetchallenge=%s\n", retiredSignetChallenge)
	require.NoError(t, os.WriteFile(m.getBitWindowConfigPath(), []byte(conf), 0o644))

	content, err := m.loadOrCreateConfigContent()
	require.NoError(t, err)

	migrated := ParseBitcoinConfig(content)
	require.Equal(t, SignetChallenge(), migrated.GetSetting("signetchallenge", "signet"))
	require.Equal(t, SignetPeer(), migrated.GetSetting("addnode", "signet"))
	requireGone(t, blocks)
	require.FileExists(t, wallet)
}

func TestSwitchToSignetTakesTheCatalogChallenge(t *testing.T) {
	home := t.TempDir()
	t.Setenv("HOME", home)
	t.Setenv("USERPROFILE", home)
	blocks, wallet := seedSignetChain(t)

	m := newTestConfManager(t)
	m.Network = NetworkRegtest
	conf := fmt.Sprintf("# bitwindow-bitcoin-conf-version=%d\n\nchain=regtest\n\n[signet]\nsignetchallenge=%s\n", BitcoinConfMigrationsVersion, retiredSignetChallenge)
	require.NoError(t, os.WriteFile(m.getBitWindowConfigPath(), []byte(conf), 0o644))
	require.NoError(t, m.LoadConfig(true))

	require.NoError(t, m.UpdateNetwork(NetworkSignet))

	require.Equal(t, NetworkSignet, m.Network)
	require.Equal(t, SignetChallenge(), m.Config.GetSetting("signetchallenge", "signet"))
	requireGone(t, blocks)
	require.FileExists(t, wallet)
}

func TestSwitchToSignetKeepsTheChainOfTheCatalogChallenge(t *testing.T) {
	home := t.TempDir()
	t.Setenv("HOME", home)
	t.Setenv("USERPROFILE", home)
	blocks, _ := seedSignetChain(t)

	m := newTestConfManager(t)
	m.Network = NetworkRegtest
	conf := fmt.Sprintf("# bitwindow-bitcoin-conf-version=%d\n\nchain=regtest\n\n[signet]\nsignetchallenge=%s\n", BitcoinConfMigrationsVersion, SignetChallenge())
	require.NoError(t, os.WriteFile(m.getBitWindowConfigPath(), []byte(conf), 0o644))
	require.NoError(t, m.LoadConfig(true))

	require.NoError(t, m.UpdateNetwork(NetworkSignet))

	require.DirExists(t, blocks)
}

func TestEsploraURLComesFromTheCatalog(t *testing.T) {
	published := eCashSignet()
	published.Backends = []netcatalog.Backend{{Kind: "esplora", URL: "https://esplora.example"}}
	publishSignet(t, published)
	require.Equal(t, []string{"https://esplora.example"}, EsploraURLsForNetwork(NetworkSignet))

	publishSignet(t, eCashSignet())
	embedded, ok := netcatalog.Embedded().ByID("signet")
	require.True(t, ok)
	require.NotEmpty(t, embedded.BackendURL("esplora"))
	require.Equal(t, []string{embedded.BackendURL("esplora")}, EsploraURLsForNetwork(NetworkSignet))

	require.Empty(t, EsploraURLsForNetwork(NetworkTestnet))
}
