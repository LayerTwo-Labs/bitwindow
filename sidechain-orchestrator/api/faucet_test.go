package api

import (
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"testing"

	"connectrpc.com/connect/v2"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	orchestrator "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator"
	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/config"
	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/config/netcatalog"
	pb "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/walletmanager/v1"
)

func faucetHandler(network string, url *string, amount *int) *WalletHandler {
	signet := netcatalog.Network{ID: "signet", Family: "bitcoin"}
	signet.Services.Faucet.URL = url
	signet.Services.Faucet.Amount = amount
	orch := &orchestrator.Orchestrator{
		Network: network,
		Catalog: netcatalog.Catalog{Networks: []netcatalog.Network{signet}},
	}
	return &WalletHandler{orch: orch}
}

func TestClaimFaucetReturnsTheTxid(t *testing.T) {
	var got map[string]any
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		assert.Equal(t, "/api/hub.v1.FaucetService/DispenseCoins", r.URL.Path)
		assert.Equal(t, "application/json", r.Header.Get("Content-Type"))
		assert.NoError(t, json.NewDecoder(r.Body).Decode(&got))
		_, _ = w.Write([]byte(`{"txid":"abc123"}`))
	}))
	defer server.Close()
	url := server.URL + "/api/"
	limit := 3
	h := faucetHandler(string(config.NetworkSignet), &url, &limit)

	faucet, err := h.GetFaucet(context.Background(), &pb.GetFaucetRequest{})
	require.NoError(t, err)
	assert.True(t, faucet.Available)
	assert.InDelta(t, 2.1, faucet.AmountBtc, 1e-9)

	resp, err := h.ClaimFaucet(context.Background(), &pb.ClaimFaucetRequest{Destination: "tb1qdest", AmountBtc: 2.1})
	require.NoError(t, err)
	assert.Equal(t, "abc123", resp.Txid)
	assert.Equal(t, map[string]any{"destination": "tb1qdest", "amount": 2.1}, got)
}

func TestClaimFaucetReturnsTheServerErrorText(t *testing.T) {
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		w.WriteHeader(http.StatusTooManyRequests)
		_, _ = w.Write([]byte(`{"code":"resource_exhausted","message":"address already claimed"}`))
	}))
	defer server.Close()
	h := faucetHandler(string(config.NetworkSignet), &server.URL, nil)

	_, err := h.ClaimFaucet(context.Background(), &pb.ClaimFaucetRequest{Destination: "tb1qdest", AmountBtc: 2.1})

	var cerr *connect.Error
	require.ErrorAs(t, err, &cerr)
	assert.Equal(t, "address already claimed", cerr.Message())
}

func TestClaimFaucetRefusesAnAmountAboveTheCap(t *testing.T) {
	url := "http://127.0.0.1:1"
	limit := 1
	h := faucetHandler(string(config.NetworkSignet), &url, &limit)

	faucet, err := h.GetFaucet(context.Background(), &pb.GetFaucetRequest{})
	require.NoError(t, err)
	assert.InDelta(t, 1.0, faucet.AmountBtc, 1e-9)

	_, err = h.ClaimFaucet(context.Background(), &pb.ClaimFaucetRequest{Destination: "tb1qdest", AmountBtc: 2.1})
	assert.Equal(t, connect.CodeInvalidArgument, connect.CodeOf(err))
}

func TestFaucetIsAbsentWhenTheCatalogHasNone(t *testing.T) {
	url := "http://127.0.0.1:1"
	for name, h := range map[string]*WalletHandler{
		"no faucet url":   faucetHandler(string(config.NetworkSignet), nil, nil),
		"not in catalog":  faucetHandler(string(config.NetworkRegtest), &url, nil),
		"no orchestrator": {},
	} {
		t.Run(name, func(t *testing.T) {
			faucet, err := h.GetFaucet(context.Background(), &pb.GetFaucetRequest{})
			require.NoError(t, err)
			assert.False(t, faucet.Available)

			_, err = h.ClaimFaucet(context.Background(), &pb.ClaimFaucetRequest{Destination: "tb1qdest", AmountBtc: 2.1})
			assert.Equal(t, connect.CodeFailedPrecondition, connect.CodeOf(err))
		})
	}
}
