package engines

import (
	"testing"
	"time"

	"github.com/btcsuite/btcd/btcec/v2"
	"github.com/btcsuite/btcd/btcec/v2/schnorr"
	"github.com/btcsuite/btcd/btcutil"
	"github.com/btcsuite/btcd/chaincfg/chainhash"
	"github.com/btcsuite/btcd/wire"
	"github.com/samber/lo"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	cnstore "github.com/LayerTwo-Labs/sidesail/bitwindow/server/models/coinnews"
	"github.com/LayerTwo-Labs/sidesail/bitwindow/server/models/opreturns"
	codec "github.com/LayerTwo-Labs/sidesail/coinnews/codec"
)

// chainOf indexes each payload in its own block from height from, at the fee given, and returns the ItemIDs.
func chainOf(t *testing.T, p *Parser, from uint32, payloads [][]byte, fees []int64) []codec.ItemID {
	t.Helper()
	var blocks []lo.Tuple2[uint32, *wire.MsgBlock]
	var rows []opreturns.OPReturn
	ids := make([]codec.ItemID, len(payloads))
	for i, payload := range payloads {
		block := blockOfWithPrevHash(t, [][]byte{payload}, time.Unix(1_700_000_000+int64(i), 0).UTC(), chainhash.Hash{0xce, byte(from), byte(i)})
		height := from + uint32(i)
		tx := block.Transactions[0]
		rows = append(rows, opreturns.OPReturn{TxID: tx.TxID(), Vout: 0, Data: payload, Fee: btcutil.Amount(fees[i]), Height: &height})
		hash := tx.TxHash()
		ids[i] = codec.ComputeItemID([32]byte(hash), 0)
		blocks = append(blocks, lo.T2(height, block))
	}
	require.NoError(t, opreturns.Persist(t.Context(), p.db, rows))
	require.NoError(t, p.indexCoinNewsBlocks(t.Context(), blocks))
	return ids
}

func signedCommentOn(t *testing.T, key *btcec.PrivateKey, parent codec.ItemID, body string) []byte {
	t.Helper()
	tlvs := []codec.TLV{{Tag: codec.TLVBody, Value: []byte(body)}}
	blob, err := codec.SerialiseTLVs(tlvs)
	require.NoError(t, err)
	digest := codec.CommentSigHash(parent, blob)
	sig, err := schnorr.Sign(key, digest[:])
	require.NoError(t, err)
	c := codec.Comment{Parent: parent, TLVs: tlvs}
	copy(c.AuthorXPK[:], schnorr.SerializePubKey(key.PubKey()))
	copy(c.Sig[:], sig.Serialize())
	payload, err := codec.EncodeComment(c)
	require.NoError(t, err)
	return payload
}

func TestCoinNewsIndexer_CommentRules(t *testing.T) {
	t.Parallel()
	p := newCoinNewsParser(t)
	key, err := btcec.NewPrivateKey()
	require.NoError(t, err)

	story, err := codec.EncodeStory(codec.Story{Topic: codec.Topic{1, 2, 3, 4}, Headline: "ab", TLVs: []codec.TLV{
		{Tag: codec.TLVBody, Value: []byte("cd")},
	}})
	require.NoError(t, err)
	storyID := chainOf(t, p, 500, [][]byte{story}, []int64{1000})[0]

	chainOf(t, p, 501, [][]byte{
		signedCommentOn(t, key, storyID, "cheap"),
		signedCommentOn(t, key, storyID, "wxyz"),
		signedCommentOn(t, key, storyID, "vwxyz"),
	}, []int64{999, 1000, 5000})

	thread, err := cnstore.ListThread(t.Context(), p.db, storyID)
	require.NoError(t, err)
	assert.Equal(t, []string{"wxyz"}, lo.Map(thread, func(c cnstore.Comment, _ int) string { return c.Body }))
}

func TestCoinNewsIndexer_Reactions(t *testing.T) {
	t.Parallel()
	p := newCoinNewsParser(t)

	story, err := codec.EncodeStory(codec.Story{Topic: codec.Topic{1, 2, 3, 4}, Headline: "Story"})
	require.NoError(t, err)
	storyID := chainOf(t, p, 500, [][]byte{story}, []int64{1000})[0]

	react := func(parent codec.ItemID, emoji string) []byte {
		payload, err := codec.EncodeReaction(codec.Reaction{Parent: parent, Emoji: emoji})
		require.NoError(t, err)
		return payload
	}
	chainOf(t, p, 501, [][]byte{
		react(storyID, "👍"), react(storyID, "👎"), react(storyID, "👎"), react(codec.ItemID{0xff}, "👍"),
	}, []int64{3513, 617, 8000, 9999})

	reactions, err := cnstore.ListReactions(t.Context(), p.db)
	require.NoError(t, err)
	assert.Equal(t, map[string][]cnstore.Reaction{storyID.String(): {
		{ParentID: storyID.String(), Emoji: "👎", FeeSats: 8617},
		{ParentID: storyID.String(), Emoji: "👍", FeeSats: 3513},
	}}, reactions)
}
