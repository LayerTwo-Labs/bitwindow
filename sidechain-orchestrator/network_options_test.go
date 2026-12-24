package orchestrator

import (
	"context"
	"testing"

	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/config"
	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/config/netcatalog"
	"github.com/stretchr/testify/require"
)

// The picker is the catalog, so a network reaches the user through an endpoint
// change rather than a release. Regtest rides along because nothing publishes
// it and the app still runs it.
func TestListNetworksComesFromTheCatalog(t *testing.T) {
	keepNetworkGlobals(t)
	o := newTestOrchestrator(t)
	o.adoptCatalog(netcatalog.Catalog{Networks: []netcatalog.Network{
		{ID: "bitcoin", Family: "bitcoin", DisplayName: "Bitcoin"},
		{ID: "signet", Family: "bitcoin", DisplayName: "L2L Signet"},
		{ID: netcatalog.ECashID, Family: "ecash", DisplayName: "eCash"},
	}})

	var ids, names []string
	for _, opt := range o.ListNetworks() {
		ids = append(ids, opt.ID)
		names = append(names, opt.DisplayName)
	}
	require.Equal(t, []string{"bitcoin", "signet", netcatalog.ECashID, "regtest"}, ids)
	require.Equal(t, "eCash", names[2])
}

// A row that maps to no slot stays out of the picker.
func TestListNetworksSkipsARowWithNoSlot(t *testing.T) {
	keepNetworkGlobals(t)
	o := newTestOrchestrator(t)
	o.adoptCatalog(netcatalog.Catalog{Networks: []netcatalog.Network{
		{ID: "gammanet", Family: "ecash", Chain: "main", DisplayName: "Gammanet"},
		{ID: netcatalog.ECashID, Family: "ecash", Chain: "main", DisplayName: "eCash"},
	}})

	var ids []string
	for _, opt := range o.ListNetworks() {
		ids = append(ids, opt.ID)
	}
	require.Equal(t, []string{netcatalog.ECashID, "regtest"}, ids)

	_, ok := o.NetworkForOption("gammanet")
	require.False(t, ok)
}

func TestListNetworksMarksTheRunningNetwork(t *testing.T) {
	keepNetworkGlobals(t)
	o := newTestOrchestrator(t)
	o.BitcoinConf.Config.SetGroupDatadir(config.DatadirGroupECash, t.TempDir())
	require.NoError(t, o.SwapNetwork(context.Background(), config.NetworkECash))
	o.adoptCatalog(netcatalog.Catalog{Networks: []netcatalog.Network{
		{ID: "bitcoin", Family: "bitcoin", DisplayName: "Bitcoin"},
		{ID: netcatalog.ECashID, Family: "ecash", DisplayName: "eCash"},
	}})

	current := map[string]bool{}
	for _, opt := range o.ListNetworks() {
		current[opt.ID] = opt.IsCurrent
	}
	require.True(t, current[netcatalog.ECashID])
	require.False(t, current["bitcoin"])
}

func TestListNetworksNamesTheExplorerHost(t *testing.T) {
	keepNetworkGlobals(t)
	o := newTestOrchestrator(t)
	o.adoptCatalog(netcatalog.Catalog{Networks: []netcatalog.Network{
		{ID: "bitcoin", Family: "bitcoin", DisplayName: "Bitcoin"},
		{ID: netcatalog.ECashID, Family: "ecash", DisplayName: "eCash", ExplorerTxTemplate: "https://explorer.example/tx/{txid}"},
	}})

	hosts := map[string]string{}
	for _, opt := range o.ListNetworks() {
		hosts[opt.ID] = opt.ExplorerHost
	}
	require.Equal(t, "explorer.example", hosts[netcatalog.ECashID])
	require.Empty(t, hosts["bitcoin"])
}

func TestNewIDsReportsWhatTheRefreshAdded(t *testing.T) {
	before := netcatalog.Catalog{Networks: []netcatalog.Network{
		{ID: "bitcoin", Family: "bitcoin"},
	}}
	after := netcatalog.Catalog{Networks: []netcatalog.Network{
		{ID: "bitcoin", Family: "bitcoin"},
		{ID: netcatalog.ECashID, Family: "ecash"},
	}}
	require.Equal(t, []string{netcatalog.ECashID}, after.NewIDs(before))
	require.Empty(t, after.NewIDs(after))
}

// A fresh install boots on the newest catalog, so a notice per network is noise.
func TestTakeNewNetworksStaysQuietOnAFreshInstall(t *testing.T) {
	keepNetworkGlobals(t)
	o := newTestOrchestrator(t)
	booted := netcatalog.Catalog{Networks: []netcatalog.Network{
		{ID: "bitcoin", Family: "bitcoin", DisplayName: "Bitcoin"},
		{ID: netcatalog.ECashID, Family: "ecash", DisplayName: "eCash"},
	}}
	o.seedToldNetworks(booted)
	o.adoptCatalog(booted)

	require.Empty(t, o.TakeNewNetworks())
}

// An install from an older build gets a notice for each network published since.
func TestTakeNewNetworksTellsAnUpgradedInstall(t *testing.T) {
	keepNetworkGlobals(t)
	o := newTestOrchestrator(t)
	o.seedToldNetworks(netcatalog.Catalog{Networks: []netcatalog.Network{
		{ID: "bitcoin", Family: "bitcoin", DisplayName: "Bitcoin"},
	}})
	o.adoptCatalog(netcatalog.Catalog{Networks: []netcatalog.Network{
		{ID: "bitcoin", Family: "bitcoin", DisplayName: "Bitcoin"},
		{ID: netcatalog.ECashID, Family: "ecash", DisplayName: "eCash"},
	}})

	fresh := o.TakeNewNetworks()
	require.Len(t, fresh, 1)
	require.Equal(t, netcatalog.ECashID, fresh[0].ID)
	require.Equal(t, "eCash", fresh[0].DisplayName)

	require.Empty(t, o.TakeNewNetworks(), "the notice must not repeat on the next poll")
}

// A later boot must not widen the baseline, or a network published between two
// starts gets no notice.
func TestSeedToldNetworksRunsOnce(t *testing.T) {
	keepNetworkGlobals(t)
	o := newTestOrchestrator(t)
	o.seedToldNetworks(netcatalog.Catalog{Networks: []netcatalog.Network{
		{ID: "bitcoin", Family: "bitcoin", DisplayName: "Bitcoin"},
	}})
	o.seedToldNetworks(netcatalog.Catalog{Networks: []netcatalog.Network{
		{ID: "bitcoin", Family: "bitcoin", DisplayName: "Bitcoin"},
		{ID: netcatalog.ECashID, Family: "ecash", DisplayName: "eCash"},
	}})
	o.adoptCatalog(netcatalog.Catalog{Networks: []netcatalog.Network{
		{ID: "bitcoin", Family: "bitcoin", DisplayName: "Bitcoin"},
		{ID: netcatalog.ECashID, Family: "ecash", DisplayName: "eCash"},
	}})

	fresh := o.TakeNewNetworks()
	require.Len(t, fresh, 1)
	require.Equal(t, netcatalog.ECashID, fresh[0].ID)
}

// eCash Signet runs chain signet, so it takes the signet slot.
func TestListNetworksPutsECashSignetInTheSignetSlot(t *testing.T) {
	keepNetworkGlobals(t)
	o := newTestOrchestrator(t)
	o.adoptCatalog(netcatalog.Catalog{Networks: []netcatalog.Network{
		{ID: "bitcoin", Family: "bitcoin", Chain: "main", DisplayName: "Bitcoin"},
		{ID: netcatalog.ECashID, Family: "ecash", Chain: "main", DisplayName: "eCash", ForkHeight: 973728},
		{ID: "signet", Family: "ecash", Chain: "signet", DisplayName: "eCash Signet"},
	}})

	slots := map[string]config.Network{}
	for _, opt := range o.ListNetworks() {
		slots[opt.ID] = opt.Network
	}
	require.Equal(t, config.NetworkSignet, slots["signet"])
	require.Equal(t, config.NetworkECash, slots[netcatalog.ECashID])

	slot, ok := o.NetworkForOption("signet")
	require.True(t, ok)
	require.Equal(t, config.NetworkSignet, slot)
}
