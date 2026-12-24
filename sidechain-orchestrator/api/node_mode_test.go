package api

import (
	"context"
	"io"
	"testing"

	"connectrpc.com/connect/v2"
	"github.com/rs/zerolog"
	"github.com/stretchr/testify/require"

	orchestrator "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator"
	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/config"
	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/config/netcatalog"
	pb "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/walletmanager/v1"
)

func TestBitcoinLightModeWithOrWithoutRemoteEnforcer(t *testing.T) {
	for network, remoteEnforcer := range map[config.Network]bool{config.NetworkMainnet: false, config.NetworkSignet: true} {
		t.Run(string(network), func(t *testing.T) {
			orch := orchestrator.New(t.TempDir(), string(network), t.TempDir(), nil, zerolog.New(io.Discard))
			require.NoError(t, orchestrator.WriteNodeMode(orch.BitwindowDir, config.Network(orch.CurrentNetwork()), orchestrator.NodeModeLight))
			handler := &WalletHandler{orch: orch}

			response, err := handler.GetNodeMode(context.Background(), &pb.GetNodeModeRequest{})

			require.NoError(t, err)
			require.Equal(t, pb.NodeMode_NODE_MODE_LIGHT, response.Mode)
			require.True(t, response.LightModeAvailable)
			require.Equal(t, remoteEnforcer, response.RemoteEnforcerAvailable)
		})
	}
}

func TestNodeModeUsesThePublishedRemoteEnforcer(t *testing.T) {
	network := config.NetworkMainnet
	original := config.PublishedEndpoints(network)
	t.Cleanup(func() { config.SetNetworkEndpoints(network, original) })
	orch := orchestrator.New(t.TempDir(), string(network), t.TempDir(), nil, zerolog.New(io.Discard))
	handler := &WalletHandler{orch: orch}

	for _, endpoint := range []string{"https://validator.example/enforcer", ""} {
		entry := original
		entry.Services.Enforcer = netcatalog.Endpoints{{URL: endpoint}}
		config.SetNetworkEndpoints(network, entry)

		response, err := handler.GetNodeMode(context.Background(), &pb.GetNodeModeRequest{})

		require.NoError(t, err)
		require.Equal(t, endpoint != "", response.RemoteEnforcerAvailable)
	}
}

// The list names every catalog network with a slot and an enforcer.
func TestNodeModeListsTheLiveCatalogEnforcers(t *testing.T) {
	network := func(id, family, name, enforcer string) netcatalog.Network {
		n := netcatalog.Network{ID: id, Family: family, DisplayName: name}
		if enforcer != "" {
			n.Services.Enforcer = netcatalog.Endpoints{{URL: enforcer}}
		}
		return n
	}
	catalog := netcatalog.Catalog{Networks: []netcatalog.Network{
		network("bitcoin", "bitcoin", "Bitcoin", ""),
		network("signet", "bitcoin", "Test Signet", "https://enforcer.signet.example"),
		network("devnet", "bitcoin", "Devnet", "https://enforcer.dev.example"),
		network("gammanet", "ecash", "Gammanet", "https://enforcer.gamma.example"),
		network("ecash", "ecash", "eCash", "https://enforcer.ecash.example"),
	}}
	orch := &orchestrator.Orchestrator{
		Network: string(config.NetworkECash), BitwindowDir: t.TempDir(), Catalog: catalog,
	}
	handler := &WalletHandler{orch: orch}

	response, err := handler.GetNodeMode(context.Background(), &pb.GetNodeModeRequest{})

	require.NoError(t, err)
	require.Equal(t, []string{"Test Signet", "eCash"}, response.RemoteEnforcerNetworks)
}

func TestRemoteEnforcerUserURLMakesTheEnforcerAvailable(t *testing.T) {
	orch := orchestrator.New(t.TempDir(), string(config.NetworkMainnet), t.TempDir(), nil, zerolog.New(io.Discard))
	handler := &WalletHandler{orch: orch}
	const userURL = "http://127.0.0.1:50051"
	available := func() bool {
		t.Helper()
		response, err := handler.GetNodeMode(context.Background(), &pb.GetNodeModeRequest{})
		require.NoError(t, err)
		return response.RemoteEnforcerAvailable
	}
	require.False(t, available())

	set, err := handler.SetRemoteEnforcer(context.Background(), &pb.SetRemoteEnforcerRequest{Url: userURL})
	require.NoError(t, err)
	require.Equal(t, userURL, set.Url)
	require.True(t, available())
	got, err := handler.GetRemoteEnforcer(context.Background(), &pb.GetRemoteEnforcerRequest{})
	require.NoError(t, err)
	require.Equal(t, userURL, got.Url)
	require.True(t, got.IsOverride)
	require.Empty(t, got.DefaultUrl)

	_, err = handler.SetRemoteEnforcer(context.Background(), &pb.SetRemoteEnforcerRequest{Url: "enforcer.example:50051"})
	require.Equal(t, connect.CodeInvalidArgument, connect.CodeOf(err))

	_, err = handler.SetRemoteEnforcer(context.Background(), &pb.SetRemoteEnforcerRequest{})
	require.NoError(t, err)
	require.False(t, available())
}
