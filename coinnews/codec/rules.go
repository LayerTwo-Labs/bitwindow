package coinnews

import (
	"errors"
	"unicode/utf8"
)

var (
	// ErrCommentFeeTooLow identifies a Comment that pays less than its root Story.
	ErrCommentFeeTooLow = errors.New("coinnews: comment fee is lower than the story fee")
	// ErrCommentTooLong identifies a Comment with more characters than its root Story.
	ErrCommentTooLong = errors.New("coinnews: comment is longer than the story")
)

// StoryRules is what spec §7.1 reads from the root Story of a Comment.
type StoryRules struct {
	FeeSats  int64
	Headline string
	Body     string
}

// MaxCommentLen is the most characters a Comment on this Story can hold.
func (s StoryRules) MaxCommentLen() int {
	return TextLen(s.Headline) + TextLen(s.Body)
}

// CheckComment applies spec §7.1. Body is the Comment's own body TLV.
func CheckComment(story StoryRules, commentFeeSats int64, body string) error {
	if commentFeeSats < story.FeeSats {
		return ErrCommentFeeTooLow
	}
	if TextLen(body) > story.MaxCommentLen() {
		return ErrCommentTooLong
	}
	return nil
}

// TextLen counts the characters of a text field, as Unicode code points.
func TextLen(s string) int {
	return utf8.RuneCountInString(Text(s))
}
