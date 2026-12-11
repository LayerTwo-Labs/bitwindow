package api

import (
	"context"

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
