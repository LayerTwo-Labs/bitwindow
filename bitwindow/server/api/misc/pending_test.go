package misc_test

import (
	"errors"
	"fmt"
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

// lightWallets is lightWallet with more wallets beside the active fixture wallet.
func lightWallets(t *testing.T, others ...*orchpb.WalletMetadata) (*mocks.MockWalletManagerServiceClient, *apitests.Sends) {
	t.Helper()
	orch := mocks.NewMockWalletManagerServiceClient(gomock.NewController(t))
	orch.EXPECT().
		GetNodeMode(gomock.Any(), gomock.Any()).
		Return(&orchpb.GetNodeModeResponse{Mode: orchpb.NodeMode_NODE_MODE_LIGHT}, nil).
		AnyTimes()
	active := &orchpb.WalletMetadata{Id: apitests.FixtureWalletID, Name: "Test Wallet", WalletType: orchpb.WalletType_WALLET_TYPE_ELECTRUM}
	orch.EXPECT().
		ListWallets(gomock.Any(), gomock.Any()).
		Return(&orchpb.ListWalletsResponse{Wallets: append(others, active), ActiveWalletId: active.Id}, nil).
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

	t.Run("a light wallet forgets a news send that a replacement took the place of", func(t *testing.T) {
		t.Parallel()
		db := database.Test(t)
		topic := validTopicID()
		seedCurrentTopic(t, t.Context(), db, topic, "Topic", 50)
		seedCurrentNews(t, t.Context(), db, topic, "A story", "", 1, time.Now())
		orch, sends := lightWallet(t)
		sends.FeeSats = 8000
		cli := miscv1connect.NewMiscServiceClient(apitests.RPC(t, db, apitests.WithOrchestrator(orch)))
		story := seededStory(t, cli, topic)
		comment, err := cli.CommentNews(t.Context(), &miscv1.CommentNewsRequest{ParentId: story, Body: "first", FeeSats: 8000})
		require.NoError(t, err)
		reaction, err := cli.ReactNews(t.Context(), &miscv1.ReactNewsRequest{ParentId: story, Emoji: "👍", FeeSats: 8000})
		require.NoError(t, err)

		sends.Replace(comment.Txid)
		sends.Replace(reaction.Txid)
		thread, err := cli.ListComments(t.Context(), &miscv1.ListCommentsRequest{ItemId: story})
		require.NoError(t, err)
		assert.Empty(t, thread.Comments)
		news, err := cli.ListCoinNews(t.Context(), &miscv1.ListCoinNewsRequest{Topic: lo.ToPtr(topic.String())})
		require.NoError(t, err)
		require.Len(t, news.CoinNews, 1)
		assert.Empty(t, news.CoinNews[0].Reactions)
	})

	t.Run("a light wallet forgets a replaced news send beside a Core wallet", func(t *testing.T) {
		t.Parallel()
		db := database.Test(t)
		topic := validTopicID()
		seedCurrentTopic(t, t.Context(), db, topic, "Topic", 50)
		seedCurrentNews(t, t.Context(), db, topic, "A story", "", 1, time.Now())
		const core = "core-wallet"
		orch, sends := lightWallets(t, &orchpb.WalletMetadata{Id: core, Name: "Core", WalletType: orchpb.WalletType_WALLET_TYPE_BITCOIN_CORE})
		coreDown := errors.New("bitcoin Core RPC not configured")
		orch.EXPECT().DeriveAddresses(gomock.Any(), gomock.Any()).Return(nil, coreDown).AnyTimes()
		sends.FailWallet(core, coreDown)
		cli := miscv1connect.NewMiscServiceClient(apitests.RPC(t, db, apitests.WithOrchestrator(orch)))
		story := seededStory(t, cli, topic)
		comment, err := cli.CommentNews(t.Context(), &miscv1.CommentNewsRequest{ParentId: story, Body: "first", FeeSats: 1000})
		require.NoError(t, err)

		sends.Replace(comment.Txid)
		thread, err := cli.ListComments(t.Context(), &miscv1.ListCommentsRequest{ItemId: story})
		require.NoError(t, err)
		assert.Empty(t, thread.Comments)
	})

	t.Run("a light wallet keeps a dropped news send of a wallet that is not active", func(t *testing.T) {
		t.Parallel()
		db := database.Test(t)
		topic := validTopicID()
		seedCurrentTopic(t, t.Context(), db, topic, "Topic", 50)
		seedCurrentNews(t, t.Context(), db, topic, "A story", "", 1, time.Now())
		const sender = "wallet-that-sent"
		orch, sends := lightWallets(t, &orchpb.WalletMetadata{Id: sender, Name: "Sender", WalletType: orchpb.WalletType_WALLET_TYPE_ELECTRUM})
		cli := miscv1connect.NewMiscServiceClient(apitests.RPC(t, db, apitests.WithOrchestrator(orch)))
		story := seededStory(t, cli, topic)
		sent, err := cli.CommentNews(t.Context(), &miscv1.CommentNewsRequest{ParentId: story, Body: "first", FeeSats: 1000})
		require.NoError(t, err)

		sends.HoldIn(sent.Txid, sender)
		thread, err := cli.ListComments(t.Context(), &miscv1.ListCommentsRequest{ItemId: story})
		require.NoError(t, err)
		require.Len(t, thread.Comments, 1)
		assert.True(t, thread.Comments[0].Pending)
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

		payload := signedComment(t, db, lo.Must(coinnews.ParseItemID(story)), "mempool")
		require.NoError(t, opreturns.Persist(t.Context(), db, []opreturns.OPReturn{
			{TxID: strings.Repeat("ab", 32), Data: payload, Fee: btcutil.Amount(500)},
		}))

		thread, err := cli.ListComments(t.Context(), &miscv1.ListCommentsRequest{ItemId: story})
		require.NoError(t, err)
		require.Len(t, thread.Comments, 1)
		assert.True(t, thread.Comments[0].Pending)
	})
}

func TestService_ListComments_PendingBreaksStoryRules(t *testing.T) {
	t.Parallel()
	db := database.Test(t)
	topic := validTopicID()
	seedCurrentTopic(t, t.Context(), db, topic, "Topic", 50)
	seedCurrentNews(t, t.Context(), db, topic, "Twenty characters ok", "", 1, time.Now())
	height := uint32(101)
	require.NoError(t, opreturns.Persist(t.Context(), db, []opreturns.OPReturn{
		{Height: &height, TxID: fmt.Sprintf("%064x", 1001), Data: []byte("story"), Fee: 3000},
	}))
	orch := mocks.NewMockWalletManagerServiceClient(gomock.NewController(t))
	apitests.ExpectOrchestratorReads(orch)
	cli := miscv1connect.NewMiscServiceClient(apitests.RPC(t, db, apitests.WithOrchestrator(orch)))
	story := lo.Must(coinnews.ParseItemID(seededStory(t, cli, topic)))

	lowFee := fmt.Sprintf("%064x", 9001)
	require.NoError(t, opreturns.Persist(t.Context(), db, []opreturns.OPReturn{
		{TxID: fmt.Sprintf("%064x", 9000), Data: signedComment(t, db, story, "pays the story fee"), Fee: 3000},
		{TxID: lowFee, Data: signedComment(t, db, story, "pays less"), Fee: 249},
		{TxID: fmt.Sprintf("%064x", 9002), Data: signedComment(t, db, story, "twenty-one characters"), Fee: 3000},
		{TxID: fmt.Sprintf("%064x", 9003), Data: signedComment(t, db, lo.Must(cnstore.ItemIDOf(lowFee, 0)), "reply"), Fee: 3000},
	}))

	thread, err := cli.ListComments(t.Context(), &miscv1.ListCommentsRequest{ItemId: story.String()})
	require.NoError(t, err)
	assert.Equal(t, []string{"pays the story fee"}, lo.Map(thread.Comments, func(c *miscv1.Comment, _ int) string { return c.Body }))
}

func TestService_PendingChunkedStory(t *testing.T) {
	t.Parallel()
	db := database.Test(t)
	topic := validTopicID()
	seedCurrentTopic(t, t.Context(), db, topic, "Topic", 50)
	orch := mocks.NewMockWalletManagerServiceClient(gomock.NewController(t))
	apitests.ExpectOrchestratorReads(orch)
	cli := miscv1connect.NewMiscServiceClient(apitests.RPC(t, db, apitests.WithOrchestrator(orch)))

	headTxID := strings.Repeat("cd", 32)
	head, err := opreturns.EncodeNewsMessageNewFormat(topic, "Chunked story", "")
	require.NoError(t, err)
	headID, err := cnstore.ItemIDOf(headTxID, 0)
	require.NoError(t, err)
	body := "A body that comes in a continuation."
	tlv, err := coinnews.SerialiseTLVs([]coinnews.TLV{{Tag: coinnews.TLVBody, Value: []byte(body)}})
	require.NoError(t, err)
	chunk, err := coinnews.EncodeContinuation(coinnews.Continuation{Head: headID, Seq: 0, Chunk: tlv})
	require.NoError(t, err)
	require.NoError(t, opreturns.Persist(t.Context(), db, []opreturns.OPReturn{
		{TxID: headTxID, Data: head, Fee: btcutil.Amount(3000)},
		{TxID: strings.Repeat("ce", 32), Data: chunk, Fee: btcutil.Amount(3000)},
	}))

	news, err := cli.ListCoinNews(t.Context(), &miscv1.ListCoinNewsRequest{})
	require.NoError(t, err)
	require.Len(t, news.CoinNews, 1)
	story := news.CoinNews[0]
	assert.True(t, story.Pending)
	assert.Equal(t, body, story.Content)
	assert.EqualValues(t, len("Chunked story"), story.MaxCommentChars, "spec §7.1 counts only the body of the story output")
}
