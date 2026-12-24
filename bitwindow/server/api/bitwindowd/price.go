package bitwindowd

import (
	"context"
	"errors"

	"connectrpc.com/connect"
	"google.golang.org/protobuf/types/known/emptypb"
	"google.golang.org/protobuf/types/known/timestamppb"

	pb "github.com/LayerTwo-Labs/sidesail/bitwindow/server/gen/bitwindowd/v1"
	"github.com/LayerTwo-Labs/sidesail/bitwindow/server/price"
)

// SetPrice sets the feed that GetPrice reads.
func (s *Server) SetPrice(feed *price.Feed) {
	s.price = feed
}

func (s *Server) GetPrice(_ context.Context, _ *emptypb.Empty) (*pb.GetPriceResponse, error) {
	if s.price == nil {
		return nil, connect.NewError(connect.CodeUnavailable, errors.New("the price feed is not ready"))
	}
	q := s.price.Quote()
	res := &pb.GetPriceResponse{Usd: q.USD, Symbol: q.Symbol, Error: q.Err}
	if !q.UpdatedAt.IsZero() {
		res.UpdatedAt = timestamppb.New(q.UpdatedAt)
	}
	return res, nil
}
