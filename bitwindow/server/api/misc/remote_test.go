package misc_test

import (
	"context"
	"errors"
	"fmt"
	"testing"
	"time"

	"connectrpc.com/connect/v2"
	"github.com/btcsuite/btcd/chaincfg"
	"github.com/samber/lo"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
	"go.uber.org/mock/gomock"

	"github.com/LayerTwo-Labs/sidesail/bitwindow/server/api/misc"
	"github.com/LayerTwo-Labs/sidesail/bitwindow/server/database"
	"github.com/LayerTwo-Labs/sidesail/bitwindow/server/engines"
	miscv1 "github.com/LayerTwo-Labs/sidesail/bitwindow/server/gen/misc/v1"
	cnstore "github.com/LayerTwo-Labs/sidesail/bitwindow/server/models/coinnews"
	"github.com/LayerTwo-Labs/sidesail/bitwindow/server/models/opreturns"
	"github.com/LayerTwo-Labs/sidesail/bitwindow/server/tests/apitests"
	"github.com/LayerTwo-Labs/sidesail/bitwindow/server/tests/mocks"
	coinnews "github.com/LayerTwo-Labs/sidesail/coinnews/codec"
)

// fullNodeWallet is a wallet engine whose orchestrator reports full mode.
func fullNodeWallet(t *testing.T) *engines.WalletEngine {
	t.Helper()
	orch := mocks.NewMockWalletManagerServiceClient(gomock.NewController(t))
	apitests.ExpectOrchestratorReads(orch)
	return engines.NewWalletEngine(nil, orch, &chaincfg.SigNetParams, nil)
}

type stubRemote []engines.RemoteItem

func (s stubRemote) ListFrontPage(_ context.Context, topicHex string, limit, offset uint32) ([]engines.RemoteItem, error) {
	items := lo.Filter(s, func(item engines.RemoteItem, _ int) bool { return item.TopicHex == topicHex })
	return lo.Subset(items, int(offset), uint(limit)), nil
}

func (stubRemote) ListThread(context.Context, string) ([]engines.RemoteComment, error) {
	return nil, nil
}

func (s stubRemote) GetItem(_ context.Context, itemIDHex string) (engines.RemoteItem, bool, error) {
	item, found := lo.Find(s, func(item engines.RemoteItem) bool { return item.ItemIDHex == itemIDHex })
	return item, found, nil
}

type noIndexer struct{}

func (noIndexer) ListThread(context.Context, string) ([]engines.RemoteComment, error) {
	return nil, engines.ErrNoIndexer
}

func (noIndexer) ListFrontPage(context.Context, string, uint32, uint32) ([]engines.RemoteItem, error) {
	return nil, engines.ErrNoIndexer
}

func (noIndexer) GetItem(context.Context, string) (engines.RemoteItem, bool, error) {
	return engines.RemoteItem{}, false, engines.ErrNoIndexer
}

func TestService_ListCoinNews_RemoteFee(t *testing.T) {
	t.Parallel()
	remote := stubRemote{
		{ItemIDHex: "aa", TopicHex: "a1a1a1a1", Headline: "Dear", FeeSats: 5000, BlockTime: time.Now()},
		{ItemIDHex: "bb", TopicHex: "a2a2a2a2", Headline: "Cheap", FeeSats: 100, BlockTime: time.Now()},
	}
	srv := misc.New(database.Test(t), nil, nil, fullNodeWallet(t), remote)

	resp, err := srv.ListCoinNews(t.Context(), &miscv1.ListCoinNewsRequest{})
	require.NoError(t, err)
	require.Len(t, resp.CoinNews, 2)
	assert.Equal(t, "Dear", resp.CoinNews[0].Headline)
	assert.EqualValues(t, 5000, resp.CoinNews[0].FeeSats)
	assert.EqualValues(t, 100, resp.CoinNews[1].FeeSats)
}

func TestService_ListCoinNews_RemoteConfirmedHidesPending(t *testing.T) {
	t.Parallel()
	db := database.Test(t)
	topic, err := opreturns.ValidNewsTopicID("a1a1a1a1")
	require.NoError(t, err)
	payload, err := opreturns.EncodeNewsMessageWithOptions(topic, "Mined", "", opreturns.StoryOptions{})
	require.NoError(t, err)
	txid := fmt.Sprintf("%064x", 42)
	require.NoError(t, opreturns.Persist(t.Context(), db, []opreturns.OPReturn{{TxID: txid, Vout: 1, Data: payload, Fee: 300}}))
	remote := stubRemote{
		{ItemIDHex: "cc", TopicHex: "a1a1a1a1", Headline: "Mined", FeeSats: 300, BlockTime: time.Now(), TxID: txid, Vout: 1},
	}
	srv := misc.New(db, nil, nil, fullNodeWallet(t), remote)

	resp, err := srv.ListCoinNews(t.Context(), &miscv1.ListCoinNewsRequest{})
	require.NoError(t, err)
	require.Len(t, resp.CoinNews, 1)
	assert.Equal(t, "cc", resp.CoinNews[0].ItemId)
}

func TestService_ListCoinNews_RemoteOutdated(t *testing.T) {
	t.Parallel()
	remote := stubRemote{
		{ItemIDHex: "aa", TopicHex: "a1a1a1a1", Headline: "Old", FeeSats: 5000, BlockTime: time.Now().AddDate(0, 0, -40)},
		{ItemIDHex: "bb", TopicHex: "a1a1a1a1", Headline: "New", FeeSats: 100, BlockTime: time.Now()},
	}
	srv := misc.New(database.Test(t), nil, nil, fullNodeWallet(t), remote)

	resp, err := srv.ListCoinNews(t.Context(), &miscv1.ListCoinNewsRequest{})
	require.NoError(t, err)
	outdated := lo.SliceToMap(resp.CoinNews, func(n *miscv1.CoinNews) (string, bool) { return n.Headline, n.Outdated })
	assert.Equal(t, map[string]bool{"Old": true, "New": false}, outdated)
}

// Outdated stories with a high fee must not take the places of the current stories.
func TestService_ListCoinNews_OutdatedKeepCurrent(t *testing.T) {
	t.Parallel()
	db := database.Test(t)
	ctx := t.Context()
	topic := validTopicID()
	seedCurrentTopic(t, ctx, db, topic, "Weekly", 1)

	height := uint32(1)
	for i := range 105 {
		seedCurrentNews(t, ctx, db, topic, "Old", "", 3+i, time.Now().AddDate(0, 0, -30))
		require.NoError(t, opreturns.Persist(ctx, db, []opreturns.OPReturn{{
			Height: &height, TxID: fmt.Sprintf("%064x", 1000+3+i), Data: []byte("old"), Fee: 500,
		}}))
	}
	seedCurrentNews(t, ctx, db, topic, "New", "", 200, time.Now())

	srv := misc.New(db, nil, nil, fullNodeWallet(t), noIndexer{})
	resp, err := srv.ListCoinNews(ctx, &miscv1.ListCoinNewsRequest{})
	require.NoError(t, err)

	outdated, current := lo.FilterReject(resp.CoinNews, func(n *miscv1.CoinNews, _ int) bool { return n.Outdated })
	assert.Len(t, outdated, 100)
	require.Len(t, current, 1)
	assert.Equal(t, "New", current[0].Headline)
}

// The indexer ranks by fee with no retention, so current stories can be on a later page.
func TestService_ListCoinNews_RemoteCurrentAfterOutdated(t *testing.T) {
	t.Parallel()
	var remote stubRemote
	for i := range 150 {
		remote = append(remote, engines.RemoteItem{
			ItemIDHex: fmt.Sprintf("%024x", i), TopicHex: "a1a1a1a1", Headline: "Old", FeeSats: 5000,
			BlockTime: time.Now().AddDate(0, 0, -40), TxID: fmt.Sprintf("%064x", i),
		})
	}
	remote = append(remote, engines.RemoteItem{
		ItemIDHex: "ff", TopicHex: "a1a1a1a1", Headline: "New", FeeSats: 100, BlockTime: time.Now(), TxID: fmt.Sprintf("%064x", 999),
	})
	srv := misc.New(database.Test(t), nil, nil, fullNodeWallet(t), remote)

	resp, err := srv.ListCoinNews(t.Context(), &miscv1.ListCoinNewsRequest{})
	require.NoError(t, err)

	outdated, current := lo.FilterReject(resp.CoinNews, func(n *miscv1.CoinNews, _ int) bool { return n.Outdated })
	assert.Len(t, outdated, 100)
	require.Len(t, current, 1)
	assert.Equal(t, "New", current[0].Headline)
}

// A story in a later block ranks first on equal fees, also with an older block
// time. A pending story is newer than both.
func TestService_ListCoinNews_RanksTiesByHeight(t *testing.T) {
	t.Parallel()
	db := database.Test(t)
	topic, err := opreturns.ValidNewsTopicID("a1a1a1a1")
	require.NoError(t, err)
	payload, err := opreturns.EncodeNewsMessageWithOptions(topic, "Pending", "", opreturns.StoryOptions{})
	require.NoError(t, err)
	require.NoError(t, opreturns.Persist(t.Context(), db, []opreturns.OPReturn{
		{TxID: fmt.Sprintf("%064x", 7), Vout: 0, Data: payload, Fee: 3000},
	}))
	now := time.Now()
	remote := stubRemote{
		{ItemIDHex: "bb", TopicHex: "a1a1a1a1", Headline: "Block 105", FeeSats: 3000, BlockHeight: 105, BlockTime: now.Add(-2 * time.Hour), TxID: fmt.Sprintf("%064x", 2)},
		{ItemIDHex: "aa", TopicHex: "a1a1a1a1", Headline: "Block 104", FeeSats: 3000, BlockHeight: 104, BlockTime: now.Add(-time.Hour), TxID: fmt.Sprintf("%064x", 1)},
		{ItemIDHex: "cc", TopicHex: "a2a2a2a2", Headline: "Block 103", FeeSats: 3000, BlockHeight: 103, BlockTime: now, TxID: fmt.Sprintf("%064x", 3)},
	}
	srv := misc.New(db, nil, nil, fullNodeWallet(t), remote)

	resp, err := srv.ListCoinNews(t.Context(), &miscv1.ListCoinNewsRequest{})
	require.NoError(t, err)
	assert.Equal(t,
		[]string{"Pending", "Block 105", "Block 104", "Block 103"},
		lo.Map(resp.CoinNews, func(n *miscv1.CoinNews, _ int) string { return n.Headline }))
}

type failedIndexer struct{}

func (failedIndexer) ListFrontPage(context.Context, string, uint32, uint32) ([]engines.RemoteItem, error) {
	return nil, errors.New("connection refused")
}

func (failedIndexer) ListThread(context.Context, string) ([]engines.RemoteComment, error) {
	return nil, errors.New("connection refused")
}

func (failedIndexer) GetItem(context.Context, string) (engines.RemoteItem, bool, error) {
	return engines.RemoteItem{}, false, errors.New("connection refused")
}

type remoteThread struct {
	noIndexer
	comments []engines.RemoteComment
}

func (r remoteThread) ListThread(context.Context, string) ([]engines.RemoteComment, error) {
	return r.comments, nil
}

func TestService_ListCoinNews_LocalStoryTheIndexerLacks(t *testing.T) {
	t.Parallel()
	db := database.Test(t)
	topic, err := opreturns.ValidNewsTopicID("a1a1a1a1")
	require.NoError(t, err)
	seedCurrentNews(t, t.Context(), db, topic, "New block", "", 3, time.Now())
	remote := stubRemote{
		{ItemIDHex: "aa", TopicHex: "a1a1a1a1", Headline: "Indexed", FeeSats: 100, BlockTime: time.Now()},
	}
	srv := misc.New(db, nil, nil, fullNodeWallet(t), remote)

	resp, err := srv.ListCoinNews(t.Context(), &miscv1.ListCoinNewsRequest{})
	require.NoError(t, err)
	assert.Empty(t, resp.IndexerError)
	assert.ElementsMatch(t, []string{"New block", "Indexed"},
		lo.Map(resp.CoinNews, func(n *miscv1.CoinNews, _ int) string { return n.Headline }))
}

// A story of both sources shows one time, with the fee that the local index lacks.
func TestService_ListCoinNews_StoryOfBothSources(t *testing.T) {
	t.Parallel()
	db := database.Test(t)
	topic, err := opreturns.ValidNewsTopicID("a1a1a1a1")
	require.NoError(t, err)
	seedCurrentNews(t, t.Context(), db, topic, "Both", "Local body", 3, time.Now())
	txid := fmt.Sprintf("%064x", 1003)
	id, err := cnstore.ItemIDOf(txid, 0)
	require.NoError(t, err)
	remote := stubRemote{
		{ItemIDHex: id.String(), TopicHex: "a1a1a1a1", Headline: "Both", FeeSats: 700, BlockTime: time.Now(), TxID: txid},
	}
	srv := misc.New(db, nil, nil, fullNodeWallet(t), remote)

	resp, err := srv.ListCoinNews(t.Context(), &miscv1.ListCoinNewsRequest{})
	require.NoError(t, err)
	require.Len(t, resp.CoinNews, 1)
	assert.Equal(t, "Local body", resp.CoinNews[0].Content)
	assert.EqualValues(t, 700, resp.CoinNews[0].FeeSats)
}

// A fee of the indexer that equals a local fee keeps the last in the block first.
func TestService_ListCoinNews_FilledFeeKeepsScanOrder(t *testing.T) {
	t.Parallel()
	db := database.Test(t)
	ctx := t.Context()
	topic := validTopicID()
	seedCurrentTopic(t, ctx, db, topic, "Weekly", 1)
	for i, headline := range []string{"First in block", "Last in block"} {
		require.NoError(t, cnstore.Index(ctx, db, cnstore.IndexEnv{
			Pos: cnstore.BlockPos{
				BlockHeight: 100, TxIndex: uint32(i + 1), BlockTime: time.Now(), TxID: fmt.Sprintf("%064x", 2000+i),
			},
			TypeTag: coinnews.TypeStory,
			Msg:     &coinnews.Story{Topic: coinnews.Topic(topic), Headline: headline},
		}))
	}
	height := uint32(100)
	require.NoError(t, opreturns.Persist(ctx, db, []opreturns.OPReturn{
		{Height: &height, TxID: fmt.Sprintf("%064x", 2000), Data: []byte("first"), Fee: 500},
	}))
	last, err := cnstore.ItemIDOf(fmt.Sprintf("%064x", 2001), 0)
	require.NoError(t, err)
	remote := stubRemote{{ItemIDHex: last.String(), TopicHex: topic.String(), FeeSats: 500, BlockHeight: 100, BlockTime: time.Now()}}
	srv := misc.New(db, nil, nil, fullNodeWallet(t), remote)

	resp, err := srv.ListCoinNews(ctx, &miscv1.ListCoinNewsRequest{})
	require.NoError(t, err)
	assert.Equal(t, []string{"Last in block", "First in block"},
		lo.Map(resp.CoinNews, func(n *miscv1.CoinNews, _ int) string { return n.Headline }))
}

func TestService_ListCoinNews_FailedIndexerKeepsLocal(t *testing.T) {
	t.Parallel()
	db := database.Test(t)
	topic, err := opreturns.ValidNewsTopicID("a1a1a1a1")
	require.NoError(t, err)
	seedCurrentNews(t, t.Context(), db, topic, "Local", "", 3, time.Now())
	payload, err := opreturns.EncodeNewsMessageWithOptions(topic, "Pending", "", opreturns.StoryOptions{})
	require.NoError(t, err)
	require.NoError(t, opreturns.Persist(t.Context(), db, []opreturns.OPReturn{{TxID: fmt.Sprintf("%064x", 42), Data: payload, Fee: 300}}))
	srv := misc.New(db, nil, nil, fullNodeWallet(t), failedIndexer{})

	resp, err := srv.ListCoinNews(t.Context(), &miscv1.ListCoinNewsRequest{})
	require.NoError(t, err)
	assert.Equal(t, "read coin news indexer: connection refused", resp.IndexerError)
	assert.Equal(t, []string{"Pending", "Local"},
		lo.Map(resp.CoinNews, func(n *miscv1.CoinNews, _ int) string { return n.Headline }))
}

func TestService_ListComments_OfTheIndexer(t *testing.T) {
	t.Parallel()
	db := database.Test(t)
	topic, err := opreturns.ValidNewsTopicID("a1a1a1a1")
	require.NoError(t, err)
	seedCurrentNews(t, t.Context(), db, topic, "Story", "", 3, time.Now())
	story, err := cnstore.ItemIDOf(fmt.Sprintf("%064x", 1003), 0)
	require.NoError(t, err)
	reply := "bbbbbbbbbbbbbbbbbbbbbbbb"
	remote := remoteThread{comments: []engines.RemoteComment{
		{ItemIDHex: "aaaaaaaaaaaaaaaaaaaaaaaa", ParentIDHex: story.String(), Body: "First", FeeSats: 500, BlockTime: time.Now()},
		{ItemIDHex: reply, ParentIDHex: "aaaaaaaaaaaaaaaaaaaaaaaa", Body: "Reply", FeeSats: 900, BlockTime: time.Now()},
	}}
	srv := misc.New(db, nil, nil, fullNodeWallet(t), remote)

	resp, err := srv.ListComments(t.Context(), &miscv1.ListCommentsRequest{ItemId: story.String()})
	require.NoError(t, err)
	assert.Empty(t, resp.IndexerError)
	require.Len(t, resp.Comments, 2)
	assert.Equal(t, reply, resp.Comments[0].ItemId)
	assert.Equal(t, "First", resp.Comments[1].Body)
	assert.EqualValues(t, 500, resp.Comments[1].FeeSats)
}

func TestService_ListComments_ReactionsOfTheIndexer(t *testing.T) {
	t.Parallel()
	db := database.Test(t)
	topic, err := opreturns.ValidNewsTopicID("a1a1a1a1")
	require.NoError(t, err)
	seedCurrentNews(t, t.Context(), db, topic, "Story", "", 3, time.Now())
	story, err := cnstore.ItemIDOf(fmt.Sprintf("%064x", 1003), 0)
	require.NoError(t, err)
	comment := lo.Must(cnstore.ItemIDOf(fmt.Sprintf("%064x", 1004), 0))
	remote := remoteThread{comments: []engines.RemoteComment{{
		ItemIDHex: comment.String(), ParentIDHex: story.String(), Body: "First", FeeSats: 500, BlockTime: time.Now(),
		Reactions: []engines.RemoteReaction{{Emoji: "🔥", FeeSats: 2000}, {Emoji: "👍", FeeSats: 1000}},
	}}}
	reaction := lo.Must(coinnews.EncodeReaction(coinnews.Reaction{Parent: comment, Emoji: "👍"}))
	require.NoError(t, opreturns.Persist(t.Context(), db, []opreturns.OPReturn{
		{TxID: fmt.Sprintf("%064x", 1005), Data: reaction, Fee: 1300},
	}))
	srv := misc.New(db, nil, nil, fullNodeWallet(t), remote)

	resp, err := srv.ListComments(t.Context(), &miscv1.ListCommentsRequest{ItemId: story.String()})
	require.NoError(t, err)
	require.Len(t, resp.Comments, 1)
	got := lo.Map(resp.Comments[0].Reactions, func(r *miscv1.Reaction, _ int) string {
		return fmt.Sprintf("%s %d", r.Emoji, r.FeeSats)
	})
	assert.Equal(t, []string{"👍 2300", "🔥 2000"}, got)
}

func TestService_ListComments_FailedIndexer(t *testing.T) {
	t.Parallel()
	srv := misc.New(database.Test(t), nil, nil, fullNodeWallet(t), failedIndexer{})

	resp, err := srv.ListComments(t.Context(), &miscv1.ListCommentsRequest{ItemId: "aaaaaaaaaaaaaaaaaaaaaaaa"})
	require.NoError(t, err)
	assert.Equal(t, "read coin news indexer: connection refused", resp.IndexerError)
	assert.Empty(t, resp.Comments)
}

// flakyIndexer answers until down is true.
type flakyIndexer struct {
	stubRemote
	thread []engines.RemoteComment
	down   bool
}

func (f *flakyIndexer) ListFrontPage(ctx context.Context, topicHex string, limit, offset uint32) ([]engines.RemoteItem, error) {
	if f.down {
		return nil, errors.New("connection refused")
	}
	return f.stubRemote.ListFrontPage(ctx, topicHex, limit, offset)
}

func (f *flakyIndexer) ListThread(context.Context, string) ([]engines.RemoteComment, error) {
	if f.down {
		return nil, errors.New("connection refused")
	}
	return f.thread, nil
}

// The stories and comments of the last good read stay while the indexer does not answer.
func TestService_CoinNews_IndexerStopsAfterARead(t *testing.T) {
	t.Parallel()
	root := "aaaaaaaaaaaaaaaaaaaaaaaa"
	indexer := &flakyIndexer{
		stubRemote: stubRemote{
			{ItemIDHex: root, TopicHex: "a1a1a1a1", Headline: "US", FeeSats: 500, BlockTime: time.Now()},
			{ItemIDHex: "bbbbbbbbbbbbbbbbbbbbbbbb", TopicHex: "a2a2a2a2", Headline: "Japan", FeeSats: 100, BlockTime: time.Now()},
		},
		thread: []engines.RemoteComment{{ItemIDHex: "cccccccccccccccccccccccc", ParentIDHex: root, Body: "First", BlockTime: time.Now()}},
	}
	srv := misc.New(database.Test(t), nil, nil, fullNodeWallet(t), indexer)
	read := func() (*miscv1.ListCoinNewsResponse, *miscv1.ListCommentsResponse) {
		news, err := srv.ListCoinNews(t.Context(), &miscv1.ListCoinNewsRequest{})
		require.NoError(t, err)
		comments, err := srv.ListComments(t.Context(), &miscv1.ListCommentsRequest{ItemId: root})
		require.NoError(t, err)
		return news, comments
	}

	news, comments := read()
	assert.Empty(t, news.IndexerError)
	assert.Empty(t, comments.IndexerError)

	indexer.down = true
	news, comments = read()
	assert.NotEmpty(t, news.IndexerError)
	assert.Equal(t, []string{"US", "Japan"},
		lo.Map(news.CoinNews, func(n *miscv1.CoinNews, _ int) string { return n.Headline }))
	assert.NotEmpty(t, comments.IndexerError)
	require.Len(t, comments.Comments, 1)
	assert.Equal(t, "First", comments.Comments[0].Body)
}

func TestService_ListCoinNews_ReactionsAndCommentLimit(t *testing.T) {
	t.Parallel()
	remote := stubRemote{{
		ItemIDHex: "aa", TopicHex: "a1a1a1a1", Headline: "Héllo", Body: "wörld", FeeSats: 5000, BlockTime: time.Now(),
		Reactions: []engines.RemoteReaction{{Emoji: "👎", FeeSats: 8617}, {Emoji: "👍", FeeSats: 3513}},
	}}
	srv := misc.New(database.Test(t), nil, nil, fullNodeWallet(t), remote)

	resp, err := srv.ListCoinNews(t.Context(), &miscv1.ListCoinNewsRequest{})
	require.NoError(t, err)
	require.Len(t, resp.CoinNews, 1)
	story := resp.CoinNews[0]
	assert.EqualValues(t, 10, story.MaxCommentChars)
	require.Len(t, story.Reactions, 2)
	assert.Equal(t, "👎", story.Reactions[0].Emoji)
	assert.EqualValues(t, 8617, story.Reactions[0].FeeSats)
	assert.Equal(t, "👍", story.Reactions[1].Emoji)
}

func TestService_ListCoinNews_MempoolReactionOnIndexerStory(t *testing.T) {
	t.Parallel()
	db := database.Test(t)
	storyID := lo.Must(cnstore.ItemIDOf(fmt.Sprintf("%064x", 77), 0))
	remote := stubRemote{{
		ItemIDHex: storyID.String(), TopicHex: "a1a1a1a1", Headline: "Light", FeeSats: 5000, BlockTime: time.Now(),
		Reactions: []engines.RemoteReaction{{Emoji: "👍", FeeSats: 1000}},
	}}
	reaction := lo.Must(coinnews.EncodeReaction(coinnews.Reaction{Parent: storyID, Emoji: "👍"}))
	require.NoError(t, opreturns.Persist(t.Context(), db, []opreturns.OPReturn{
		{TxID: fmt.Sprintf("%064x", 78), Data: reaction, Fee: 300},
	}))
	srv := misc.New(db, nil, nil, fullNodeWallet(t), remote)

	resp, err := srv.ListCoinNews(t.Context(), &miscv1.ListCoinNewsRequest{})
	require.NoError(t, err)
	require.Len(t, resp.CoinNews, 1)
	require.Len(t, resp.CoinNews[0].Reactions, 1)
	assert.EqualValues(t, 1300, resp.CoinNews[0].Reactions[0].FeeSats)
}

// indexerOnly holds a story and a thread that only the indexer has.
type indexerOnly struct {
	stubRemote
	thread []engines.RemoteComment
}

func (r indexerOnly) ListThread(_ context.Context, root string) ([]engines.RemoteComment, error) {
	if root != r.stubRemote[0].ItemIDHex {
		return nil, nil
	}
	return r.thread, nil
}

func TestService_CommentNews_ReplyToIndexerComment(t *testing.T) {
	t.Parallel()
	const story, comment, stranger = "aaaaaaaaaaaaaaaaaaaaaaaa", "bbbbbbbbbbbbbbbbbbbbbbbb", "cccccccccccccccccccccccc"
	remote := indexerOnly{
		stubRemote: stubRemote{{ItemIDHex: story, TopicHex: "a1a1a1a1", Headline: "Indexed", FeeSats: 5000, BlockTime: time.Now()}},
		thread:     []engines.RemoteComment{{ItemIDHex: comment, ParentIDHex: story, Body: "First", FeeSats: 5000}},
	}
	srv := misc.New(database.Test(t), nil, nil, fullNodeWallet(t), remote)
	reply := func(parent, root string) error {
		_, err := srv.CommentNews(t.Context(), &miscv1.CommentNewsRequest{ParentId: parent, RootId: root, Body: "Agreed.", FeeSats: 10})
		return err
	}

	assert.Equal(t, connect.CodeFailedPrecondition, connect.CodeOf(reply(comment, "")))
	assert.Equal(t, connect.CodeFailedPrecondition, connect.CodeOf(reply(stranger, story)))
	err := reply(comment, story)
	assert.Equal(t, connect.CodeInvalidArgument, connect.CodeOf(err))
	assert.ErrorIs(t, err, coinnews.ErrCommentFeeTooLow)
}

// TestListCoinNews_TieAcrossTopicsKeepsScanOrder proves that two stories of
// two topics with the same fee in one block rank by their place in the block
// (spec §13), not by the order of the topics.
func TestListCoinNews_TieAcrossTopicsKeepsScanOrder(t *testing.T) {
	t.Parallel()
	db := database.Test(t)
	ctx := t.Context()
	height := uint32(100)
	for i, topicHex := range []string{"a1a1a1a1", "a2a2a2a2"} {
		topic, err := opreturns.ValidNewsTopicID(topicHex)
		require.NoError(t, err)
		txid := fmt.Sprintf("%064x", 3000+i)
		require.NoError(t, cnstore.Index(ctx, db, cnstore.IndexEnv{
			Pos:     cnstore.BlockPos{BlockHeight: height, TxIndex: uint32(i + 1), BlockTime: time.Now(), TxID: txid},
			TypeTag: coinnews.TypeStory,
			Msg:     &coinnews.Story{Topic: coinnews.Topic(topic), Headline: "story " + topicHex},
		}))
		require.NoError(t, opreturns.Persist(ctx, db, []opreturns.OPReturn{{Height: &height, TxID: txid, Data: []byte("x"), Fee: 500}}))
	}

	headlines := func(remote engines.RemoteCoinNews) []string {
		resp, err := misc.New(db, nil, nil, fullNodeWallet(t), remote).ListCoinNews(ctx, &miscv1.ListCoinNewsRequest{})
		require.NoError(t, err)
		return lo.Map(resp.CoinNews, func(n *miscv1.CoinNews, _ int) string { return n.Headline })
	}
	assert.Equal(t, []string{"story a2a2a2a2", "story a1a1a1a1"}, headlines(noIndexer{}))

	// A story that only the indexer has comes after the stories of the local index in that block.
	remote := stubRemote{{ItemIDHex: "dd", TopicHex: "a1a1a1a1", Headline: "indexer only", FeeSats: 500, BlockHeight: height, BlockTime: time.Now(), TxID: fmt.Sprintf("%064x", 4000)}}
	assert.Equal(t, []string{"story a2a2a2a2", "story a1a1a1a1", "indexer only"}, headlines(remote))
}
