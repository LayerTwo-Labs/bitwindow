package orchestrator

import (
	"context"
	"testing"

	"connectrpc.com/connect/v2"
	"connectrpc.com/connect/v2/connecthttp"
	"github.com/stretchr/testify/require"

	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/config"
	enforcerpb "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/cusf/mainchain/v1"
	enforcerrpc "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/cusf/mainchain/v1/mainchainv1connect"
)

func TestRemoteEnforcerOverride(t *testing.T) {
	published := remoteValidatorServer(t, 42, nil)
	user := remoteValidatorServer(t, 56, nil)
	o := remoteTestOrchestrator(t, published.URL)
	endpoint, err := o.EnforcerURL()
	require.NoError(t, err)
	client := enforcerrpc.NewValidatorServiceClient(connect.NewClient(connecthttp.NewTransport(o.enforcerHTTP(), endpoint, connecthttp.WithReadMaxBytes(0), connecthttp.WithGRPC())))
	height := func() uint32 {
		t.Helper()
		tip, err := client.GetChainTip(context.Background(), &enforcerpb.GetChainTipRequest{})
		require.NoError(t, err)
		return tip.BlockHeaderInfo.Height
	}
	require.EqualValues(t, 42, height())

	require.NoError(t, o.SetRemoteEnforcerOverride(" "+user.URL+" "))
	require.Equal(t, user.URL, o.RemoteEnforcerOverride(config.NetworkSignet))
	require.Equal(t, user.URL, o.RemoteEnforcerURL(config.NetworkSignet))
	require.Empty(t, o.RemoteEnforcerOverride(config.NetworkMainnet))
	require.EqualValues(t, 56, height())
	reloaded, err := NewSettingsStore(o.Settings.bitwindowDir)
	require.NoError(t, err)
	require.Equal(t, user.URL, reloaded.RemoteEnforcerURL(string(config.NetworkSignet)))

	require.ErrorIs(t, o.SetRemoteEnforcerOverride("ftp://enforcer.example:21"), config.ErrInvalidRemoteEnforcerURL)
	require.Equal(t, user.URL, o.RemoteEnforcerOverride(config.NetworkSignet))

	require.NoError(t, o.SetRemoteEnforcerOverride(""))
	require.Empty(t, o.RemoteEnforcerOverride(config.NetworkSignet))
	require.Equal(t, published.URL, o.RemoteEnforcerURL(config.NetworkSignet))
	require.EqualValues(t, 42, height())
}

func TestRemoteEnforcerOverrideIsPerNetwork(t *testing.T) {
	store, err := NewSettingsStore(t.TempDir())
	require.NoError(t, err)
	o := &Orchestrator{Network: string(config.NetworkSignet), Settings: store}
	const mainnetURL = "http://127.0.0.1:50051"

	require.NoError(t, store.SetRemoteEnforcerURL(string(config.NetworkMainnet), mainnetURL))

	require.Equal(t, mainnetURL, o.RemoteEnforcerURL(config.NetworkMainnet))
	require.Empty(t, o.RemoteEnforcerOverride(config.NetworkSignet))
	require.Equal(t, config.RemoteEnforcerURLForNetwork(config.NetworkSignet), o.RemoteEnforcerURL(config.NetworkSignet))

	require.NoError(t, store.SetRemoteEnforcerURL(string(config.NetworkMainnet), ""))
	require.Empty(t, store.Get().RemoteEnforcerURLs)
}
