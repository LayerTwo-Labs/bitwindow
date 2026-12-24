package misc_test

import (
	"bytes"
	"context"
	"crypto/rand"
	"database/sql"
	"encoding/hex"
	"errors"
	"fmt"
	"strings"
	"testing"
	"time"

	connectv1 "connectrpc.com/connect"
	"connectrpc.com/connect/v2"
	corepb "github.com/barebitcoin/btc-buf/gen/bitcoin/bitcoind/v1alpha"
	"github.com/btcsuite/btcd/btcec/v2/schnorr"
	"github.com/btcsuite/btcd/btcutil"
	"github.com/samber/lo"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
	"go.uber.org/mock/gomock"
	"google.golang.org/protobuf/proto"
	"google.golang.org/protobuf/types/known/emptypb"
	"google.golang.org/protobuf/types/known/timestamppb"

	"github.com/LayerTwo-Labs/sidesail/bitwindow/server/database"
	miscv1 "github.com/LayerTwo-Labs/sidesail/bitwindow/server/gen/misc/v1"
	miscv1connect "github.com/LayerTwo-Labs/sidesail/bitwindow/server/gen/misc/v1/miscv1connect"
	"github.com/LayerTwo-Labs/sidesail/bitwindow/server/models/blocks"
	cnstore "github.com/LayerTwo-Labs/sidesail/bitwindow/server/models/coinnews"
	"github.com/LayerTwo-Labs/sidesail/bitwindow/server/models/opreturns"
	"github.com/LayerTwo-Labs/sidesail/bitwindow/server/models/timestamps"
	"github.com/LayerTwo-Labs/sidesail/bitwindow/server/tests/apitests"
	"github.com/LayerTwo-Labs/sidesail/bitwindow/server/tests/mocks"
	coinnews "github.com/LayerTwo-Labs/sidesail/coinnews/codec"
	orchpb "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/walletmanager/v1"
)

func TestService_ListOPReturn(t *testing.T) {
	t.Parallel()

	t.Run("list empty op returns", func(t *testing.T) {
		t.Parallel()

		database := database.Test(t)
		cli := miscv1connect.NewMiscServiceClient(apitests.RPC(t, database))

		resp, err := cli.ListOPReturn(t.Context(), &miscv1.ListOPReturnRequest{})
		require.NoError(t, err)
		assert.Empty(t, resp.OpReturns)
	})

	t.Run("list op returns with data", func(t *testing.T) {
		t.Parallel()

		database := database.Test(t)
		// Insert test data using the Persist function
		ctx := t.Context()
		height := uint32(100)
		err := opreturns.Persist(ctx, database, []opreturns.OPReturn{
			{
				Height: &height,
				TxID:   "txid1",
				Vout:   0,
				Data:   []byte("test message"),
				Fee:    624,
			},
		})
		require.NoError(t, err)

		cli := miscv1connect.NewMiscServiceClient(apitests.RPC(t, database))

		resp, err := cli.ListOPReturn(t.Context(), &miscv1.ListOPReturnRequest{})
		require.NoError(t, err)
		require.Len(t, resp.OpReturns, 1)
		assert.Equal(t, "test message", resp.OpReturns[0].Message)
		assert.Equal(t, "txid1", resp.OpReturns[0].Txid)
		assert.EqualValues(t, 0, resp.OpReturns[0].Vout)
		assert.EqualValues(t, 100, lo.FromPtr(resp.OpReturns[0].Height))
		assert.EqualValues(t, 624, resp.OpReturns[0].FeeSats)
	})

	t.Run("list and find literal hex text", func(t *testing.T) {
		t.Parallel()

		db := database.Test(t)
		require.NoError(t, opreturns.Persist(t.Context(), db, []opreturns.OPReturn{
			{TxID: "first", Data: []byte("68656c6c6f")},
			{TxID: "second", Data: []byte("hello")},
		}))
		cli := miscv1connect.NewMiscServiceClient(apitests.RPC(t, db))
		resp, err := cli.ListOPReturn(t.Context(), &miscv1.ListOPReturnRequest{Search: "68656C6C6F"})
		require.NoError(t, err)
		require.Len(t, resp.OpReturns, 1)
		assert.Equal(t, "first", resp.OpReturns[0].Txid)
		assert.Equal(t, "68656c6c6f", resp.OpReturns[0].Message)
	})
}

// seedOPReturns stores count rows. Row i has height 100+i, a create time i
// minutes after start, the fee i+1 and the message "bulk <i>".
func seedOPReturns(t *testing.T, db *sql.DB, start time.Time, count int) {
	t.Helper()
	rows := make([]opreturns.OPReturn, count)
	for i := range rows {
		height := uint32(100 + i)
		rows[i] = opreturns.OPReturn{
			TxID:      fmt.Sprintf("%064x", i),
			Data:      fmt.Appendf(nil, "bulk #%d;", i),
			Fee:       btcutil.Amount(i + 1),
			Height:    &height,
			CreatedAt: lo.ToPtr(start.Add(time.Duration(i) * time.Minute)),
		}
	}
	require.NoError(t, opreturns.Persist(t.Context(), db, rows))
}

func TestService_ListOPReturn_Filter(t *testing.T) {
	t.Parallel()

	start := time.Date(2026, 1, 1, 0, 0, 0, 0, time.UTC)
	db := database.Test(t)
	seedOPReturns(t, db, start, 1100)
	cli := miscv1connect.NewMiscServiceClient(apitests.RPC(t, db))

	list := func(t *testing.T, req *miscv1.ListOPReturnRequest) []*miscv1.OPReturn {
		t.Helper()
		resp, err := cli.ListOPReturn(t.Context(), req)
		require.NoError(t, err)
		return resp.OpReturns
	}
	messages := func(rows []*miscv1.OPReturn) []string {
		return lo.Map(rows, func(r *miscv1.OPReturn, _ int) string { return r.Message })
	}

	t.Run("no filter gives the newest rows first, at the cap", func(t *testing.T) {
		t.Parallel()
		rows := list(t, &miscv1.ListOPReturnRequest{})
		require.Len(t, rows, 1000)
		assert.Equal(t, "bulk #1099;", rows[0].Message)
		assert.Equal(t, "bulk #100;", rows[999].Message)
	})

	t.Run("search finds a row older than the cap", func(t *testing.T) {
		t.Parallel()
		assert.Equal(t, []string{"bulk #7;"}, messages(list(t, &miscv1.ListOPReturnRequest{Search: "BULK #7;"})))
	})

	t.Run("search matches the txid", func(t *testing.T) {
		t.Parallel()
		rows := list(t, &miscv1.ListOPReturnRequest{Search: strings.ToUpper(fmt.Sprintf("%064x", 3))})
		assert.Equal(t, []string{"bulk #3;"}, messages(rows))
	})

	t.Run("search matches decoded text with no case match", func(t *testing.T) {
		t.Parallel()
		db := database.Test(t)
		require.NoError(t, opreturns.Persist(t.Context(), db, []opreturns.OPReturn{
			{TxID: "aa", Data: []byte("Blåbær ØL")},
			{TxID: "bb", Data: []byte("other")},
		}))
		cli := miscv1connect.NewMiscServiceClient(apitests.RPC(t, db))
		resp, err := cli.ListOPReturn(t.Context(), &miscv1.ListOPReturnRequest{Search: "bær øl"})
		require.NoError(t, err)
		assert.Equal(t, []string{"Blåbær ØL"}, messages(resp.OpReturns))
	})

	t.Run("ascending height starts at the oldest row", func(t *testing.T) {
		t.Parallel()
		rows := list(t, &miscv1.ListOPReturnRequest{Sort: miscv1.OPReturnSort_OP_RETURN_SORT_HEIGHT, Ascending: true})
		require.Len(t, rows, 1000)
		assert.EqualValues(t, 100, lo.FromPtr(rows[0].Height))
	})

	t.Run("descending fee starts at the highest fee", func(t *testing.T) {
		t.Parallel()
		rows := list(t, &miscv1.ListOPReturnRequest{Sort: miscv1.OPReturnSort_OP_RETURN_SORT_FEE})
		assert.EqualValues(t, 1100, rows[0].FeeSats)
	})

	t.Run("date range holds each row in it and none outside", func(t *testing.T) {
		t.Parallel()
		rows := list(t, &miscv1.ListOPReturnRequest{
			From:      timestamppb.New(start.Add(10 * time.Minute)),
			To:        timestamppb.New(start.Add(13 * time.Minute)),
			Ascending: true,
		})
		assert.Equal(t, []string{"bulk #10;", "bulk #11;", "bulk #12;"}, messages(rows))
	})

	t.Run("date range compares rows stored in another zone", func(t *testing.T) {
		t.Parallel()
		db := database.Test(t)
		oslo := time.FixedZone("CET", 3600)
		require.NoError(t, opreturns.Persist(t.Context(), db, []opreturns.OPReturn{
			{TxID: "aa", Data: []byte("in"), CreatedAt: lo.ToPtr(time.Date(2026, 1, 1, 0, 30, 0, 0, oslo))},
			{TxID: "bb", Data: []byte("out"), CreatedAt: lo.ToPtr(time.Date(2026, 1, 1, 1, 30, 0, 0, oslo))},
		}))
		cli := miscv1connect.NewMiscServiceClient(apitests.RPC(t, db))
		resp, err := cli.ListOPReturn(t.Context(), &miscv1.ListOPReturnRequest{
			From: timestamppb.New(time.Date(2025, 12, 31, 23, 0, 0, 0, time.UTC)),
			To:   timestamppb.New(time.Date(2026, 1, 1, 0, 0, 0, 0, time.UTC)),
		})
		require.NoError(t, err)
		assert.Equal(t, []string{"in"}, messages(resp.OpReturns))
	})

	t.Run("message sort uses the shown text", func(t *testing.T) {
		t.Parallel()
		db := database.Test(t)
		require.NoError(t, opreturns.Persist(t.Context(), db, []opreturns.OPReturn{
			{TxID: "aa", Data: []byte("7a")},
			{TxID: "bb", Data: []byte("b")},
			{TxID: "cc", Data: []byte("c")},
		}))
		cli := miscv1connect.NewMiscServiceClient(apitests.RPC(t, db))
		resp, err := cli.ListOPReturn(t.Context(), &miscv1.ListOPReturnRequest{
			Sort: miscv1.OPReturnSort_OP_RETURN_SORT_MESSAGE, Ascending: true,
		})
		require.NoError(t, err)
		assert.Equal(t, []string{"7a", "b", "c"}, messages(resp.OpReturns))
	})

	t.Run("unknown sort is an invalid argument", func(t *testing.T) {
		t.Parallel()
		_, err := cli.ListOPReturn(t.Context(), &miscv1.ListOPReturnRequest{Sort: 99})
		assert.Equal(t, connect.CodeInvalidArgument, connect.CodeOf(err))
	})
}

func TestService_ListOPReturn_TimeOrder(t *testing.T) {
	t.Parallel()
	db := database.Test(t)
	daylight := time.FixedZone("PDT", -7*3600)
	standard := time.FixedZone("PST", -8*3600)
	require.NoError(t, opreturns.Persist(t.Context(), db, []opreturns.OPReturn{
		{TxID: "newer", Data: []byte("newer"), CreatedAt: lo.ToPtr(time.Date(2026, 11, 1, 1, 10, 0, 900000000, standard))},
		{TxID: "older", Data: []byte("older"), CreatedAt: lo.ToPtr(time.Date(2026, 11, 1, 1, 50, 0, 0, daylight))},
		{TxID: "middle", Data: []byte("middle"), CreatedAt: lo.ToPtr(time.Date(2026, 11, 1, 1, 10, 0, 100000000, standard))},
	}))
	cli := miscv1connect.NewMiscServiceClient(apitests.RPC(t, db))
	for _, ascending := range []bool{false, true} {
		resp, err := cli.ListOPReturn(t.Context(), &miscv1.ListOPReturnRequest{
			Sort: miscv1.OPReturnSort_OP_RETURN_SORT_TIME, Ascending: ascending,
		})
		require.NoError(t, err)
		want := []string{"newer", "middle", "older"}
		if ascending {
			want = []string{"older", "middle", "newer"}
		}
		assert.Equal(t, want, lo.Map(resp.OpReturns, func(row *miscv1.OPReturn, _ int) string { return row.Txid }))
	}
}

func TestService_BroadcastNews(t *testing.T) {
	t.Parallel()

	t.Run("broadcast news success", func(t *testing.T) {
		t.Parallel()

		ctrl := gomock.NewController(t)
		mockOrch := mocks.NewMockWalletManagerServiceClient(ctrl)
		apitests.ExpectOrchestratorReads(mockOrch)

		apitests.ExpectSends(mockOrch)

		database := database.Test(t)
		ctx := t.Context()
		topicID := validTopicID()
		seedCurrentTopic(t, ctx, database, topicID, "Test Topic", 50)

		cli := miscv1connect.NewMiscServiceClient(apitests.RPC(t, database, apitests.WithOrchestrator(mockOrch)))

		resp, err := cli.BroadcastNews(t.Context(), &miscv1.BroadcastNewsRequest{
			Topic:    topicID.String(),
			Headline: "Test News Headline",
			Content:  "https://example.com/news",
		})
		require.NoError(t, err)
		assert.NotEmpty(t, resp.Txid)
	})

	t.Run("broadcast news with empty topic", func(t *testing.T) {
		t.Parallel()

		database := database.Test(t)
		cli := miscv1connect.NewMiscServiceClient(apitests.RPC(t, database))

		_, err := cli.BroadcastNews(t.Context(), &miscv1.BroadcastNewsRequest{
			Topic:    "",
			Headline: "Test News Headline",
			Content:  "https://example.com/news",
		})
		require.ErrorContains(t, err, "topic must be set")
	})

	t.Run("broadcast news with invalid topic format", func(t *testing.T) {
		t.Parallel()

		database := database.Test(t)
		cli := miscv1connect.NewMiscServiceClient(apitests.RPC(t, database))

		_, err := cli.BroadcastNews(t.Context(), &miscv1.BroadcastNewsRequest{
			Topic:    "123456", // Too short, should be 8 hex characters (4 bytes)
			Headline: "Test News Headline",
			Content:  "https://example.com/news",
		})
		require.ErrorContains(t, err, "is not 4 bytes")
	})

	t.Run("broadcast news with empty headline", func(t *testing.T) {
		t.Parallel()

		database := database.Test(t)
		// First create a topic
		ctx := t.Context()

		topicID := validTopicID()
		seedCurrentTopic(t, ctx, database, topicID, "Test Topic", 50)

		cli := miscv1connect.NewMiscServiceClient(apitests.RPC(t, database))

		_, err := cli.BroadcastNews(t.Context(), &miscv1.BroadcastNewsRequest{
			Topic:    topicID.String(),
			Headline: "",
			Content:  "https://example.com/news",
		})
		require.ErrorContains(t, err, "headline must be set")
	})

	t.Run("broadcast news with whitespace-only headline", func(t *testing.T) {
		t.Parallel()

		database := database.Test(t)
		ctx := t.Context()
		topicID := validTopicID()
		seedCurrentTopic(t, ctx, database, topicID, "Test Topic", 50)

		cli := miscv1connect.NewMiscServiceClient(apitests.RPC(t, database))

		// Whitespace-only headlines previously passed validation, got
		// stored as spaces, and rendered blank in the UI Title column.
		for _, h := range []string{"   ", "\t", "\n", " \t "} {
			t.Run(fmt.Sprintf("%q", h), func(t *testing.T) {
				_, err := cli.BroadcastNews(t.Context(), &miscv1.BroadcastNewsRequest{
					Topic:    topicID.String(),
					Headline: h,
					Content:  "content",
				})
				require.ErrorContains(t, err, "headline must be set")
			})
		}
	})

	t.Run("broadcast news with headline too long", func(t *testing.T) {
		t.Parallel()

		database := database.Test(t)
		// First create a topic
		ctx := t.Context()
		topicID := validTopicID()
		seedCurrentTopic(t, ctx, database, topicID, "Test Topic", 50)

		cli := miscv1connect.NewMiscServiceClient(apitests.RPC(t, database))

		longHeadline := strings.Repeat("a", 65) // 65 characters, exceeds 64 limit
		_, err := cli.BroadcastNews(t.Context(), &miscv1.BroadcastNewsRequest{
			Topic:    topicID.String(),
			Headline: longHeadline,
			Content:  "https://example.com/news",
		})
		require.ErrorContains(t, err, "headline cannot be longer than 64 bytes")
	})

	t.Run("broadcast news with non-existent topic", func(t *testing.T) {
		t.Parallel()

		database := database.Test(t)
		cli := miscv1connect.NewMiscServiceClient(apitests.RPC(t, database))

		_, err := cli.BroadcastNews(t.Context(), &miscv1.BroadcastNewsRequest{
			Topic:    "87654321", // Non-existent topic (4 bytes)
			Headline: "Test News Headline",
			Content:  "https://example.com/news",
		})
		require.ErrorContains(t, err, "topic does not exist")
	})

	t.Run("broadcast news with text content", func(t *testing.T) {
		t.Parallel()

		ctrl := gomock.NewController(t)
		mockOrch := mocks.NewMockWalletManagerServiceClient(ctrl)
		apitests.ExpectOrchestratorReads(mockOrch)

		topicID := validTopicID()

		apitests.ExpectSends(mockOrch)

		database := database.Test(t)
		ctx := t.Context()
		seedCurrentTopic(t, ctx, database, topicID, "Test Topic", 50)

		cli := miscv1connect.NewMiscServiceClient(apitests.RPC(t, database, apitests.WithOrchestrator(mockOrch)))

		resp, err := cli.BroadcastNews(t.Context(), &miscv1.BroadcastNewsRequest{
			Topic:    topicID.String(),
			Headline: "Test News Headline",
			Content:  "This is the news content",
		})
		require.NoError(t, err)
		assert.NotEmpty(t, resp.Txid)
	})

	t.Run("broadcast news with hex content", func(t *testing.T) {
		t.Parallel()

		ctrl := gomock.NewController(t)
		mockOrch := mocks.NewMockWalletManagerServiceClient(ctrl)
		apitests.ExpectOrchestratorReads(mockOrch)

		apitests.ExpectSends(mockOrch)

		database := database.Test(t)
		ctx := t.Context()
		topicID := validTopicID()
		seedCurrentTopic(t, ctx, database, topicID, "Test Topic", 50)

		cli := miscv1connect.NewMiscServiceClient(apitests.RPC(t, database, apitests.WithOrchestrator(mockOrch)))

		hexContent := hex.EncodeToString([]byte("hex content"))
		resp, err := cli.BroadcastNews(t.Context(), &miscv1.BroadcastNewsRequest{
			Topic:    topicID.String(),
			Headline: "Test News Headline",
			Content:  hexContent,
		})
		require.NoError(t, err)
		assert.NotEmpty(t, resp.Txid)
	})
}

func TestService_Comments(t *testing.T) {
	t.Parallel()

	const validItemID = "0123456789abcdef01234567" // 12-byte hex

	walletReturningTxid := func(t *testing.T) *mocks.MockWalletManagerServiceClient {
		t.Helper()
		mockOrch := mocks.NewMockWalletManagerServiceClient(gomock.NewController(t))
		apitests.ExpectOrchestratorReads(mockOrch)
		apitests.ExpectSends(mockOrch)
		return mockOrch
	}

	// storyInBlock indexes a story with this fee and returns its ItemID.
	storyInBlock := func(t *testing.T, db *sql.DB, headline string, fee int64) string {
		t.Helper()
		topic, err := opreturns.ValidNewsTopicID("a1a1a1a1")
		require.NoError(t, err)
		payload, err := opreturns.EncodeNewsMessageWithOptions(topic, headline, "", opreturns.StoryOptions{})
		require.NoError(t, err)
		txid := strings.Repeat("e5", 32)
		height := uint32(100)
		require.NoError(t, opreturns.Persist(t.Context(), db, []opreturns.OPReturn{
			{TxID: txid, Data: payload, Fee: btcutil.Amount(fee), Height: &height},
		}))
		tag, msg, err := coinnews.DecodeMessage(payload)
		require.NoError(t, err)
		require.NoError(t, cnstore.Index(t.Context(), db, cnstore.IndexEnv{
			Pos: cnstore.BlockPos{BlockHeight: height, BlockTime: time.Now(), TxID: txid}, TypeTag: tag, Msg: msg,
		}))
		id, err := cnstore.ItemIDOf(txid, 0)
		require.NoError(t, err)
		return id.String()
	}

	t.Run("comment rejects a short parent_id", func(t *testing.T) {
		t.Parallel()
		cli := miscv1connect.NewMiscServiceClient(apitests.RPC(t, database.Test(t)))
		_, err := cli.CommentNews(t.Context(), &miscv1.CommentNewsRequest{ParentId: "abcd", Body: "hi"})
		require.Equal(t, connect.CodeInvalidArgument, connect.CodeOf(err))
		assert.Contains(t, err.Error(), "parent_id must be")
	})

	t.Run("list comments rejects a malformed item_id", func(t *testing.T) {
		t.Parallel()
		cli := miscv1connect.NewMiscServiceClient(apitests.RPC(t, database.Test(t)))
		_, err := cli.ListComments(t.Context(), &miscv1.ListCommentsRequest{ItemId: "nothex"})
		require.Equal(t, connect.CodeInvalidArgument, connect.CodeOf(err))
		assert.Contains(t, err.Error(), "item_id must be")
	})

	t.Run("comment success", func(t *testing.T) {
		t.Parallel()
		db := database.Test(t)
		story := storyInBlock(t, db, "A story about a great article", 1000)
		cli := miscv1connect.NewMiscServiceClient(apitests.RPC(t, db, apitests.WithOrchestrator(walletReturningTxid(t))))
		resp, err := cli.CommentNews(t.Context(), &miscv1.CommentNewsRequest{
			ParentId: story,
			Body:     "great article",
			FeeSats:  1000,
		})
		require.NoError(t, err)
		assert.NotEmpty(t, resp.Txid)
	})

	t.Run("comment rejects empty body and url", func(t *testing.T) {
		t.Parallel()
		cli := miscv1connect.NewMiscServiceClient(apitests.RPC(t, database.Test(t)))
		_, err := cli.CommentNews(t.Context(), &miscv1.CommentNewsRequest{
			ParentId: validItemID,
			Body:     "  ",
		})
		require.ErrorContains(t, err, "body or url")
	})

	// walletPreviewing prices a preview at 21 sat/vB, and records each payload.
	t.Run("comment obeys the rules of the story", func(t *testing.T) {
		t.Parallel()
		db := database.Test(t)
		story := storyInBlock(t, db, "Ten chars!", 1000)
		cli := miscv1connect.NewMiscServiceClient(apitests.RPC(t, db, apitests.WithOrchestrator(walletReturningTxid(t))))

		for _, tc := range []struct {
			name, body, wantErr string
			fee                 uint64
		}{
			{"no fee", "ok", "fee_sats must be set", 0},
			{"fee below the story fee", "ok", "lower than the story fee", 999},
			{"longer than the story", "eleven char", "longer than the story", 1000},
			{"equal fee and length", "ten chars!", "", 1000},
		} {
			_, err := cli.CommentNews(t.Context(), &miscv1.CommentNewsRequest{ParentId: story, Body: tc.body, FeeSats: tc.fee})
			if tc.wantErr == "" {
				require.NoError(t, err, tc.name)
				continue
			}
			require.Equal(t, connect.CodeInvalidArgument, connect.CodeOf(err), tc.name)
			assert.Contains(t, err.Error(), tc.wantErr, tc.name)
		}
	})

	t.Run("comment on a story that no index holds", func(t *testing.T) {
		t.Parallel()
		cli := miscv1connect.NewMiscServiceClient(apitests.RPC(t, database.Test(t)))
		_, err := cli.CommentNews(t.Context(), &miscv1.CommentNewsRequest{ParentId: validItemID, Body: "hi", FeeSats: 1000})
		require.Equal(t, connect.CodeFailedPrecondition, connect.CodeOf(err))
	})

	walletPreviewing := func(t *testing.T, previewed, sent *[]string) *mocks.MockWalletManagerServiceClient {
		t.Helper()
		mockOrch := mocks.NewMockWalletManagerServiceClient(gomock.NewController(t))
		apitests.ExpectOrchestratorReads(mockOrch)
		mockOrch.EXPECT().
			PreviewSend(gomock.Any(), gomock.Any()).
			DoAndReturn(func(_ context.Context, req *orchpb.PreviewSendRequest) (*orchpb.PreviewSendResponse, error) {
				*previewed = append(*previewed, req.OpReturnHex)
				assert.NotEmpty(t, req.WalletId, "the active wallet prices the send")
				assert.Zero(t, req.FeeRateSatPerVbyte, "the wallet uses its send default")
				vsize := int64(110 + len(req.OpReturnHex)/2)
				return &orchpb.PreviewSendResponse{FeeSats: 21 * vsize, VsizeVbytes: vsize}, nil
			}).AnyTimes()
		apitests.ExpectSends(mockOrch).OnSend = func(req *orchpb.SendTransactionRequest) {
			*sent = append(*sent, req.OpReturnHex)
		}
		return mockOrch
	}

	t.Run("react news broadcasts the reaction", func(t *testing.T) {
		t.Parallel()
		var previewed, sent []string
		cli := miscv1connect.NewMiscServiceClient(apitests.RPC(t, database.Test(t), apitests.WithOrchestrator(walletPreviewing(t, &previewed, &sent))))

		_, err := cli.ReactNews(t.Context(), &miscv1.ReactNewsRequest{ParentId: validItemID, Emoji: "👎", FeeSats: 8000})
		require.NoError(t, err)
		require.Len(t, sent, 1)
		raw, err := hex.DecodeString(sent[0])
		require.NoError(t, err)
		_, msg, err := coinnews.DecodeMessage(raw)
		require.NoError(t, err)
		assert.Equal(t, &coinnews.Reaction{Parent: lo.Must(coinnews.ParseItemID(validItemID)), Emoji: "👎"}, msg)

		estimate, err := cli.EstimateNewsFee(t.Context(), &miscv1.EstimateNewsFeeRequest{
			Action: miscv1.NewsAction_NEWS_ACTION_REACTION, Emoji: "👎",
		})
		require.NoError(t, err)
		require.Len(t, previewed, 1)
		assert.Len(t, previewed[0], len(sent[0]), "the estimate prices a payload of the size that the reaction sends")
		assert.Positive(t, estimate.FeeSats)

		_, err = cli.ReactNews(t.Context(), &miscv1.ReactNewsRequest{ParentId: validItemID, Emoji: "", FeeSats: 8000})
		require.Equal(t, connect.CodeInvalidArgument, connect.CodeOf(err))
		_, err = cli.ReactNews(t.Context(), &miscv1.ReactNewsRequest{ParentId: validItemID, Emoji: "👍"})
		require.Equal(t, connect.CodeInvalidArgument, connect.CodeOf(err))
	})

	t.Run("comment fee estimate counts the url", func(t *testing.T) {
		t.Parallel()
		var previewed, sent []string
		cli := miscv1connect.NewMiscServiceClient(apitests.RPC(t, database.Test(t), apitests.WithOrchestrator(walletPreviewing(t, &previewed, &sent))))

		estimate := func(body, url string) (*miscv1.EstimateNewsFeeResponse, error) {
			return cli.EstimateNewsFee(t.Context(), &miscv1.EstimateNewsFeeRequest{
				Action: miscv1.NewsAction_NEWS_ACTION_COMMENT,
				Body:   body,
				Url:    url,
			})
		}

		urlOnly, err := estimate("", "https://example.com/a")
		require.NoError(t, err)
		bodyOnly, err := estimate("hi", "")
		require.NoError(t, err)
		both, err := estimate("hi", "https://example.com/a")
		require.NoError(t, err)
		assert.Greater(t, both.Vsize, bodyOnly.Vsize)
		assert.Greater(t, both.Vsize, urlOnly.Vsize)

		_, err = estimate("  ", "")
		require.Equal(t, connect.CodeInvalidArgument, connect.CodeOf(err))
		assert.Contains(t, err.Error(), "body or url")
	})

	t.Run("comment fee estimate is the wallet preview of the comment bytes", func(t *testing.T) {
		t.Parallel()
		var previewed, sent []string
		db := database.Test(t)
		story := storyInBlock(t, db, "A story about a great article", 1000)
		cli := miscv1connect.NewMiscServiceClient(apitests.RPC(t, db, apitests.WithOrchestrator(walletPreviewing(t, &previewed, &sent))))

		estimate, err := cli.EstimateNewsFee(t.Context(), &miscv1.EstimateNewsFeeRequest{
			Action: miscv1.NewsAction_NEWS_ACTION_COMMENT,
			Body:   "great article æøå",
		})
		require.NoError(t, err)
		_, err = cli.CommentNews(t.Context(), &miscv1.CommentNewsRequest{ParentId: story, Body: "great article æøå", FeeSats: 1000})
		require.NoError(t, err)

		require.Len(t, previewed, 1)
		require.Len(t, sent, 1)
		assert.Len(t, previewed[0], len(sent[0]), "the estimate prices a payload of the size that the comment sends")
		assert.EqualValues(t, 110+len(sent[0])/2, estimate.Vsize)
		assert.Equal(t, 21*estimate.Vsize, estimate.FeeSats)
		assert.InDelta(t, 21, estimate.FeeSatPerVbyte, 1e-9)
	})

	t.Run("story fee estimate is the wallet preview of the story bytes", func(t *testing.T) {
		t.Parallel()
		var previewed, sent []string
		db := database.Test(t)
		topicID := validTopicID()
		seedCurrentTopic(t, t.Context(), db, topicID, "Test Topic", 50)
		cli := miscv1connect.NewMiscServiceClient(apitests.RPC(t, db, apitests.WithOrchestrator(walletPreviewing(t, &previewed, &sent))))

		estimate, err := cli.EstimateNewsFee(t.Context(), &miscv1.EstimateNewsFeeRequest{
			Action:   miscv1.NewsAction_NEWS_ACTION_STORY,
			Headline: "Ask: what does a story cost?",
			Body:     "The body, with æøå.",
			Url:      "https://example.com/story",
			Subtype:  2,
			Nsfw:     true,
		})
		require.NoError(t, err)
		_, err = cli.BroadcastNews(t.Context(), &miscv1.BroadcastNewsRequest{
			Topic:    topicID.String(),
			Headline: "Ask: what does a story cost?",
			Content:  "The body, with æøå.",
			Url:      "https://example.com/story",
			Subtype:  2,
			Nsfw:     true,
		})
		require.NoError(t, err)

		require.Len(t, previewed, 1)
		require.Len(t, sent, 1)
		assert.Len(t, previewed[0], len(sent[0]), "the estimate prices a payload of the size that the story sends")
		assert.Equal(t, 21*estimate.Vsize, estimate.FeeSats)

		plain, err := cli.EstimateNewsFee(t.Context(), &miscv1.EstimateNewsFeeRequest{
			Action:   miscv1.NewsAction_NEWS_ACTION_STORY,
			Headline: "Ask: what does a story cost?",
			Body:     "The body, with æøå.",
			Url:      "https://example.com/story",
		})
		require.NoError(t, err)
		assert.Less(t, plain.Vsize, estimate.Vsize, "the kind and the NSFW mark add bytes")
	})

	t.Run("story fee estimate rejects the headline that the broadcast rejects", func(t *testing.T) {
		t.Parallel()
		cli := miscv1connect.NewMiscServiceClient(apitests.RPC(t, database.Test(t)))
		_, err := cli.EstimateNewsFee(t.Context(), &miscv1.EstimateNewsFeeRequest{
			Action:   miscv1.NewsAction_NEWS_ACTION_STORY,
			Headline: strings.Repeat("a", 65),
		})
		require.Equal(t, connect.CodeInvalidArgument, connect.CodeOf(err))
		assert.Contains(t, err.Error(), "64 bytes")
	})

	t.Run("topic fee estimate is the wallet preview of the topic bytes", func(t *testing.T) {
		t.Parallel()
		var previewed, sent []string
		cli := miscv1connect.NewMiscServiceClient(apitests.RPC(t, database.Test(t), apitests.WithOrchestrator(walletPreviewing(t, &previewed, &sent))))

		estimate, err := cli.EstimateNewsFee(t.Context(), &miscv1.EstimateNewsFeeRequest{
			Action:        miscv1.NewsAction_NEWS_ACTION_TOPIC,
			TopicName:     "Nyheter æøå",
			RetentionDays: 30,
		})
		require.NoError(t, err)
		_, err = cli.CreateTopic(t.Context(), &miscv1.CreateTopicRequest{
			Topic:         "c3c3c3c3",
			Name:          "Nyheter æøå",
			RetentionDays: 30,
		})
		require.NoError(t, err)

		require.Len(t, previewed, 1)
		require.Len(t, sent, 1)
		assert.Len(t, previewed[0], len(sent[0]), "the estimate prices a payload of the size that the topic sends")
		assert.EqualValues(t, 110+len(sent[0])/2, estimate.Vsize)
		assert.Equal(t, 21*estimate.Vsize, estimate.FeeSats)
	})

	for name, req := range map[string]*miscv1.EstimateNewsFeeRequest{
		"title must be set":                        {TopicName: "  "},
		"title cannot be longer than 64 bytes":     {TopicName: strings.Repeat("æ", 33)},
		"retention days must be between 0 and 255": {TopicName: "Topic", RetentionDays: 256},
	} {
		t.Run("topic fee estimate rejects: "+name, func(t *testing.T) {
			t.Parallel()
			req.Action = miscv1.NewsAction_NEWS_ACTION_TOPIC
			cli := miscv1connect.NewMiscServiceClient(apitests.RPC(t, database.Test(t)))
			_, err := cli.EstimateNewsFee(t.Context(), req)
			require.Equal(t, connect.CodeInvalidArgument, connect.CodeOf(err))
			assert.Contains(t, err.Error(), name)
		})
	}

	t.Run("fee estimate gives the reason when the wallet cannot pay", func(t *testing.T) {
		t.Parallel()
		mockOrch := mocks.NewMockWalletManagerServiceClient(gomock.NewController(t))
		apitests.ExpectOrchestratorReads(mockOrch)
		mockOrch.EXPECT().
			PreviewSend(gomock.Any(), gomock.Any()).
			Return(nil, connect.NewError(connect.CodeFailedPrecondition, "insufficient funds"))
		cli := miscv1connect.NewMiscServiceClient(apitests.RPC(t, database.Test(t), apitests.WithOrchestrator(mockOrch)))

		_, err := cli.EstimateNewsFee(t.Context(), &miscv1.EstimateNewsFeeRequest{
			Action:   miscv1.NewsAction_NEWS_ACTION_STORY,
			Headline: "A story",
		})
		require.ErrorContains(t, err, "insufficient funds")
	})

	t.Run("list comments includes the comments in the mempool", func(t *testing.T) {
		t.Parallel()
		db := database.Test(t)
		root, err := coinnews.ParseItemID(validItemID)
		require.NoError(t, err)
		seen := time.Date(2026, 11, 25, 10, 0, 0, 0, time.UTC)
		commentTx, replyTx, otherTx := strings.Repeat("a1", 32), strings.Repeat("b2", 32), strings.Repeat("c3", 32)
		commentID, err := cnstore.ItemIDOf(commentTx, 0)
		require.NoError(t, err)
		mined := uint32(100)
		require.NoError(t, opreturns.Persist(t.Context(), db, []opreturns.OPReturn{
			{TxID: commentTx, Data: signedComment(t, db, root, "in the mempool"), Fee: 700, CreatedAt: &seen},
			{TxID: replyTx, Data: signedComment(t, db, commentID, "reply in the mempool"), Fee: 900, CreatedAt: &seen},
			{TxID: otherTx, Data: signedComment(t, db, coinnews.ItemID{7}, "other story"), Fee: 5000, CreatedAt: &seen},
			{TxID: strings.Repeat("d4", 32), Data: signedComment(t, db, root, "mined, dropped by the index"), Height: &mined},
		}))
		require.NoError(t, blocks.MarkBlocksProcessed(t.Context(), db, []blocks.ProcessedBlock{{Height: mined, BlockTime: seen}}))

		cli := miscv1connect.NewMiscServiceClient(apitests.RPC(t, db))
		resp, err := cli.ListComments(t.Context(), &miscv1.ListCommentsRequest{ItemId: validItemID})
		require.NoError(t, err)
		require.Len(t, resp.Comments, 2)

		reply, comment := resp.Comments[0], resp.Comments[1]
		assert.Equal(t, "reply in the mempool", reply.Body)
		assert.Equal(t, commentID.String(), reply.ParentId)
		assert.Equal(t, "in the mempool", comment.Body)
		assert.Equal(t, commentID.String(), comment.ItemId)
		assert.Equal(t, validItemID, comment.ParentId)
		assert.Equal(t, int64(700), comment.FeeSats)
		assert.True(t, comment.Pending)
		assert.Equal(t, seen, comment.CreateTime.AsTime())
	})

	t.Run("list comments empty", func(t *testing.T) {
		t.Parallel()
		cli := miscv1connect.NewMiscServiceClient(apitests.RPC(t, database.Test(t)))
		resp, err := cli.ListComments(t.Context(), &miscv1.ListCommentsRequest{ItemId: validItemID})
		require.NoError(t, err)
		assert.Empty(t, resp.Comments)
	})
}

func TestService_CreateTopic(t *testing.T) {
	t.Parallel()

	for _, days := range []int32{-1, 256} {
		t.Run(fmt.Sprintf("reject retention %d", days), func(t *testing.T) {
			t.Parallel()
			mockOrch := mocks.NewMockWalletManagerServiceClient(gomock.NewController(t))
			apitests.ExpectOrchestratorReads(mockOrch)
			cli := miscv1connect.NewMiscServiceClient(apitests.RPC(t, database.Test(t), apitests.WithOrchestrator(mockOrch)))
			_, err := cli.CreateTopic(t.Context(), &miscv1.CreateTopicRequest{
				Topic:         "deadbeef",
				Name:          "Test Topic",
				RetentionDays: days,
			})
			require.ErrorContains(t, err, "retention days must be between 0 and 255")
			require.Equal(t, connect.CodeInvalidArgument, connect.CodeOf(err))
		})
	}

	for _, days := range []int32{0, 7, 255} {
		t.Run(fmt.Sprintf("keep retention %d", days), func(t *testing.T) {
			t.Parallel()
			mockOrch := mocks.NewMockWalletManagerServiceClient(gomock.NewController(t))
			apitests.ExpectOrchestratorReads(mockOrch)
			sends := apitests.ExpectSends(mockOrch)
			cli := miscv1connect.NewMiscServiceClient(apitests.RPC(t, database.Test(t), apitests.WithOrchestrator(mockOrch)))
			_, err := cli.CreateTopic(t.Context(), &miscv1.CreateTopicRequest{
				Topic:         "deadbeef",
				Name:          "Test Topic",
				RetentionDays: days,
			})
			require.NoError(t, err)
			require.Len(t, sends.Sent(), 1)
			payload, err := hex.DecodeString(sends.Sent()[0].OpReturnHex)
			require.NoError(t, err)
			_, msg, err := coinnews.DecodeMessage(payload)
			require.NoError(t, err)
			creation := msg.(*coinnews.TopicCreation)
			require.EqualValues(t, days, creation.RetentionDays)
		})
	}

	t.Run("create topic success", func(t *testing.T) {
		t.Parallel()

		ctrl := gomock.NewController(t)
		mockOrch := mocks.NewMockWalletManagerServiceClient(ctrl)
		apitests.ExpectOrchestratorReads(mockOrch)

		apitests.ExpectSends(mockOrch)

		database := database.Test(t)
		cli := miscv1connect.NewMiscServiceClient(apitests.RPC(t, database, apitests.WithOrchestrator(mockOrch)))

		resp, err := cli.CreateTopic(t.Context(), &miscv1.CreateTopicRequest{
			Topic: "deadbeef",
			Name:  "Test Topic",
		})
		require.NoError(t, err)
		assert.NotEmpty(t, resp.Txid)
	})

	t.Run("create topic with empty topic", func(t *testing.T) {
		t.Parallel()

		database := database.Test(t)
		cli := miscv1connect.NewMiscServiceClient(apitests.RPC(t, database))

		_, err := cli.CreateTopic(t.Context(), &miscv1.CreateTopicRequest{
			Topic: "",
			Name:  "Test Topic",
		})
		require.ErrorContains(t, err, "topic ID is empty")
	})

	t.Run("create topic with invalid format", func(t *testing.T) {
		t.Parallel()

		database := database.Test(t)
		cli := miscv1connect.NewMiscServiceClient(apitests.RPC(t, database))

		_, err := cli.CreateTopic(t.Context(), &miscv1.CreateTopicRequest{
			Topic: "123456", // Too short, should be 8 hex characters (4 bytes)
			Name:  "Test Topic",
		})
		require.ErrorContains(t, err, "is not 4 bytes")
	})

	t.Run("create topic with empty name", func(t *testing.T) {
		t.Parallel()

		database := database.Test(t)
		cli := miscv1connect.NewMiscServiceClient(apitests.RPC(t, database))

		_, err := cli.CreateTopic(t.Context(), &miscv1.CreateTopicRequest{
			Topic: validTopicID().String(),
			Name:  "",
		})
		require.ErrorContains(t, err, "title must be set")
	})

	t.Run("create topic with name too long", func(t *testing.T) {
		t.Parallel()

		database := database.Test(t)
		cli := miscv1connect.NewMiscServiceClient(apitests.RPC(t, database))

		longName := bytes.Repeat(make([]byte, 65), 64) // 65 bytes, exceeds 64 limit
		_, err := cli.CreateTopic(t.Context(), &miscv1.CreateTopicRequest{
			Topic: validTopicID().String(),
			Name:  string(longName),
		})
		require.ErrorContains(t, err, "title cannot be longer than 64 bytes")
	})

	t.Run("create duplicate topic", func(t *testing.T) {
		t.Parallel()

		database := database.Test(t)
		ctx := t.Context()
		topicID := validTopicID()
		seedCurrentTopic(t, ctx, database, topicID, "Existing Topic", 50)

		cli := miscv1connect.NewMiscServiceClient(apitests.RPC(t, database))

		_, err := cli.CreateTopic(t.Context(), &miscv1.CreateTopicRequest{
			Topic: topicID.String(),
			Name:  "New Topic",
		})
		require.ErrorContains(t, err, "topic already exists")
		require.Equal(t, connect.CodeAlreadyExists, connect.CodeOf(err))
	})

	t.Run("create topic whose creation waits in the mempool", func(t *testing.T) {
		t.Parallel()

		database := database.Test(t)
		topicID := validTopicID()
		persistPendingTopic(t, database, topicID, "Pending Topic")

		cli := miscv1connect.NewMiscServiceClient(apitests.RPC(t, database))

		_, err := cli.CreateTopic(t.Context(), &miscv1.CreateTopicRequest{
			Topic: topicID.String(),
			Name:  "Pending Topic",
		})
		require.ErrorContains(t, err, "topic already exists")
		require.Equal(t, connect.CodeAlreadyExists, connect.CodeOf(err))
	})
}

func persistPendingTopic(t *testing.T, db *sql.DB, topicID opreturns.TopicID, name string) string {
	t.Helper()
	data, err := opreturns.EncodeTopicCreationMessageNewFormat(topicID, name, 7)
	require.NoError(t, err)
	txid := fmt.Sprintf("%x%056x", topicID[:], 1)
	require.NoError(t, opreturns.Persist(t.Context(), db, []opreturns.OPReturn{{TxID: txid, Data: data, Fee: 300}}))
	return txid
}

func TestService_ListTopics(t *testing.T) {
	t.Parallel()

	t.Run("list default topics", func(t *testing.T) {
		t.Parallel()

		database := database.Test(t)
		cli := miscv1connect.NewMiscServiceClient(apitests.RPC(t, database))

		resp, err := cli.ListTopics(t.Context(), &emptypb.Empty{})
		require.NoError(t, err)
		// A fresh DB ships the two bootstrap default topics.
		require.Len(t, resp.Topics, 2)
		assert.True(t, lo.ContainsBy(resp.Topics, func(tp *miscv1.Topic) bool { return tp.Name == "US Weekly" }))
		assert.True(t, lo.ContainsBy(resp.Topics, func(tp *miscv1.Topic) bool { return tp.Name == "Japan Weekly" }))
	})

	t.Run("list the same topics on each read", func(t *testing.T) {
		t.Parallel()

		database := database.Test(t)
		cli := miscv1connect.NewMiscServiceClient(apitests.RPC(t, database))

		first, err := cli.ListTopics(t.Context(), &emptypb.Empty{})
		require.NoError(t, err)
		time.Sleep(time.Millisecond)
		second, err := cli.ListTopics(t.Context(), &emptypb.Empty{})
		require.NoError(t, err)
		assert.True(t, proto.Equal(first, second), "first %v, second %v", first, second)
	})

	t.Run("list subscribed topics with data", func(t *testing.T) {
		t.Parallel()

		database := database.Test(t)
		ctx := t.Context()
		topicID1 := validTopicID()
		seedCurrentTopic(t, ctx, database, topicID1, "Norway Weekly", 50)
		topicID2 := validTopicID()
		seedCurrentTopic(t, ctx, database, topicID2, "Bitcoin Weekly", 51)
		seedChainTopic(t, ctx, database, validTopicID(), "Other Weekly", 52)

		cli := miscv1connect.NewMiscServiceClient(apitests.RPC(t, database))

		resp, err := cli.ListTopics(t.Context(), &emptypb.Empty{})
		require.NoError(t, err)
		require.Len(t, resp.Topics, 4) // 2 seeded + 2 bootstrap defaults

		assert.True(t, lo.ContainsBy(resp.Topics, func(topic *miscv1.Topic) bool {
			return topic.Topic == topicID1.String()
		}), "topic 1 not found")
		assert.True(t, lo.ContainsBy(resp.Topics, func(topic *miscv1.Topic) bool {
			return topic.Topic == topicID2.String()
		}), "topic 2 not found")
	})

	t.Run("list a topic whose creation waits in the mempool", func(t *testing.T) {
		t.Parallel()

		database := database.Test(t)
		topicID := validTopicID()
		txid := persistPendingTopic(t, database, topicID, "Pending Topic")
		require.NoError(t, opreturns.SetTopicSubscribed(t.Context(), database, topicID, true))

		cli := miscv1connect.NewMiscServiceClient(apitests.RPC(t, database))

		resp, err := cli.ListTopics(t.Context(), &emptypb.Empty{})
		require.NoError(t, err)
		topic, ok := lo.Find(resp.Topics, func(tp *miscv1.Topic) bool { return tp.Topic == topicID.String() })
		require.True(t, ok)
		assert.Equal(t, "Pending Topic", topic.Name)
		assert.False(t, topic.Confirmed)
		assert.Equal(t, txid, topic.Txid)
	})
}

func TestService_TopicSubscriptions(t *testing.T) {
	t.Parallel()

	find := func(topics []*miscv1.Topic, topic opreturns.TopicID) (*miscv1.Topic, bool) {
		return lo.Find(topics, func(tp *miscv1.Topic) bool { return tp.Topic == topic.String() })
	}

	t.Run("a topic of another user stays out until a subscribe", func(t *testing.T) {
		t.Parallel()

		db := database.Test(t)
		ctx := t.Context()
		other := validTopicID()
		seedChainTopic(t, ctx, db, other, "Other Weekly", 60)
		seedCurrentNews(t, ctx, db, other, "Other story", "Body", 61, time.Now())
		cli := miscv1connect.NewMiscServiceClient(apitests.RPC(t, db))

		mine, err := cli.ListTopics(ctx, &emptypb.Empty{})
		require.NoError(t, err)
		_, ok := find(mine.Topics, other)
		assert.False(t, ok)
		assert.True(t, lo.EveryBy(mine.Topics, func(tp *miscv1.Topic) bool { return tp.Subscribed }))

		chain, err := cli.ListChainTopics(ctx, &emptypb.Empty{})
		require.NoError(t, err)
		listed, ok := find(chain.Topics, other)
		require.True(t, ok)
		assert.False(t, listed.Subscribed)
		assert.Equal(t, "Other Weekly", listed.Name)

		news, err := cli.ListCoinNews(ctx, &miscv1.ListCoinNewsRequest{})
		require.NoError(t, err)
		assert.Empty(t, news.CoinNews)

		_, err = cli.SetTopicSubscribed(ctx, &miscv1.SetTopicSubscribedRequest{Topic: other.String(), Subscribed: true})
		require.NoError(t, err)

		mine, err = cli.ListTopics(ctx, &emptypb.Empty{})
		require.NoError(t, err)
		listed, ok = find(mine.Topics, other)
		require.True(t, ok)
		assert.True(t, listed.Subscribed)
		news, err = cli.ListCoinNews(ctx, &miscv1.ListCoinNewsRequest{})
		require.NoError(t, err)
		require.Len(t, news.CoinNews, 1)
		assert.Equal(t, "Other story", news.CoinNews[0].Headline)

		_, err = cli.SetTopicSubscribed(ctx, &miscv1.SetTopicSubscribedRequest{Topic: other.String()})
		require.NoError(t, err)
		mine, err = cli.ListTopics(ctx, &emptypb.Empty{})
		require.NoError(t, err)
		_, ok = find(mine.Topics, other)
		assert.False(t, ok)
		news, err = cli.ListCoinNews(ctx, &miscv1.ListCoinNewsRequest{})
		require.NoError(t, err)
		assert.Empty(t, news.CoinNews)
	})

	t.Run("leave a default topic", func(t *testing.T) {
		t.Parallel()

		db := database.Test(t)
		ctx := t.Context()
		cli := miscv1connect.NewMiscServiceClient(apitests.RPC(t, db))

		_, err := cli.SetTopicSubscribed(ctx, &miscv1.SetTopicSubscribedRequest{Topic: "a1a1a1a1"})
		require.NoError(t, err)

		mine, err := cli.ListTopics(ctx, &emptypb.Empty{})
		require.NoError(t, err)
		require.Len(t, mine.Topics, 1)
		assert.Equal(t, "a2a2a2a2", mine.Topics[0].Topic)
	})

	t.Run("subscribe to a topic in the mempool", func(t *testing.T) {
		t.Parallel()

		db := database.Test(t)
		ctx := t.Context()
		topicID := validTopicID()
		persistPendingTopic(t, db, topicID, "Pending Topic")
		cli := miscv1connect.NewMiscServiceClient(apitests.RPC(t, db))

		_, err := cli.SetTopicSubscribed(ctx, &miscv1.SetTopicSubscribedRequest{Topic: topicID.String(), Subscribed: true})
		require.NoError(t, err)

		mine, err := cli.ListTopics(ctx, &emptypb.Empty{})
		require.NoError(t, err)
		listed, ok := find(mine.Topics, topicID)
		require.True(t, ok)
		assert.False(t, listed.Confirmed)
	})

	t.Run("reject a subscribe to a topic that no one created", func(t *testing.T) {
		t.Parallel()

		db := database.Test(t)
		cli := miscv1connect.NewMiscServiceClient(apitests.RPC(t, db))

		_, err := cli.SetTopicSubscribed(t.Context(), &miscv1.SetTopicSubscribedRequest{Topic: "c3c3c3c3", Subscribed: true})
		require.ErrorContains(t, err, "no topic c3c3c3c3 is in a block or in the mempool")
		require.Equal(t, connect.CodeNotFound, connect.CodeOf(err))
	})

	t.Run("reject a bad topic ID", func(t *testing.T) {
		t.Parallel()

		db := database.Test(t)
		cli := miscv1connect.NewMiscServiceClient(apitests.RPC(t, db))

		_, err := cli.SetTopicSubscribed(t.Context(), &miscv1.SetTopicSubscribedRequest{Topic: "c3c3"})
		require.Equal(t, connect.CodeInvalidArgument, connect.CodeOf(err))
	})

	t.Run("create a topic and subscribe to it", func(t *testing.T) {
		t.Parallel()

		mockOrch := mocks.NewMockWalletManagerServiceClient(gomock.NewController(t))
		apitests.ExpectOrchestratorReads(mockOrch)
		apitests.ExpectSends(mockOrch)
		db := database.Test(t)
		ctx := t.Context()
		topicID := validTopicID()
		cli := miscv1connect.NewMiscServiceClient(apitests.RPC(t, db, apitests.WithOrchestrator(mockOrch)))

		_, err := cli.CreateTopic(ctx, &miscv1.CreateTopicRequest{Topic: topicID.String(), Name: "New Topic", RetentionDays: 7})
		require.NoError(t, err)
		persistPendingTopic(t, db, topicID, "New Topic")

		mine, err := cli.ListTopics(ctx, &emptypb.Empty{})
		require.NoError(t, err)
		listed, ok := find(mine.Topics, topicID)
		require.True(t, ok)
		assert.True(t, listed.Subscribed)
	})
}

func TestService_ListCoinNews(t *testing.T) {
	t.Parallel()

	t.Run("list empty coin news", func(t *testing.T) {
		t.Parallel()

		database := database.Test(t)
		cli := miscv1connect.NewMiscServiceClient(apitests.RPC(t, database))

		resp, err := cli.ListCoinNews(t.Context(), &miscv1.ListCoinNewsRequest{})
		require.NoError(t, err)
		assert.Empty(t, resp.CoinNews)
	})

	t.Run("list coin news with data", func(t *testing.T) {
		t.Parallel()

		database := database.Test(t)
		ctx := t.Context()
		topicID1 := validTopicID()
		seedCurrentTopic(t, ctx, database, topicID1, "Test Topic 1", 1)
		topicID2 := validTopicID()
		seedCurrentTopic(t, ctx, database, topicID2, "Test Topic 2", 2)

		headline1 := "News Headline 1"
		seedCurrentNews(t, ctx, database, topicID1, headline1, "Content for news 1", 3, time.Now().Add(-2*time.Hour))

		headline2 := "News Headline 2"
		seedCurrentNews(t, ctx, database, topicID2, headline2, "Content for news 2", 4, time.Now().Add(-1*time.Hour))

		cli := miscv1connect.NewMiscServiceClient(apitests.RPC(t, database))

		resp, err := cli.ListCoinNews(t.Context(), &miscv1.ListCoinNewsRequest{})
		require.NoError(t, err)
		require.Len(t, resp.CoinNews, 2)

		// Equal fees list the newest first.
		assert.Equal(t, topicID2.String(), resp.CoinNews[0].Topic)
		assert.Equal(t, "News Headline 2", resp.CoinNews[0].Headline)
		assert.Equal(t, "Content for news 2", resp.CoinNews[0].Content)
		assert.Equal(t, topicID1.String(), resp.CoinNews[1].Topic)
		assert.Equal(t, "News Headline 1", resp.CoinNews[1].Headline)
		assert.Equal(t, "Content for news 1", resp.CoinNews[1].Content)
	})

	t.Run("list coin news filtered by topic", func(t *testing.T) {
		t.Parallel()

		database := database.Test(t)
		ctx := t.Context()

		firstTopicID := validTopicID()
		seedCurrentTopic(t, ctx, database, firstTopicID, "Test Topic 1", 1)

		secondTopicID := validTopicID()
		seedCurrentTopic(t, ctx, database, secondTopicID, "Test Topic 2", 2)

		headline1 := "News Headline 1"
		seedCurrentNews(t, ctx, database, firstTopicID, headline1, "Content for news 1", 3, time.Now())

		headline2 := "News Headline 2"
		seedCurrentNews(t, ctx, database, secondTopicID, headline2, "Content for news 2", 4, time.Now().Add(time.Second))

		cli := miscv1connect.NewMiscServiceClient(apitests.RPC(t, database))

		// Filter by topic
		topic := firstTopicID.String()
		resp, err := cli.ListCoinNews(t.Context(), &miscv1.ListCoinNewsRequest{
			Topic: &topic,
		})
		require.NoError(t, err)
		require.Len(t, resp.CoinNews, 1)
		assert.Equal(t, topic, resp.CoinNews[0].Topic)
		assert.Equal(t, "News Headline 1", resp.CoinNews[0].Headline)
	})

	t.Run("list coin news with equal fees newest first", func(t *testing.T) {
		t.Parallel()

		database := database.Test(t)
		ctx := t.Context()
		firstTopicID := validTopicID()
		seedCurrentTopic(t, ctx, database, firstTopicID, "Test Topic 1", 1)
		secondTopicID := validTopicID()
		seedCurrentTopic(t, ctx, database, secondTopicID, "Test Topic 2", 2)

		headline1 := "Old News"
		seedCurrentNews(t, ctx, database, firstTopicID, headline1, "Content for old news", 3, time.Now().Add(-3*time.Hour))

		headline2 := "Recent News"
		seedCurrentNews(t, ctx, database, secondTopicID, headline2, "Content for recent news", 4, time.Now().Add(-2*time.Hour))

		headline3 := "Latest News"
		seedCurrentNews(t, ctx, database, firstTopicID, headline3, "Content for latest news", 5, time.Now().Add(-1*time.Hour))

		cli := miscv1connect.NewMiscServiceClient(apitests.RPC(t, database))

		resp, err := cli.ListCoinNews(t.Context(), &miscv1.ListCoinNewsRequest{})
		require.NoError(t, err)
		require.Len(t, resp.CoinNews, 3)

		assert.Equal(t, "Latest News", resp.CoinNews[0].Headline)
		assert.Equal(t, "Recent News", resp.CoinNews[1].Headline)
		assert.Equal(t, "Old News", resp.CoinNews[2].Headline)
	})

	t.Run("list coin news limited to 100 entries", func(t *testing.T) {
		t.Parallel()

		database := database.Test(t)
		ctx := t.Context()
		firstTopicID := validTopicID()
		seedCurrentTopic(t, ctx, database, firstTopicID, "Test Topic 1", 1)

		secondTopicID := validTopicID()
		seedCurrentTopic(t, ctx, database, secondTopicID, "Test Topic 2", 2)

		seedCurrentNews(t, ctx, database, secondTopicID, "Quiet topic", "", 2, time.Now().Add(-time.Hour))
		for i := range 105 {
			headline := "News"
			seedCurrentNews(t, ctx, database, firstTopicID, headline, "Content for news", 3+i, time.Now().Add(time.Duration(i)*time.Second))
		}

		cli := miscv1connect.NewMiscServiceClient(apitests.RPC(t, database))

		resp, err := cli.ListCoinNews(t.Context(), &miscv1.ListCoinNewsRequest{})
		require.NoError(t, err)
		byTopic := lo.GroupBy(resp.CoinNews, func(n *miscv1.CoinNews) string { return n.Topic })
		assert.Len(t, byTopic[firstTopicID.String()], 100)
		require.Len(t, byTopic[secondTopicID.String()], 1)
		assert.Equal(t, "Quiet topic", byTopic[secondTopicID.String()][0].Headline)
	})

	t.Run("list coin news with its txid and vout", func(t *testing.T) {
		t.Parallel()

		database := database.Test(t)
		ctx := t.Context()
		topicID := validTopicID()
		seedCurrentTopic(t, ctx, database, topicID, "Test Topic", 1)
		seedCurrentNews(t, ctx, database, topicID, "Placed", "", 7, time.Now())

		cli := miscv1connect.NewMiscServiceClient(apitests.RPC(t, database))

		resp, err := cli.ListCoinNews(t.Context(), &miscv1.ListCoinNewsRequest{})
		require.NoError(t, err)
		require.Len(t, resp.CoinNews, 1)
		assert.Equal(t, fmt.Sprintf("%064x", 1007), resp.CoinNews[0].Txid)
		assert.EqualValues(t, 0, resp.CoinNews[0].Vout)
	})

	t.Run("list coin news with mempool stories and their fee", func(t *testing.T) {
		t.Parallel()

		database := database.Test(t)
		ctx := t.Context()
		topicID := validTopicID()
		seedCurrentTopic(t, ctx, database, topicID, "Test Topic", 1)
		seedCurrentNews(t, ctx, database, topicID, "Confirmed", "", 3, time.Now().Add(-time.Hour))

		payload, err := opreturns.EncodeNewsMessageWithOptions(topicID, "Pending", "pending body", opreturns.StoryOptions{URL: "https://example.com"})
		require.NoError(t, err)
		pendingTxID := fmt.Sprintf("%064x", 9001)
		require.NoError(t, opreturns.Persist(ctx, database, []opreturns.OPReturn{
			{TxID: pendingTxID, Vout: 1, Data: payload, Fee: 777},
		}))

		cli := miscv1connect.NewMiscServiceClient(apitests.RPC(t, database))

		resp, err := cli.ListCoinNews(t.Context(), &miscv1.ListCoinNewsRequest{})
		require.NoError(t, err)
		require.Len(t, resp.CoinNews, 2)
		pending := resp.CoinNews[0]
		assert.Equal(t, "Pending", pending.Headline)
		assert.Equal(t, "pending body", pending.Content)
		assert.Equal(t, "https://example.com", pending.Url)
		assert.EqualValues(t, 777, pending.FeeSats)
		assert.Equal(t, topicID.String(), pending.Topic)
		assert.Equal(t, pendingTxID, pending.Txid)
		assert.EqualValues(t, 1, pending.Vout)
		assert.Empty(t, pending.ItemId)
		assert.True(t, pending.Pending)
		assert.False(t, resp.CoinNews[1].Pending)

		height := uint32(500)
		require.NoError(t, opreturns.Persist(ctx, database, []opreturns.OPReturn{
			{TxID: pendingTxID, Vout: 1, Data: payload, Height: &height},
		}))
		resp, err = cli.ListCoinNews(t.Context(), &miscv1.ListCoinNewsRequest{})
		require.NoError(t, err)
		require.Len(t, resp.CoinNews, 2, "a story in a block that the parser did not finish stays pending")
		assert.True(t, resp.CoinNews[0].Pending)

		require.NoError(t, blocks.MarkBlocksProcessed(ctx, database, []blocks.ProcessedBlock{{Height: height, BlockTime: time.Now()}}))
		resp, err = cli.ListCoinNews(t.Context(), &miscv1.ListCoinNewsRequest{})
		require.NoError(t, err)
		require.Len(t, resp.CoinNews, 1)
		assert.Equal(t, "Confirmed", resp.CoinNews[0].Headline)
	})

	t.Run("list coin news adds mempool reactions to the totals", func(t *testing.T) {
		t.Parallel()

		database := database.Test(t)
		ctx := t.Context()
		topicID := validTopicID()
		seedCurrentTopic(t, ctx, database, topicID, "Test Topic", 1)
		seedCurrentNews(t, ctx, database, topicID, "Story", "", 3, time.Now().Add(-time.Hour))
		story := lo.Must(cnstore.ItemIDOf(fmt.Sprintf("%064x", 1003), 0))

		confirmedTxID := fmt.Sprintf("%064x", 9101)
		confirmed := lo.Must(coinnews.EncodeReaction(coinnews.Reaction{Parent: story, Emoji: "👍"}))
		height := uint32(200)
		require.NoError(t, opreturns.Persist(ctx, database, []opreturns.OPReturn{
			{TxID: confirmedTxID, Data: confirmed, Fee: 500, Height: &height},
		}))
		require.NoError(t, cnstore.Index(ctx, database, cnstore.IndexEnv{
			Pos:     cnstore.BlockPos{BlockHeight: height, BlockTime: time.Now(), TxID: confirmedTxID},
			TypeTag: coinnews.TypeReaction,
			Msg:     &coinnews.Reaction{Parent: story, Emoji: "👍"},
		}))

		require.NoError(t, opreturns.Persist(ctx, database, []opreturns.OPReturn{
			{TxID: fmt.Sprintf("%064x", 9102), Data: confirmed, Fee: 300},
			{TxID: fmt.Sprintf("%064x", 9103), Data: lo.Must(coinnews.EncodeReaction(coinnews.Reaction{Parent: story, Emoji: "🔥"})), Fee: 1000},
		}))

		cli := miscv1connect.NewMiscServiceClient(apitests.RPC(t, database))
		resp, err := cli.ListCoinNews(ctx, &miscv1.ListCoinNewsRequest{})
		require.NoError(t, err)
		require.Len(t, resp.CoinNews, 1)
		got := lo.Map(resp.CoinNews[0].Reactions, func(r *miscv1.Reaction, _ int) string {
			return fmt.Sprintf("%s %d", r.Emoji, r.FeeSats)
		})
		assert.Equal(t, []string{"🔥 1000", "👍 800"}, got)
	})

	t.Run("list comments adds the reactions of each comment", func(t *testing.T) {
		t.Parallel()

		database := database.Test(t)
		ctx := t.Context()
		topicID := validTopicID()
		seedCurrentTopic(t, ctx, database, topicID, "Test Topic", 1)
		seedCurrentNews(t, ctx, database, topicID, "Story", "", 3, time.Now().Add(-time.Hour))
		story := lo.Must(cnstore.ItemIDOf(fmt.Sprintf("%064x", 1003), 0))

		commentTxID := fmt.Sprintf("%064x", 9200)
		require.NoError(t, cnstore.Index(ctx, database, cnstore.IndexEnv{
			Pos:     cnstore.BlockPos{BlockHeight: 201, BlockTime: time.Now(), TxID: commentTxID},
			TypeTag: coinnews.TypeComment,
			Msg: &coinnews.Comment{Parent: story, TLVs: []coinnews.TLV{
				{Tag: coinnews.TLVBody, Value: []byte("A comment")},
			}},
		}))
		comment := lo.Must(cnstore.ItemIDOf(commentTxID, 0))

		confirmedTxID := fmt.Sprintf("%064x", 9201)
		thumbs := lo.Must(coinnews.EncodeReaction(coinnews.Reaction{Parent: comment, Emoji: "👍"}))
		height := uint32(202)
		require.NoError(t, opreturns.Persist(ctx, database, []opreturns.OPReturn{
			{TxID: confirmedTxID, Data: thumbs, Fee: 500, Height: &height},
		}))
		require.NoError(t, cnstore.Index(ctx, database, cnstore.IndexEnv{
			Pos:     cnstore.BlockPos{BlockHeight: height, BlockTime: time.Now(), TxID: confirmedTxID},
			TypeTag: coinnews.TypeReaction,
			Msg:     &coinnews.Reaction{Parent: comment, Emoji: "👍"},
		}))
		require.NoError(t, opreturns.Persist(ctx, database, []opreturns.OPReturn{
			{TxID: fmt.Sprintf("%064x", 9202), Data: thumbs, Fee: 300},
			{TxID: fmt.Sprintf("%064x", 9203), Data: lo.Must(coinnews.EncodeReaction(coinnews.Reaction{Parent: comment, Emoji: "🔥"})), Fee: 1000},
			{TxID: fmt.Sprintf("%064x", 9204), Data: lo.Must(coinnews.EncodeReaction(coinnews.Reaction{Parent: story, Emoji: "💯"})), Fee: 700},
		}))

		cli := miscv1connect.NewMiscServiceClient(apitests.RPC(t, database))
		resp, err := cli.ListComments(ctx, &miscv1.ListCommentsRequest{ItemId: story.String()})
		require.NoError(t, err)
		require.Len(t, resp.Comments, 1)
		assert.Equal(t, comment.String(), resp.Comments[0].ItemId)
		got := lo.Map(resp.Comments[0].Reactions, func(r *miscv1.Reaction, _ int) string {
			return fmt.Sprintf("%s %d", r.Emoji, r.FeeSats)
		})
		assert.Equal(t, []string{"🔥 1000", "👍 800"}, got)
	})
}

// seedCurrentTopic indexes a topic creation and subscribes to the topic.
func seedCurrentTopic(
	t *testing.T, ctx context.Context, db *sql.DB,
	topic opreturns.TopicID, name string, height int,
) {
	t.Helper()
	seedChainTopic(t, ctx, db, topic, name, height)
	require.NoError(t, opreturns.SetTopicSubscribed(ctx, db, topic, true))
}

// seedChainTopic indexes a topic creation of another user.
func seedChainTopic(
	t *testing.T, ctx context.Context, db *sql.DB,
	topic opreturns.TopicID, name string, height int,
) {
	t.Helper()
	var ct coinnews.Topic
	copy(ct[:], topic[:])
	require.NoError(t, cnstore.Index(ctx, db, cnstore.IndexEnv{
		Pos: cnstore.BlockPos{
			BlockHeight: uint32(height),
			TxIndex:     0,
			VoutIndex:   0,
			BlockTime:   time.Now(),
			TxID:        fmt.Sprintf("%064x", height),
		},
		TypeTag: coinnews.TypeTopicCreation,
		Msg: &coinnews.TopicCreation{
			Topic:         ct,
			RetentionDays: 7,
			Name:          name,
		},
	}))
}

func seedCurrentNews(
	t *testing.T, ctx context.Context, db *sql.DB,
	topic opreturns.TopicID, headline, content string, order int, blockTime time.Time,
) {
	t.Helper()
	var ct coinnews.Topic
	copy(ct[:], topic[:])
	story := &coinnews.Story{Topic: ct, Headline: headline}
	if content != "" {
		story.TLVs = append(story.TLVs, coinnews.TLV{Tag: coinnews.TLVBody, Value: []byte(content)})
	}
	require.NoError(t, cnstore.Index(ctx, db, cnstore.IndexEnv{
		Pos: cnstore.BlockPos{
			BlockHeight: uint32(100 + order),
			TxIndex:     uint32(order),
			VoutIndex:   0,
			BlockTime:   blockTime,
			TxID:        fmt.Sprintf("%064x", 1000+order),
		},
		TypeTag: coinnews.TypeStory,
		Msg:     story,
	}))
}

func validTopicID() opreturns.TopicID {
	buf := make([]byte, opreturns.TopicIdLength)
	if _, err := rand.Read(buf); err != nil {
		panic(err)
	}
	return opreturns.TopicID(buf)
}

func TestService_TimestampFile(t *testing.T) {
	t.Parallel()

	t.Run("timestamp file success", func(t *testing.T) {
		t.Parallel()

		ctrl := gomock.NewController(t)
		mockOrch := mocks.NewMockWalletManagerServiceClient(ctrl)
		apitests.ExpectOrchestratorReads(mockOrch)

		mockOrch.EXPECT().
			SendTransaction(gomock.Any(), gomock.Any()).
			Return(&orchpb.SendTransactionResponse{Txid: "timestamp-txid"}, nil)

		database := database.Test(t)
		cli := miscv1connect.NewMiscServiceClient(apitests.RPC(t, database, apitests.WithOrchestrator(mockOrch)))

		resp, err := cli.TimestampFile(t.Context(), &miscv1.TimestampFileRequest{
			Filename: "test-document.pdf",
			FileData: []byte("This is the content of the test document"),
		})
		require.NoError(t, err)
		assert.NotEmpty(t, resp.Id)
		assert.NotEmpty(t, resp.FileHash)
		assert.NotEmpty(t, resp.Txid)
	})

	t.Run("timestamp file with empty filename", func(t *testing.T) {
		t.Parallel()

		database := database.Test(t)
		cli := miscv1connect.NewMiscServiceClient(apitests.RPC(t, database))

		_, err := cli.TimestampFile(t.Context(), &miscv1.TimestampFileRequest{
			Filename: "",
			FileData: []byte("content"),
		})
		require.ErrorContains(t, err, "filename must be set")
	})

	t.Run("timestamp file with empty file data", func(t *testing.T) {
		t.Parallel()

		database := database.Test(t)
		cli := miscv1connect.NewMiscServiceClient(apitests.RPC(t, database))

		_, err := cli.TimestampFile(t.Context(), &miscv1.TimestampFileRequest{
			Filename: "test.pdf",
			FileData: []byte{},
		})
		require.ErrorContains(t, err, "file data must be set")
	})

	t.Run("timestamp same file twice returns same timestamp", func(t *testing.T) {
		t.Parallel()

		ctrl := gomock.NewController(t)
		mockOrch := mocks.NewMockWalletManagerServiceClient(ctrl)
		apitests.ExpectOrchestratorReads(mockOrch)

		// Only one transaction should be sent
		mockOrch.EXPECT().
			SendTransaction(gomock.Any(), gomock.Any()).
			Return(&orchpb.SendTransactionResponse{Txid: "timestamp-txid"}, nil).
			Times(1)

		database := database.Test(t)
		cli := miscv1connect.NewMiscServiceClient(apitests.RPC(t, database, apitests.WithOrchestrator(mockOrch)))

		fileData := []byte("duplicate content")

		// First timestamp
		resp1, err := cli.TimestampFile(t.Context(), &miscv1.TimestampFileRequest{
			Filename: "first.pdf",
			FileData: fileData,
		})
		require.NoError(t, err)

		// Second timestamp with same content
		resp2, err := cli.TimestampFile(t.Context(), &miscv1.TimestampFileRequest{
			Filename: "second.pdf",
			FileData: fileData,
		})
		require.NoError(t, err)

		// Should return the same timestamp ID and hash
		assert.Equal(t, resp1.Id, resp2.Id)
		assert.Equal(t, resp1.FileHash, resp2.FileHash)
	})
}

func TestService_ListTimestamps(t *testing.T) {
	t.Parallel()

	t.Run("list empty timestamps", func(t *testing.T) {
		t.Parallel()

		ctrl := gomock.NewController(t)
		mockBitcoind := mocks.NewMockBitcoinServiceClient(ctrl)

		// Background operations
		mockBitcoind.EXPECT().
			ListWallets(gomock.Any(), gomock.Any()).
			Return(&connectv1.Response[corepb.ListWalletsResponse]{
				Msg: &corepb.ListWalletsResponse{Wallets: []string{}},
			}, nil).
			AnyTimes()
		mockBitcoind.EXPECT().
			CreateWallet(gomock.Any(), gomock.Any()).
			Return(&connectv1.Response[corepb.CreateWalletResponse]{
				Msg: &corepb.CreateWalletResponse{Name: "test_wallet"},
			}, nil).
			AnyTimes()
		// Required for ListTimestamps to get current block height
		mockBitcoind.EXPECT().
			GetBlockchainInfo(gomock.Any(), gomock.Any()).
			Return(&connectv1.Response[corepb.GetBlockchainInfoResponse]{
				Msg: &corepb.GetBlockchainInfoResponse{
					Chain:  "signet",
					Blocks: 1000,
				},
			}, nil).
			AnyTimes()

		database := database.Test(t)
		cli := miscv1connect.NewMiscServiceClient(apitests.RPC(t, database, apitests.WithBitcoind(mockBitcoind)))

		resp, err := cli.ListTimestamps(t.Context(), &emptypb.Empty{})
		require.NoError(t, err)
		assert.Empty(t, resp.Timestamps)
	})

	t.Run("list timestamps with data", func(t *testing.T) {
		t.Parallel()

		ctrl := gomock.NewController(t)
		mockOrch := mocks.NewMockWalletManagerServiceClient(ctrl)
		apitests.ExpectOrchestratorReads(mockOrch)
		mockBitcoind := mocks.NewMockBitcoinServiceClient(ctrl)

		mockOrch.EXPECT().
			SendTransaction(gomock.Any(), gomock.Any()).
			Return(&orchpb.SendTransactionResponse{Txid: "timestamp-txid-1"}, nil).
			Times(2)

		// Background operations
		mockBitcoind.EXPECT().
			ListWallets(gomock.Any(), gomock.Any()).
			Return(&connectv1.Response[corepb.ListWalletsResponse]{
				Msg: &corepb.ListWalletsResponse{Wallets: []string{}},
			}, nil).
			AnyTimes()
		mockBitcoind.EXPECT().
			CreateWallet(gomock.Any(), gomock.Any()).
			Return(&connectv1.Response[corepb.CreateWalletResponse]{
				Msg: &corepb.CreateWalletResponse{Name: "test_wallet"},
			}, nil).
			AnyTimes()
		// Required for ListTimestamps to get current block height
		mockBitcoind.EXPECT().
			GetBlockchainInfo(gomock.Any(), gomock.Any()).
			Return(&connectv1.Response[corepb.GetBlockchainInfoResponse]{
				Msg: &corepb.GetBlockchainInfoResponse{
					Chain:  "signet",
					Blocks: 1000,
				},
			}, nil).
			AnyTimes()

		database := database.Test(t)
		cli := miscv1connect.NewMiscServiceClient(apitests.RPC(t, database,
			apitests.WithOrchestrator(mockOrch),
			apitests.WithBitcoind(mockBitcoind),
		))

		// Create some timestamps
		_, err := cli.TimestampFile(t.Context(), &miscv1.TimestampFileRequest{
			Filename: "file1.pdf",
			FileData: []byte("content 1"),
		})
		require.NoError(t, err)

		_, err = cli.TimestampFile(t.Context(), &miscv1.TimestampFileRequest{
			Filename: "file2.pdf",
			FileData: []byte("content 2"),
		})
		require.NoError(t, err)

		resp, err := cli.ListTimestamps(t.Context(), &emptypb.Empty{})
		require.NoError(t, err)
		require.Len(t, resp.Timestamps, 2)
	})
}

func TestService_ListTimestampsBlockHeight(t *testing.T) {
	t.Parallel()

	t.Run("a failed Core read returns the error", func(t *testing.T) {
		t.Parallel()

		ctrl := gomock.NewController(t)
		mockBitcoind := mocks.NewMockBitcoinServiceClient(ctrl)
		apitests.ExpectCoreWalletSetup(mockBitcoind)
		mockBitcoind.EXPECT().
			GetBlockchainInfo(gomock.Any(), gomock.Any()).
			Return(nil, connectv1.NewError(connectv1.CodeUnavailable, errors.New("core is down"))).
			AnyTimes()

		cli := miscv1connect.NewMiscServiceClient(apitests.RPC(t, database.Test(t), apitests.WithBitcoind(mockBitcoind)))

		_, err := cli.ListTimestamps(t.Context(), &emptypb.Empty{})
		require.ErrorContains(t, err, "core is down")
	})

	t.Run("light mode reads no Core", func(t *testing.T) {
		t.Parallel()

		ctrl := gomock.NewController(t)
		mockOrch := mocks.NewMockWalletManagerServiceClient(ctrl)
		mockOrch.EXPECT().
			GetNodeMode(gomock.Any(), gomock.Any()).
			Return(&orchpb.GetNodeModeResponse{Mode: orchpb.NodeMode_NODE_MODE_LIGHT}, nil).
			AnyTimes()
		apitests.ExpectOrchestratorReads(mockOrch)
		mockBitcoind := mocks.NewMockBitcoinServiceClient(ctrl)
		apitests.ExpectCoreWalletSetup(mockBitcoind)

		cli := miscv1connect.NewMiscServiceClient(apitests.RPC(t, database.Test(t),
			apitests.WithOrchestrator(mockOrch),
			apitests.WithBitcoind(mockBitcoind),
		))

		resp, err := cli.ListTimestamps(t.Context(), &emptypb.Empty{})
		require.NoError(t, err)
		assert.Empty(t, resp.Timestamps)
	})
}

func TestService_VerifyTimestamp(t *testing.T) {
	t.Parallel()

	t.Run("verify non-existent timestamp", func(t *testing.T) {
		t.Parallel()

		database := database.Test(t)
		cli := miscv1connect.NewMiscServiceClient(apitests.RPC(t, database))

		_, err := cli.VerifyTimestamp(t.Context(), &miscv1.VerifyTimestampRequest{
			FileData: []byte("unknown content"),
		})
		require.Equal(t, connect.CodeNotFound, connect.CodeOf(err))
	})

	t.Run("verify with empty file data", func(t *testing.T) {
		t.Parallel()

		database := database.Test(t)
		cli := miscv1connect.NewMiscServiceClient(apitests.RPC(t, database))

		_, err := cli.VerifyTimestamp(t.Context(), &miscv1.VerifyTimestampRequest{
			FileData: []byte{},
		})
		require.ErrorContains(t, err, "file data must be set")
	})

	t.Run("verify accepts only a confirmed timestamp", func(t *testing.T) {
		t.Parallel()

		ctrl := gomock.NewController(t)
		mockOrch := mocks.NewMockWalletManagerServiceClient(ctrl)
		apitests.ExpectOrchestratorReads(mockOrch)
		mockBitcoind := mocks.NewMockBitcoinServiceClient(ctrl)

		mockOrch.EXPECT().
			SendTransaction(gomock.Any(), gomock.Any()).
			Return(&orchpb.SendTransactionResponse{Txid: "timestamp-txid"}, nil)

		// Background operations
		mockBitcoind.EXPECT().
			ListWallets(gomock.Any(), gomock.Any()).
			Return(&connectv1.Response[corepb.ListWalletsResponse]{
				Msg: &corepb.ListWalletsResponse{Wallets: []string{}},
			}, nil).
			AnyTimes()
		mockBitcoind.EXPECT().
			CreateWallet(gomock.Any(), gomock.Any()).
			Return(&connectv1.Response[corepb.CreateWalletResponse]{
				Msg: &corepb.CreateWalletResponse{Name: "test_wallet"},
			}, nil).
			AnyTimes()
		// Required for VerifyTimestamp to get current block height
		mockBitcoind.EXPECT().
			GetBlockchainInfo(gomock.Any(), gomock.Any()).
			Return(&connectv1.Response[corepb.GetBlockchainInfoResponse]{
				Msg: &corepb.GetBlockchainInfoResponse{
					Chain:  "signet",
					Blocks: 1000,
				},
			}, nil).
			AnyTimes()

		database := database.Test(t)
		cli := miscv1connect.NewMiscServiceClient(apitests.RPC(t, database,
			apitests.WithOrchestrator(mockOrch),
			apitests.WithBitcoind(mockBitcoind),
		))

		fileData := []byte("content to verify")

		// First create the timestamp
		_, err := cli.TimestampFile(t.Context(), &miscv1.TimestampFileRequest{
			Filename: "verify-test.pdf",
			FileData: fileData,
		})
		require.NoError(t, err)

		verify := func() (*miscv1.VerifyTimestampResponse, error) {
			return cli.VerifyTimestamp(t.Context(), &miscv1.VerifyTimestampRequest{
				FileData: fileData,
			})
		}

		_, err = verify()
		require.ErrorContains(t, err, "the timestamp is not confirmed yet")
		assert.Equal(t, connect.CodeFailedPrecondition, connect.CodeOf(err))

		rows, err := timestamps.List(t.Context(), database)
		require.NoError(t, err)
		require.Len(t, rows, 1)

		require.NoError(t, timestamps.Update(t.Context(), database, rows[0].ID, nil, nil, timestamps.StatusFailed, nil))
		_, err = verify()
		require.ErrorContains(t, err, "the timestamp transaction failed")
		assert.Equal(t, connect.CodeFailedPrecondition, connect.CodeOf(err))

		confirmedAt := time.Now()
		height := int64(990)
		require.NoError(t, timestamps.Update(t.Context(), database, rows[0].ID, nil, &height, timestamps.StatusConfirmed, &confirmedAt))
		resp, err := verify()
		require.NoError(t, err)
		assert.NotNil(t, resp.Timestamp)
		assert.Contains(t, resp.Message, "verified")
	})
}

// signedComment encodes a comment on parent, signed by the identity of db.
func signedComment(t *testing.T, db *sql.DB, parent coinnews.ItemID, body string) []byte {
	t.Helper()
	return signedCommentTLVs(t, db, parent, []coinnews.TLV{{Tag: coinnews.TLVBody, Value: []byte(body)}})
}

// signedCommentTLVs encodes a comment with tlvs on parent, signed by the identity of db.
func signedCommentTLVs(t *testing.T, db *sql.DB, parent coinnews.ItemID, tlvs []coinnews.TLV) []byte {
	t.Helper()
	priv, xpk, err := cnstore.LoadOrCreateIdentity(t.Context(), db)
	require.NoError(t, err)
	blob, err := coinnews.SerialiseTLVs(tlvs)
	require.NoError(t, err)
	digest := coinnews.CommentSigHash(parent, blob)
	sig, err := schnorr.Sign(priv, digest[:])
	require.NoError(t, err)
	comment := coinnews.Comment{Parent: parent, AuthorXPK: xpk, TLVs: tlvs}
	copy(comment.Sig[:], sig.Serialize())
	data, err := coinnews.EncodeComment(comment)
	require.NoError(t, err)
	return data
}

func TestService_CoinNewsTextFromTheChain(t *testing.T) {
	t.Parallel()
	ctx := t.Context()
	db := database.Test(t)
	cli := miscv1connect.NewMiscServiceClient(apitests.RPC(t, db))

	topic := opreturns.TopicID{0xe1, 0xe1, 0xe1, 0xe1}
	seedCurrentTopic(t, ctx, db, topic, "Caf\xe9\nnews", 1)
	noName := opreturns.TopicID{0xe2, 0xe2, 0xe2, 0xe2}
	seedChainTopic(t, ctx, db, noName, "", 2)
	storyTxID := fmt.Sprintf("%064x", 500)
	storyID, err := cnstore.ItemIDOf(storyTxID, 0)
	require.NoError(t, err)
	index := func(height uint32, txid string, tag coinnews.TypeTag, msg any) {
		require.NoError(t, cnstore.Index(ctx, db, cnstore.IndexEnv{
			Pos:     cnstore.BlockPos{BlockHeight: height, BlockTime: time.Now(), TxID: txid},
			TypeTag: tag,
			Msg:     msg,
		}))
	}
	index(3, storyTxID, coinnews.TypeStory, &coinnews.Story{
		Topic:    coinnews.Topic(topic),
		Headline: "Head\x00line \xff",
		TLVs: []coinnews.TLV{
			{Tag: coinnews.TLVBody, Value: []byte("one\n\xfe")},
			{Tag: coinnews.TLVURL, Value: []byte("http://example.org/\xff")},
		},
	})
	bad := []coinnews.TLV{
		{Tag: coinnews.TLVBody, Value: []byte("body \xff")},
		{Tag: coinnews.TLVURL, Value: []byte("http://example.org/\xff")},
		{Tag: coinnews.TLVLang, Value: []byte("\xff")},
		{Tag: coinnews.TLVReplyQuote, Value: []byte("\xff")},
	}
	index(4, fmt.Sprintf("%064x", 501), coinnews.TypeComment, &coinnews.Comment{Parent: storyID, TLVs: bad})
	require.NoError(t, opreturns.Persist(ctx, db, []opreturns.OPReturn{{
		TxID: fmt.Sprintf("%064x", 502),
		Data: signedCommentTLVs(t, db, storyID, bad),
	}}))

	topics, err := cli.ListChainTopics(ctx, &emptypb.Empty{})
	require.NoError(t, err)
	names := lo.SliceToMap(topics.Topics, func(t *miscv1.Topic) (string, string) { return t.Topic, t.Name })
	assert.Equal(t, "Caf\ufffd news", names[topic.String()])
	assert.Equal(t, noName.String(), names[noName.String()])
	_, err = cli.ListTopics(ctx, &emptypb.Empty{})
	require.NoError(t, err)

	news, err := cli.ListCoinNews(ctx, &miscv1.ListCoinNewsRequest{})
	require.NoError(t, err)
	require.Len(t, news.CoinNews, 1)
	assert.Equal(t, "Head line \ufffd", news.CoinNews[0].Headline)
	assert.Equal(t, "one\n\ufffd", news.CoinNews[0].Content)
	assert.Equal(t, "http://example.org/\ufffd", news.CoinNews[0].Url)

	thread, err := cli.ListComments(ctx, &miscv1.ListCommentsRequest{ItemId: storyID.String()})
	require.NoError(t, err)
	require.Len(t, thread.Comments, 2)
	for _, comment := range thread.Comments {
		assert.Equal(t, "body \ufffd", comment.Body)
		assert.Equal(t, "http://example.org/\ufffd", comment.Url)
	}
}

func TestService_ListOPReturnTexts(t *testing.T) {
	t.Parallel()

	db := database.Test(t)
	topic, err := opreturns.ValidNewsTopicID("a1a1a1a1")
	require.NoError(t, err)
	story, err := opreturns.EncodeNewsMessageNewFormat(topic, "QA headline", "QA body")
	require.NoError(t, err)
	require.NoError(t, opreturns.Persist(t.Context(), db, []opreturns.OPReturn{
		{TxID: "news", Vout: 1, Data: story},
		{TxID: "outside", Vout: 0, Data: []byte("outside op_return")},
	}))
	cli := miscv1connect.NewMiscServiceClient(apitests.RPC(t, db))

	resp, err := cli.ListOPReturnTexts(t.Context(), &miscv1.ListOPReturnTextsRequest{Txids: []string{"news", "outside", "payment"}})
	require.NoError(t, err)
	assert.Equal(t, map[string]string{"news": "QA headline", "outside": "outside op_return"}, resp.Texts)
}
