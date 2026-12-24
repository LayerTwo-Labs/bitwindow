package server

import (
	"context"
	"net/http"
	"net/http/httptest"
	"testing"

	"connectrpc.com/connect/v2"
	"connectrpc.com/connect/v2/connecthttp"
	"connectrpc.com/grpcreflect"
	btcrpc "github.com/barebitcoin/btc-buf/gen/bitcoin/bitcoind/v1/bitcoindv1connect"

	api_explorer "github.com/LayerTwo-Labs/sidesail/dc-hub/server/api/explorer"
	"github.com/LayerTwo-Labs/sidesail/dc-hub/server/dial"
	"github.com/LayerTwo-Labs/sidesail/dc-hub/server/gen/cusf/mainchain/v1/mainchainv1connect"
	"github.com/LayerTwo-Labs/sidesail/dc-hub/server/gen/explorer/v1/explorerv1connect"
	"github.com/LayerTwo-Labs/sidesail/dc-hub/server/gen/hub/v1/hubv1connect"
)

func TestOptionsDisableServices(t *testing.T) {
	api := New(t.Context(), btcrpc.NewBitcoinServiceClient(connect.NewClient(connecthttp.NewTransport(http.DefaultClient, "http://127.0.0.1:1"))), &api_explorer.RpcClients{},
		func(ctx context.Context) (mainchainv1connect.ValidatorServiceClient, error) {
			return dial.EnforcerValidator(ctx, "http://127.0.0.1:1")
		},
		Options{DisableFaucet: true, DisableValidatorProxy: true},
	)
	// Reflection streams, which need HTTP/2.
	server := httptest.NewUnstartedServer(api.Handler(t.Context()))
	server.EnableHTTP2 = true
	server.StartTLS()
	t.Cleanup(server.Close)

	for _, procedure := range []string{
		hubv1connect.FaucetServiceDispenseCoinsProcedure,
		mainchainv1connect.ValidatorServiceGetChainInfoProcedure,
	} {
		response, err := server.Client().Post(server.URL+procedure, "application/json", nil)
		if err != nil {
			t.Fatal(err)
		}
		_ = response.Body.Close()
		if response.StatusCode != http.StatusNotFound {
			t.Fatalf("%s answered %d.", procedure, response.StatusCode)
		}
	}

	reflection := grpcreflect.NewClient(server.Client(), server.URL)
	stream := reflection.NewStream(t.Context())
	services, err := stream.ListServices()
	if err != nil {
		t.Fatal(err)
	}
	if len(services) != 1 || services[0] != explorerv1connect.ExplorerServiceName {
		t.Fatalf("Reflection returned %v.", services)
	}
	if _, err := stream.Close(); err != nil {
		t.Fatal(err)
	}
}
