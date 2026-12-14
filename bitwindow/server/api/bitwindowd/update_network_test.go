package bitwindowd_test

import (
	"context"
	"net/http"
	"net/http/httptest"
	"testing"

	"connectrpc.com/connect/v2"
	"connectrpc.com/connect/v2/connecthttp"
	"github.com/stretchr/testify/require"

	api_bitwindowd "github.com/LayerTwo-Labs/sidesail/bitwindow/server/api/bitwindowd"
	"github.com/LayerTwo-Labs/sidesail/bitwindow/server/config"
	pb "github.com/LayerTwo-Labs/sidesail/bitwindow/server/gen/bitwindowd/v1"
	orchpb "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/orchestrator/v1"
	orchrpc "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/orchestrator/v1/orchestratorv1connect"
)

type networkConfServer struct {
	orchrpc.UnimplementedBitcoinConfServiceHandler
	err   error
	calls chan string
}

func (s *networkConfServer) SetBitcoinConfigNetwork(_ context.Context, req *orchpb.SetBitcoinConfigNetworkRequest) (*orchpb.SetBitcoinConfigNetworkResponse, error) {
	s.calls <- "select:" + req.Network
	if s.err != nil {
		return nil, s.err
	}
	return &orchpb.SetBitcoinConfigNetworkResponse{}, nil
}

func newNetworkConfServer(t *testing.T, handler *networkConfServer) string {
	t.Helper()
	handler.calls = make(chan string, 10)
	mux := http.NewServeMux()
	srv := connect.NewServer()
	orchrpc.RegisterBitcoinConfServiceHandler(srv, handler)
	connecthttp.Mount(mux, srv, connecthttp.WithReadMaxBytes(0))

	server := httptest.NewServer(mux)
	t.Cleanup(server.Close)
	return server.URL
}

func drainCalls(handler *networkConfServer) []string {
	var calls []string
	for len(handler.calls) > 0 {
		calls = append(calls, <-handler.calls)
	}
	return calls
}

func TestUpdateNetworkSelectsTheCatalogIDThenRecycles(t *testing.T) {
	for _, test := range []struct {
		name    string
		req     *pb.UpdateNetworkRequest
		network config.Network
		target  string
	}{
		{name: "the catalog id goes to the orchestrator", req: &pb.UpdateNetworkRequest{Network: "mainnet", NetworkId: "bitcoin"},
			network: config.NetworkMainnet, target: "bitcoin"},
		{name: "no id falls back to the network", req: &pb.UpdateNetworkRequest{Network: "ecash"},
			network: config.NetworkECash, target: "ecash"},
	} {
		t.Run(test.name, func(t *testing.T) {
			handler := &networkConfServer{}
			conf := config.Config{Datadir: t.TempDir(), OrchestratorAddr: newNetworkConfServer(t, handler)}
			server := api_bitwindowd.New(nil, nil, nil, nil, nil, nil, conf, func(_ context.Context, network config.Network) error {
				handler.calls <- "recycle:" + string(network)
				return nil
			})

			_, err := server.UpdateNetwork(t.Context(), test.req)
			require.NoError(t, err)
			require.Equal(t, []string{"select:" + test.target, "recycle:" + string(test.network)}, drainCalls(handler))
		})
	}
}

func TestUpdateNetworkStopsWhenTheOrchestratorRefuses(t *testing.T) {
	handler := &networkConfServer{err: connect.NewError(connect.CodeFailedPrecondition, "The datadir is not writable.")}
	conf := config.Config{Datadir: t.TempDir(), OrchestratorAddr: newNetworkConfServer(t, handler)}
	server := api_bitwindowd.New(nil, nil, nil, nil, nil, nil, conf, func(context.Context, config.Network) error {
		t.Fatal("A refused network change must not recycle the runtime.")
		return nil
	})

	_, err := server.UpdateNetwork(t.Context(), &pb.UpdateNetworkRequest{Network: "ecash"})
	require.ErrorContains(t, err, "The datadir is not writable.")
	require.Equal(t, connect.CodeFailedPrecondition, connect.CodeOf(err))
	require.Equal(t, []string{"select:ecash"}, drainCalls(handler))
}
