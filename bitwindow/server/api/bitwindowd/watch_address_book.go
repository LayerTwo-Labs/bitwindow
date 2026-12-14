package bitwindowd

import (
	"context"
	"time"

	"google.golang.org/protobuf/proto"
	"google.golang.org/protobuf/types/known/emptypb"

	pb "github.com/LayerTwo-Labs/sidesail/bitwindow/server/gen/bitwindowd/v1"
	rpc "github.com/LayerTwo-Labs/sidesail/bitwindow/server/gen/bitwindowd/v1/bitwindowdv1connect"
	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/watch"
)

const (
	// addressBookRecheckInterval bounds how late a window sees a label that another window saved.
	addressBookRecheckInterval = time.Second
	// addressBookHeartbeatInterval keeps the client watchdog fed on a quiet stream.
	addressBookHeartbeatInterval = 5 * time.Second
)

func (s *Server) WatchAddressBook(ctx context.Context, _ *emptypb.Empty, stream rpc.BitwindowdServiceWatchAddressBookServerStream) error {
	return watch.Changes(ctx, nil, addressBookRecheckInterval, addressBookHeartbeatInterval,
		func() (*pb.WatchAddressBookResponse, error) {
			walletID, err := s.activeWalletID(ctx)
			if err != nil {
				return nil, err
			}
			list, err := s.listAddressBook(ctx, walletID)
			if err != nil {
				return nil, err
			}
			return &pb.WatchAddressBookResponse{Entries: list, WalletId: walletID}, nil
		},
		func(a, b *pb.WatchAddressBookResponse) bool { return proto.Equal(a, b) },
		stream.Send,
		func() error { return stream.Send(&pb.WatchAddressBookResponse{Heartbeat: true}) },
	)
}
