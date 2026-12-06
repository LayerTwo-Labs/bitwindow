package misc_test

import (
	"errors"
	"strings"
	"testing"
	"time"

	"github.com/btcsuite/btcd/btcutil"
	"github.com/samber/lo"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
	"go.uber.org/mock/gomock"
	"google.golang.org/protobuf/types/known/emptypb"

	"github.com/LayerTwo-Labs/sidesail/bitwindow/server/database"
	miscv1 "github.com/LayerTwo-Labs/sidesail/bitwindow/server/gen/misc/v1"
	"github.com/LayerTwo-Labs/sidesail/bitwindow/server/gen/misc/v1/miscv1connect"
	cnstore "github.com/LayerTwo-Labs/sidesail/bitwindow/server/models/coinnews"
	"github.com/LayerTwo-Labs/sidesail/bitwindow/server/models/opreturns"
	"github.com/LayerTwo-Labs/sidesail/bitwindow/server/tests/apitests"
	"github.com/LayerTwo-Labs/sidesail/bitwindow/server/tests/mocks"
	coinnews "github.com/LayerTwo-Labs/sidesail/coinnews/codec"
	orchpb "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/walletmanager/v1"
)

// lightWallet is an orchestrator in light mode that answers sends.
func lightWallet(t *testing.T) (*mocks.MockWalletManagerServiceClient, *apitests.Sends) {
	t.Helper()
	orch := mocks.NewMockWalletManagerServiceClient(gomock.NewController(t))
	orch.EXPECT().
		GetNodeMode(gomock.Any(), gomock.Any()).
		Return(&orchpb.GetNodeModeResponse{Mode: orchpb.NodeMode_NODE_MODE_LIGHT}, nil).
		AnyTimes()
	apitests.ExpectOrchestratorReads(orch)
	return orch, apitests.ExpectSends(orch)
}

// seededStory indexes a story in a subscribed topic and returns its ItemID.
func seededStory(t *testing.T, cli miscv1connect.MiscServiceClient, topic opreturns.TopicID) string {
	t.Helper()
	news, err := cli.ListCoinNews(t.Context(), &miscv1.ListCoinNewsRequest{Topic: lo.ToPtr(topic.String())})
	require.NoError(t, err)
	require.Len(t, news.CoinNews, 1)
	return news.CoinNews[0].ItemId
}

func TestService_NewsShowsAtOnce(t *testing.T) {
	t.Parallel()

	t.Run("a light wallet sees its comment before a block holds it", func(t *testing.T) {
		t.Parallel()
		db := database.Test(t)
		topic := validTopicID()
		seedCurrentTopic(t, t.Context(), db, topic, "Topic", 50)
		seedCurrentNews(t, t.Context(), db, topic, "A story", "", 1, time.Now())
		orch, sends := lightWallet(t)
		sends.OpReturnVout = 2
		sends.FeeSats = 1234
		cli := miscv1connect.NewMiscServiceClient(apitests.RPC(t, db, apitests.WithOrchestrator(orch)))
		story := seededStory(t, cli, topic)

		sent, err := cli.CommentNews(t.Context(), &miscv1.CommentNewsRequest{ParentId: story, Body: "first", FeeSats: 1234})
		require.NoError(t, err)

		thread, err := cli.ListComments(t.Context(), &miscv1.ListCommentsRequest{ItemId: story})
		require.NoError(t, err)
		require.Len(t, thread.Comments, 1)
		comment := thread.Comments[0]
		assert.True(t, comment.Pending)
		assert.Equal(t, "first", comment.Body)
		assert.EqualValues(t, 1234, comment.FeeSats)
		id, err := cnstore.ItemIDOf(sent.Txid, 2)
		require.NoError(t, err)
		assert.Equal(t, id.String(), comment.ItemId, "the ItemID names the vout of the OP_RETURN")

		comments := func() int {
			thread, err := cli.ListComments(t.Context(), &miscv1.ListCommentsRequest{ItemId: story})
			require.NoError(t, err)
			return len(thread.Comments)
		}
		sends.Confirm(sent.Txid, 5)
		assert.Equal(t, 1, comments(), "the indexer can lag a few blocks")
		sends.Confirm(sent.Txid, 6)
		assert.Zero(t, comments(), "the indexer holds a comment six blocks deep")
	})

	t.Run("a light wallet stops the count of a reaction when its block arrives", func(t *testing.T) {
		t.Parallel()
		db := database.Test(t)
		topic := validTopicID()
		seedCurrentTopic(t, t.Context(), db, topic, "Topic", 50)
		seedCurrentNews(t, t.Context(), db, topic, "A story", "", 1, time.Now())
		orch, sends := lightWallet(t)
		sends.FeeSats = 8000
		cli := miscv1connect.NewMiscServiceClient(apitests.RPC(t, db, apitests.WithOrchestrator(orch)))
		story := seededStory(t, cli, topic)

		sent, err := cli.ReactNews(t.Context(), &miscv1.ReactNewsRequest{ParentId: story, Emoji: "👍", FeeSats: 8000})
		require.NoError(t, err)

		reactions := func() []*miscv1.Reaction {
			news, err := cli.ListCoinNews(t.Context(), &miscv1.ListCoinNewsRequest{Topic: lo.ToPtr(topic.String())})
			require.NoError(t, err)
			require.Len(t, news.CoinNews, 1)
			return news.CoinNews[0].Reactions
		}
		require.Len(t, reactions(), 1)
		assert.EqualValues(t, 8000, reactions()[0].FeeSats)

		sends.Confirm(sent.Txid, 1)
		assert.Empty(t, reactions(), "the indexer total counts a confirmed reaction")
	})

	t.Run("a light wallet keeps its topic after the block", func(t *testing.T) {
		t.Parallel()
		orch, sends := lightWallet(t)
		cli := miscv1connect.NewMiscServiceClient(apitests.RPC(t, database.Test(t), apitests.WithOrchestrator(orch)))
		topic := validTopicID()

		sent, err := cli.CreateTopic(t.Context(), &miscv1.CreateTopicRequest{Topic: topic.String(), Name: "Mine", RetentionDays: 7})
		require.NoError(t, err)
		sends.Confirm(sent.Txid, 100)
		_, err = cli.ListCoinNews(t.Context(), &miscv1.ListCoinNewsRequest{})
		require.NoError(t, err)

		topics, err := cli.ListTopics(t.Context(), &emptypb.Empty{})
		require.NoError(t, err)
		assert.True(t, lo.ContainsBy(topics.Topics, func(got *miscv1.Topic) bool { return got.Topic == topic.String() }))
	})

	t.Run("a light wallet reads its news when the chain source fails", func(t *testing.T) {
		t.Parallel()
		db := database.Test(t)
		topic := validTopicID()
		seedCurrentTopic(t, t.Context(), db, topic, "Topic", 50)
		seedCurrentNews(t, t.Context(), db, topic, "A story", "", 1, time.Now())
		orch, sends := lightWallet(t)
		cli := miscv1connect.NewMiscServiceClient(apitests.RPC(t, db, apitests.WithOrchestrator(orch)))
		story := seededStory(t, cli, topic)
		_, err := cli.CommentNews(t.Context(), &miscv1.CommentNewsRequest{ParentId: story, Body: "first", FeeSats: 1000})
		require.NoError(t, err)

		sends.FailDetails(errors.New("electrum is down"))
		thread, err := cli.ListComments(t.Context(), &miscv1.ListCommentsRequest{ItemId: story})
		require.NoError(t, err)
		require.Len(t, thread.Comments, 1)
		assert.True(t, thread.Comments[0].Pending)
	})

	t.Run("a full node keeps its pending rows for the parser", func(t *testing.T) {
		t.Parallel()
		db := database.Test(t)
		topic := validTopicID()
		seedCurrentTopic(t, t.Context(), db, topic, "Topic", 50)
		seedCurrentNews(t, t.Context(), db, topic, "A story", "", 1, time.Now())
		orch := mocks.NewMockWalletManagerServiceClient(gomock.NewController(t))
		apitests.ExpectOrchestratorReads(orch)
		orch.EXPECT().GetTransactionDetails(gomock.Any(), gomock.Any()).Times(0)
		cli := miscv1connect.NewMiscServiceClient(apitests.RPC(t, db, apitests.WithOrchestrator(orch)))
		story := seededStory(t, cli, topic)

		payload := signedComment(t, db, lo.Must(coinnews.ParseItemID(story)), "from the mempool")
		require.NoError(t, opreturns.Persist(t.Context(), db, []opreturns.OPReturn{
			{TxID: strings.Repeat("ab", 32), Data: payload, Fee: btcutil.Amount(500)},
		}))

		thread, err := cli.ListComments(t.Context(), &miscv1.ListCommentsRequest{ItemId: story})
		require.NoError(t, err)
		require.Len(t, thread.Comments, 1)
		assert.True(t, thread.Comments[0].Pending)
	})
}
