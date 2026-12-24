// Package coinnews persists CoinNews messages decoded by the
// `sidesail/coinnews/codec` package. The codec is pure bytes, the store is
// database/SQL only. The engine's parser joins them (see `bitwindow/server/engines`).
package coinnews

import (
	"cmp"
	"context"
	"database/sql"
	"encoding/hex"
	"errors"
	"fmt"
	"slices"
	"time"

	"github.com/LayerTwo-Labs/sidesail/bitwindow/server/database"
	codec "github.com/LayerTwo-Labs/sidesail/coinnews/codec"
)

// Comment is one node in a reply thread (spec §7).
type Comment struct {
	ItemID     string    `db:"item_id"`    // hex 12-byte ItemID
	ParentID   string    `db:"parent_id"`  // hex 12-byte parent ItemID
	Author     string    `db:"author_xpk"` // hex 32-byte x-only pubkey
	Body       string    `db:"body"`
	URL        string    `db:"url"`
	Lang       string    `db:"lang"`
	ReplyQuote string    `db:"reply_quote"`
	FeeSats    int64     `db:"fee_sats"` // 0 when unknown
	CreatedAt  time.Time `db:"block_time"`
	// Pending is true while the comment has no block. CreatedAt is then the
	// time the mempool got it.
	Pending bool `db:"-"`
}

// ListThread returns every Comment transitively rooted at `root` (a
// story or comment ItemID), highest fee first, then in scan order.
// Callers build the reply tree from each Comment's ParentID.
func ListThread(ctx context.Context, db *sql.DB, root codec.ItemID) ([]Comment, error) {
	out, err := database.Select[Comment](ctx, db, `
		WITH RECURSIVE thread(item_id) AS (
			SELECT item_id FROM cn_comments WHERE parent_id = ?
			UNION
			SELECT c.item_id FROM cn_comments c JOIN thread t ON c.parent_id = t.item_id
		)
		SELECT
			lower(hex(cm.item_id)) AS item_id,
			lower(hex(cm.parent_id)) AS parent_id,
			lower(hex(cm.author_xpk)) AS author_xpk,
			COALESCE(cm.body, '') AS body,
			COALESCE(cm.url, '') AS url,
			COALESCE(cm.lang, '') AS lang,
			COALESCE(cm.reply_quote, '') AS reply_quote,
			i.block_time,
			COALESCE(o.fee_sats, 0) AS fee_sats
		FROM thread t
		JOIN cn_comments cm ON cm.item_id = t.item_id
		JOIN cn_items i ON i.item_id = cm.item_id
		LEFT JOIN op_returns o ON o.txid = i.txid AND o.vout = i.vout
		ORDER BY fee_sats DESC, i.block_height, i.tx_index, i.vout_index
	`, root[:])
	if err != nil {
		return nil, fmt.Errorf("coinnews: query thread: %w", err)
	}
	return out, nil
}

// WithPending adds the mempool comments that reply to root, or to a comment of
// the thread, and ranks the result as ListThread does.
func WithPending(root codec.ItemID, thread, pending []Comment) []Comment {
	inThread := map[string]bool{root.String(): true}
	for _, c := range thread {
		inThread[c.ItemID] = true
	}
	out := slices.Clone(thread)
	// A reply can come before its pending parent, so read until no comment joins.
	for joined := true; joined; {
		joined = false
		for _, c := range pending {
			if inThread[c.ItemID] || !inThread[c.ParentID] {
				continue
			}
			inThread[c.ItemID] = true
			out = append(out, c)
			joined = true
		}
	}
	slices.SortStableFunc(out, func(a, b Comment) int { return cmp.Compare(b.FeeSats, a.FeeSats) })
	return out
}

// KeepAllowed returns the comments of pending that the rules of story let an index hold (spec §7.1).
func KeepAllowed(story codec.StoryRules, pending []Comment) []Comment {
	return slices.DeleteFunc(slices.Clone(pending), func(c Comment) bool {
		return codec.CheckComment(story, c.FeeSats, c.Body) != nil
	})
}

// PendingComment returns the comment of a mempool output, or false for a
// payload that is not a comment with a valid signature.
func PendingComment(txid string, vout uint32, data []byte, feeSats int64, seen time.Time) (Comment, bool, error) {
	_, msg, err := codec.DecodeMessage(data)
	if err != nil {
		return Comment{}, false, nil
	}
	c, ok := msg.(*codec.Comment)
	if !ok || codec.VerifyComment(c) != nil {
		return Comment{}, false, nil
	}
	id, err := ItemIDOf(txid, vout)
	if err != nil {
		return Comment{}, false, err
	}
	url, body, lang, replyQuote := extractCommentTLV(c.TLVs)
	return Comment{
		ItemID:     id.String(),
		ParentID:   c.Parent.String(),
		Author:     hex.EncodeToString(c.AuthorXPK[:]),
		Body:       body,
		URL:        url,
		Lang:       lang,
		ReplyQuote: replyQuote,
		FeeSats:    feeSats,
		CreatedAt:  seen,
		Pending:    true,
	}, true, nil
}

// ItemIDOf returns the ItemID of an output (spec §4.1). txid is display hex.
func ItemIDOf(txid string, vout uint32) (codec.ItemID, error) {
	raw, err := hex.DecodeString(txid)
	if err != nil {
		return codec.ItemID{}, fmt.Errorf("coinnews: decode txid %q: %w", txid, err)
	}
	if len(raw) != 32 {
		return codec.ItemID{}, fmt.Errorf("coinnews: txid %q is %d bytes, want 32", txid, len(raw))
	}
	// The spec hashes the txid in natural byte order.
	slices.Reverse(raw)
	return codec.ComputeItemID([32]byte(raw), vout), nil
}

// BlockPos locates an Item in canonical scan order (spec §4.2). It is a value
// type, so an indexed Item always has a full position.
type BlockPos struct {
	BlockHeight uint32
	TxIndex     uint32
	VoutIndex   uint32
	BlockTime   time.Time
	TxID        string
}

// IndexEnv is everything the persistence layer needs about a single
// decoded Message: where it lives on chain (BlockPos) plus the typed
// payload returned by codec.DecodeMessage.
type IndexEnv struct {
	Pos     BlockPos
	TypeTag codec.TypeTag
	Msg     any // *codec.TopicCreation | *codec.Story | *codec.Comment | *codec.Continuation | *codec.Reaction
}

// ItemRef is an indexed Item's canonical scan position (spec §4.2):
// (block_height, tx_index, vout_index).
type ItemRef struct {
	BlockHeight uint32        `db:"block_height"`
	TxIndex     uint32        `db:"tx_index"`
	VoutIndex   uint32        `db:"vout_index"`
	TypeTag     codec.TypeTag `db:"type_tag"`
}

// Before reports whether a is strictly earlier than b in canonical scan
// order. This is the spec's only notion of "earlier" (spec §4.2).
func (a ItemRef) Before(b ItemRef) bool {
	if a.BlockHeight != b.BlockHeight {
		return a.BlockHeight < b.BlockHeight
	}
	if a.TxIndex != b.TxIndex {
		return a.TxIndex < b.TxIndex
	}
	return a.VoutIndex < b.VoutIndex
}

// ResolveItem looks up an ItemID in the index (items_by_id, spec §4.1)
// and returns its scan position plus whether it is present. References
// to absent ItemIDs are unresolvable and the referring Message MUST be
// dropped (spec §4.1, §7, §8).
func ResolveItem(ctx context.Context, db *sql.DB, id codec.ItemID) (ItemRef, bool, error) {
	ref, err := database.Get[ItemRef](ctx, db,
		`SELECT block_height, tx_index, vout_index, type_tag FROM cn_items WHERE item_id = ?`,
		id[:],
	)
	switch {
	case err == nil:
		return ref, true, nil
	case errors.Is(err, sql.ErrNoRows):
		return ItemRef{}, false, nil
	default:
		return ItemRef{}, false, fmt.Errorf("coinnews: resolve item: %w", err)
	}
}

// RootStory walks up the comment chain from id to its Story (spec §7.1).
// It returns false when the chain ends at no Story.
func RootStory(ctx context.Context, db *sql.DB, id codec.ItemID) (codec.StoryRules, bool, error) {
	type row struct {
		FeeSats  int64  `db:"fee_sats"`
		Headline string `db:"headline"`
		Body     string `db:"body"`
	}
	r, err := database.Get[row](ctx, db, `
		WITH RECURSIVE up(id) AS (
			SELECT ?
			UNION ALL
			SELECT c.parent_id FROM cn_comments c JOIN up ON c.item_id = up.id
		)
		SELECT COALESCE(o.fee_sats, 0) AS fee_sats, s.headline, COALESCE(s.body, '') AS body
		FROM up
		JOIN cn_stories s ON s.item_id = up.id
		JOIN cn_items   i ON i.item_id = s.item_id
		LEFT JOIN op_returns o ON o.txid = i.txid AND o.vout = i.vout
	`, id[:])
	switch {
	case errors.Is(err, sql.ErrNoRows):
		return codec.StoryRules{}, false, nil
	case err != nil:
		return codec.StoryRules{}, false, fmt.Errorf("coinnews: root story: %w", err)
	}
	return codec.StoryRules{FeeSats: r.FeeSats, Headline: r.Headline, Body: r.Body}, true, nil
}

// StoryRulesOf returns what spec §7.1 reads from each indexed Story, by hex ItemID.
func StoryRulesOf(ctx context.Context, db *sql.DB) (map[string]codec.StoryRules, error) {
	type row struct {
		ItemID   string `db:"item_id"`
		FeeSats  int64  `db:"fee_sats"`
		Headline string `db:"headline"`
		Body     string `db:"body"`
	}
	rows, err := database.Select[row](ctx, db, `
		SELECT lower(hex(s.item_id)) AS item_id, COALESCE(o.fee_sats, 0) AS fee_sats,
		       s.headline, COALESCE(s.body, '') AS body
		FROM cn_stories s
		JOIN cn_items i ON i.item_id = s.item_id
		LEFT JOIN op_returns o ON o.txid = i.txid AND o.vout = i.vout
	`)
	if err != nil {
		return nil, fmt.Errorf("coinnews: story rules: %w", err)
	}
	out := make(map[string]codec.StoryRules, len(rows))
	for _, r := range rows {
		out[r.ItemID] = codec.StoryRules{FeeSats: r.FeeSats, Headline: r.Headline, Body: r.Body}
	}
	return out, nil
}

// TxFee returns the fee of a transaction with an OP_RETURN, 0 when unknown.
func TxFee(ctx context.Context, db *sql.DB, txid string) (int64, error) {
	fee, err := database.Get[int64](ctx, db,
		`SELECT COALESCE(MAX(fee_sats), 0) FROM op_returns WHERE txid = ?`, txid)
	if err != nil {
		return 0, fmt.Errorf("coinnews: fee of %s: %w", txid, err)
	}
	return fee, nil
}

// Reaction is the fee total of one emoji on an Item (spec §8).
type Reaction struct {
	ParentID string `db:"parent_id"`
	Emoji    string `db:"emoji"`
	FeeSats  int64  `db:"fee_sats"`
}

// ListReactions returns the reactions of every Item by hex ItemID, highest total first.
func ListReactions(ctx context.Context, db *sql.DB) (map[string][]Reaction, error) {
	rows, err := database.Select[Reaction](ctx, db, `
		SELECT lower(hex(r.parent_id)) AS parent_id, r.emoji, SUM(COALESCE(o.fee_sats, 0)) AS fee_sats
		FROM cn_reactions r
		JOIN cn_items i ON i.item_id = r.item_id
		LEFT JOIN op_returns o ON o.txid = i.txid AND o.vout = i.vout
		GROUP BY r.parent_id, r.emoji
		ORDER BY fee_sats DESC, r.emoji ASC
	`)
	if err != nil {
		return nil, fmt.Errorf("coinnews: list reactions: %w", err)
	}
	out := map[string][]Reaction{}
	for _, r := range rows {
		out[r.ParentID] = append(out[r.ParentID], r)
	}
	return out, nil
}

// Index writes one decoded CoinNews message. It is idempotent on (txid, vout).
// The caller must verify the signatures and the references first (spec §4.1).
func Index(ctx context.Context, db *sql.DB, env IndexEnv) error {
	tx, err := db.BeginTx(ctx, nil)
	if err != nil {
		return fmt.Errorf("coinnews: begin tx: %w", err)
	}
	defer database.SafeDefer(ctx, tx.Rollback)

	itemID, err := registerItem(ctx, tx, env)
	if err != nil {
		return err
	}

	switch m := env.Msg.(type) {
	case *codec.TopicCreation:
		if err := indexTopic(ctx, tx, env.Pos, m); err != nil {
			return err
		}
	case *codec.Story:
		if err := indexStory(ctx, tx, itemID, m); err != nil {
			return err
		}
	case *codec.Comment:
		if err := indexComment(ctx, tx, itemID, m); err != nil {
			return err
		}
	case *codec.Continuation:
		if err := indexContinuation(ctx, tx, env.Pos, m); err != nil {
			return err
		}
	case *codec.Reaction:
		if _, err := tx.ExecContext(ctx, `
			INSERT OR IGNORE INTO cn_reactions (item_id, parent_id, emoji) VALUES (?, ?, ?)
		`, itemID[:], m.Parent[:], m.Emoji); err != nil {
			return fmt.Errorf("coinnews: insert cn_reactions: %w", err)
		}
	default:
		return fmt.Errorf("coinnews: unhandled message type %T", env.Msg)
	}

	return tx.Commit()
}

// registerItem inserts the row in cn_items and returns the ItemID it
// was indexed by. Every confirmed CoinNews Message — including Topic
// Creations — gets a row here so the determinism budget (spec §4.2)
// can hash a stable items_by_id tuple.
func registerItem(ctx context.Context, tx *sql.Tx, env IndexEnv) (codec.ItemID, error) {
	id, err := ItemIDOf(env.Pos.TxID, env.Pos.VoutIndex)
	if err != nil {
		return codec.ItemID{}, err
	}

	_, err = tx.ExecContext(ctx, `
		INSERT OR IGNORE INTO cn_items
			(item_id, txid, vout, block_height, tx_index, vout_index, type_tag, block_time)
		VALUES (?, ?, ?, ?, ?, ?, ?, ?)
	`, id[:], env.Pos.TxID, env.Pos.VoutIndex, env.Pos.BlockHeight, env.Pos.TxIndex, env.Pos.VoutIndex, byte(env.TypeTag), env.Pos.BlockTime)
	if err != nil {
		return codec.ItemID{}, fmt.Errorf("coinnews: insert cn_items: %w", err)
	}
	return id, nil
}

func indexTopic(ctx context.Context, tx *sql.Tx, pos BlockPos, t *codec.TopicCreation) error {
	// Earliest confirmed creation per topic wins. PRIMARY KEY conflict
	// ⇒ silently ignored — exactly the spec §5 semantics.
	_, err := tx.ExecContext(ctx, `
		INSERT OR IGNORE INTO cn_topics
			(topic, name, retention_days, created_height, txid)
		VALUES (?, ?, ?, ?, ?)
	`, t.Topic[:], t.Name, t.RetentionDays, pos.BlockHeight, pos.TxID)
	if err != nil {
		return fmt.Errorf("coinnews: insert cn_topics: %w", err)
	}
	return nil
}

func indexStory(ctx context.Context, tx *sql.Tx, id codec.ItemID, s *codec.Story) error {
	url, body, lang, nsfw, mediaHash, subtype := ExtractStoryTLV(s.TLVs)
	rawTLV, err := codec.SerialiseTLVs(s.TLVs)
	if err != nil {
		return fmt.Errorf("coinnews: serialise story tlvs: %w", err)
	}
	_, err = tx.ExecContext(ctx, `
		INSERT OR IGNORE INTO cn_stories
			(item_id, topic, headline, subtype, url, body, lang, nsfw, media_hash, raw_tlv)
		VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
	`, id[:], s.Topic[:], s.Headline, byte(subtype),
		nullableString(url), nullableString(body), nullableString(lang),
		nsfw, nullableBytes(mediaHash), rawTLV)
	if err != nil {
		return fmt.Errorf("coinnews: insert cn_stories: %w", err)
	}
	return nil
}

func indexComment(ctx context.Context, tx *sql.Tx, id codec.ItemID, c *codec.Comment) error {
	url, body, lang, replyQuote := extractCommentTLV(c.TLVs)
	rawTLV, err := codec.SerialiseTLVs(c.TLVs)
	if err != nil {
		return fmt.Errorf("coinnews: serialise comment tlvs: %w", err)
	}
	_, err = tx.ExecContext(ctx, `
		INSERT OR IGNORE INTO cn_comments
			(item_id, parent_id, author_xpk, body, url, lang, reply_quote, raw_tlv)
		VALUES (?, ?, ?, ?, ?, ?, ?, ?)
	`, id[:], c.Parent[:], c.AuthorXPK[:],
		nullableString(body), nullableString(url), nullableString(lang),
		nullableString(replyQuote), rawTLV)
	if err != nil {
		return fmt.Errorf("coinnews: insert cn_comments: %w", err)
	}
	return nil
}

func indexContinuation(ctx context.Context, tx *sql.Tx, pos BlockPos, c *codec.Continuation) error {
	_, err := tx.ExecContext(ctx, `
		INSERT OR IGNORE INTO cn_continuations
			(head_id, seq, chunk, block_height, tx_index, vout_index)
		VALUES (?, ?, ?, ?, ?, ?)
	`, c.Head[:], c.Seq, c.Chunk, pos.BlockHeight, pos.TxIndex, pos.VoutIndex)
	if err != nil {
		return fmt.Errorf("coinnews: insert cn_continuations: %w", err)
	}
	return nil
}

// StoryWindow is the stories with a headline in blocks with a block time at or
// after a time.
type StoryWindow struct {
	Stories int64 `db:"stories"`
	// OldestUnix is the block time of the oldest story, in Unix seconds.
	OldestUnix int64 `db:"oldest"`
}

// Oldest returns the block time of the oldest story, or the zero time for no story.
func (w StoryWindow) Oldest() time.Time {
	if w.Stories == 0 {
		return time.Time{}
	}
	return time.Unix(w.OldestUnix, 0)
}

// StoriesSince returns the stories with a headline in blocks with a block time
// at or after since. It compares whole seconds.
func StoriesSince(ctx context.Context, db *sql.DB, since time.Time) (StoryWindow, error) {
	window, err := database.Get[StoryWindow](ctx, db, `
		SELECT COUNT(*) AS stories,
		       COALESCE(CAST(strftime('%s', MIN(datetime(i.block_time))) AS INTEGER), 0) AS oldest
		FROM cn_stories s
		JOIN cn_items i ON i.item_id = s.item_id
		WHERE datetime(i.block_time) >= datetime(?)
		  AND trim(s.headline) != ''
	`, since)
	if err != nil {
		return StoryWindow{}, fmt.Errorf("read stories since %s: %w", since, err)
	}
	return window, nil
}

// ReassembleTLVs returns the TLV section of a head with its confirmed
// continuations, as JoinChunks joins them. It uses the chunks from seq 0 up to
// the first gap or the first chunk that is not after the chunk before it in
// scan order: spec §9 drops such a continuation, not the story.
func ReassembleTLVs(ctx context.Context, db *sql.DB, headID codec.ItemID, headRawTLV []byte) ([]codec.TLV, error) {
	headTLVs, err := codec.DecodeTLVs(headRawTLV)
	if err != nil {
		return nil, fmt.Errorf("coinnews: decode head tlv: %w", err)
	}

	type continuation struct {
		Seq       int    `db:"seq"`
		Chunk     []byte `db:"chunk"`
		TxIndex   uint32 `db:"tx_index"`
		VoutIndex uint32 `db:"vout_index"`
	}
	chunks, err := database.Select[continuation](ctx, db, `
		SELECT seq, chunk, tx_index, vout_index
		FROM cn_continuations WHERE head_id = ? ORDER BY seq
	`, headID[:])
	if err != nil {
		return nil, fmt.Errorf("coinnews: query continuations: %w", err)
	}

	var (
		parts   [][]byte
		prevPos ItemRef
	)
	for _, c := range chunks {
		pos := ItemRef{TxIndex: c.TxIndex, VoutIndex: c.VoutIndex}
		if c.Seq != len(parts) || (len(parts) > 0 && !prevPos.Before(pos)) {
			break
		}
		parts = append(parts, c.Chunk)
		prevPos = pos
	}
	return JoinChunks(headTLVs, headRawTLV, parts), nil
}

// JoinChunks appends continuation chunks, in seq order from 0, to the TLV
// section of a head (spec §9). It uses the most chunks that decode to TLVs
// within MaxReassembledLen, so a chunk that anybody can add after the last
// chunk of the author cannot hide the story. With no such chunk it returns
// headTLVs.
func JoinChunks(headTLVs []codec.TLV, headRawTLV []byte, chunks [][]byte) []codec.TLV {
	full := slices.Clone(headRawTLV)
	boundaries := make(map[int]bool, len(chunks))
	for _, chunk := range chunks {
		if len(full)+len(chunk) > codec.MaxReassembledLen {
			break
		}
		full = append(full, chunk...)
		boundaries[len(full)] = true
	}
	tlvs, ends, _ := codec.DecodeTLVPrefix(full)
	for i := len(ends) - 1; i >= 0; i-- {
		if boundaries[ends[i]] {
			return tlvs[:i+1]
		}
	}
	return headTLVs
}

// ExtractStoryTLV pulls the columns we hoist out of the Story TLV blob
// for fast feed queries. Anything we don't hoist remains in raw_tlv so
// schema upgrades can re-derive without re-scanning the chain.
func ExtractStoryTLV(tlvs []codec.TLV) (url, body, lang string, nsfw bool, mediaHash []byte, subtype codec.Subtype) {
	if t := codec.FindFirst(tlvs, codec.TLVURL); t != nil {
		url = string(t.Value)
	}
	if t := codec.FindFirst(tlvs, codec.TLVBody); t != nil {
		body = string(t.Value)
	}
	if t := codec.FindFirst(tlvs, codec.TLVLang); t != nil {
		lang = string(t.Value)
	}
	if t := codec.FindFirst(tlvs, codec.TLVNSFW); t != nil {
		nsfw = len(t.Value) > 0 && t.Value[0] != 0
	}
	if t := codec.FindFirst(tlvs, codec.TLVMediaHash); t != nil && len(t.Value) == 32 {
		mediaHash = append([]byte{}, t.Value...)
	}
	if t := codec.FindFirst(tlvs, codec.TLVSubtype); t != nil && len(t.Value) > 0 {
		subtype = codec.Subtype(t.Value[0])
	}
	return
}

func extractCommentTLV(tlvs []codec.TLV) (url, body, lang, replyQuote string) {
	if t := codec.FindFirst(tlvs, codec.TLVURL); t != nil {
		url = string(t.Value)
	}
	if t := codec.FindFirst(tlvs, codec.TLVBody); t != nil {
		body = string(t.Value)
	}
	if t := codec.FindFirst(tlvs, codec.TLVLang); t != nil {
		lang = string(t.Value)
	}
	if t := codec.FindFirst(tlvs, codec.TLVReplyQuote); t != nil {
		replyQuote = string(t.Value)
	}
	return
}

func nullableString(s string) any {
	if s == "" {
		return nil
	}
	return s
}

func nullableBytes(b []byte) any {
	if len(b) == 0 {
		return nil
	}
	return b
}
