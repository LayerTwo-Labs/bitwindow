package consolidation

import (
	"context"
	"database/sql"
	"errors"
	"fmt"

	"connectrpc.com/connect/v2"
	"github.com/samber/lo"
	"google.golang.org/protobuf/types/known/emptypb"

	"github.com/LayerTwo-Labs/sidesail/bitwindow/server/engines"
	pb "github.com/LayerTwo-Labs/sidesail/bitwindow/server/gen/consolidation/v1"
	rpc "github.com/LayerTwo-Labs/sidesail/bitwindow/server/gen/consolidation/v1/consolidationv1connect"
	"github.com/LayerTwo-Labs/sidesail/bitwindow/server/models/consolidation"
)

var _ rpc.ConsolidationServiceHandler = new(Server)

type Server struct {
	store *consolidation.Store
	// pushFrozen hands the orchestrator the frozen coins.
	pushFrozen func(context.Context) error
}

func New(db *sql.DB, pushFrozen func(context.Context) error) *Server {
	return &Server{store: consolidation.NewStore(db), pushFrozen: pushFrozen}
}

func (s *Server) ListRuns(ctx context.Context, req *pb.ListRunsRequest) (*pb.ListRunsResponse, error) {
	if req.WalletId == "" {
		return nil, connect.NewError(connect.CodeInvalidArgument, "wallet id is required")
	}
	runs, err := s.store.List(ctx, req.WalletId)
	if err != nil {
		return nil, connect.NewError(connect.CodeInternal, err.Error()).WithCause(err)
	}
	return &pb.ListRunsResponse{Runs: lo.Map(runs, func(r consolidation.Run, _ int) *pb.Run {
		return runToProto(r)
	})}, nil
}

func (s *Server) ReplaceRuns(ctx context.Context, req *pb.ReplaceRunsRequest) (*pb.ReplaceRunsResponse, error) {
	if req.WalletId == "" {
		return nil, connect.NewError(connect.CodeInvalidArgument, "wallet id is required")
	}
	runs := make([]consolidation.Run, 0, len(req.Runs))
	for _, r := range req.Runs {
		run, err := runFromProto(r)
		if err != nil {
			return nil, err
		}
		if len(run.Outpoints) == 0 {
			return nil, connect.NewError(connect.CodeInvalidArgument, "a run must hold a coin")
		}
		for _, outpoint := range run.Outpoints {
			if _, _, ok := engines.SplitOutpoint(outpoint); !ok {
				return nil, connect.NewError(connect.CodeInvalidArgument, fmt.Sprintf("coin %q is not a txid:vout", outpoint))
			}
		}
		runs = append(runs, run)
	}

	saved, err := s.store.Replace(ctx, req.WalletId, runs)
	if errors.Is(err, consolidation.ErrCoinsFrozen) {
		return nil, connect.NewError(connect.CodeFailedPrecondition, err.Error()).WithCause(err)
	}
	if err != nil {
		return nil, connect.NewError(connect.CodeInternal, err.Error()).WithCause(err)
	}
	if err := s.pushFrozen(ctx); err != nil {
		// The caller gets no id for a run that failed, so it must not stay.
		err = errors.Join(err, s.store.Drop(ctx, req.WalletId))
		return nil, connect.NewError(connect.CodeUnavailable, fmt.Sprintf("freeze the coins: %s", err)).WithCause(err)
	}
	return &pb.ReplaceRunsResponse{Ids: lo.Map(saved, func(r consolidation.Run, _ int) string {
		return r.ID
	})}, nil
}

func (s *Server) SaveRun(ctx context.Context, req *pb.SaveRunRequest) (*emptypb.Empty, error) {
	if req.Run.GetId() == "" {
		return nil, connect.NewError(connect.CodeInvalidArgument, "run id is required")
	}
	run, err := runFromProto(req.Run)
	if err != nil {
		return nil, err
	}
	err = s.store.Save(ctx, run)
	if errors.Is(err, consolidation.ErrUnknownRun) {
		return nil, connect.NewError(connect.CodeNotFound, err.Error()).WithCause(err)
	}
	if err != nil {
		return nil, connect.NewError(connect.CodeInternal, err.Error()).WithCause(err)
	}
	if err := s.pushFrozen(ctx); err != nil {
		return nil, connect.NewError(connect.CodeUnavailable, fmt.Sprintf("hand over the frozen coins: %s", err)).WithCause(err)
	}
	return &emptypb.Empty{}, nil
}

func runToProto(r consolidation.Run) *pb.Run {
	return &pb.Run{
		Id:          r.ID,
		Outpoints:   r.Outpoints,
		Status:      pb.RunStatus(r.Status),
		Vbytes:      r.Vbytes,
		OutputSats:  r.OutputSats,
		Address:     r.Address,
		Txid:        r.Txid,
		Error:       r.Error,
		CoinsFrozen: r.CoinsFrozen,
	}
}

func runFromProto(r *pb.Run) (consolidation.Run, error) {
	if _, known := pb.RunStatus_name[int32(r.GetStatus())]; !known || r.GetStatus() == pb.RunStatus_RUN_STATUS_UNSPECIFIED {
		return consolidation.Run{}, connect.NewError(connect.CodeInvalidArgument, "run status is required")
	}
	return consolidation.Run{
		ID:          r.Id,
		Outpoints:   r.Outpoints,
		Status:      consolidation.Status(r.Status),
		Vbytes:      r.Vbytes,
		OutputSats:  r.OutputSats,
		Address:     r.Address,
		Txid:        r.Txid,
		Error:       r.Error,
		CoinsFrozen: r.CoinsFrozen,
	}, nil
}
