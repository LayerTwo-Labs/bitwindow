package bitwindowd_test

import (
	"context"
	"testing"
	"time"

	"github.com/stretchr/testify/require"
	"google.golang.org/protobuf/types/known/emptypb"

	"github.com/LayerTwo-Labs/sidesail/bitwindow/server/database"
	pb "github.com/LayerTwo-Labs/sidesail/bitwindow/server/gen/bitwindowd/v1"
	v1connect "github.com/LayerTwo-Labs/sidesail/bitwindow/server/gen/bitwindowd/v1/bitwindowdv1connect"
	"github.com/LayerTwo-Labs/sidesail/bitwindow/server/tests/apitests"
	walletpb "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/walletmanager/v1"
)

func TestWatchAddressBookSendsAnotherClientsLabel(t *testing.T) {
	t.Parallel()

	const addr = "bcrt1qw508d6qejxtdg4y5r3zarvary0c5xw7kygt080"

	db := database.Test(t)
	client := func() v1connect.BitwindowdServiceClient {
		orch := apitests.OpenWallet(apitests.CoreWalletOrchestrator(t), &walletpb.WalletMetadata{Id: "wallet-a"})
		return v1connect.NewBitwindowdServiceClient(apitests.RPC(t, db, apitests.WithOrchestrator(orch)))
	}
	watcher, writer := client(), client()

	ctx, cancel := context.WithTimeout(t.Context(), 10*time.Second)
	defer cancel()
	stream, err := watcher.WatchAddressBook(ctx, &emptypb.Empty{})
	require.NoError(t, err)

	next := func() *pb.WatchAddressBookResponse {
		for {
			msg, err := stream.Receive()
			require.NoError(t, err)
			if !msg.GetHeartbeat() {
				return msg
			}
		}
	}

	first := next()
	require.Equal(t, "wallet-a", first.GetWalletId())
	require.Empty(t, first.GetEntries())

	_, err = writer.CreateAddressBookEntry(ctx, &pb.CreateAddressBookEntryRequest{
		Label: "Rent", Address: addr, Direction: pb.Direction_DIRECTION_RECEIVE,
	})
	require.NoError(t, err)

	changed := next()
	require.Equal(t, "wallet-a", changed.GetWalletId())
	require.Len(t, changed.GetEntries(), 1)
	require.Equal(t, "Rent", changed.GetEntries()[0].GetLabel())
	require.Equal(t, addr, changed.GetEntries()[0].GetAddress())
}
