package wallet

import (
	"testing"

	"github.com/btcsuite/btcd/chaincfg"
	"github.com/stretchr/testify/require"
)

func TestCheckRelayable(t *testing.T) {
	net := &chaincfg.RegressionNetParams
	const p2wpkh = "bcrt1qw508d6qejxtdg4y5r3zarvary0c5xw7kygt080"
	const p2pkh = "mipcBbFg9gMiCh81Kj8tqqdgoZub1ZJRfn"
	fixed := SendRequest{FixedFeeSats: 1000}
	preview := func(fee int64, outs ...SendPreviewOutput) *SendPreview {
		return &SendPreview{FeeSats: fee, VsizeVBytes: 141, Outputs: outs}
	}

	tests := []struct {
		name    string
		preview *SendPreview
		req     SendRequest
		wantErr string
	}{
		{"a payment at the dust limit", preview(1000, SendPreviewOutput{Address: p2wpkh, AmountSats: 294}), fixed, ""},
		{"a payment below dust", preview(1000, SendPreviewOutput{Address: p2wpkh, AmountSats: 1}), fixed,
			"the payment to " + p2wpkh + " is 1 sats. Nodes relay a payment of 294 sats or more."},
		{"a legacy payment below its dust", preview(1000, SendPreviewOutput{Address: p2pkh, AmountSats: 545}), fixed,
			"Nodes relay a payment of 546 sats or more."},
		{"a small change output", preview(1000, SendPreviewOutput{Address: p2wpkh, AmountSats: 1000}, SendPreviewOutput{AmountSats: 1, IsChange: true}), fixed, ""},
		{"a fixed fee below the floor", preview(50, SendPreviewOutput{Address: p2wpkh, AmountSats: 10_000}), fixed,
			"the fee of 50 sats is 0.35 sat/vB. Nodes relay a fee of 1.00 sat/vB or more, 141 sats for this send."},
		{"a fixed fee at the floor", preview(141, SendPreviewOutput{Address: p2wpkh, AmountSats: 10_000}), fixed, ""},
		{"a fixed fee above the rate limit", preview(5_000_000, SendPreviewOutput{Address: p2wpkh, AmountSats: 10_000}), fixed,
			"the fee of 5000000 sats is 35461 sat/vB. The wallet broadcasts a fee of at most 10000000 sats and 10000 sat/vB."},
		{"a rate send leaves the fee to its funder", preview(50, SendPreviewOutput{Address: p2wpkh, AmountSats: 10_000}), SendRequest{FeeRateSatPerVB: 1}, ""},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			err := checkRelayable(tt.preview, tt.req, 1, net)
			if tt.wantErr == "" {
				require.NoError(t, err)
				return
			}
			require.ErrorContains(t, err, tt.wantErr)
		})
	}
}
