package scanner

import (
	"context"
	"encoding/hex"
	"fmt"
	"slices"
	"testing"
	"time"

	"github.com/btcsuite/btcd/btcec/v2"
	"github.com/btcsuite/btcd/btcec/v2/schnorr"
	"github.com/rs/zerolog"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	codec "github.com/LayerTwo-Labs/sidesail/coinnews/codec"
	"github.com/LayerTwo-Labs/sidesail/coinnews/server/store"
)

type board struct {
	t    *testing.T
	s    *Scanner
	key  *btcec.PrivateKey
	next uint32
}

func newBoard(t *testing.T) *board {
	t.Helper()
	db, err := store.Open(context.Background(), t.TempDir()+"/coinnews.db")
	require.NoError(t, err)
	t.Cleanup(func() { _ = db.Close() })
	key, err := btcec.NewPrivateKey()
	require.NoError(t, err)
	return &board{t: t, s: &Scanner{DB: db, Log: zerolog.Nop()}, key: key}
}

// post indexes payload in its own transaction of block 10 and returns its ItemID.
func (b *board) post(payload []byte, feeSats int64) codec.ItemID {
	b.t.Helper()
	b.next++
	txid := fmt.Sprintf("%064x", b.next)
	pos := store.BlockPos{
		BlockHeight: 10, TxIndex: b.next, BlockTime: time.Unix(1_700_000_000, 0).UTC(),
		TxID: txid, FeeSats: feeSats,
	}
	require.NoError(b.t, b.s.indexPayload(context.Background(), payload, pos))

	raw, err := hex.DecodeString(txid)
	require.NoError(b.t, err)
	slices.Reverse(raw)
	return codec.ComputeItemID([32]byte(raw), 0)
}

func (b *board) story(headline, body string, feeSats int64) codec.ItemID {
	b.t.Helper()
	var tlvs []codec.TLV
	if body != "" {
		tlvs = append(tlvs, codec.TLV{Tag: codec.TLVBody, Value: []byte(body)})
	}
	payload, err := codec.EncodeStory(codec.Story{Topic: codec.Topic{1, 2, 3, 4}, Headline: headline, TLVs: tlvs})
	require.NoError(b.t, err)
	return b.post(payload, feeSats)
}

func (b *board) comment(parent codec.ItemID, body string, feeSats int64) codec.ItemID {
	b.t.Helper()
	tlvs := []codec.TLV{{Tag: codec.TLVBody, Value: []byte(body)}}
	blob, err := codec.SerialiseTLVs(tlvs)
	require.NoError(b.t, err)
	digest := codec.CommentSigHash(parent, blob)
	sig, err := schnorr.Sign(b.key, digest[:])
	require.NoError(b.t, err)
	c := codec.Comment{Parent: parent, TLVs: tlvs}
	copy(c.AuthorXPK[:], schnorr.SerializePubKey(b.key.PubKey()))
	copy(c.Sig[:], sig.Serialize())
	payload, err := codec.EncodeComment(c)
	require.NoError(b.t, err)
	return b.post(payload, feeSats)
}

func (b *board) react(parent codec.ItemID, emoji string, feeSats int64) {
	b.t.Helper()
	payload, err := codec.EncodeReaction(codec.Reaction{Parent: parent, Emoji: emoji})
	require.NoError(b.t, err)
	b.post(payload, feeSats)
}

func (b *board) thread(root codec.ItemID) []string {
	b.t.Helper()
	rows, err := store.ListThread(context.Background(), b.s.DB, root)
	require.NoError(b.t, err)
	out := make([]string, len(rows))
	for i, r := range rows {
		out[i] = r.Body
	}
	return out
}

func TestCommentRules(t *testing.T) {
	t.Parallel()

	t.Run("a comment pays at least the story fee", func(t *testing.T) {
		b := newBoard(t)
		story := b.story("Twelve chars", "", 1000)
		b.comment(story, "cheap", 999)
		b.comment(story, "equal", 1000)
		b.comment(story, "more", 5000)
		assert.Equal(t, []string{"more", "equal"}, b.thread(story))
	})

	t.Run("a comment holds no more characters than the headline and the body", func(t *testing.T) {
		b := newBoard(t)
		story := b.story("ab", "cd", 1000)
		b.comment(story, "wxyz", 1000)
		b.comment(story, "vwxyz", 1000)
		b.comment(story, "👍👍👍👍", 1000)
		assert.Equal(t, []string{"wxyz", "👍👍👍👍"}, b.thread(story))
	})

	t.Run("a reply obeys the root story", func(t *testing.T) {
		b := newBoard(t)
		story := b.story("root story", "", 1000)
		top := b.comment(story, "top", 4000)
		b.comment(top, "cheap reply", 999)
		b.comment(top, "reply", 1000)
		assert.Equal(t, []string{"top", "reply"}, b.thread(story))
	})

	t.Run("a reply to a dropped comment is dropped", func(t *testing.T) {
		b := newBoard(t)
		story := b.story("root story", "", 1000)
		dropped := b.comment(story, "cheap", 1)
		b.comment(dropped, "reply", 5000)
		assert.Empty(t, b.thread(story))
	})
}

func TestContinuationOfACommentIsDropped(t *testing.T) {
	t.Parallel()
	ctx := context.Background()
	b := newBoard(t)
	story := b.story("root story", "", 1000)
	comment := b.comment(story, "short", 1000)

	for i, head := range []codec.ItemID{story, comment} {
		payload, err := codec.EncodeContinuation(codec.Continuation{Head: head, Seq: byte(i), Chunk: []byte("more")})
		require.NoError(t, err)
		b.post(payload, 1000)
	}

	var heads [][]byte
	rows, err := b.s.DB.QueryContext(ctx, `SELECT head_id FROM cn_continuations`)
	require.NoError(t, err)
	defer rows.Close() //nolint:errcheck
	for rows.Next() {
		var h []byte
		require.NoError(t, rows.Scan(&h))
		heads = append(heads, h)
	}
	require.NoError(t, rows.Err())
	assert.Equal(t, [][]byte{story[:]}, heads)
}

func TestReactions(t *testing.T) {
	t.Parallel()
	ctx := context.Background()
	b := newBoard(t)
	story := b.story("root story", "", 1000)
	b.react(story, "👍", 3513)
	b.react(story, "👎", 617)
	b.react(story, "💯", 398)
	b.react(story, "👎", 8000)
	b.react(codec.ItemID{0xff}, "👍", 9999)

	got, err := store.ListReactions(ctx, b.s.DB, []codec.ItemID{story})
	require.NoError(t, err)
	assert.Equal(t, []store.Reaction{
		{Emoji: "👎", FeeSats: 8617},
		{Emoji: "👍", FeeSats: 3513},
		{Emoji: "💯", FeeSats: 398},
	}, got[story])
	assert.Len(t, got, 1, "a reaction to an unknown item is dropped")
}
