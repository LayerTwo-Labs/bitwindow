package wallet

import (
	"testing"

	"github.com/stretchr/testify/assert"
)

func TestCpfpPaidForCountsLowFeeAncestors(t *testing.T) {
	chain := map[string]unconfirmedTx{
		"parent": {FeeSats: 208, Vsize: 208, Parents: []string{"grand"}},
		"grand":  {FeeSats: 208, Vsize: 208},
	}
	assert.Equal(t, CpfpPaidFor{Count: 2, FeeSats: 416, Vsize: 416}, cpfpPaidFor("parent", chain, 20))
}

func TestCpfpPaidForSkipsAncestorThatPaysTheRate(t *testing.T) {
	chain := map[string]unconfirmedTx{
		"parent": {FeeSats: 208, Vsize: 208, Parents: []string{"grand"}},
		"grand":  {FeeSats: 50 * 141, Vsize: 141},
	}
	assert.Equal(t, CpfpPaidFor{Count: 1, FeeSats: 208, Vsize: 208}, cpfpPaidFor("parent", chain, 20))
}

func TestCpfpPaidForSkipsTheAncestorsOfAnAncestorThatPaysTheRate(t *testing.T) {
	chain := map[string]unconfirmedTx{
		"parent": {FeeSats: 100, Vsize: 100, Parents: []string{"middle"}},
		"middle": {FeeSats: 3_900, Vsize: 100, Parents: []string{"root"}},
		"root":   {FeeSats: 100, Vsize: 100},
	}
	assert.Equal(t, CpfpPaidFor{Count: 1, FeeSats: 100, Vsize: 100}, cpfpPaidFor("parent", chain, 20))
}

func TestCpfpPaidForCountsASharedHighFeeRootOnce(t *testing.T) {
	chain := map[string]unconfirmedTx{
		"parent": {FeeSats: 100, Vsize: 100, Parents: []string{"left", "right"}},
		"left":   {FeeSats: 100, Vsize: 100, Parents: []string{"root"}},
		"right":  {FeeSats: 100, Vsize: 100, Parents: []string{"root"}},
		"root":   {FeeSats: 10_000, Vsize: 100},
	}
	assert.Equal(t, CpfpPaidFor{Count: 3, FeeSats: 300, Vsize: 300}, cpfpPaidFor("parent", chain, 40))
}

func TestCpfpPaidForCountsSharedAncestorOnce(t *testing.T) {
	chain := map[string]unconfirmedTx{
		"parent": {FeeSats: 100, Vsize: 100, Parents: []string{"left", "right"}},
		"left":   {FeeSats: 100, Vsize: 100, Parents: []string{"root"}},
		"right":  {FeeSats: 100, Vsize: 100, Parents: []string{"root"}},
		"root":   {FeeSats: 100, Vsize: 100},
	}
	assert.Equal(t, CpfpPaidFor{Count: 4, FeeSats: 400, Vsize: 400}, cpfpPaidFor("parent", chain, 10))
}

func TestPlanCpfpReachesTargetWithAncestors(t *testing.T) {
	chain := map[string]unconfirmedTx{
		"parent": {FeeSats: 208, Vsize: 208, Parents: []string{"grand"}},
		"grand":  {FeeSats: 208, Vsize: 208},
	}
	preview := &CpfpPreview{ParentValueSats: 20_000_000, ChildVsize: 110, TargetRate: 20}
	planCpfp(preview, "parent", chain, 0, false)

	assert.Empty(t, preview.Reason)
	assert.Equal(t, int64(20*(416+110)-416), preview.ChildFeeSats)
	assert.Equal(t, preview.ParentValueSats-preview.ChildFeeSats, preview.AmountBackSats)
	assert.InDelta(t, 20.0, preview.PackageRate, 1e-9)
	assert.Equal(t, int64(2), preview.SuggestedRate)
}

func TestPlanCpfpSuggestsTheEstimate(t *testing.T) {
	chain := map[string]unconfirmedTx{"parent": {FeeSats: 150, Vsize: 150}}
	preview := &CpfpPreview{ParentValueSats: 100_000, ChildVsize: 110}
	planCpfp(preview, "parent", chain, 7.2, true)

	assert.Equal(t, int64(8), preview.SuggestedRate)
	assert.Equal(t, int64(8), preview.TargetRate)
	assert.Equal(t, int64(8*260-150), preview.ChildFeeSats)
}

func TestPlanCpfpRefusesAChainThatPaysTheRate(t *testing.T) {
	chain := map[string]unconfirmedTx{
		"parent": {FeeSats: 10 * 208, Vsize: 208, Parents: []string{"grand"}},
		"grand":  {FeeSats: 10 * 208, Vsize: 208},
	}
	preview := &CpfpPreview{ParentValueSats: 100_000, ChildVsize: 110, TargetRate: 5}
	planCpfp(preview, "parent", chain, 0, false)

	assert.Equal(t, "it pays 10.0 sat/vB already", preview.Reason)
	assert.Zero(t, preview.ChildFeeSats)
	assert.Zero(t, preview.AmountBackSats)
}

func TestPlanCpfpRefusesAChildFeeOverTheOutput(t *testing.T) {
	chain := map[string]unconfirmedTx{"parent": {FeeSats: 150, Vsize: 150}}
	preview := &CpfpPreview{ParentValueSats: 1_000, ChildVsize: 110, TargetRate: 20}
	planCpfp(preview, "parent", chain, 0, false)

	assert.Equal(t, "the child fee of 5050 sats is more than the 1000 sats it spends", preview.Reason)
	assert.Zero(t, preview.AmountBackSats)
}
