package api

import (
	"context"
	"errors"
	"net/http"
	"time"

	"connectrpc.com/connect/v2"

	pb "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/walletmanager/v1"
	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/sidechain/solana"
	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/wallet"
)

var solanaHTTP = &http.Client{Timeout: 15 * time.Second}

func (h *WalletHandler) GetSolanaBalance(ctx context.Context, req *pb.GetSolanaBalanceRequest) (*pb.GetSolanaBalanceResponse, error) {
	if h.orch == nil {
		return nil, connect.Errorf(connect.CodeFailedPrecondition, "the network catalog is not loaded")
	}
	entry, ok := h.orch.RunningCatalogEntry()
	if !ok || entry.Services.Solana.RPCURL == "" {
		return nil, connect.Errorf(connect.CodeFailedPrecondition, "the network catalog publishes no Solana RPC for this network")
	}
	address, err := h.svc.SolanaAddress(req.WalletId)
	if errors.Is(err, wallet.ErrNoSolanaKey) {
		return nil, connect.NewError(connect.CodeFailedPrecondition, err.Error()).WithCause(err)
	}
	if err != nil {
		return nil, connect.NewError(connect.CodeNotFound, err.Error()).WithCause(err)
	}
	lamports, err := solana.Balance(ctx, solanaHTTP, entry.Services.Solana.RPCURL, address)
	if err != nil {
		return nil, connect.NewError(connect.CodeUnavailable, err.Error()).WithCause(err)
	}
	return &pb.GetSolanaBalanceResponse{BalanceSats: solana.LamportsToSats(lamports)}, nil
}
