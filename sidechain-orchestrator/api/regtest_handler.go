package api

import (
	"context"

	"connectrpc.com/connect/v2"

	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/btcguest"
	pb "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/orchestrator/v1"
	rpc "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/orchestrator/v1/orchestratorv1connect"
)

var _ rpc.RegtestServiceHandler = (*Handler)(nil)

func (h *Handler) ResetRegtest(ctx context.Context, _ *pb.ResetRegtestRequest, stream rpc.RegtestServiceResetRegtestServerStream) error {
	ch, err := h.orch.ResetRegtest(ctx)
	if err != nil {
		return err
	}
	// A client that leaves does not stop the reset, so the stream drains to the end.
	var sendErr error
	for evt := range ch {
		if sendErr == nil {
			sendErr = stream.Send(&pb.ResetRegtestResponse{Message: evt.Message, Error: evt.Error})
		}
	}
	return sendErr
}

// btcGuest returns the guest of this install, or FAILED_PRECONDITION when it has none or a regtest reset runs.
func (h *Handler) btcGuest() (*btcguest.Guest, error) {
	g := h.orch.BtcGuest()
	if g == nil {
		return nil, connect.Errorf(connect.CodeFailedPrecondition,
			"no BTC guest: it runs on regtest with %s and %s set, unless CoinShift follows real BTC headers",
			btcguest.BinEnv, btcguest.CoinShiftBinEnv)
	}
	if !h.orch.OwnsInstall() {
		return nil, connect.Errorf(connect.CodeFailedPrecondition, "another BitWindow owns this install")
	}
	if err := h.orch.RefuseWhileRegtestReset(); err != nil {
		return nil, err
	}
	return g, nil
}

func btcGuestStatus(ctx context.Context, g *btcguest.Guest) *pb.BtcGuestStatus {
	status := &pb.BtcGuestStatus{Configured: true, RpcUrl: g.RPCURL(), Datadir: g.Datadir()}
	if !g.Running(ctx) {
		return status
	}
	status.Running = true
	height, tip, err := g.Info(ctx)
	if err != nil {
		status.Error = err.Error()
		return status
	}
	status.Height, status.TipHash = height, tip
	return status
}

func (h *Handler) GetBtcGuest(ctx context.Context, _ *pb.BtcGuestRequest) (*pb.BtcGuestStatus, error) {
	g := h.orch.BtcGuest()
	if g == nil {
		return &pb.BtcGuestStatus{}, nil
	}
	return btcGuestStatus(ctx, g), nil
}

func (h *Handler) StartBtcGuest(ctx context.Context, _ *pb.BtcGuestRequest) (*pb.BtcGuestStatus, error) {
	g, err := h.btcGuest()
	if err != nil {
		return nil, err
	}
	if err := g.Start(ctx); err != nil {
		return nil, err
	}
	return btcGuestStatus(ctx, g), nil
}

func (h *Handler) MineBtcGuest(ctx context.Context, req *pb.BtcGuestRequest) (*pb.BtcGuestStatus, error) {
	g, err := h.btcGuest()
	if err != nil {
		return nil, err
	}
	if req.Blocks < 1 {
		return nil, connect.Errorf(connect.CodeInvalidArgument, "blocks must be at least 1")
	}
	if _, err := g.Mine(ctx, int(req.Blocks)); err != nil {
		return nil, err
	}
	return btcGuestStatus(ctx, g), nil
}

func (h *Handler) ReorgBtcGuest(ctx context.Context, req *pb.BtcGuestRequest) (*pb.BtcGuestStatus, error) {
	g, err := h.btcGuest()
	if err != nil {
		return nil, err
	}
	if req.Depth < 1 || req.Blocks <= req.Depth {
		return nil, connect.Errorf(connect.CodeInvalidArgument, "give depth >= 1 and blocks > depth")
	}
	old, err := g.Reorg(ctx, int(req.Depth), int(req.Blocks))
	if err != nil {
		return nil, err
	}
	status := btcGuestStatus(ctx, g)
	status.OldTipHash = old
	return status, nil
}
