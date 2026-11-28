package engines

import (
	"fmt"
	"testing"

	"github.com/stretchr/testify/require"

	"github.com/LayerTwo-Labs/sidesail/bitwindow/server/models/deniability"
)

func TestSimpleSplitKeepsValueForEachRemainingHop(t *testing.T) {
	t.Parallel()

	for hops := int32(1); hops <= 6; hops++ {
		for percentage := 10; percentage < 90; percentage++ {
			tip := DenialMinValue(hops, nil)
			for done := int32(0); done < hops; done++ {
				require.GreaterOrEqual(t, tip, uint64(denialHopFee+denialDustLimit), "hop %d of %d at %d%%", done+1, hops, percentage)
				available := tip - denialHopFee
				hopsAfter := hops - done - 1

				sent := simpleSplitAmount(available, percentage, hopsAfter, nil)

				require.GreaterOrEqual(t, available-sent, uint64(denialDustLimit), "change of hop %d of %d at %d%%", done+1, hops, percentage)
				if hopsAfter > 0 {
					require.GreaterOrEqual(t, sent, DenialMinValue(hopsAfter, nil), "tip after hop %d of %d at %d%%", done+1, hops, percentage)
				}
				tip = sent
			}
		}
	}
}

func TestSimpleSplitKeepsThePercentageOfALargeCoin(t *testing.T) {
	t.Parallel()

	require.Equal(t, uint64(25_000_000), simpleSplitAmount(100_000_000, 25, 5, nil))
}

func TestSimpleSplitOfACoinBelowTheMinimumUsesTheDustFloor(t *testing.T) {
	t.Parallel()

	require.Equal(t, uint64(1_500), simpleSplitAmount(15_000, 10, 2, nil))
}

func TestEachTargetSizeStaysInTheWallet(t *testing.T) {
	t.Parallel()

	for _, targets := range [][]int64{
		{20_000, 0, 0},
		{100_000_000, 0, 0},
		{0, 1_500_000, 0},
		{0, 0, 4_000_000_000},
		{300_000_000, 200_000_000, 100_000_000},
		{546, 0, 600},
	} {
		least := DenialMinValue(3, targets)
		for _, value := range []uint64{least, least + 10, least * 2, 5_000_000_000} {
			for percentage := 10; percentage < 90; percentage++ {
				name := fmt.Sprintf("targets %v of %d sats at %d%%", targets, value, percentage)
				denial := deniability.Denial{NumHops: 3, TargetUTXOSizes: targets}
				tip := value
				var kept []uint64
				for hop := range 3 {
					require.GreaterOrEqual(t, tip, uint64(denialHopFee+2*denialDustLimit), name)
					available := tip - denialHopFee

					sent, err := hopAmount(denial, available, percentage)
					require.NoError(t, err, name)

					kept = append(kept, available-sent)
					require.GreaterOrEqual(t, available-sent, uint64(denialDustLimit), name)
					denial.ExecutedDenials = append(denial.ExecutedDenials, deniability.ExecutedDenial{ToTxID: fmt.Sprint(hop)})
					tip = sent
				}
				require.GreaterOrEqual(t, tip, uint64(denialDustLimit), name)
				for hop, target := range targets {
					if target > 0 {
						require.Equal(t, uint64(target), kept[hop], name)
					}
				}
			}
		}
	}
}

func TestATargetSizeThatTheCoinCannotPayStopsThePlan(t *testing.T) {
	t.Parallel()

	denial := deniability.Denial{NumHops: 2, TargetUTXOSizes: []int64{100_000, 50_000}}
	tip := DenialMinValue(2, denial.TargetUTXOSizes)

	_, err := hopAmount(denial, tip-denialHopFee-1, 50)
	require.ErrorIs(t, err, errDenialAmountTooSmall)

	sent, err := hopAmount(denial, tip-denialHopFee, 50)
	require.NoError(t, err)
	require.Equal(t, DenialMinValue(1, []int64{50_000}), sent)
}

func TestValidateDenialTargets(t *testing.T) {
	t.Parallel()

	require.NoError(t, ValidateDenialTargets(3, nil))
	require.NoError(t, ValidateDenialTargets(3, []int64{0, 546, 100_000_000}))
	require.ErrorContains(t, ValidateDenialTargets(1, []int64{1_000, 1_000}), "2 target sizes for 1 hops")
	for _, size := range []int64{-5, 1, 545, 2_100_000_000_000_001} {
		require.ErrorContains(t, ValidateDenialTargets(1, []int64{size}), fmt.Sprintf("target size of %d sats", size))
	}
}
