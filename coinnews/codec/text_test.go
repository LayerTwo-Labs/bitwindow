package coinnews

import (
	"testing"

	"github.com/stretchr/testify/assert"
)

func TestText(t *testing.T) {
	t.Parallel()
	for in, want := range map[string]string{
		"":                      "",
		"Grüße 🚀":               "Grüße 🚀",
		"two\nlines":            "two\nlines",
		"Caf\xe9 news":          "Caf� news",
		"http://a.org/\xff\xfe": "http://a.org/�",
	} {
		assert.Equal(t, want, Text(in))
	}
}

func TestLine(t *testing.T) {
	t.Parallel()
	for in, want := range map[string]string{
		"":                   "",
		"Grüße 👨‍👩‍👧 end":    "Grüße 👨‍👩‍👧 end",
		"Line one\r\nLine 2": "Line one Line 2",
		"nul\x00 and tab\t!": "nul and tab !",
		" \n\x00":            "",
		"Caf\xe9":            "Caf�",
	} {
		assert.Equal(t, want, Line(in))
	}
}
