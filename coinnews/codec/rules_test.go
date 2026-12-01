package coinnews_test

import (
	"testing"

	"github.com/stretchr/testify/require"

	coinnews "github.com/LayerTwo-Labs/sidesail/coinnews/codec"
)

func TestCheckComment(t *testing.T) {
	story := coinnews.StoryRules{FeeSats: 1000, Headline: "Héllo", Body: "wörld"}
	for _, tc := range []struct {
		name string
		fee  int64
		body string
		want error
	}{
		{"same fee, same length", 1000, "0123456789", nil},
		{"higher fee, empty", 5000, "", nil},
		{"lower fee", 999, "ok", coinnews.ErrCommentFeeTooLow},
		{"one character too long", 1000, "01234567890", coinnews.ErrCommentTooLong},
		{"emoji count as one character", 1000, "👍👍👍👍👍👍👍👍👍👍", nil},
		{"invalid bytes count as one character each", 1000, "\xff\xff\xff\xff\xff\xff\xff\xff\xff\xff", nil},
	} {
		t.Run(tc.name, func(t *testing.T) {
			require.ErrorIs(t, coinnews.CheckComment(story, tc.fee, tc.body), tc.want)
		})
	}
}
