package config

import (
	"testing"

	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/config/netcatalog"
	"github.com/stretchr/testify/require"
)

// Core's estimator reads a mempool that carries transactions no miner takes,
// so the eCash network reads its own explorer instead.
func TestFeeExplorerURLForNetwork(t *testing.T) {
	require.Equal(t, "https://explorer.ecash.ninja", FeeExplorerURLForNetwork(NetworkECash))
	for _, n := range []Network{NetworkMainnet, NetworkSignet, NetworkRegtest} {
		require.Empty(t, FeeExplorerURLForNetwork(n), n)
	}
}

func TestECashReplayLockTimeFollowsTheCatalog(t *testing.T) {
	previous := ECashEndpoints()
	t.Cleanup(func() { SetECashEndpoints(previous) })

	got, err := ECashReplayLockTime()
	require.NoError(t, err)
	require.EqualValues(t, 499999998, got)

	SetECashEndpoints(netcatalog.Network{ID: netcatalog.ECashID})
	got, err = ECashReplayLockTime()
	require.NoError(t, err)
	require.EqualValues(t, netcatalog.DefaultReplayLockTime, got)
}

func TestECashReleaseChannelIsMainnet(t *testing.T) {
	require.Equal(t, "mainnet", ECashReleaseChannel())
}

// eCash is the catalog row with id ecash. Another eCash-family row on the main
// chain runs in no slot.
func TestNetworkForCatalogEntryTakesECashByID(t *testing.T) {
	for _, tc := range []struct {
		entry netcatalog.Network
		want  Network
		ok    bool
	}{
		{netcatalog.Network{ID: netcatalog.ECashID, Family: "ecash", Chain: "main"}, NetworkECash, true},
		{netcatalog.Network{ID: "bitcoin", Family: "bitcoin", Chain: "main"}, NetworkMainnet, true},
		{netcatalog.Network{ID: "signet", Family: "ecash", Chain: "signet"}, NetworkSignet, true},
		{netcatalog.Network{ID: "gammanet", Family: "ecash", Chain: "main"}, "", false},
	} {
		got, ok := NetworkForCatalogEntry(tc.entry)
		require.Equal(t, tc.ok, ok, tc.entry.ID)
		if tc.ok {
			require.Equal(t, tc.want, got, tc.entry.ID)
		}
	}
}

func TestCusfNetworkName(t *testing.T) {
	for n, want := range map[Network]string{
		NetworkECash:   "mainnet",
		NetworkSignet:  "signet",
		NetworkRegtest: "regtest",
		NetworkMainnet: "",
		NetworkTestnet: "",
	} {
		require.Equal(t, want, CusfNetworkName(n), n)
	}
}
