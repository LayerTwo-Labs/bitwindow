package consolidation_test

import (
	"context"
	"database/sql"
	"errors"
	"strings"
	"testing"

	"connectrpc.com/connect/v2"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
	"go.uber.org/mock/gomock"

	api "github.com/LayerTwo-Labs/sidesail/bitwindow/server/api/consolidation"
	"github.com/LayerTwo-Labs/sidesail/bitwindow/server/database"
	pb "github.com/LayerTwo-Labs/sidesail/bitwindow/server/gen/consolidation/v1"
	rpc "github.com/LayerTwo-Labs/sidesail/bitwindow/server/gen/consolidation/v1/consolidationv1connect"
	"github.com/LayerTwo-Labs/sidesail/bitwindow/server/models/utxometadata"
	"github.com/LayerTwo-Labs/sidesail/bitwindow/server/tests/apitests"
	"github.com/LayerTwo-Labs/sidesail/bitwindow/server/tests/mocks"
)

var (
	coinA = strings.Repeat("aa", 32) + ":0"
	coinB = strings.Repeat("bb", 32) + ":1"
	coinC = strings.Repeat("cc", 32) + ":2"
)

func queued(outpoints ...string) *pb.Run {
	return &pb.Run{
		Outpoints: outpoints, Status: pb.RunStatus_RUN_STATUS_QUEUED,
		Vbytes: 200, OutputSats: 5000, CoinsFrozen: true,
	}
}

// server returns a server and the frozen set of its last push.
func server(t *testing.T, db *sql.DB) (*api.Server, *[]string) {
	t.Helper()
	pushed := new([]string)
	return api.New(db, func(ctx context.Context) error {
		var err error
		*pushed, err = utxometadata.FrozenOutpoints(ctx, db)
		return err
	}), pushed
}

func list(t *testing.T, srv *api.Server, walletID string) []*pb.Run {
	t.Helper()
	resp, err := srv.ListRuns(t.Context(), &pb.ListRunsRequest{WalletId: walletID})
	require.NoError(t, err)
	return resp.Runs
}

func TestRunsFreezeTheirCoins(t *testing.T) {
	t.Parallel()

	db := database.Test(t)
	srv, pushed := server(t, db)
	ctx := t.Context()
	label := "savings"
	require.NoError(t, utxometadata.Set(ctx, db, "w1", coinA, nil, &label))

	resp, err := srv.ReplaceRuns(ctx, &pb.ReplaceRunsRequest{
		WalletId: "w1", Runs: []*pb.Run{queued(coinA, coinB), queued(coinC)},
	})
	require.NoError(t, err)
	require.Len(t, resp.Ids, 2)
	assert.ElementsMatch(t, []string{coinA, coinB, coinC}, *pushed)

	runs := list(t, srv, "w1")
	require.Len(t, runs, 2)
	assert.Equal(t, resp.Ids[0], runs[0].Id)
	assert.Equal(t, []string{coinA, coinB}, runs[0].Outpoints)
	assert.Equal(t, pb.RunStatus_RUN_STATUS_QUEUED, runs[1].Status)
	assert.True(t, runs[1].CoinsFrozen)
	assert.Empty(t, list(t, srv, "w2"))

	_, err = srv.SaveRun(ctx, &pb.SaveRunRequest{Run: &pb.Run{
		Id: resp.Ids[0], Status: pb.RunStatus_RUN_STATUS_CONFIRMED, Address: "tb1qfresh", Txid: "tx", Vbytes: 190, OutputSats: 4900, Error: "note",
	}})
	require.NoError(t, err)
	assert.Equal(t, []string{coinC}, *pushed)

	saved := list(t, srv, "w1")[0]
	assert.Equal(t, pb.RunStatus_RUN_STATUS_CONFIRMED, saved.Status)
	assert.Equal(t, "tx", saved.Txid)
	assert.Equal(t, "tb1qfresh", saved.Address)
	assert.EqualValues(t, 190, saved.Vbytes)
	assert.EqualValues(t, 4900, saved.OutputSats)
	assert.Equal(t, "note", saved.Error)
	assert.False(t, saved.CoinsFrozen)
	assert.Equal(t, []string{coinA, coinB}, saved.Outpoints)

	metadata, err := utxometadata.Get(ctx, db, "w1", []string{coinA})
	require.NoError(t, err)
	assert.Equal(t, "savings", metadata[coinA].Label)
}

// A save that changes no mark must leave a mark the user changed by hand.
func TestSaveRunLeavesTheMarksWhenTheyDoNotChange(t *testing.T) {
	t.Parallel()

	db := database.Test(t)
	srv, _ := server(t, db)
	ctx := t.Context()
	resp, err := srv.ReplaceRuns(ctx, &pb.ReplaceRunsRequest{WalletId: "w1", Runs: []*pb.Run{queued(coinA)}})
	require.NoError(t, err)
	thawed := false
	require.NoError(t, utxometadata.Set(ctx, db, "w1", coinA, &thawed, nil))

	_, err = srv.SaveRun(ctx, &pb.SaveRunRequest{Run: &pb.Run{
		Id: resp.Ids[0], Status: pb.RunStatus_RUN_STATUS_PENDING, Txid: "tx", CoinsFrozen: true,
	}})
	require.NoError(t, err)

	frozen, err := utxometadata.FrozenOutpoints(ctx, db)
	require.NoError(t, err)
	assert.Empty(t, frozen)
}

func TestReplaceRunsKeepsRunsThatHoldFrozenCoins(t *testing.T) {
	t.Parallel()

	srv, _ := server(t, database.Test(t))
	ctx := t.Context()
	first, err := srv.ReplaceRuns(ctx, &pb.ReplaceRunsRequest{WalletId: "w1", Runs: []*pb.Run{queued(coinA)}})
	require.NoError(t, err)

	_, err = srv.ReplaceRuns(ctx, &pb.ReplaceRunsRequest{WalletId: "w1", Runs: []*pb.Run{queued(coinB)}})
	assert.Equal(t, connect.CodeFailedPrecondition, connect.CodeOf(err))
	require.Len(t, list(t, srv, "w1"), 1)

	_, err = srv.ReplaceRuns(ctx, &pb.ReplaceRunsRequest{WalletId: "w2", Runs: []*pb.Run{queued(coinC)}})
	require.NoError(t, err, "another wallet starts its own runs")

	_, err = srv.SaveRun(ctx, &pb.SaveRunRequest{Run: &pb.Run{Id: first.Ids[0], Status: pb.RunStatus_RUN_STATUS_STOPPED}})
	require.NoError(t, err)
	_, err = srv.ReplaceRuns(ctx, &pb.ReplaceRunsRequest{WalletId: "w1"})
	require.NoError(t, err)
	assert.Empty(t, list(t, srv, "w1"))
	assert.Len(t, list(t, srv, "w2"), 1)
}

// The caller gets no id for a run whose freeze failed, so no run and no mark stay.
func TestReplaceRunsLeavesNothingWhenTheHandOverFails(t *testing.T) {
	t.Parallel()

	db := database.Test(t)
	srv := api.New(db, func(context.Context) error { return errors.New("drivechaind is down") })
	_, err := srv.ReplaceRuns(t.Context(), &pb.ReplaceRunsRequest{WalletId: "w1", Runs: []*pb.Run{queued(coinA)}})
	require.ErrorContains(t, err, "drivechaind is down")

	assert.Empty(t, list(t, srv, "w1"))
	frozen, err := utxometadata.FrozenOutpoints(t.Context(), db)
	require.NoError(t, err)
	assert.Empty(t, frozen)
}

// A save whose hand-over failed must hand the marks over when it repeats.
func TestARepeatedSaveHandsTheMarksOver(t *testing.T) {
	t.Parallel()

	db := database.Test(t)
	var pushed []string
	var down error
	srv := api.New(db, func(ctx context.Context) error {
		if down != nil {
			return down
		}
		var err error
		pushed, err = utxometadata.FrozenOutpoints(ctx, db)
		return err
	})
	resp, err := srv.ReplaceRuns(t.Context(), &pb.ReplaceRunsRequest{WalletId: "w1", Runs: []*pb.Run{queued(coinA)}})
	require.NoError(t, err)
	stopped := &pb.SaveRunRequest{Run: &pb.Run{Id: resp.Ids[0], Status: pb.RunStatus_RUN_STATUS_STOPPED}}

	down = errors.New("drivechaind is down")
	_, err = srv.SaveRun(t.Context(), stopped)
	require.ErrorContains(t, err, "drivechaind is down")
	assert.Equal(t, []string{coinA}, pushed)

	down = nil
	_, err = srv.SaveRun(t.Context(), stopped)
	require.NoError(t, err)
	assert.Empty(t, pushed)
}

// Each network has its own database, so a run of another network is unknown here.
func TestSaveRunRefusesAnUnknownRun(t *testing.T) {
	t.Parallel()

	srv, _ := server(t, database.Test(t))
	_, err := srv.SaveRun(t.Context(), &pb.SaveRunRequest{Run: &pb.Run{
		Id: "other-network", Outpoints: []string{coinA}, Status: pb.RunStatus_RUN_STATUS_FAILED, CoinsFrozen: true,
	}})
	assert.Equal(t, connect.CodeNotFound, connect.CodeOf(err))
}

func TestRequestsWithAMissingField(t *testing.T) {
	t.Parallel()

	orch := mocks.NewMockWalletManagerServiceClient(gomock.NewController(t))
	apitests.ExpectOrchestratorReads(orch)
	cli := rpc.NewConsolidationServiceClient(apitests.RPC(t, database.Test(t), apitests.WithOrchestrator(orch)))
	ctx := t.Context()

	_, err := cli.ListRuns(ctx, &pb.ListRunsRequest{})
	assert.Equal(t, connect.CodeInvalidArgument, connect.CodeOf(err))
	_, err = cli.ReplaceRuns(ctx, &pb.ReplaceRunsRequest{})
	assert.Equal(t, connect.CodeInvalidArgument, connect.CodeOf(err))
	for _, run := range []*pb.Run{{Outpoints: []string{coinA}}, queued(), queued("not a coin")} {
		_, err = cli.ReplaceRuns(ctx, &pb.ReplaceRunsRequest{WalletId: "w1", Runs: []*pb.Run{run}})
		assert.Equal(t, connect.CodeInvalidArgument, connect.CodeOf(err))
	}
	for _, run := range []*pb.Run{nil, {Status: pb.RunStatus_RUN_STATUS_FAILED}, {Id: "r1"}} {
		_, err = cli.SaveRun(ctx, &pb.SaveRunRequest{Run: run})
		assert.Equal(t, connect.CodeInvalidArgument, connect.CodeOf(err))
	}
}
