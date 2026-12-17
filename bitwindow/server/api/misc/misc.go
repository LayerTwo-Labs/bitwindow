package misc

import (
	"cmp"
	"context"
	"database/sql"
	"errors"
	"fmt"
	"slices"
	"strings"
	"sync"
	"time"

	connectv1 "connectrpc.com/connect"
	"connectrpc.com/connect/v2"
	corepb "github.com/barebitcoin/btc-buf/gen/bitcoin/bitcoind/v1alpha"
	corerpc "github.com/barebitcoin/btc-buf/gen/bitcoin/bitcoind/v1alpha/bitcoindv1alphaconnect"
	"github.com/btcsuite/btcd/btcec/v2/schnorr"
	"github.com/rs/zerolog"
	"github.com/samber/lo"
	"google.golang.org/protobuf/types/known/emptypb"
	"google.golang.org/protobuf/types/known/timestamppb"

	"github.com/LayerTwo-Labs/sidesail/bitwindow/server/engines"
	miscv1 "github.com/LayerTwo-Labs/sidesail/bitwindow/server/gen/misc/v1"
	rpc "github.com/LayerTwo-Labs/sidesail/bitwindow/server/gen/misc/v1/miscv1connect"
	cnstore "github.com/LayerTwo-Labs/sidesail/bitwindow/server/models/coinnews"
	"github.com/LayerTwo-Labs/sidesail/bitwindow/server/models/opreturns"
	"github.com/LayerTwo-Labs/sidesail/bitwindow/server/models/timestamps"
	service "github.com/LayerTwo-Labs/sidesail/bitwindow/server/service"
	codec "github.com/LayerTwo-Labs/sidesail/coinnews/codec"
)

var _ rpc.MiscServiceHandler = new(Server)

// New creates a new misc Server.
func New(
	database *sql.DB,
	timestampEngine *engines.TimestampEngine,
	bitcoind *service.Service[corerpc.BitcoinServiceClient],
	walletEngine *engines.WalletEngine,
	remoteCoinNews engines.RemoteCoinNews,
) *Server {
	return &Server{
		database:        database,
		timestampEngine: timestampEngine,
		bitcoind:        bitcoind,
		walletEngine:    walletEngine,
		remoteCoinNews:  remoteCoinNews,
		lastItems:       map[opreturns.TopicID][]engines.RemoteItem{},
		lastThreads:     map[string][]engines.RemoteComment{},
	}
}

type Server struct {
	database        *sql.DB
	timestampEngine *engines.TimestampEngine
	bitcoind        *service.Service[corerpc.BitcoinServiceClient]
	walletEngine    *engines.WalletEngine
	remoteCoinNews  engines.RemoteCoinNews

	// The last answers of the indexer, for the time that it does not answer.
	indexerMu   sync.Mutex
	lastItems   map[opreturns.TopicID][]engines.RemoteItem
	lastThreads map[string][]engines.RemoteComment
}

// listOPReturnLimit is the cap for the gRPC ListOPReturn handler.
const listOPReturnLimit = 1000

var opReturnSorts = map[miscv1.OPReturnSort]opreturns.SortColumn{
	miscv1.OPReturnSort_OP_RETURN_SORT_UNSPECIFIED: opreturns.SortByTime,
	miscv1.OPReturnSort_OP_RETURN_SORT_TIME:        opreturns.SortByTime,
	miscv1.OPReturnSort_OP_RETURN_SORT_HEIGHT:      opreturns.SortByHeight,
	miscv1.OPReturnSort_OP_RETURN_SORT_FEE:         opreturns.SortByFee,
	miscv1.OPReturnSort_OP_RETURN_SORT_TXID:        opreturns.SortByTxID,
	miscv1.OPReturnSort_OP_RETURN_SORT_MESSAGE:     opreturns.SortByMessage,
}

// ListOPReturn implements miscv1connect.MiscServiceHandler.
func (s *Server) ListOPReturn(ctx context.Context, req *miscv1.ListOPReturnRequest) (*miscv1.ListOPReturnResponse, error) {
	sort, ok := opReturnSorts[req.Sort]
	if !ok {
		return nil, connect.NewError(connect.CodeInvalidArgument, fmt.Sprintf("unknown sort %d", req.Sort))
	}
	filter := opreturns.Filter{
		Search:    strings.TrimSpace(req.Search),
		Sort:      sort,
		Ascending: req.Ascending,
	}
	if req.From != nil {
		filter.From = req.From.AsTime()
	}
	if req.To != nil {
		filter.To = req.To.AsTime()
	}

	opReturns, err := opreturns.Query(ctx, s.database, filter, listOPReturnLimit)
	if err != nil {
		return nil, err
	}

	return &miscv1.ListOPReturnResponse{
		OpReturns: lo.Map(opReturns, opReturnToProto),
	}, nil
}

// ListOPReturnTexts implements miscv1connect.MiscServiceHandler.
func (s *Server) ListOPReturnTexts(ctx context.Context, req *miscv1.ListOPReturnTextsRequest) (*miscv1.ListOPReturnTextsResponse, error) {
	texts, err := opreturns.TextsByTxID(ctx, s.database, req.Txids)
	if err != nil {
		return nil, err
	}
	return &miscv1.ListOPReturnTextsResponse{Texts: texts}, nil
}

func opReturnToProto(opReturn opreturns.OPReturn, _ int) *miscv1.OPReturn {
	var height *int32
	if opReturn.Height != nil {
		height = lo.ToPtr(int32(*opReturn.Height))
	}
	return &miscv1.OPReturn{
		Id:         opReturn.ID,
		Message:    opReturn.Message(),
		Txid:       opReturn.TxID,
		Vout:       opReturn.Vout,
		Height:     height,
		CreateTime: timestamppb.New(lo.FromPtr(opReturn.CreatedAt)),
		FeeSats:    int64(opReturn.Fee),
	}
}

// broadcastNews broadcasts a CoinNews payload and saves it as pending, so a
// list shows it before a block or the indexer holds it.
func (s *Server) broadcastNews(ctx context.Context, payload []byte, feeSatPerVbyte, feeSats uint64) (string, error) {
	txid, err := s.walletEngine.BroadcastOpReturn(ctx, payload, feeSatPerVbyte, feeSats)
	if err != nil {
		return "", err
	}
	sent, err := s.walletEngine.SentOpReturn(ctx, txid, payload)
	if err != nil {
		return "", fmt.Errorf("the send %s went out, but bitwindow cannot read it back: %w", txid, err)
	}
	if err := opreturns.Persist(ctx, s.database, []opreturns.OPReturn{sent}); err != nil {
		return "", fmt.Errorf("the send %s went out, but bitwindow cannot save it: %w", txid, err)
	}
	return txid, nil
}

// indexerDepth is the confirmations after which the indexer holds a story or
// a comment. Each list hides the pending copy of one the indexer holds.
const indexerDepth = 6

// forgetConfirmed drops the pending news of a light wallet that the indexer
// holds, or that a replacement took the place of. A reaction goes at its first
// confirmation, as the indexer total then counts it. A topic creation stays:
// no indexer read gives the topics.
func (s *Server) forgetConfirmed(ctx context.Context) error {
	if s.walletEngine.NodeMode().RunsLocalNode(ctx) {
		return nil
	}
	sends, err := opreturns.PendingIndexed(ctx, s.database)
	if err != nil {
		return err
	}
	for _, send := range sends {
		confirmations, err := s.walletEngine.Confirmations(ctx, send.TxID)
		switch {
		case connect.CodeOf(err) == connect.CodeNotFound:
			// A fee bump or a cancel replaced the send. A dropped send still reads in its wallet.
		case err != nil:
			// The row stays until a read succeeds: a chain source outage must not hide the news.
			zerolog.Ctx(ctx).Warn().Err(err).Str("txid", send.TxID).Msg("read the state of a news send")
			continue
		case confirmations == 0 || (!send.Reaction && confirmations < indexerDepth):
			continue
		}
		if err := opreturns.ForgetPending(ctx, s.database, send.TxID); err != nil {
			return err
		}
	}
	return nil
}

// BroadcastNews implements miscv1connect.MiscServiceHandler.
func (s *Server) BroadcastNews(ctx context.Context, req *miscv1.BroadcastNewsRequest) (*miscv1.BroadcastNewsResponse, error) {
	if req.Topic == "" {
		err := errors.New("topic must be set")
		return nil, connect.NewError(connect.CodeInvalidArgument, err.Error()).WithCause(err)
	}
	topicID, err := opreturns.ValidNewsTopicID(req.Topic)
	if err != nil {
		return nil, connect.NewError(connect.CodeInvalidArgument, err.Error()).WithCause(err)
	}

	storyBytes, err := storyPayload(topicID, req.Headline, req.Content, opreturns.StoryOptions{
		URL:     req.Url,
		Lang:    req.Lang,
		Subtype: req.Subtype,
		NSFW:    req.Nsfw,
	})
	if err != nil {
		return nil, connect.NewError(connect.CodeInvalidArgument, err.Error()).WithCause(err)
	}

	exists, err := opreturns.TopicExists(ctx, s.database, topicID)
	if err != nil {
		return nil, fmt.Errorf("check if topic exists: %w", err)
	}
	if !exists {
		err := errors.New("topic does not exist")
		return nil, connect.NewError(connect.CodeInvalidArgument, err.Error()).WithCause(err)
	}

	txid, err := s.broadcastNews(ctx, storyBytes, req.FeeSatPerVbyte, req.FeeSats)
	if err != nil {
		return nil, fmt.Errorf("broadcast news: %w", err)
	}

	log := zerolog.Ctx(ctx)
	log.Info().
		Hex("topic", topicID[:]).
		Str("headline", req.Headline).
		Str("txid", txid).
		Msg("broadcast news transaction")

	return &miscv1.BroadcastNewsResponse{
		Txid: txid,
	}, nil
}

func parseItemID(hexID, field string) (codec.ItemID, error) {
	id, err := codec.ParseItemID(hexID)
	if err != nil {
		return codec.ItemID{}, connect.NewError(connect.CodeInvalidArgument,
			fmt.Sprintf("%s must be %d-byte hex: %s", field, codec.ItemIDLen, err)).WithCause(err)
	}
	return id, nil
}

// storyPayload checks the headline and encodes the bytes that a story puts in
// the OP_RETURN.
func storyPayload(topic opreturns.TopicID, headline, content string, opts opreturns.StoryOptions) ([]byte, error) {
	if strings.TrimSpace(headline) == "" {
		return nil, errors.New("headline must be set")
	}
	if len([]byte(headline)) > 64 {
		return nil, errors.New("headline cannot be longer than 64 bytes")
	}
	return opreturns.EncodeNewsMessageWithOptions(topic, headline, content, opts)
}

// EstimateNewsFee implements miscv1connect.MiscServiceHandler. It encodes the
// payload of the action, and the active wallet prices the send as it builds it.
func (s *Server) EstimateNewsFee(ctx context.Context, req *miscv1.EstimateNewsFeeRequest) (*miscv1.EstimateNewsFeeResponse, error) {
	payload, err := newsPayloadFor(req)
	if err != nil {
		return nil, connect.NewError(connect.CodeInvalidArgument, err.Error()).WithCause(err)
	}

	feeSats, vsize, err := s.walletEngine.PreviewOpReturn(ctx, payload)
	if err != nil {
		return nil, fmt.Errorf("estimate news fee: %w", err)
	}
	if feeSats <= 0 || vsize <= 0 {
		return nil, fmt.Errorf("estimate news fee: the wallet gave fee %d sats and size %d vB", feeSats, vsize)
	}

	return &miscv1.EstimateNewsFeeResponse{
		Vsize:          uint64(vsize),
		FeeSatPerVbyte: float64(feeSats) / float64(vsize),
		FeeSats:        uint64(feeSats),
	}, nil
}

// newsPayloadFor encodes the exact bytes the action would put in the OP_RETURN.
// Signatures and ids are zero — only the length matters here.
func newsPayloadFor(req *miscv1.EstimateNewsFeeRequest) ([]byte, error) {
	switch req.Action {
	case miscv1.NewsAction_NEWS_ACTION_COMMENT:
		if strings.TrimSpace(req.Body) == "" && req.Url == "" {
			return nil, errors.New("comment must have a body or url")
		}
		return codec.EncodeComment(codec.Comment{
			TLVs: commentTLVs(&miscv1.CommentNewsRequest{Body: req.Body, Url: req.Url, Lang: req.Lang}),
		})

	case miscv1.NewsAction_NEWS_ACTION_STORY:
		return storyPayload(opreturns.TopicID{}, req.Headline, req.Body, opreturns.StoryOptions{
			URL:     req.Url,
			Lang:    req.Lang,
			Subtype: req.Subtype,
			NSFW:    req.Nsfw,
		})

	case miscv1.NewsAction_NEWS_ACTION_TOPIC:
		return topicPayload(opreturns.TopicID{}, req.TopicName, req.RetentionDays)

	case miscv1.NewsAction_NEWS_ACTION_REACTION:
		return codec.EncodeReaction(codec.Reaction{Emoji: req.Emoji})

	case miscv1.NewsAction_NEWS_ACTION_UNSPECIFIED:
		return nil, errors.New("action must be set")

	default:
		return nil, errors.New("action must be set")
	}
}

// CreateTopic implements miscv1connect.MiscServiceHandler.
func (s *Server) CreateTopic(ctx context.Context, req *miscv1.CreateTopicRequest) (*miscv1.CreateTopicResponse, error) {
	topicID, err := opreturns.ValidNewsTopicID(req.Topic)
	if err != nil {
		return nil, connect.NewError(connect.CodeInvalidArgument, err.Error()).WithCause(err)
	}
	topicCreationBytes, err := topicPayload(topicID, req.Name, req.RetentionDays)
	if err != nil {
		return nil, connect.NewError(connect.CodeInvalidArgument, err.Error()).WithCause(err)
	}

	exists, err := opreturns.TopicExists(ctx, s.database, topicID)
	if err != nil {
		return nil, err
	}
	if exists {
		err := errors.New("topic already exists")
		return nil, connect.NewError(connect.CodeAlreadyExists, err.Error()).WithCause(err)
	}

	txid, err := s.broadcastNews(ctx, topicCreationBytes, 0, 0)
	if err != nil {
		return nil, fmt.Errorf("broadcast topic creation: %w", err)
	}
	if err := opreturns.SetTopicSubscribed(ctx, s.database, topicID, true); err != nil {
		return nil, fmt.Errorf("subscribe to topic %s of txid %s: %w", topicID, txid, err)
	}

	log := zerolog.Ctx(ctx)
	log.Info().
		Stringer("topic", topicID).
		Str("title", req.Name).
		Str("txid", txid).
		Msg("broadcast create topic transaction")

	return &miscv1.CreateTopicResponse{
		Txid: txid,
	}, nil
}

// topicPayload checks the title and the retention, and encodes the bytes that
// a topic creation puts in the OP_RETURN.
func topicPayload(topic opreturns.TopicID, name string, retentionDays int32) ([]byte, error) {
	if retentionDays < 0 || retentionDays > 255 {
		return nil, errors.New("retention days must be between 0 and 255")
	}
	if strings.TrimSpace(name) == "" {
		return nil, errors.New("title must be set")
	}
	if len([]byte(name)) > 64 {
		return nil, errors.New("title cannot be longer than 64 bytes")
	}
	return opreturns.EncodeTopicCreationMessageNewFormat(topic, name, retentionDays)
}

// ListTopics implements miscv1connect.MiscServiceHandler.
func (s *Server) ListTopics(ctx context.Context, req *emptypb.Empty) (*miscv1.ListTopicsResponse, error) {
	topics, err := subscribedTopics(ctx, s.database)
	if err != nil {
		return nil, err
	}

	return &miscv1.ListTopicsResponse{
		Topics: lo.Map(topics, topicToProto),
	}, nil
}

// ListChainTopics implements miscv1connect.MiscServiceHandler.
func (s *Server) ListChainTopics(ctx context.Context, req *emptypb.Empty) (*miscv1.ListTopicsResponse, error) {
	topics, err := opreturns.ListTopics(ctx, s.database)
	if err != nil {
		return nil, err
	}

	return &miscv1.ListTopicsResponse{
		Topics: lo.Map(topics, topicToProto),
	}, nil
}

// SetTopicSubscribed implements miscv1connect.MiscServiceHandler.
func (s *Server) SetTopicSubscribed(ctx context.Context, req *miscv1.SetTopicSubscribedRequest) (*emptypb.Empty, error) {
	topicID, err := opreturns.ValidNewsTopicID(req.Topic)
	if err != nil {
		return nil, connect.NewError(connect.CodeInvalidArgument, err.Error()).WithCause(err)
	}
	if req.Subscribed {
		exists, err := opreturns.TopicExists(ctx, s.database, topicID)
		if err != nil {
			return nil, err
		}
		if !exists {
			err := fmt.Errorf("no topic %s is in a block or in the mempool", topicID)
			return nil, connect.NewError(connect.CodeNotFound, err.Error()).WithCause(err)
		}
	}
	if err := opreturns.SetTopicSubscribed(ctx, s.database, topicID, req.Subscribed); err != nil {
		return nil, err
	}
	return &emptypb.Empty{}, nil
}

func subscribedTopics(ctx context.Context, db *sql.DB) ([]opreturns.Topic, error) {
	topics, err := opreturns.ListTopics(ctx, db)
	if err != nil {
		return nil, err
	}
	return lo.Filter(topics, func(t opreturns.Topic, _ int) bool { return t.Subscribed }), nil
}

func topicToProto(topic opreturns.Topic, _ int) *miscv1.Topic {
	out := &miscv1.Topic{
		Id:            topic.ID,
		Topic:         topic.Topic.String(),
		Name:          cmp.Or(codec.Line(topic.Name), topic.Topic.String()),
		Confirmed:     topic.Confirmed,
		Txid:          topic.Txid,
		RetentionDays: topic.RetentionDays,
		Subscribed:    topic.Subscribed,
	}
	if !topic.CreatedAt.IsZero() {
		out.CreateTime = timestamppb.New(topic.CreatedAt)
	}
	return out
}

// coinNewsPerTopic is the number of current stories ListCoinNews returns for
// each topic. It returns the same number of outdated stories.
const coinNewsPerTopic = 100

// ListCoinNews implements miscv1connect.MiscServiceHandler.
func (s *Server) ListCoinNews(ctx context.Context, req *miscv1.ListCoinNewsRequest) (*miscv1.ListCoinNewsResponse, error) {
	if err := s.forgetConfirmed(ctx); err != nil {
		return nil, fmt.Errorf("list coin news: %w", err)
	}
	known, err := opreturns.ListTopics(ctx, s.database)
	if err != nil {
		return nil, err
	}
	subscribed := lo.Filter(known, func(t opreturns.Topic, _ int) bool { return t.Subscribed })
	topics := lo.Map(subscribed, func(t opreturns.Topic, _ int) opreturns.TopicID { return t.Topic })
	if req.Topic != nil {
		topicID, err := opreturns.ValidNewsTopicID(*req.Topic)
		if err != nil {
			return nil, connect.NewError(connect.CodeInvalidArgument, err.Error()).WithCause(err)
		}
		topics = []opreturns.TopicID{topicID}
	}
	retention := lo.SliceToMap(known, func(t opreturns.Topic) (opreturns.TopicID, int32) { return t.Topic, t.RetentionDays })
	pending, err := opreturns.ListPendingCoinNews(ctx, s.database)
	if err != nil {
		return nil, err
	}

	indexed, err := opreturns.ListCoinNews(ctx, s.database)
	if err != nil {
		return nil, fmt.Errorf("list coin news: %w", err)
	}
	// The last in the block first: the merge can change a fee, and rankCoinNews keeps this order on a tie.
	slices.SortFunc(indexed, func(a, b opreturns.CoinNews) int {
		return cmp.Or(
			cmp.Compare(b.BlockHeight, a.BlockHeight),
			cmp.Compare(b.TxIndex, a.TxIndex),
			cmp.Compare(b.Vout, a.Vout),
		)
	})
	local := lo.GroupBy(indexed, func(n opreturns.CoinNews) opreturns.TopicID { return n.Topic })
	rules, err := cnstore.StoryRulesOf(ctx, s.database)
	if err != nil {
		return nil, err
	}
	reactions, err := cnstore.ListReactions(ctx, s.database)
	if err != nil {
		return nil, err
	}
	pendingReactions, err := opreturns.ListPendingReactions(ctx, s.database)
	if err != nil {
		return nil, err
	}
	toProto := func(n opreturns.CoinNews) *miscv1.CoinNews {
		story := coinNewsToProto(n, 0)
		rule, found := rules[n.ItemID]
		if !found {
			rule = codec.StoryRules{Headline: n.Headline, Body: n.HeadBody}
		}
		story.MaxCommentChars = int32(rule.MaxCommentLen())
		story.Reactions = localReactionsToProto(reactions[n.ItemID])
		return story
	}

	var out []rankedStory
	var indexerErr error
	for _, topic := range topics {
		news := lo.Map(local[topic], func(n opreturns.CoinNews, i int) rankedStory {
			return rankedStory{story: toProto(n), height: n.BlockHeight, scan: &scanPos{txIndex: n.TxIndex, vout: n.Vout}}
		})
		var items []engines.RemoteItem
		items, indexerErr = s.indexerItems(ctx, topic, retention[topic], indexerErr)
		news = mergeStories(news, remoteStories(items, retention[topic]))
		for _, n := range news {
			n.story.Reactions = withPendingReactions(n.story.Reactions, pendingReactions[n.story.ItemId])
		}
		confirmed := lo.SliceToMap(news, func(n rankedStory) (string, bool) {
			return fmt.Sprintf("%s:%d", n.story.Txid, n.story.Vout), true
		})
		for _, story := range pending {
			if story.Topic == topic && !confirmed[fmt.Sprintf("%s:%d", story.TxID, story.Vout)] {
				news = append(news, rankedStory{story: toProto(story)})
			}
		}
		rankCoinNews(news)
		outdated, current := lo.FilterReject(news, func(n rankedStory, _ int) bool { return n.story.Outdated })
		out = append(out, current[:min(len(current), coinNewsPerTopic)]...)
		out = append(out, outdated[:min(len(outdated), coinNewsPerTopic)]...)
	}
	rankCoinNews(out)
	return &miscv1.ListCoinNewsResponse{
		CoinNews:     lo.Map(out, func(n rankedStory, _ int) *miscv1.CoinNews { return n.story }),
		IndexerError: indexerErrorText(indexerErr),
	}, nil
}

// indexerErrorText gives the reason the client shows. A network with no indexer is no failure.
func indexerErrorText(err error) string {
	if err == nil || errors.Is(err, engines.ErrNoIndexer) {
		return ""
	}
	return fmt.Sprintf("read coin news indexer: %s", err)
}

// mergeStories adds the indexer stories that the local index does not hold. A
// local story with no fee takes the fee of the indexer.
func mergeStories(local, remote []rankedStory) []rankedStory {
	byID := lo.KeyBy(local, func(n rankedStory) string { return n.story.ItemId })
	for _, r := range remote {
		l, found := byID[r.story.ItemId]
		if !found {
			local = append(local, r)
			continue
		}
		if l.story.FeeSats == 0 {
			l.story.FeeSats = r.story.FeeSats
		}
		l.story.Reactions = mergeReactions(l.story.Reactions, r.story.Reactions)
	}
	return local
}

// mergeReactions keeps the higher total of each emoji: one source can lag the other.
func mergeReactions(local, remote []*miscv1.Reaction) []*miscv1.Reaction {
	totals := map[string]int64{}
	for _, r := range slices.Concat(local, remote) {
		totals[r.Emoji] = max(totals[r.Emoji], r.FeeSats)
	}
	return sortedReactions(totals)
}

// sortedReactions lists the total of each emoji, highest first.
func sortedReactions(totals map[string]int64) []*miscv1.Reaction {
	out := make([]*miscv1.Reaction, 0, len(totals))
	for emoji, fee := range totals {
		out = append(out, &miscv1.Reaction{Emoji: emoji, FeeSats: fee})
	}
	slices.SortFunc(out, func(a, b *miscv1.Reaction) int {
		return cmp.Or(cmp.Compare(b.FeeSats, a.FeeSats), strings.Compare(a.Emoji, b.Emoji))
	})
	return out
}

func localReactionsToProto(in []cnstore.Reaction) []*miscv1.Reaction {
	return lo.Map(in, func(r cnstore.Reaction, _ int) *miscv1.Reaction {
		return &miscv1.Reaction{Emoji: r.Emoji, FeeSats: r.FeeSats}
	})
}

func remoteReactionsToProto(in []engines.RemoteReaction) []*miscv1.Reaction {
	return lo.Map(in, func(r engines.RemoteReaction, _ int) *miscv1.Reaction {
		return &miscv1.Reaction{Emoji: r.Emoji, FeeSats: r.FeeSats}
	})
}

// withPendingReactions adds the fees of the mempool reactions to the totals.
func withPendingReactions(totals []*miscv1.Reaction, pending []cnstore.Reaction) []*miscv1.Reaction {
	if len(pending) == 0 {
		return totals
	}
	sums := map[string]int64{}
	for _, r := range totals {
		sums[r.Emoji] += r.FeeSats
	}
	for _, r := range pending {
		sums[r.Emoji] += r.FeeSats
	}
	return sortedReactions(sums)
}

// remoteCoinNewsPages is the number of indexer pages that one topic can take.
const remoteCoinNewsPages = 10

// indexerItems reads the indexer items of one topic. After a failure, also one
// of an earlier topic in failed, it returns the last items that it read.
func (s *Server) indexerItems(
	ctx context.Context, topic opreturns.TopicID, retentionDays int32, failed error,
) ([]engines.RemoteItem, error) {
	var items []engines.RemoteItem
	err := failed
	if err == nil {
		items, err = s.readIndexerItems(ctx, topic, retentionDays)
	}

	s.indexerMu.Lock()
	defer s.indexerMu.Unlock()
	if err != nil {
		return s.lastItems[topic], err
	}
	s.lastItems[topic] = items
	return items, nil
}

// readIndexerItems reads the indexer by fee, page after page, until it holds
// coinNewsPerTopic current stories. The indexer does not know the retention,
// so outdated stories with a high fee come before the current ones.
func (s *Server) readIndexerItems(ctx context.Context, topic opreturns.TopicID, retentionDays int32) ([]engines.RemoteItem, error) {
	now := time.Now()
	var read []engines.RemoteItem
	current := 0
	for page := range uint32(remoteCoinNewsPages) {
		items, err := s.remoteCoinNews.ListFrontPage(ctx, topic.String(), coinNewsPerTopic, page*coinNewsPerTopic)
		if err != nil {
			return nil, err
		}
		current += lo.CountBy(items, func(i engines.RemoteItem) bool { return !opreturns.Outdated(i.BlockTime, retentionDays, now) })
		read = append(read, items...)
		if current >= coinNewsPerTopic || len(items) < coinNewsPerTopic {
			break
		}
	}
	return read, nil
}

func remoteStories(items []engines.RemoteItem, retentionDays int32) []rankedStory {
	now := time.Now()
	return lo.Map(items, func(item engines.RemoteItem, i int) rankedStory {
		story := remoteCoinNewsToProto(item, i)
		story.Outdated = opreturns.Outdated(item.BlockTime, retentionDays, now)
		return rankedStory{story: story, height: item.BlockHeight}
	})
}

// rankedStory is a story with the height of its block, 0 for a pending story.
type rankedStory struct {
	story  *miscv1.CoinNews
	height uint32
	// scan is the place in the block, nil when only the indexer has the story.
	scan *scanPos
}

type scanPos struct {
	txIndex uint32
	vout    uint32
}

// rankCoinNews orders stories as the indexer does (spec §13): the highest fee
// first, then the newest. A pending story is newer than each story in a block.
// In one block the last in the block comes first. Stories that only the indexer
// has carry no place in the block: they come after the other stories of that
// block, in the order they come in.
func rankCoinNews(news []rankedStory) {
	slices.SortStableFunc(news, func(a, b rankedStory) int {
		if c := cmp.Compare(b.story.FeeSats, a.story.FeeSats); c != 0 {
			return c
		}
		if a.story.Pending != b.story.Pending {
			if a.story.Pending {
				return -1
			}
			return 1
		}
		if a.story.Pending {
			return b.story.CreateTime.AsTime().Compare(a.story.CreateTime.AsTime())
		}
		if c := cmp.Compare(b.height, a.height); c != 0 {
			return c
		}
		switch {
		case a.scan == nil && b.scan == nil:
			return 0
		case a.scan == nil:
			return 1
		case b.scan == nil:
			return -1
		}
		return cmp.Or(cmp.Compare(b.scan.txIndex, a.scan.txIndex), cmp.Compare(b.scan.vout, a.scan.vout))
	})
}

func remoteCoinNewsToProto(item engines.RemoteItem, _ int) *miscv1.CoinNews {
	return &miscv1.CoinNews{
		MaxCommentChars: int32(codec.StoryRules{Headline: item.Headline, Body: item.Body}.MaxCommentLen()),
		Reactions:       remoteReactionsToProto(item.Reactions),
		Topic:           item.TopicHex,
		Headline:        codec.Line(item.Headline),
		Content:         codec.Text(item.Body),
		CreateTime:      timestamppb.New(item.BlockTime),
		ItemId:          item.ItemIDHex,
		FeeSats:         item.FeeSats,
		Url:             codec.Text(item.URL),
		Subtype:         item.Subtype,
		Nsfw:            item.NSFW,
		Txid:            item.TxID,
		Vout:            item.Vout,
	}
}

func coinNewsToProto(coinNews opreturns.CoinNews, _ int) *miscv1.CoinNews {
	return &miscv1.CoinNews{
		Id:         coinNews.ID,
		Topic:      coinNews.Topic.String(),
		Headline:   codec.Line(coinNews.Headline),
		Content:    codec.Text(coinNews.Content),
		FeeSats:    int64(coinNews.Fee),
		CreateTime: timestamppb.New(lo.FromPtr(coinNews.CreatedAt)),
		ItemId:     coinNews.ItemID,
		Url:        codec.Text(coinNews.URL),
		Subtype:    coinNews.Subtype,
		Nsfw:       coinNews.NSFW,
		Txid:       coinNews.TxID,
		Vout:       coinNews.Vout,
		Outdated:   coinNews.Outdated,
		Pending:    coinNews.Pending,
	}
}

// CommentNews implements miscv1connect.MiscServiceHandler. It signs a
// CoinNews Comment (0x03) on the parent Item with this node's identity
// key and broadcasts it as an OP_RETURN. The body and optional url/lang/
// reply_quote ride in the trailing TLV section (spec §7, §10).
func (s *Server) CommentNews(ctx context.Context, req *miscv1.CommentNewsRequest) (*miscv1.CommentNewsResponse, error) {
	parent, err := parseItemID(req.ParentId, "parent_id")
	if err != nil {
		return nil, err
	}

	if strings.TrimSpace(req.Body) == "" && req.Url == "" {
		err := errors.New("comment must have a body or url")
		return nil, connect.NewError(connect.CodeInvalidArgument, err.Error()).WithCause(err)
	}
	if req.FeeSats == 0 {
		return nil, connect.NewError(connect.CodeInvalidArgument, "fee_sats must be set")
	}
	var root *codec.ItemID
	if req.RootId != "" {
		id, err := parseItemID(req.RootId, "root_id")
		if err != nil {
			return nil, err
		}
		root = &id
	}
	story, err := s.rootStory(ctx, parent, root)
	if err != nil {
		return nil, err
	}
	if err := codec.CheckComment(story, int64(req.FeeSats), strings.TrimSpace(req.Body)); err != nil {
		return nil, connect.NewError(connect.CodeInvalidArgument, err.Error()).WithCause(err)
	}

	priv, xpk, err := cnstore.LoadOrCreateIdentity(ctx, s.database)
	if err != nil {
		return nil, fmt.Errorf("comment news: load identity: %w", err)
	}

	tlvs := commentTLVs(req)
	blob, err := codec.SerialiseTLVs(tlvs)
	if err != nil {
		return nil, fmt.Errorf("comment news: serialise tlvs: %w", err)
	}
	digest := codec.CommentSigHash(parent, blob)
	sig, err := schnorr.Sign(priv, digest[:])
	if err != nil {
		return nil, fmt.Errorf("comment news: sign comment: %w", err)
	}

	comment := codec.Comment{Parent: parent, AuthorXPK: xpk, TLVs: tlvs}
	copy(comment.Sig[:], sig.Serialize())
	commentBytes, err := codec.EncodeComment(comment)
	if err != nil {
		return nil, fmt.Errorf("comment news: encode comment: %w", err)
	}

	txid, err := s.broadcastNews(ctx, commentBytes, 0, req.FeeSats)
	if err != nil {
		return nil, fmt.Errorf("comment news: %w", err)
	}

	zerolog.Ctx(ctx).Info().
		Str("parent_id", req.ParentId).
		Str("txid", txid).
		Msg("broadcast comment transaction")

	return &miscv1.CommentNewsResponse{
		Txid: txid,
	}, nil
}

// rootStory finds the story at the top of the parent chain, in the local index
// or else at the indexer. The indexer reads no comment by its ID, so a parent
// comment that only the indexer holds must be in the thread of root.
func (s *Server) rootStory(ctx context.Context, parent codec.ItemID, root *codec.ItemID) (codec.StoryRules, error) {
	story, found, err := s.storyRules(ctx, parent)
	if err != nil || found {
		return story, err
	}
	if root != nil && *root != parent {
		thread, err := s.remoteCoinNews.ListThread(ctx, root.String())
		if err != nil && !errors.Is(err, engines.ErrNoIndexer) {
			return codec.StoryRules{}, fmt.Errorf("read the thread at the indexer: %w", err)
		}
		if lo.ContainsBy(thread, func(c engines.RemoteComment) bool { return c.ItemIDHex == parent.String() }) {
			story, found, err = s.storyRules(ctx, *root)
			if err != nil || found {
				return story, err
			}
		}
	}
	return codec.StoryRules{}, connect.NewError(connect.CodeFailedPrecondition, "the story is not in a block yet")
}

// storyRules finds the root story of item in the local index, or reads item as a story at the indexer.
func (s *Server) storyRules(ctx context.Context, item codec.ItemID) (codec.StoryRules, bool, error) {
	story, found, err := cnstore.RootStory(ctx, s.database, item)
	if err != nil || found {
		return story, found, err
	}
	remote, found, err := s.remoteCoinNews.GetItem(ctx, item.String())
	if err != nil && !errors.Is(err, engines.ErrNoIndexer) {
		return codec.StoryRules{}, false, fmt.Errorf("read the story at the indexer: %w", err)
	}
	if !found {
		return codec.StoryRules{}, false, nil
	}
	return codec.StoryRules{FeeSats: remote.FeeSats, Headline: remote.Headline, Body: remote.Body}, true, nil
}

// ReactNews implements miscv1connect.MiscServiceHandler.
func (s *Server) ReactNews(ctx context.Context, req *miscv1.ReactNewsRequest) (*miscv1.ReactNewsResponse, error) {
	parent, err := parseItemID(req.ParentId, "parent_id")
	if err != nil {
		return nil, err
	}
	if req.FeeSats == 0 {
		return nil, connect.NewError(connect.CodeInvalidArgument, "fee_sats must be set")
	}
	payload, err := codec.EncodeReaction(codec.Reaction{Parent: parent, Emoji: req.Emoji})
	if err != nil {
		return nil, connect.NewError(connect.CodeInvalidArgument, err.Error()).WithCause(err)
	}
	txid, err := s.broadcastNews(ctx, payload, 0, req.FeeSats)
	if err != nil {
		return nil, fmt.Errorf("react news: %w", err)
	}
	zerolog.Ctx(ctx).Info().Str("parent_id", req.ParentId).Str("txid", txid).Msg("broadcast reaction transaction")
	return &miscv1.ReactNewsResponse{Txid: txid}, nil
}

// commentTLVs builds the trailing TLV section for a comment from the
// request's optional fields, in a stable order (the signature covers
// these exact bytes).
func commentTLVs(req *miscv1.CommentNewsRequest) []codec.TLV {
	var tlvs []codec.TLV
	if body := strings.TrimSpace(req.Body); body != "" {
		tlvs = append(tlvs, codec.TLV{Tag: codec.TLVBody, Value: []byte(body)})
	}
	if req.Url != "" {
		tlvs = append(tlvs, codec.TLV{Tag: codec.TLVURL, Value: []byte(req.Url)})
	}
	if req.Lang != "" {
		tlvs = append(tlvs, codec.TLV{Tag: codec.TLVLang, Value: []byte(req.Lang)})
	}
	if req.ReplyQuote != "" {
		tlvs = append(tlvs, codec.TLV{Tag: codec.TLVReplyQuote, Value: []byte(req.ReplyQuote)})
	}
	return tlvs
}

// ListComments implements miscv1connect.MiscServiceHandler.
func (s *Server) ListComments(ctx context.Context, req *miscv1.ListCommentsRequest) (*miscv1.ListCommentsResponse, error) {
	root, err := parseItemID(req.ItemId, "item_id")
	if err != nil {
		return nil, err
	}
	if err := s.forgetConfirmed(ctx); err != nil {
		return nil, fmt.Errorf("list comments: %w", err)
	}

	comments, err := cnstore.ListThread(ctx, s.database, root)
	if err != nil {
		return nil, fmt.Errorf("list comments: %w", err)
	}
	pending, err := opreturns.ListPendingComments(ctx, s.database)
	if err != nil {
		return nil, fmt.Errorf("list comments: %w", err)
	}
	reactions, err := cnstore.ListReactions(ctx, s.database)
	if err != nil {
		return nil, fmt.Errorf("list comments: %w", err)
	}
	pendingReactions, err := opreturns.ListPendingReactions(ctx, s.database)
	if err != nil {
		return nil, fmt.Errorf("list comments: %w", err)
	}
	remote, indexerErr := s.indexerThread(ctx, root.String())
	if len(pending) > 0 {
		story, found, err := s.storyRules(ctx, root)
		switch {
		case err != nil:
			indexerErr = cmp.Or(indexerErr, err)
		case found:
			pending = cnstore.KeepAllowed(story, pending)
		}
	}
	remoteReactions := lo.SliceToMap(remote, func(c engines.RemoteComment) (string, []*miscv1.Reaction) {
		return c.ItemIDHex, remoteReactionsToProto(c.Reactions)
	})
	comments = mergeComments(comments, remote)
	out := lo.Map(cnstore.WithPending(root, comments, pending), commentToProto)
	for _, c := range out {
		c.Reactions = withPendingReactions(
			mergeReactions(localReactionsToProto(reactions[c.ItemId]), remoteReactions[c.ItemId]),
			pendingReactions[c.ItemId],
		)
	}
	return &miscv1.ListCommentsResponse{
		Comments:     out,
		IndexerError: indexerErrorText(indexerErr),
	}, nil
}

// indexerThread reads the indexer comments of one root item. After a failure it
// returns the last comments that it read.
func (s *Server) indexerThread(ctx context.Context, root string) ([]engines.RemoteComment, error) {
	thread, err := s.remoteCoinNews.ListThread(ctx, root)

	s.indexerMu.Lock()
	defer s.indexerMu.Unlock()
	if err != nil {
		return s.lastThreads[root], err
	}
	s.lastThreads[root] = thread
	return thread, nil
}

// mergeComments adds the indexer comments that the local index does not hold. A
// local comment with no fee takes the fee of the indexer.
func mergeComments(local []cnstore.Comment, remote []engines.RemoteComment) []cnstore.Comment {
	out := slices.Clone(local)
	index := make(map[string]int, len(out))
	for i, c := range out {
		index[c.ItemID] = i
	}
	for _, r := range remote {
		i, found := index[r.ItemIDHex]
		if !found {
			out = append(out, remoteComment(r))
			continue
		}
		if out[i].FeeSats == 0 {
			out[i].FeeSats = r.FeeSats
		}
	}
	return out
}

func remoteComment(r engines.RemoteComment) cnstore.Comment {
	return cnstore.Comment{
		ItemID:     r.ItemIDHex,
		ParentID:   r.ParentIDHex,
		Author:     r.AuthorHex,
		Body:       r.Body,
		URL:        r.URL,
		Lang:       r.Lang,
		ReplyQuote: r.ReplyQuote,
		CreatedAt:  r.BlockTime,
		FeeSats:    r.FeeSats,
	}
}

func commentToProto(c cnstore.Comment, _ int) *miscv1.Comment {
	return &miscv1.Comment{
		ItemId:     c.ItemID,
		ParentId:   c.ParentID,
		Author:     c.Author,
		Body:       codec.Text(c.Body),
		Url:        codec.Text(c.URL),
		Lang:       codec.Text(c.Lang),
		ReplyQuote: codec.Text(c.ReplyQuote),
		CreateTime: timestamppb.New(c.CreatedAt),
		FeeSats:    c.FeeSats,
		Pending:    c.Pending,
	}
}

// TimestampFile implements miscv1connect.MiscServiceHandler.
func (s *Server) TimestampFile(ctx context.Context, req *miscv1.TimestampFileRequest) (*miscv1.TimestampFileResponse, error) {
	if req.Filename == "" {
		return nil, connect.NewError(connect.CodeInvalidArgument, "filename must be set")
	}
	if len(req.FileData) == 0 {
		return nil, connect.NewError(connect.CodeInvalidArgument, "file data must be set")
	}

	ts, err := s.timestampEngine.TimestampFile(ctx, req.Filename, req.FileData)
	if err != nil {
		return nil, fmt.Errorf("timestamp file: %w", err)
	}

	txid := ""
	if ts.TxID != nil {
		txid = *ts.TxID
	}

	return &miscv1.TimestampFileResponse{
		Id:       ts.ID,
		FileHash: ts.FileHash,
		Txid:     txid,
	}, nil
}

// ListTimestamps implements miscv1connect.MiscServiceHandler.
func (s *Server) ListTimestamps(ctx context.Context, req *emptypb.Empty) (*miscv1.ListTimestampsResponse, error) {
	tsList, err := s.timestampEngine.ListTimestamps(ctx)
	if err != nil {
		return nil, fmt.Errorf("list timestamps: %w", err)
	}

	currentBlockHeight, err := s.getCurrentBlockHeight(ctx)
	if err != nil {
		return nil, err
	}

	return &miscv1.ListTimestampsResponse{
		Timestamps: lo.Map(tsList, func(ts timestamps.FileTimestamp, _ int) *miscv1.FileTimestamp {
			return timestampToProto(ts, currentBlockHeight)
		}),
	}, nil
}

func timestampToProto(ts timestamps.FileTimestamp, currentBlockHeight int64) *miscv1.FileTimestamp {
	proto := &miscv1.FileTimestamp{
		Id:        ts.ID,
		Filename:  ts.Filename,
		FileHash:  ts.FileHash,
		Status:    string(ts.Status),
		CreatedAt: timestamppb.New(ts.CreatedAt),
	}

	if ts.TxID != nil {
		proto.Txid = ts.TxID
	}
	if ts.BlockHeight != nil {
		proto.BlockHeight = ts.BlockHeight
		if currentBlockHeight > 0 {
			proto.Confirmations = uint32(currentBlockHeight - *ts.BlockHeight + 1)
		}
	}
	if ts.ConfirmedAt != nil {
		proto.ConfirmedAt = timestamppb.New(*ts.ConfirmedAt)
	}

	return proto
}

// VerifyTimestamp implements miscv1connect.MiscServiceHandler.
func (s *Server) VerifyTimestamp(ctx context.Context, req *miscv1.VerifyTimestampRequest) (*miscv1.VerifyTimestampResponse, error) {
	if len(req.FileData) == 0 {
		return nil, connect.NewError(connect.CodeInvalidArgument, "file data must be set")
	}

	filename := ""
	if req.Filename != nil {
		filename = *req.Filename
	}

	ts, err := s.timestampEngine.VerifyTimestamp(ctx, req.FileData, filename)
	switch {
	case errors.Is(err, engines.ErrTimestampNotFound):
		return nil, connect.NewError(connect.CodeNotFound, err.Error()).WithCause(err)
	case err != nil:
		return nil, connect.NewError(connect.CodeInternal, fmt.Sprintf("verify timestamp: %s", err)).WithCause(err)
	}
	if ts.Status == timestamps.StatusFailed {
		return nil, connect.NewError(connect.CodeFailedPrecondition, "the timestamp transaction failed")
	}
	if ts.Status != timestamps.StatusConfirmed {
		return nil, connect.NewError(connect.CodeFailedPrecondition, "the timestamp is not confirmed yet")
	}

	currentBlockHeight, err := s.getCurrentBlockHeight(ctx)
	if err != nil {
		return nil, err
	}

	return &miscv1.VerifyTimestampResponse{
		Timestamp: timestampToProto(*ts, currentBlockHeight),
		Message:   fmt.Sprintf("File verified! Transaction: %s", *ts.TxID),
	}, nil
}

// getCurrentBlockHeight gives 0 in light mode, which runs no local Bitcoin Core.
func (s *Server) getCurrentBlockHeight(ctx context.Context) (int64, error) {
	if !s.walletEngine.NodeMode().RunsLocalNode(ctx) {
		return 0, nil
	}
	bitcoind, err := s.bitcoind.Get(ctx)
	if err != nil {
		return 0, err
	}
	info, err := bitcoind.GetBlockchainInfo(ctx, &connectv1.Request[corepb.GetBlockchainInfoRequest]{})
	if err != nil {
		return 0, fmt.Errorf("get blockchain info: %w", err)
	}
	return int64(info.Msg.Blocks), nil
}
