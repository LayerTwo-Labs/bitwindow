package wallet

import (
	"cmp"
	"context"
	"fmt"
	"math"
	"slices"

	"connectrpc.com/connect/v2"
)

// maxCpfpAncestors is the mempool's own limit on the unconfirmed ancestors of
// a transaction, the child included.
const maxCpfpAncestors = 25

// CpfpRequest selects an unconfirmed wallet UTXO (the parent's output that this
// wallet can spend) and a target package fee rate. The backend builds a child
// transaction spending that outpoint so the parent+child package clears the
// target rate.
type CpfpRequest struct {
	ParentTxID string
	ParentVout int
	// AnyVout lets the backend pick the largest wallet output of the parent.
	AnyVout    bool
	TargetRate int64 // sat/vB, package fee rate the parent+child must reach
}

// CpfpPreview is the child a CPFP request builds, before it broadcasts.
type CpfpPreview struct {
	ParentVout      int
	ParentValueSats int64
	ChildVsize      int64
	ChildFeeSats    int64
	AmountBackSats  int64
	// AddedCoin is the confirmed wallet coin the child also spends, because the
	// parent output alone cannot pay the child fee and an output above dust.
	AddedCoin *CpfpCoin
	// PaidFor holds the parent and each unconfirmed ancestor the child pays for.
	PaidFor       CpfpPaidFor
	PackageRate   float64
	TargetRate    int64
	SuggestedRate int64
	// Reason tells why no child reaches TargetRate. Empty when the plan holds.
	Reason string
}

// CpfpCoin is a confirmed wallet coin a child can spend next to the parent output.
type CpfpCoin struct {
	Outpoint   Outpoint
	ValueSats  int64
	InputVsize int64
}

// CpfpCoins are the coins a child can add, and the dust limit of its output.
type CpfpCoins struct {
	Coins          []CpfpCoin
	OutputDustSats int64
}

// CpfpPaidFor sums the unconfirmed transactions a child lifts with its fee.
type CpfpPaidFor struct {
	Count   int
	FeeSats int64
	Vsize   int64
}

// unconfirmedTx is one mempool transaction of the chain under a child.
type unconfirmedTx struct {
	FeeSats int64
	Vsize   int64
	Parents []string
}

// ancestorSets returns a function that gives the set of txid and each of its
// ancestors in chain.
func ancestorSets(chain map[string]unconfirmedTx) func(txid string) map[string]bool {
	ancestors := map[string]map[string]bool{}
	var walk func(txid string) map[string]bool
	walk = func(txid string) map[string]bool {
		if set, ok := ancestors[txid]; ok {
			return set
		}
		set := map[string]bool{txid: true}
		ancestors[txid] = set
		for _, p := range chain[txid].Parents {
			if _, ok := chain[p]; !ok {
				continue
			}
			for a := range walk(p) {
				set[a] = true
			}
		}
		return set
	}
	return walk
}

// packageOf sums the fee and size of txid and its ancestors, less covered.
func packageOf(txid string, walk func(string) map[string]bool, chain map[string]unconfirmedTx, covered map[string]bool) (fee, vsize int64) {
	for a := range walk(txid) {
		if !covered[a] {
			fee += chain[a].FeeSats
			vsize += chain[a].Vsize
		}
	}
	return fee, vsize
}

// bestPackage returns the tx of candidates whose ancestors, less covered, pay
// the highest fee rate, with their fee and size.
func bestPackage(
	candidates map[string]bool, walk func(string) map[string]bool, chain map[string]unconfirmedTx, covered map[string]bool,
	skip func(txid string, fee, vsize int64) bool,
) (best string, bestFee, bestVsize int64) {
	for txid := range candidates {
		if covered[txid] {
			continue
		}
		fee, vsize := packageOf(txid, walk, chain, covered)
		if skip(txid, fee, vsize) {
			continue
		}
		if best == "" || fee*bestVsize > bestFee*vsize {
			best, bestFee, bestVsize = txid, fee, vsize
		}
	}
	return best, bestFee, bestVsize
}

// cpfpPaidFor sums parent and each unconfirmed ancestor that no miner takes
// at targetRate without the child.
func cpfpPaidFor(parent string, chain map[string]unconfirmedTx, targetRate int64) CpfpPaidFor {
	walk := ancestorSets(chain)

	// A miner takes the best-paying ancestor package first, then prices the
	// rest without it, until no package left pays the rate.
	covered := map[string]bool{}
	for {
		best, _, _ := bestPackage(walk(parent), walk, chain, covered, func(txid string, fee, vsize int64) bool {
			return txid == parent || fee < targetRate*vsize
		})
		if best == "" {
			break
		}
		for a := range walk(best) {
			covered[a] = true
		}
	}

	var paid CpfpPaidFor
	for txid := range walk(parent) {
		if covered[txid] {
			continue
		}
		paid.Count++
		paid.FeeSats += chain[txid].FeeSats
		paid.Vsize += chain[txid].Vsize
	}
	return paid
}

// miningRate is the fee rate a miner takes parent at: the rate of the package
// that holds parent, once each ancestor package that pays as much or more is
// taken first.
func miningRate(parent string, chain map[string]unconfirmedTx) float64 {
	walk := ancestorSets(chain)
	covered := map[string]bool{}
	for {
		fee, vsize := packageOf(parent, walk, chain, covered)
		if vsize == 0 {
			return 0
		}
		best, bestFee, bestVsize := bestPackage(walk(parent), walk, chain, covered, func(txid string, _, _ int64) bool {
			return txid == parent
		})
		if best == "" || bestFee*vsize < fee*bestVsize {
			return float64(fee) / float64(vsize)
		}
		for a := range walk(best) {
			covered[a] = true
		}
	}
}

// packageChildFee returns the child fee (sats) that makes the parent+child
// package reach targetRate sat/vB:
//
//	child_fee = targetRate*(parentVsize+childVsize) - parentFee
//
// clamped up to the child's own minimum-relay fee (minRelayRate sat/vB) so the
// child alone always relays even when the parent already overpays.
func packageChildFee(targetRate, parentVsize, parentFee, childVsize, minRelayRate int64) int64 {
	pkg := targetRate*(parentVsize+childVsize) - parentFee
	childMin := int64(math.Ceil(float64(childVsize) * float64(minRelayRate)))
	if pkg < childMin {
		return childMin
	}
	return pkg
}

// planCpfp fills the child of preview for the chain under parent. When the
// parent output cannot pay the child fee and an output above dust, the child
// adds the smallest coin that can. It sets Reason when the chain pays the rate
// already or no coin helps.
func planCpfp(
	preview *CpfpPreview, parent string, chain map[string]unconfirmedTx, estimate float64, hasEstimate bool, extra CpfpCoins,
) {
	rate := miningRate(parent, chain)
	preview.SuggestedRate = int64(math.Floor(rate)) + 1
	if hasEstimate {
		preview.SuggestedRate = max(preview.SuggestedRate, int64(math.Ceil(estimate)))
	}
	if preview.TargetRate <= 0 {
		preview.TargetRate = preview.SuggestedRate
	}

	preview.PaidFor = cpfpPaidFor(parent, chain, preview.TargetRate)
	paid := preview.PaidFor
	if paid.FeeSats >= preview.TargetRate*paid.Vsize {
		paidRate := float64(paid.FeeSats) / float64(paid.Vsize)
		if paid.Count > 1 {
			preview.Reason = fmt.Sprintf("with its unconfirmed parents, it pays %.1f sat/vB already", paidRate)
		} else {
			preview.Reason = fmt.Sprintf("it pays %.1f sat/vB already", paidRate)
		}
		return
	}
	childFee := func(vsize int64) int64 {
		return packageChildFee(preview.TargetRate, paid.Vsize, paid.FeeSats, vsize, 1)
	}
	plan := func(vsize, fee, spent int64, coin *CpfpCoin) {
		preview.ChildVsize = vsize
		preview.ChildFeeSats = fee
		preview.AmountBackSats = spent - fee
		preview.AddedCoin = coin
		preview.PackageRate = float64(paid.FeeSats+fee) / float64(paid.Vsize+vsize)
		// The node checks the child alone against the broadcast limit.
		if err := checkFeeLimit(fee, vsize); err != nil {
			preview.Reason = err.Error()
		}
	}

	minBack := max(extra.OutputDustSats, 1)
	alone := childFee(preview.ChildVsize)
	if preview.ParentValueSats-alone >= minBack {
		plan(preview.ChildVsize, alone, preview.ParentValueSats, nil)
		return
	}
	coins := slices.SortedStableFunc(slices.Values(extra.Coins), func(a, b CpfpCoin) int {
		return cmp.Compare(a.ValueSats, b.ValueSats)
	})
	for _, coin := range coins {
		vsize := preview.ChildVsize + coin.InputVsize
		fee := childFee(vsize)
		spent := preview.ParentValueSats + coin.ValueSats
		if spent-fee >= minBack {
			plan(vsize, fee, spent, &coin)
			return
		}
	}

	preview.ChildFeeSats = alone
	if alone >= preview.ParentValueSats {
		preview.Reason = fmt.Sprintf("the child fee of %d sats is more than the %d sats it spends, "+
			"and no confirmed coin of this wallet can pay the rest", alone, preview.ParentValueSats)
		return
	}
	preview.Reason = fmt.Sprintf("the child pays back %d sats, under the %d-sat dust limit, "+
		"and no confirmed coin of this wallet can pay the rest", preview.ParentValueSats-alone, extra.OutputDustSats)
}

// pickCpfpOutput selects the parent output the child spends from the
// unconfirmed wallet outputs of the parent.
func pickCpfpOutput(req CpfpRequest, outs []cpfpOutput) (cpfpOutput, error) {
	var best cpfpOutput
	found := false
	for _, o := range outs {
		if req.AnyVout {
			if !o.Confirmed && (!found || o.ValueSats > best.ValueSats) {
				best, found = o, true
			}
			continue
		}
		if o.Vout == req.ParentVout {
			best, found = o, true
		}
	}
	if !found {
		if req.AnyVout {
			return cpfpOutput{}, connect.Errorf(connect.CodeFailedPrecondition,
				"this wallet owns no unconfirmed output of %s, so no child can spend it", req.ParentTxID)
		}
		return cpfpOutput{}, connect.Errorf(connect.CodeInvalidArgument,
			"outpoint %s:%d is not a spendable wallet UTXO", req.ParentTxID, req.ParentVout)
	}
	if best.Confirmed {
		return cpfpOutput{}, connect.Errorf(connect.CodeInvalidArgument,
			"outpoint %s:%d is already confirmed; CPFP only applies to unconfirmed parents", req.ParentTxID, best.Vout)
	}
	return best, nil
}

// cpfpOutput is one spendable wallet output of a CPFP parent.
type cpfpOutput struct {
	Vout      int
	ValueSats int64
	Address   string
	Confirmed bool
	// Descriptor sizes the input that spends the output.
	Descriptor string
}

func (s *Service) checkCpfpParent(ctx context.Context, walletID string, req CpfpRequest) error {
	parent := Outpoint{TxID: req.ParentTxID, Vout: req.ParentVout}
	frozen, err := s.FrozenCoins(ctx, walletID, []Outpoint{parent})
	if err != nil {
		return err
	}
	if frozen[parent.Key()] {
		return connect.Errorf(connect.CodeFailedPrecondition, "outpoint %s is held by a live bmm bid", parent.Key())
	}
	return nil
}
