package api

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"strings"

	"buf.build/go/protovalidate"
	"connectrpc.com/connect/v2"

	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/config/netcatalog"
	pb "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/walletmanager/v1"
	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/wallet"
)

const faucetClaimBTC = 2.1

type faucet struct {
	url    string
	capBTC float64 // 0 = no cap
}

func (h *WalletHandler) runningFaucet() (faucet, bool) {
	if h.orch == nil {
		return faucet{}, false
	}
	entry, ok := h.orch.RunningCatalogEntry()
	if !ok {
		return faucet{}, false
	}
	return faucetFromCatalog(entry)
}

func faucetFromCatalog(entry netcatalog.Network) (faucet, bool) {
	published := entry.Services.Faucet
	if published.URL == nil || *published.URL == "" {
		return faucet{}, false
	}
	f := faucet{url: strings.TrimSuffix(*published.URL, "/")}
	if published.Amount != nil {
		f.capBTC = float64(*published.Amount)
	}
	return f, true
}

func (f faucet) claimBTC() float64 {
	if f.capBTC > 0 && f.capBTC < faucetClaimBTC {
		return f.capBTC
	}
	return faucetClaimBTC
}

func (h *WalletHandler) GetFaucet(_ context.Context, _ *pb.GetFaucetRequest) (*pb.GetFaucetResponse, error) {
	f, ok := h.runningFaucet()
	if !ok {
		return &pb.GetFaucetResponse{}, nil
	}
	return &pb.GetFaucetResponse{Available: true, AmountBtc: f.claimBTC()}, nil
}

func (h *WalletHandler) ClaimFaucet(ctx context.Context, req *pb.ClaimFaucetRequest) (*pb.ClaimFaucetResponse, error) {
	if err := protovalidate.Validate(req); err != nil {
		return nil, connect.NewError(connect.CodeInvalidArgument, err.Error()).WithCause(err)
	}
	f, ok := h.runningFaucet()
	if !ok {
		return nil, connect.NewError(connect.CodeFailedPrecondition, "the network catalog publishes no faucet for this network")
	}
	if f.capBTC > 0 && req.AmountBtc > f.capBTC {
		return nil, connect.NewError(connect.CodeInvalidArgument, fmt.Sprintf("the faucet gives at most %v per claim", f.capBTC))
	}

	destination := req.Destination
	if destination == "" {
		if err := h.requireEngine(); err != nil {
			return nil, connect.NewError(connect.CodeFailedPrecondition, err.Error()).WithCause(err)
		}
		walletID, err := h.engine.ResolveWalletID("")
		if err != nil {
			return nil, connect.NewError(connect.CodeFailedPrecondition, err.Error()).WithCause(err)
		}
		addr, err := h.engine.Backend().NextReceiveAddress(ctx, walletID, wallet.ScriptUnknown)
		if err != nil {
			return nil, rpcError(err)
		}
		destination = addr.Address
	}

	txid, err := dispenseCoins(ctx, f.url, destination, req.AmountBtc)
	if err != nil {
		return nil, err
	}
	return &pb.ClaimFaucetResponse{Txid: txid}, nil
}

// dispenseCoins calls hub.v1.FaucetService/DispenseCoins over Connect JSON.
func dispenseCoins(ctx context.Context, baseURL, destination string, amountBTC float64) (string, error) {
	body, err := json.Marshal(map[string]any{"destination": destination, "amount": amountBTC})
	if err != nil {
		return "", connect.NewError(connect.CodeInternal, err.Error()).WithCause(err)
	}
	httpReq, err := http.NewRequestWithContext(ctx, http.MethodPost, baseURL+"/hub.v1.FaucetService/DispenseCoins", bytes.NewReader(body))
	if err != nil {
		return "", connect.NewError(connect.CodeInternal, err.Error()).WithCause(err)
	}
	httpReq.Header.Set("Content-Type", "application/json")
	resp, err := http.DefaultClient.Do(httpReq)
	if err != nil {
		return "", connect.NewError(connect.CodeUnavailable, err.Error()).WithCause(err)
	}
	defer resp.Body.Close() //nolint:errcheck
	raw, err := io.ReadAll(resp.Body)
	if err != nil {
		return "", connect.NewError(connect.CodeUnavailable, err.Error()).WithCause(err)
	}

	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		var failure struct {
			Message string `json:"message"`
		}
		if json.Unmarshal(raw, &failure) == nil && failure.Message != "" {
			return "", connect.NewError(connect.CodeUnavailable, failure.Message)
		}
		return "", connect.NewError(connect.CodeUnavailable, fmt.Sprintf("HTTP %d", resp.StatusCode))
	}

	var ok struct {
		Txid string `json:"txid"`
	}
	if err := json.Unmarshal(raw, &ok); err != nil {
		return "", connect.NewError(connect.CodeUnavailable, fmt.Sprintf("read the faucet answer: %v", err)).WithCause(err)
	}
	if ok.Txid == "" {
		return "", connect.NewError(connect.CodeUnavailable, "the faucet answer holds no txid")
	}
	return ok.Txid, nil
}
