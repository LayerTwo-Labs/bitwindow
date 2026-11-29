package coinnews

import (
	"strings"
	"unicode"
)

// Text returns the text of a message field as valid UTF-8. The chain can hold
// any bytes in a text field.
func Text(s string) string {
	return strings.ToValidUTF8(s, string(unicode.ReplacementChar))
}

// Line returns the text of a message field as valid UTF-8 on one line, with
// one space for each run of white space and control characters.
func Line(s string) string {
	return strings.Join(strings.FieldsFunc(Text(s), func(r rune) bool {
		return unicode.IsSpace(r) || unicode.IsControl(r)
	}), " ")
}
