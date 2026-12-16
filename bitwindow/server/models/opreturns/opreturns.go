package opreturns

import (
	"context"
	"database/sql"
	"encoding/hex"
	"errors"
	"fmt"
	"slices"
	"strings"
	"sync"
	"time"
	"unicode"
	"unicode/utf8"

	sq "github.com/Masterminds/squirrel"
	"github.com/btcsuite/btcd/btcutil"
	"github.com/rs/zerolog"
	"github.com/samber/lo"

	"github.com/LayerTwo-Labs/sidesail/bitwindow/server/database"
	cnstore "github.com/LayerTwo-Labs/sidesail/bitwindow/server/models/coinnews"
	codec "github.com/LayerTwo-Labs/sidesail/coinnews/codec"
)

// Persist clears the caches. The TTL covers a query that races a write.
const listCacheTTL = 2 * time.Second

// The *sql.DB key keeps the caches of parallel tests apart.

type listCacheEntry struct {
	rows []OPReturn
	at   time.Time
}

type coinNewsCacheEntry struct {
	rows []CoinNews
	at   time.Time
}

var (
	listCacheMu      sync.RWMutex
	listCacheEntries = map[*sql.DB]map[int]listCacheEntry{}

	coinNewsCacheMu      sync.RWMutex
	coinNewsCacheEntries = map[*sql.DB]coinNewsCacheEntry{}
)

// invalidateCaches drops cached List / ListCoinNews entries for db.
// Called from Persist.
func invalidateCaches(db *sql.DB) {
	listCacheMu.Lock()
	delete(listCacheEntries, db)
	listCacheMu.Unlock()

	InvalidateCoinNewsCache(db)
}

func InvalidateCoinNewsCache(db *sql.DB) {
	coinNewsCacheMu.Lock()
	delete(coinNewsCacheEntries, db)
	coinNewsCacheMu.Unlock()
}

func Persist(
	ctx context.Context, db *sql.DB, values []OPReturn,
) error {
	if len(values) == 0 {
		return nil
	}

	start := time.Now()
	builder := sq.
		Insert("op_returns").
		Columns("txid", "vout", "op_return_data", "fee_sats", "height", "created_at", "explorer_message")

	for _, value := range values {
		createdAt := time.Now()
		if value.CreatedAt != nil {
			createdAt = *value.CreatedAt
		}
		builder = builder.Values(
			value.TxID, value.Vout,
			hex.EncodeToString(value.Data),
			value.Fee, value.Height, createdAt, value.ExplorerMessage,
		)
	}

	builder = builder.Suffix(
		`ON CONFLICT (txid, vout) DO UPDATE SET 
			op_return_data = excluded.op_return_data,
			explorer_message = excluded.explorer_message,
			height = COALESCE(excluded.height, op_returns.height), 
			-- Zero reads as unknown: a scan on a node with no txindex cannot
			-- fetch the fee, and must not erase one the mempool already gave us.
			fee_sats = COALESCE(NULLIF(excluded.fee_sats, 0), op_returns.fee_sats),
			created_at = CASE
				WHEN excluded.height IS NOT NULL THEN excluded.created_at
				ELSE op_returns.created_at
			END`,
	)

	sql, args := builder.MustSql()
	if _, err := db.ExecContext(ctx, sql, args...); err != nil {
		return fmt.Errorf("persist %d OP_RETURN(s): %w", len(values), err)
	}

	invalidateCaches(db)

	zerolog.Ctx(ctx).Debug().
		Msgf("opreturns: persisted %d OP_RETURN(s) in %s", len(values), time.Since(start))

	return nil
}

type OPReturn struct {
	ID              int64          `db:"id"`
	TxID            string         `db:"txid"`
	Vout            int32          `db:"vout"`
	Data            []byte         `db:"op_return_data"`
	ExplorerMessage *string        `db:"explorer_message"`
	Fee             btcutil.Amount `db:"fee_sats"` // 0 can either mean zero fee or unknown fee
	Height          *uint32        `db:"height"`
	CreatedAt       *time.Time     `db:"created_at"`
}

// Message returns the text or hex that the explorer shows.
func (o OPReturn) Message() string {
	if o.ExplorerMessage != nil {
		return *o.ExplorerMessage
	}
	return OPReturnToReadable(o.Data)
}

// GetByTxID returns the OP_RETURN of the transaction with the lowest vout, or nil
// when the transaction has none.
func GetByTxID(ctx context.Context, db *sql.DB, txid string) (*OPReturn, error) {
	opReturn, err := database.Get[OPReturn](ctx, db, `
		SELECT id, txid, vout, unhex(op_return_data) AS op_return_data, fee_sats, height, created_at
		FROM op_returns
		WHERE txid = ?
		ORDER BY vout
		LIMIT 1
	`, txid)
	switch {
	case errors.Is(err, sql.ErrNoRows):
		return nil, nil
	case err != nil:
		return nil, fmt.Errorf("get op_return %s: %w", txid, err)
	}
	return &opReturn, nil
}

// textBatchSize keeps each query under the SQLite limit of 32766 parameters.
const textBatchSize = 10000

// TextsByTxID gives the HistoryText of the lowest-vout OP_RETURN of each
// transaction in txids. A transaction the index holds no OP_RETURN of has no entry.
func TextsByTxID(ctx context.Context, db *sql.DB, txids []string) (map[string]string, error) {
	texts := make(map[string]string)
	for _, batch := range lo.Chunk(lo.Uniq(txids), textBatchSize) {
		query, args, err := sq.
			Select("id", "txid", "vout", "unhex(op_return_data) AS op_return_data", "explorer_message", "fee_sats", "height", "created_at").
			From("op_returns").
			Where(sq.Eq{"txid": batch}).
			OrderBy("txid", "vout").
			ToSql()
		if err != nil {
			return nil, fmt.Errorf("build op_return text query: %w", err)
		}
		rows, err := database.Select[OPReturn](ctx, db, query, args...)
		if err != nil {
			return nil, fmt.Errorf("list op_return texts: %w", err)
		}
		for _, row := range rows {
			if _, ok := texts[row.TxID]; !ok {
				texts[row.TxID] = row.HistoryText()
			}
		}
	}
	return texts, nil
}

// HistoryText is what the wallet history shows for the OP_RETURN: the
// headline of a Coin News story, the name of a new topic, else Message.
func (o OPReturn) HistoryText() string {
	_, msg, err := codec.DecodeMessage(o.Data)
	if err != nil {
		return o.Message()
	}
	switch m := msg.(type) {
	case *codec.Story:
		return codec.Line(m.Headline)
	case *codec.TopicCreation:
		return codec.Line(m.Name)
	default:
		return o.Message()
	}
}

// List returns the newest OP_RETURNs first, at most limit rows. A limit of 0 or less returns all rows.
// Do not change the returned values: the cache shares them.
func List(ctx context.Context, db *sql.DB, limit int) ([]OPReturn, error) {
	listCacheMu.RLock()
	cached, hit := listCacheEntries[db][limit]
	listCacheMu.RUnlock()
	if hit && time.Since(cached.at) < listCacheTTL {
		out := make([]OPReturn, len(cached.rows))
		copy(out, cached.rows)
		return out, nil
	}

	query := `
		SELECT id, txid, vout, unhex(op_return_data) AS op_return_data, fee_sats, height, created_at
		FROM op_returns
		ORDER BY created_at DESC
	`
	args := []any{}
	if limit > 0 {
		query += "\nLIMIT ?"
		args = append(args, limit)
	}

	opReturns, err := database.Select[OPReturn](ctx, db, query, args...)
	if err != nil {
		return nil, fmt.Errorf("list op_returns: %w", err)
	}

	snapshot := make([]OPReturn, len(opReturns))
	copy(snapshot, opReturns)
	listCacheMu.Lock()
	byLimit, ok := listCacheEntries[db]
	if !ok {
		byLimit = map[int]listCacheEntry{}
		listCacheEntries[db] = byLimit
	}
	byLimit[limit] = listCacheEntry{rows: snapshot, at: time.Now()}
	listCacheMu.Unlock()

	return opReturns, nil
}

// SortColumn selects the order of Query.
type SortColumn int

const (
	SortByTime SortColumn = iota
	SortByHeight
	SortByFee
	SortByTxID
	SortByMessage
)

var sortColumns = map[SortColumn]string{
	SortByTime:    "julianday(created_at)",
	SortByHeight:  "height",
	SortByFee:     "fee_sats",
	SortByTxID:    "txid",
	SortByMessage: "id",
}

// Filter selects the rows of Query. A zero Filter returns the newest rows first.
type Filter struct {
	// Search is text that the readable message or the txid holds, with no case match.
	Search string
	// From and To bound the create time: From <= created_at < To. A zero time sets no bound.
	From, To  time.Time
	Sort      SortColumn
	Ascending bool
}

// Query returns at most limit OP_RETURNs that match the filter, in the filter order.
// A limit of 0 or less returns all matches.
func Query(ctx context.Context, db *sql.DB, filter Filter, limit int) ([]OPReturn, error) {
	column, ok := sortColumns[filter.Sort]
	if !ok {
		return nil, fmt.Errorf("unknown sort column %d", filter.Sort)
	}
	direction := "DESC"
	if filter.Ascending {
		direction = "ASC"
	}

	var where []string
	var args []any
	// datetime() reads each stored zone offset, so rows from other offsets compare right.
	if !filter.From.IsZero() {
		where = append(where, "datetime(created_at) >= datetime(?)")
		args = append(args, filter.From.UTC().Format(time.DateTime))
	}
	if !filter.To.IsZero() {
		where = append(where, "datetime(created_at) < datetime(?)")
		args = append(args, filter.To.UTC().Format(time.DateTime))
	}
	query := "SELECT id, txid, vout, unhex(op_return_data) AS op_return_data, explorer_message, fee_sats, height, created_at FROM op_returns"
	if len(where) > 0 {
		query += " WHERE " + strings.Join(where, " AND ")
	}
	query += fmt.Sprintf(" ORDER BY %s %s, id %s", column, direction, direction)

	var keep func(OPReturn) bool
	if search := strings.ToLower(filter.Search); search != "" {
		keep = func(o OPReturn) bool {
			return strings.Contains(strings.ToLower(o.TxID), search) ||
				strings.Contains(strings.ToLower(o.Message()), search)
		}
	}

	if filter.Sort != SortByMessage {
		opReturns, err := database.SelectMatching(ctx, db, max(limit, 0), keep, query, args...)
		if err != nil {
			return nil, fmt.Errorf("query op_returns: %w", err)
		}
		return opReturns, nil
	}

	// The shown message is decoded in Go, so SQL cannot sort by it.
	opReturns, err := database.SelectMatching(ctx, db, 0, keep, query, args...)
	if err != nil {
		return nil, fmt.Errorf("query op_returns: %w", err)
	}
	slices.SortStableFunc(opReturns, func(a, b OPReturn) int {
		order := strings.Compare(a.Message(), b.Message())
		if !filter.Ascending {
			order = -order
		}
		return order
	})
	if limit > 0 && len(opReturns) > limit {
		opReturns = opReturns[:limit]
	}
	return opReturns, nil
}

// PendingState returns the pending row count and the OP_RETURN insert sequence.
func PendingState(ctx context.Context, db *sql.DB) (string, error) {
	var count, insertSequence int64
	err := db.QueryRowContext(ctx, `
		SELECT COUNT(*), COALESCE((SELECT seq FROM sqlite_sequence WHERE name = 'op_returns'), 0)
		FROM op_returns
		WHERE height IS NULL
	`).Scan(&count, &insertSequence)
	if err != nil {
		return "", fmt.Errorf("read pending OP_RETURN state: %w", err)
	}
	if insertSequence == 0 {
		return "", nil
	}
	return fmt.Sprintf("%d:%d", count, insertSequence), nil
}

// ForgetPending removes the unconfirmed outputs for a transaction.
func ForgetPending(ctx context.Context, db *sql.DB, txid string) error {
	result, err := db.ExecContext(ctx, `DELETE FROM op_returns WHERE txid = ? AND height IS NULL`, txid)
	if err != nil {
		return fmt.Errorf("delete pending OP_RETURNs for %s: %w", txid, err)
	}
	count, err := result.RowsAffected()
	if err != nil {
		return fmt.Errorf("count deleted OP_RETURNs for %s: %w", txid, err)
	}
	if count > 0 {
		invalidateCaches(db)
	}
	return nil
}

// PruneMempool drops pending OP_RETURNs absent from Core's mempool.
func PruneMempool(ctx context.Context, db *sql.DB, mempoolTxIDs func() ([]string, error)) error {
	candidates, err := database.Select[string](ctx, db, `
		SELECT DISTINCT txid FROM op_returns WHERE height IS NULL
	`)
	if err != nil {
		return fmt.Errorf("select pending OP_RETURNs: %w", err)
	}
	if len(candidates) == 0 {
		return nil
	}

	txids, err := mempoolTxIDs()
	if err != nil {
		return fmt.Errorf("read mempool: %w", err)
	}
	live := lo.Keyify(txids)
	for _, txid := range candidates {
		if _, found := live[txid]; found {
			continue
		}
		if err := ForgetPending(ctx, db, txid); err != nil {
			return err
		}
	}
	return nil
}

// OPReturnToReadable returns printable UTF-8 as text and other bytes as hex.
func OPReturnToReadable(data []byte) string {
	if isPrintableText(data) {
		return string(data)
	}
	return hex.EncodeToString(data)
}

func isPrintableText(b []byte) bool {
	if !utf8.Valid(b) {
		return false
	}
	for _, r := range string(b) {
		if !unicode.IsPrint(r) && !unicode.IsSpace(r) {
			return false
		}
	}
	return true
}

func ValidNewsTopicID(topic string) (TopicID, error) {
	if topic == "" {
		return TopicID{}, errors.New("topic ID is empty")
	}

	decode, err := hex.DecodeString(topic)
	if err != nil {
		return TopicID{}, fmt.Errorf("topic ID %q is not hex: %w", topic, err)
	}

	if len(decode) != TopicIdLength {
		return TopicID{}, fmt.Errorf("topic ID %q is not 4 bytes: %d", topic, len(decode))
	}

	return TopicID(decode), nil
}

const TopicIdLength = 4

type Topic struct {
	ID            int64
	Topic         TopicID
	Name          string
	Confirmed     bool
	Txid          string
	RetentionDays int32
	// Subscribed is true for a topic that the user subscribes to.
	Subscribed bool

	// CreatedAt is zero for a topic with no known creation time.
	CreatedAt time.Time
}

type CoinNews struct {
	ID        int64
	Topic     TopicID
	TopicName string
	Headline  string
	Content   string
	// HeadBody is the body TLV of the story output alone, with no continuation chunk.
	// The comment rules of spec §7.1 count only it.
	HeadBody string
	Fee      btcutil.Amount
	ItemID   string // hex-encoded 12-byte ItemID; comment parent
	URL      string // optional link (TLV §10)
	Subtype  int32  // 0=link,1=text,2=ask,3=show,4=poll,5=job
	NSFW     bool
	TxID     string
	Vout     uint32
	// RetentionDays is the retention of the topic of the story, 0 for no limit.
	RetentionDays int32
	// Outdated is true for a story older than the retention of its topic.
	Outdated bool
	// Pending is true for a story in the mempool.
	Pending bool
	// BlockHeight is the height of the block of the story, or 0 for a pending story.
	BlockHeight uint32
	// TxIndex is the place of the transaction in the block.
	TxIndex uint32

	CreatedAt *time.Time
}

// Outdated reports whether a story of blockTime is older than retentionDays at now.
// A retention of 0 keeps a story forever.
func Outdated(blockTime time.Time, retentionDays int32, now time.Time) bool {
	if retentionDays <= 0 {
		return false
	}
	return blockTime.Before(now.Add(-time.Duration(retentionDays) * 24 * time.Hour))
}

// ListTopics returns the confirmed topics, then each topic whose creation
// waits in the mempool, subscribed or not. The earliest creation of a topic wins.
func ListTopics(ctx context.Context, db *sql.DB) ([]Topic, error) {
	topics, err := listConfirmedTopics(ctx, db)
	if err != nil {
		return nil, err
	}
	pending, err := listPendingTopics(ctx, db)
	if err != nil {
		return nil, err
	}
	known := lo.SliceToMap(topics, func(t Topic) (TopicID, bool) { return t.Topic, true })
	for _, topic := range pending {
		if known[topic.Topic] {
			continue
		}
		known[topic.Topic] = true
		topics = append(topics, topic)
	}
	subscribed, err := subscribedTopics(ctx, db)
	if err != nil {
		return nil, err
	}
	for i := range topics {
		topics[i].Subscribed = subscribed[topics[i].Topic]
	}
	return topics, nil
}

func subscribedTopics(ctx context.Context, db *sql.DB) (map[TopicID]bool, error) {
	rows, err := db.QueryContext(ctx, `SELECT topic FROM cn_subscriptions`)
	if err != nil {
		return nil, fmt.Errorf("list subscriptions: query: %w", err)
	}
	defer database.SafeDefer(ctx, rows.Close)

	out := map[TopicID]bool{}
	for rows.Next() {
		var topic TopicID
		if err := rows.Scan(&topic); err != nil {
			return nil, fmt.Errorf("list subscriptions: scan: %w", err)
		}
		out[topic] = true
	}
	if err := rows.Err(); err != nil {
		return nil, fmt.Errorf("list subscriptions: iterate: %w", err)
	}
	return out, nil
}

// SubscriptionState returns the subscribed topics, sorted, in hex.
func SubscriptionState(ctx context.Context, db *sql.DB) (string, error) {
	var state string
	err := db.QueryRowContext(ctx, `
		SELECT COALESCE(group_concat(topic, ','), '')
		FROM (SELECT lower(hex(topic)) AS topic FROM cn_subscriptions ORDER BY topic)
	`).Scan(&state)
	if err != nil {
		return "", fmt.Errorf("read news subscription state: %w", err)
	}
	return state, nil
}

// SetTopicSubscribed adds the topic to the subscriptions, or removes it.
func SetTopicSubscribed(ctx context.Context, db *sql.DB, topic TopicID, subscribed bool) error {
	query := `DELETE FROM cn_subscriptions WHERE topic = ?`
	if subscribed {
		query = `INSERT OR IGNORE INTO cn_subscriptions (topic) VALUES (?)`
	}
	if _, err := db.ExecContext(ctx, query, topic[:]); err != nil {
		return fmt.Errorf("set topic %s subscribed=%t: %w", topic, subscribed, err)
	}
	return nil
}

func listConfirmedTopics(ctx context.Context, db *sql.DB) ([]Topic, error) {
	rows, err := db.QueryContext(ctx, `
	SELECT rowid, topic, name, COALESCE(txid, ''), retention_days,
		(SELECT i.block_time FROM cn_items i WHERE i.txid = cn_topics.txid ORDER BY i.block_time ASC LIMIT 1) AS created_at
	FROM cn_topics
	ORDER BY created_at ASC, rowid ASC
`)
	if err != nil {
		return nil, fmt.Errorf("list topics: query: %w", err)
	}
	defer database.SafeDefer(ctx, rows.Close)

	var topics []Topic
	for rows.Next() {
		topic := Topic{Confirmed: true}
		var createdAt sql.NullTime
		err := rows.Scan(&topic.ID, &topic.Topic, &topic.Name, &topic.Txid, &topic.RetentionDays, &createdAt)
		if err != nil {
			return nil, fmt.Errorf("list topics: scan: %w", err)
		}
		if createdAt.Valid {
			topic.CreatedAt = createdAt.Time
		}

		topics = append(topics, topic)
	}

	if err := rows.Err(); err != nil {
		return nil, fmt.Errorf("list topics: iterate: %w", err)
	}

	return topics, nil
}

// listPendingTopics returns the topic creations in the mempool, the first seen first.
func listPendingTopics(ctx context.Context, db *sql.DB) ([]Topic, error) {
	rows, err := listPendingOPReturns(ctx, db)
	if err != nil {
		return nil, fmt.Errorf("list pending topics: %w", err)
	}

	var out []Topic
	for _, row := range rows {
		_, msg, err := codec.DecodeMessage(row.Data)
		if err != nil {
			continue
		}
		creation, ok := msg.(*codec.TopicCreation)
		if !ok {
			continue
		}
		out = append(out, Topic{
			ID:            row.ID,
			Topic:         TopicID(creation.Topic),
			Name:          creation.Name,
			Txid:          row.TxID,
			RetentionDays: int32(creation.RetentionDays),
			CreatedAt:     lo.FromPtr(row.CreatedAt),
		})
	}
	return out, nil
}

// listPendingOPReturns returns the OP_RETURNs that the CoinNews index does not hold yet, the
// first seen first: those in the mempool, and those in a block that the parser did not finish.
func listPendingOPReturns(ctx context.Context, db *sql.DB) ([]OPReturn, error) {
	return database.Select[OPReturn](ctx, db, `
		SELECT o.id, o.txid, o.vout, unhex(o.op_return_data) AS op_return_data, o.fee_sats, o.height, o.created_at
		FROM op_returns o
		WHERE (o.height IS NULL OR o.height > (SELECT COALESCE(MAX(height), -1) FROM processed_blocks))
		  AND NOT EXISTS (SELECT 1 FROM cn_items i WHERE i.txid = o.txid AND i.vout = o.vout)
		ORDER BY o.created_at ASC, o.id ASC
	`)
}

// PendingSend is an unconfirmed OP_RETURN that the indexer reads after a block.
type PendingSend struct {
	TxID string
	// Reaction is true for a reaction, which the indexer adds to a total.
	Reaction bool
}

// PendingIndexed returns the unconfirmed CoinNews messages but the topic
// creations, which no indexer read gives.
func PendingIndexed(ctx context.Context, db *sql.DB) ([]PendingSend, error) {
	rows, err := listPendingOPReturns(ctx, db)
	if err != nil {
		return nil, fmt.Errorf("list pending indexed OP_RETURNs: %w", err)
	}
	var out []PendingSend
	for _, row := range rows {
		_, msg, err := codec.DecodeMessage(row.Data)
		if err != nil {
			continue
		}
		switch msg.(type) {
		case *codec.TopicCreation:
			continue
		case *codec.Reaction:
			out = append(out, PendingSend{TxID: row.TxID, Reaction: true})
		default:
			out = append(out, PendingSend{TxID: row.TxID})
		}
	}
	return lo.Uniq(out), nil
}

// TopicExists reports whether a block or the mempool holds a creation of the topic.
func TopicExists(ctx context.Context, db *sql.DB, topic TopicID) (bool, error) {
	topics, err := ListTopics(ctx, db)
	if err != nil {
		return false, fmt.Errorf("topic exists: %w", err)
	}
	return lo.ContainsBy(topics, func(t Topic) bool { return t.Topic == topic }), nil
}

// EncodeNewsMessageNewFormat produces the current CoinNews Story wire
// format used by BroadcastNews and decoded by the cn_* block parser.
func EncodeNewsMessageNewFormat(topic TopicID, headline string, content string) ([]byte, error) {
	return EncodeNewsMessageWithOptions(topic, headline, content, StoryOptions{})
}

// StoryOptions holds the optional Story TLVs (spec §6, §10): a link
// URL, language, content subtype, and the NSFW flag.
type StoryOptions struct {
	URL     string
	Lang    string
	Subtype int32
	NSFW    bool
}

// EncodeNewsMessageWithOptions builds a Story payload with the body and
// any provided optional TLVs, in the canonical order body, url, lang,
// subtype, nsfw.
func EncodeNewsMessageWithOptions(topic TopicID, headline, content string, opts StoryOptions) ([]byte, error) {
	var t codec.Topic
	copy(t[:], topic[:])
	story := codec.Story{Topic: t, Headline: headline}
	if content != "" {
		story.TLVs = append(story.TLVs, codec.TLV{Tag: codec.TLVBody, Value: []byte(content)})
	}
	if opts.URL != "" {
		story.TLVs = append(story.TLVs, codec.TLV{Tag: codec.TLVURL, Value: []byte(opts.URL)})
	}
	if opts.Lang != "" {
		story.TLVs = append(story.TLVs, codec.TLV{Tag: codec.TLVLang, Value: []byte(opts.Lang)})
	}
	if opts.Subtype != 0 {
		story.TLVs = append(story.TLVs, codec.TLV{Tag: codec.TLVSubtype, Value: []byte{byte(opts.Subtype)}})
	}
	if opts.NSFW {
		story.TLVs = append(story.TLVs, codec.TLV{Tag: codec.TLVNSFW, Value: []byte{0x01}})
	}
	return codec.EncodeStory(story)
}

// EncodeTopicCreationMessageNewFormat produces the current CoinNews
// TopicCreation wire format. Retention days are clamped to the
// single-byte field.
func EncodeTopicCreationMessageNewFormat(topic TopicID, name string, retentionDays int32) ([]byte, error) {
	if retentionDays < 0 {
		retentionDays = 0
	}
	if retentionDays > 255 {
		retentionDays = 255
	}
	var t codec.Topic
	copy(t[:], topic[:])
	return codec.EncodeTopicCreation(codec.TopicCreation{
		Topic:         t,
		RetentionDays: byte(retentionDays),
		Name:          name,
	})
}

type TopicID [TopicIdLength]byte

func (t TopicID) String() string {
	return hex.EncodeToString(t[:])
}

func (t *TopicID) Scan(src any) error {
	b, ok := src.([]byte)
	if !ok {
		return fmt.Errorf("topic ID is %T, want []byte", src)
	}
	if len(b) != TopicIdLength {
		return fmt.Errorf("topic ID %x is %d bytes, want %d", b, len(b), TopicIdLength)
	}
	copy(t[:], b)
	return nil
}

// ListCoinNews returns the stories in the order of the feed (spec §13): the
// highest fee first, then the last in scan order first.
func ListCoinNews(ctx context.Context, db *sql.DB) ([]CoinNews, error) {
	coinNewsCacheMu.RLock()
	cached, hit := coinNewsCacheEntries[db]
	coinNewsCacheMu.RUnlock()
	if hit && time.Since(cached.at) < listCacheTTL {
		out := make([]CoinNews, len(cached.rows))
		copy(out, cached.rows)
		return withOutdated(out, time.Now()), nil
	}

	coinNews, err := listCoinNewsNewFormat(ctx, db)
	if err != nil {
		return nil, err
	}

	snapshot := make([]CoinNews, len(coinNews))
	copy(snapshot, coinNews)
	coinNewsCacheMu.Lock()
	coinNewsCacheEntries[db] = coinNewsCacheEntry{rows: snapshot, at: time.Now()}
	coinNewsCacheMu.Unlock()
	withOutdated(coinNews, time.Now())

	return coinNews, nil
}

// withOutdated flags each story of news that is past its retention at now.
// The flag changes with the clock, so the cache does not hold it.
func withOutdated(news []CoinNews, now time.Time) []CoinNews {
	for i := range news {
		news[i].Outdated = Outdated(*news[i].CreatedAt, news[i].RetentionDays, now)
	}
	return news
}

func listCoinNewsNewFormat(ctx context.Context, db *sql.DB) ([]CoinNews, error) {
	type storyRow struct {
		ID        int64          `db:"id"`
		Topic     TopicID        `db:"topic"`
		TopicName string         `db:"topic_name"`
		Headline  string         `db:"headline"`
		Content   string         `db:"content"`
		Fee       btcutil.Amount `db:"fee"`
		Retention int32          `db:"retention_days"`
		BlockTime time.Time      `db:"block_time"`
		Height    uint32         `db:"block_height"`
		TxIndex   uint32         `db:"tx_index"`
		ItemID    string         `db:"item_id"`
		RawTLV    []byte         `db:"raw_tlv"`
		URL       string         `db:"url"`
		Subtype   int32          `db:"subtype"`
		NSFW      bool           `db:"nsfw"`
		TxID      string         `db:"txid"`
		Vout      uint32         `db:"vout"`
	}
	rows, err := database.Select[storyRow](ctx, db, `
		SELECT
			i.rowid AS id,
			s.topic AS topic,
			COALESCE(ct.name, '') AS topic_name,
			s.headline AS headline,
			COALESCE(s.body, '') AS content,
			COALESCE(o.fee_sats, 0) AS fee,
			COALESCE(ct.retention_days, 0) AS retention_days,
			i.block_time AS block_time,
			i.block_height AS block_height,
			i.tx_index AS tx_index,
			lower(hex(s.item_id)) AS item_id,
			COALESCE(s.raw_tlv, x'') AS raw_tlv,
			COALESCE(s.url, '') AS url,
			s.subtype AS subtype,
			s.nsfw AS nsfw,
			i.txid AS txid,
			i.vout AS vout
		FROM cn_stories s
		JOIN cn_items i ON i.item_id = s.item_id
		LEFT JOIN cn_topics ct ON ct.topic = s.topic
		LEFT JOIN op_returns o ON o.txid = i.txid AND o.vout = i.vout
		WHERE trim(s.headline) != ''
		ORDER BY fee DESC, i.block_height DESC, i.tx_index DESC, i.vout_index DESC
	`)
	if err != nil {
		return nil, fmt.Errorf("list coin news: query new-format stories: %w", err)
	}

	type continuationTarget struct {
		idx    int
		itemID string
		rawTLV []byte
	}
	var out []CoinNews
	var toReassemble []continuationTarget
	for _, row := range rows {
		if strings.TrimSpace(row.Headline) == "" {
			continue
		}
		blockTime := row.BlockTime
		out = append(out, CoinNews{
			ID:            row.ID,
			Topic:         row.Topic,
			TopicName:     row.TopicName,
			Headline:      row.Headline,
			Content:       row.Content,
			HeadBody:      row.Content,
			Fee:           row.Fee,
			ItemID:        row.ItemID,
			URL:           row.URL,
			Subtype:       row.Subtype,
			NSFW:          row.NSFW,
			TxID:          row.TxID,
			Vout:          row.Vout,
			RetentionDays: row.Retention,
			BlockHeight:   row.Height,
			TxIndex:       row.TxIndex,
			CreatedAt:     &blockTime,
		})
		toReassemble = append(toReassemble, continuationTarget{idx: len(out) - 1, itemID: row.ItemID, rawTLV: row.RawTLV})
	}

	heads, err := database.Select[string](ctx, db, `SELECT DISTINCT lower(hex(head_id)) FROM cn_continuations`)
	if err != nil {
		return nil, fmt.Errorf("list coin news: select continuation heads: %w", err)
	}
	headSet := lo.Keyify(heads)
	invalid := make(map[int]bool)
	for _, t := range toReassemble {
		if _, ok := headSet[t.itemID]; !ok {
			continue
		}
		tlvs, err := reassembledTLVs(ctx, db, t.itemID, t.rawTLV)
		if errors.Is(err, cnstore.ErrInvalidContinuation) {
			invalid[t.idx] = true
			continue
		}
		if err != nil {
			return nil, fmt.Errorf("list coin news: %w", err)
		}
		url, body, _, nsfw, _, subtype := cnstore.ExtractStoryTLV(tlvs)
		out[t.idx].Content, out[t.idx].URL, out[t.idx].Subtype, out[t.idx].NSFW = body, url, int32(subtype), nsfw
	}
	return lo.Filter(out, func(_ CoinNews, i int) bool { return !invalid[i] }), nil
}

// ListPendingCoinNews returns the stories in the mempool, with the fee the
// mempool gave and the body of their mempool continuations. They have no
// ItemID: a comment needs a confirmed parent.
func ListPendingCoinNews(ctx context.Context, db *sql.DB) ([]CoinNews, error) {
	rows, err := listPendingOPReturns(ctx, db)
	if err != nil {
		return nil, fmt.Errorf("list pending coin news: %w", err)
	}

	type pendingStory struct {
		row   OPReturn
		story *codec.Story
	}
	var stories []pendingStory
	chunks := map[codec.ItemID]map[byte][]byte{}
	for _, row := range rows {
		_, msg, err := codec.DecodeMessage(row.Data)
		if err != nil {
			continue
		}
		switch m := msg.(type) {
		case *codec.Story:
			if strings.TrimSpace(m.Headline) != "" {
				stories = append(stories, pendingStory{row: row, story: m})
			}
		case *codec.Continuation:
			if chunks[m.Head] == nil {
				chunks[m.Head] = map[byte][]byte{}
			}
			// The first seen chunk of a seq wins, as the index keeps the first.
			if _, found := chunks[m.Head][m.Seq]; !found {
				chunks[m.Head][m.Seq] = m.Chunk
			}
		}
	}

	out := make([]CoinNews, 0, len(stories))
	for _, s := range stories {
		tlvs, err := pendingStoryTLVs(s.row, s.story, chunks)
		if err != nil {
			return nil, fmt.Errorf("list pending coin news: %w", err)
		}
		url, body, _, nsfw, _, subtype := cnstore.ExtractStoryTLV(tlvs)
		_, headBody, _, _, _, _ := cnstore.ExtractStoryTLV(s.story.TLVs)
		out = append(out, CoinNews{
			ID:        s.row.ID,
			Topic:     TopicID(s.story.Topic),
			Headline:  s.story.Headline,
			Content:   body,
			HeadBody:  headBody,
			Fee:       s.row.Fee,
			URL:       url,
			Subtype:   int32(subtype),
			NSFW:      nsfw,
			TxID:      s.row.TxID,
			Vout:      uint32(s.row.Vout),
			Pending:   true,
			CreatedAt: s.row.CreatedAt,
		})
	}
	return out, nil
}

// pendingStoryTLVs joins the mempool chunks of a pending story to its own TLVs.
// It uses the chunks from seq 0 up to the first gap. While a chunk is still
// missing, the joined bytes can end in a cut TLV: then the story shows its own TLVs.
func pendingStoryTLVs(row OPReturn, story *codec.Story, chunks map[codec.ItemID]map[byte][]byte) ([]codec.TLV, error) {
	id, err := cnstore.ItemIDOf(row.TxID, uint32(row.Vout))
	if err != nil {
		return nil, err
	}
	var parts [][]byte
	for seq := 0; seq <= 0xff; seq++ {
		chunk, found := chunks[id][byte(seq)]
		if !found {
			break
		}
		parts = append(parts, chunk)
	}
	if len(parts) == 0 {
		return story.TLVs, nil
	}
	raw, err := codec.SerialiseTLVs(story.TLVs)
	if err != nil {
		return nil, fmt.Errorf("serialise story tlvs: %w", err)
	}
	tlvs, err := cnstore.JoinChunks(story.TLVs, raw, parts)
	if errors.Is(err, cnstore.ErrInvalidContinuation) {
		return story.TLVs, nil
	}
	return tlvs, err
}

// ListPendingComments returns the signed comments in the mempool, the first seen first.
func ListPendingComments(ctx context.Context, db *sql.DB) ([]cnstore.Comment, error) {
	rows, err := listPendingOPReturns(ctx, db)
	if err != nil {
		return nil, fmt.Errorf("list pending comments: %w", err)
	}

	var out []cnstore.Comment
	for _, row := range rows {
		comment, ok, err := cnstore.PendingComment(row.TxID, uint32(row.Vout), row.Data, int64(row.Fee), lo.FromPtr(row.CreatedAt))
		if err != nil {
			return nil, fmt.Errorf("list pending comments: %w", err)
		}
		if ok {
			out = append(out, comment)
		}
	}
	return out, nil
}

// ListPendingReactions returns the reactions that the CoinNews index does not
// hold yet, with the fee the mempool gave, by hex parent ItemID.
func ListPendingReactions(ctx context.Context, db *sql.DB) (map[string][]cnstore.Reaction, error) {
	rows, err := listPendingOPReturns(ctx, db)
	if err != nil {
		return nil, fmt.Errorf("list pending reactions: %w", err)
	}

	out := map[string][]cnstore.Reaction{}
	for _, row := range rows {
		_, msg, err := codec.DecodeMessage(row.Data)
		if err != nil {
			continue
		}
		reaction, ok := msg.(*codec.Reaction)
		if !ok {
			continue
		}
		parent := reaction.Parent.String()
		out[parent] = append(out[parent], cnstore.Reaction{ParentID: parent, Emoji: reaction.Emoji, FeeSats: int64(row.Fee)})
	}
	return out, nil
}

func reassembledTLVs(ctx context.Context, db *sql.DB, itemIDHex string, rawTLV []byte) ([]codec.TLV, error) {
	raw, err := hex.DecodeString(itemIDHex)
	if err != nil {
		return nil, fmt.Errorf("decode item id %q: %w", itemIDHex, err)
	}
	if len(raw) != codec.ItemIDLen {
		return nil, fmt.Errorf("item id %q is %d bytes, want %d", itemIDHex, len(raw), codec.ItemIDLen)
	}
	var headID codec.ItemID
	copy(headID[:], raw)

	tlvs, err := cnstore.ReassembleTLVs(ctx, db, headID, rawTLV)
	if err != nil {
		return nil, fmt.Errorf("reassemble story %s: %w", itemIDHex, err)
	}
	return tlvs, nil
}
