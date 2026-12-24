package orchestrator

import (
	"context"
	"testing"

	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/config"
	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/config/netcatalog"
	"github.com/stretchr/testify/require"
)

func keepNetworkGlobals(t *testing.T) {
	t.Helper()
	endpoints := config.ECashEndpoints()
	height := config.PublishedForkHeight(config.NetworkECash)
	name := config.PublishedDisplayName(config.NetworkECash)
	bitcoin := config.PublishedEndpoints(config.NetworkMainnet)
	signet := config.PublishedEndpoints(config.NetworkSignet)
	t.Cleanup(func() {
		config.SetECashEndpoints(endpoints)
		config.SetForkHeight(config.NetworkECash, height)
		config.SetNetworkDisplayName(config.NetworkECash, name)
		config.SetNetworkEndpoints(config.NetworkMainnet, bitcoin)
		config.SetNetworkEndpoints(config.NetworkSignet, signet)
	})
}

// catalogWithExtraRow is the embedded document plus an eCash-family row on the
// main chain that is not the eCash network.
func catalogWithExtraRow() netcatalog.Catalog {
	c := netcatalog.Embedded()
	extra, _ := c.ByID(netcatalog.ECashID)
	extra.ID = "gammanet"
	extra.DisplayName = "Gammanet"
	extra.NetworkMagic = "00112233"
	extra.P2P.Address = "seed.gammanet.example:9999"
	c.Networks = append(c.Networks, extra)
	return c
}

func TestTheECashRowNeverMapsToBitcoinMainnet(t *testing.T) {
	keepNetworkGlobals(t)
	cat := netcatalog.Embedded()
	bitcoin, ok := cat.ByID("bitcoin")
	require.True(t, ok)
	o := newTestOrchestrator(t)

	o.adoptCatalog(cat)

	require.Zero(t, config.PublishedForkHeight(config.NetworkMainnet), "BTC mainnet has no fork")
	require.Equal(t, bitcoin, config.PublishedEndpoints(config.NetworkMainnet))
	require.Equal(t, "Bitcoin", config.PublishedDisplayName(config.NetworkMainnet))

	for id, want := range map[string]config.Network{
		"bitcoin":          config.NetworkMainnet,
		"mainnet":          config.NetworkMainnet,
		netcatalog.ECashID: config.NetworkECash,
	} {
		got, ok := o.NetworkForOption(id)
		require.True(t, ok, id)
		require.Equal(t, want, got, id)
	}

	require.Equal(t, 973728, config.PublishedForkHeight(config.NetworkECash))
	require.Equal(t, "eCash", config.PublishedDisplayName(config.NetworkECash))
	require.Equal(t, "https://esplora.ecash.ninja", config.EsploraURLForNetwork(config.NetworkECash))
}

// The eCash slot takes the row with id ecash, whatever else the document lists.
func TestAnotherECashFamilyRowTakesNoSlot(t *testing.T) {
	keepNetworkGlobals(t)
	o := newTestOrchestrator(t)

	o.adoptCatalog(catalogWithExtraRow())

	require.Equal(t, "seed.ecash.ninja:8533", config.ECashEndpoints().P2P.Address)
	_, ok := o.NetworkForOption("gammanet")
	require.False(t, ok)
	for _, opt := range o.ListNetworks() {
		require.NotEqual(t, "gammanet", opt.ID)
	}
}

func TestReadDatadirNetworkKeepsBitcoinAndECashApart(t *testing.T) {
	keepNetworkGlobals(t)
	cat := netcatalog.Embedded()
	bitcoin, _ := cat.ByID("bitcoin")
	ecash, _ := cat.ByID(netcatalog.ECashID)

	o := fullModeInstall(t)
	o.setNetwork(string(config.NetworkMainnet))
	o.BitcoinConf.Network = config.NetworkMainnet
	o.Catalog = cat
	writeBlockFile(t, o.BitcoinConf.DataDir(), bitcoin.NetworkMagic)
	out, err := o.ReadDatadirNetwork(context.Background())
	require.NoError(t, err)
	require.Equal(t, "bitcoin", out.DetectedID)
	require.Equal(t, "bitcoin", out.SelectedID)
	require.False(t, out.Mismatch)

	o = fullModeInstall(t)
	o.setNetwork(string(config.NetworkECash))
	o.BitcoinConf.Network = config.NetworkECash
	o.Catalog = cat
	writeBlockFile(t, o.BitcoinConf.DataDir(), ecash.NetworkMagic)
	out, err = o.ReadDatadirNetwork(context.Background())
	require.NoError(t, err)
	require.Equal(t, netcatalog.ECashID, out.DetectedID)
	require.Equal(t, "eCash", out.SelectedName)
	require.False(t, out.Mismatch)

	writeBlockFile(t, o.BitcoinConf.DataDir(), bitcoin.NetworkMagic)
	out, err = o.ReadDatadirNetwork(context.Background())
	require.NoError(t, err)
	require.Equal(t, "bitcoin", out.DetectedID)
	require.True(t, out.Mismatch, "BTC blocks under eCash disagree")
}

// The release channel picks the download folder, and the id the install folder.
func TestTheReleaseChannelPicksTheL1Download(t *testing.T) {
	keepNetworkGlobals(t)
	o := newTestOrchestrator(t)
	o.adoptCatalogRows(netcatalog.Embedded())

	v := o.configs["bitcoind"].Variants["ecash"]
	require.Equal(t, "https://releases.ecash.com/L1-ecash-bitcoin/mainnet/latest/", v.BaseURL)
	require.Equal(t, "ecash", v.Subfolder)
	require.Equal(t, "L1-ecash-bitcoin-latest-aarch64-apple-darwin.zip", v.Files["macos-arm64"])
	require.Equal(t, "L1-ecash-bitcoin-latest-x86_64-apple-darwin.zip", v.Files["macos-x86_64"])
	require.Equal(t, "L1-ecash-bitcoin-latest-x86_64-unknown-linux-gnu.zip", v.Files["linux-x86_64"])
	require.Equal(t, "L1-ecash-bitcoin-latest-x86_64-w64-msvc.zip", v.Files["windows-x86_64"])
}

func TestStartEnforcerWhenReadyRefusesAnUnknownFork(t *testing.T) {
	o := newTestOrchestrator(t)
	o.BitcoinConf = nil

	err := o.startEnforcerWhenReady(context.Background(), StartOpts{EnforcerArgs: []string{"--fork=gammanet"}}, nil)

	require.ErrorContains(t, err, `"gammanet"`)
	mon := o.getOrCreateMonitor("enforcer", &mockChecker{}, enforcerStartupPatterns)
	require.Contains(t, mon.ConnectionError(), `"gammanet"`)
}

func TestPrepareEnforcerArgsOnECashNamesItsFork(t *testing.T) {
	keepNetworkGlobals(t)
	o := newTestOrchestrator(t)
	o.BitcoinConf.Config.SetGroupDatadir(config.DatadirGroupECash, t.TempDir())
	require.NoError(t, o.SwapNetwork(context.Background(), config.NetworkECash))
	o.adoptCatalog(netcatalog.Embedded())

	var opts StartOpts
	o.prepareEnforcerArgs(&opts)

	require.Contains(t, opts.EnforcerArgs, "--fork=ecash")
	require.NoError(t, config.CheckEnforcerFork(opts.EnforcerArgs))
}

func TestSidechainsGetMainnetOnECash(t *testing.T) {
	require.Equal(t, "mainnet", config.CusfNetworkName(config.NetworkECash))
	require.Empty(t, config.SidechainSeedPeerForNetwork("thunder", config.NetworkECash))
}

func TestTheEnforcerDownloadsTheStableRelease(t *testing.T) {
	o := newTestOrchestrator(t)

	enforcer := o.configs["enforcer"]
	require.Equal(t, "https://releases.ecash.com/bip300301-enforcer/stable/latest/", enforcer.BaseURL(netcatalog.ECashID))
	require.Equal(t, "bip300301-enforcer-latest-aarch64-apple-darwin.zip", enforcer.Files["macos-arm64"])
}

// The adopt rewrites the eCash [main] section, so an install written with the
// old ports takes the catalog peer and its port.
func TestAdoptCatalogRewritesTheECashSection(t *testing.T) {
	keepNetworkGlobals(t)
	o := newTestOrchestrator(t)
	o.BitcoinConf.Config.SetGroupDatadir(config.DatadirGroupECash, t.TempDir())
	require.NoError(t, o.SwapNetwork(context.Background(), config.NetworkECash))
	o.BitcoinConf.Config.SetSetting("port", "8301", "main")
	o.BitcoinConf.Config.SetSetting("drivechain", "1", "main")

	o.adoptCatalog(netcatalog.Embedded())

	require.Equal(t, "8533", o.BitcoinConf.Config.GetSetting("port", "main"))
	require.Equal(t, "seed.ecash.ninja:8533", o.BitcoinConf.Config.GetSetting("addnode", "main"))
	require.Empty(t, o.BitcoinConf.Config.GetSetting("drivechain", "main"))
}
