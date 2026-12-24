package wallet

import (
	"testing"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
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
	planCpfp(preview, "parent", chain, 0, false, CpfpCoins{OutputDustSats: 294})

	assert.Empty(t, preview.Reason)
	assert.Equal(t, int64(20*(416+110)-416), preview.ChildFeeSats)
	assert.Equal(t, preview.ParentValueSats-preview.ChildFeeSats, preview.AmountBackSats)
	assert.InDelta(t, 20.0, preview.PackageRate, 1e-9)
	assert.Equal(t, int64(2), preview.SuggestedRate)
}

func TestPlanCpfpSuggestsTheRateAMinerTakesTheParentAt(t *testing.T) {
	chain := map[string]unconfirmedTx{
		"parent": {FeeSats: 150, Vsize: 110, Parents: []string{"grand"}},
		"grand":  {FeeSats: 14_100, Vsize: 141},
	}
	preview := &CpfpPreview{ParentValueSats: 99_999_850, ChildVsize: 110}
	planCpfp(preview, "parent", chain, 0, false, CpfpCoins{OutputDustSats: 294})

	assert.Empty(t, preview.Reason)
	assert.Equal(t, int64(2), preview.SuggestedRate)
	assert.Equal(t, int64(2*(110+110)-150), preview.ChildFeeSats)
}

func TestMiningRateTakesBetterPayingAncestorsFirst(t *testing.T) {
	chain := map[string]unconfirmedTx{
		"parent": {FeeSats: 2_820, Vsize: 141, Parents: []string{"grand"}},
		"grand":  {FeeSats: 14_100, Vsize: 141},
	}
	assert.InDelta(t, 20.0, miningRate("parent", chain), 1e-9)
}

func TestMiningRateCountsLowFeeAncestors(t *testing.T) {
	chain := map[string]unconfirmedTx{
		"parent": {FeeSats: 5_000, Vsize: 100, Parents: []string{"grand"}},
		"grand":  {FeeSats: 100, Vsize: 100},
	}
	assert.InDelta(t, 25.5, miningRate("parent", chain), 1e-9)
}

func TestMiningRateTakesAHighFeeMiddleWithItsAncestors(t *testing.T) {
	chain := map[string]unconfirmedTx{
		"parent": {FeeSats: 100, Vsize: 100, Parents: []string{"middle"}},
		"middle": {FeeSats: 3_900, Vsize: 100, Parents: []string{"root"}},
		"root":   {FeeSats: 100, Vsize: 100},
	}
	assert.InDelta(t, 1.0, miningRate("parent", chain), 1e-9)
}

func TestMiningRateTakesAncestorsFirstAtAnEqualRate(t *testing.T) {
	chain := map[string]unconfirmedTx{
		"parent": {FeeSats: 100, Vsize: 100, Parents: []string{"left", "right"}},
		"left":   {FeeSats: 1_900, Vsize: 100, Parents: []string{"root"}},
		"right":  {FeeSats: 1_900, Vsize: 100, Parents: []string{"root"}},
		"root":   {FeeSats: 100, Vsize: 100},
	}
	for range 100 {
		require.InDelta(t, 1.0, miningRate("parent", chain), 1e-9)
	}
}

func TestMiningRateOfAParentWithNoAncestors(t *testing.T) {
	chain := map[string]unconfirmedTx{"parent": {FeeSats: 150, Vsize: 150}}
	assert.InDelta(t, 1.0, miningRate("parent", chain), 1e-9)
	assert.Zero(t, miningRate("parent", map[string]unconfirmedTx{}))
}

func TestPlanCpfpSuggestsTheEstimate(t *testing.T) {
	chain := map[string]unconfirmedTx{"parent": {FeeSats: 150, Vsize: 150}}
	preview := &CpfpPreview{ParentValueSats: 100_000, ChildVsize: 110}
	planCpfp(preview, "parent", chain, 7.2, true, CpfpCoins{OutputDustSats: 294})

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
	planCpfp(preview, "parent", chain, 0, false, CpfpCoins{OutputDustSats: 294})

	assert.Equal(t, "it pays 10.0 sat/vB already", preview.Reason)
	assert.Zero(t, preview.ChildFeeSats)
	assert.Zero(t, preview.AmountBackSats)
}

func TestPlanCpfpRefusesAChildFeeOverTheOutput(t *testing.T) {
	chain := map[string]unconfirmedTx{"parent": {FeeSats: 150, Vsize: 150}}
	preview := &CpfpPreview{ParentValueSats: 1_000, ChildVsize: 110, TargetRate: 20}
	planCpfp(preview, "parent", chain, 0, false, CpfpCoins{OutputDustSats: 294})

	assert.Equal(t, "the child fee of 5050 sats is more than the 1000 sats it spends, "+
		"and no confirmed coin of this wallet can pay the rest", preview.Reason)
	assert.Zero(t, preview.AmountBackSats)
}

func TestPlanCpfpRefusesADustOutput(t *testing.T) {
	chain := map[string]unconfirmedTx{"parent": {FeeSats: 141, Vsize: 141}}
	preview := &CpfpPreview{ParentValueSats: 5_000, ChildVsize: 110, TargetRate: 20}
	planCpfp(preview, "parent", chain, 0, false, CpfpCoins{OutputDustSats: 294})

	assert.Equal(t, "the child pays back 121 sats, under the 294-sat dust limit, "+
		"and no confirmed coin of this wallet can pay the rest", preview.Reason)
	assert.Zero(t, preview.AmountBackSats)
	assert.Nil(t, preview.AddedCoin)
}

func TestPlanCpfpAddsTheSmallestCoinThatPays(t *testing.T) {
	chain := map[string]unconfirmedTx{"parent": {FeeSats: 141, Vsize: 141}}
	tooSmall := CpfpCoin{Outpoint: Outpoint{TxID: "small", Vout: 0}, ValueSats: 1_000, InputVsize: 68}
	enough := CpfpCoin{Outpoint: Outpoint{TxID: "enough", Vout: 1}, ValueSats: 50_000, InputVsize: 68}
	large := CpfpCoin{Outpoint: Outpoint{TxID: "large", Vout: 2}, ValueSats: 5_000_000, InputVsize: 68}
	preview := &CpfpPreview{ParentValueSats: 5_000, ChildVsize: 110, TargetRate: 20}
	planCpfp(preview, "parent", chain, 0, false, CpfpCoins{
		Coins:          []CpfpCoin{large, tooSmall, enough},
		OutputDustSats: 294,
	})

	require.Empty(t, preview.Reason)
	require.NotNil(t, preview.AddedCoin)
	assert.Equal(t, enough, *preview.AddedCoin)
	assert.Equal(t, int64(178), preview.ChildVsize)
	assert.Equal(t, int64(20*(141+178)-141), preview.ChildFeeSats)
	assert.Equal(t, 5_000+50_000-preview.ChildFeeSats, preview.AmountBackSats)
	assert.InDelta(t, 20.0, preview.PackageRate, 1e-9)
}

func TestPlanCpfpKeepsOneInputWhenTheParentPays(t *testing.T) {
	chain := map[string]unconfirmedTx{"parent": {FeeSats: 141, Vsize: 141}}
	coin := CpfpCoin{Outpoint: Outpoint{TxID: "coin", Vout: 0}, ValueSats: 50_000, InputVsize: 68}
	preview := &CpfpPreview{ParentValueSats: 100_000, ChildVsize: 110, TargetRate: 20}
	planCpfp(preview, "parent", chain, 0, false, CpfpCoins{Coins: []CpfpCoin{coin}, OutputDustSats: 294})

	assert.Empty(t, preview.Reason)
	assert.Nil(t, preview.AddedCoin)
	assert.Equal(t, int64(110), preview.ChildVsize)
}

// The node checks the child alone, so a high target can put the child over the
// broadcast limit while the package rate stays under it.
func TestPlanCpfpRefusesAChildOverTheBroadcastLimit(t *testing.T) {
	chain := map[string]unconfirmedTx{"parent": {FeeSats: 141, Vsize: 141}}
	preview := &CpfpPreview{ParentValueSats: 20_000_000, ChildVsize: 110, TargetRate: 5_000}
	planCpfp(preview, "parent", chain, 0, false, CpfpCoins{OutputDustSats: 294})

	assert.Equal(t, "the fee of 1254859 sats is 11408 sat/vB. "+
		"The wallet broadcasts a fee of at most 10000000 sats and 10000 sat/vB", preview.Reason)
}

func TestPlanCpfpKeepsAChildAtTheBroadcastLimit(t *testing.T) {
	chain := map[string]unconfirmedTx{"parent": {FeeSats: 141, Vsize: 141}}
	preview := &CpfpPreview{ParentValueSats: 20_000_000, ChildVsize: 110, TargetRate: 4_000}
	planCpfp(preview, "parent", chain, 0, false, CpfpCoins{OutputDustSats: 294})

	assert.Empty(t, preview.Reason)
	assert.Equal(t, int64(1_003_859), preview.ChildFeeSats)
}
