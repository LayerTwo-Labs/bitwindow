package drivechain

import (
	"bytes"
	"cmp"
	"context"
	"encoding/hex"
	"errors"
	"fmt"
	"maps"
	"slices"
	"sync"
	"unicode"

	"connectrpc.com/connect/v2"
	"github.com/btcsuite/btcd/wire"
	"github.com/samber/lo"
	"github.com/sourcegraph/conc/pool"
	"google.golang.org/protobuf/proto"
	"google.golang.org/protobuf/types/known/wrapperspb"

	pb "github.com/LayerTwo-Labs/sidesail/bitwindow/server/gen/drivechain/v1"
	bmmpb "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/bmm/v1"
	commonpb "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/cusf/common/v1"
	validatorpb "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/cusf/mainchain/v1"
	validatorrpc "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/cusf/mainchain/v1/mainchainv1connect"
)

// activityWindow is the number of mainchain blocks the activity feed reads.
const activityWindow uint32 = 1000

const (
	// bmmFeeBlocks is how many of the newest BMM blocks get the fee of their M8.
	bmmFeeBlocks = 50
	// bmmFeeReadsPerCall caps the blocks one call reads. A light node downloads each block.
	bmmFeeReadsPerCall = 10
)

// blockBidsReader reads the M8 bids of a mainchain block.
type blockBidsReader interface {
	ListBlockBids(context.Context, *bmmpb.ListBlockBidsRequest) (*bmmpb.ListBlockBidsResponse, error)
}

// activityCache holds the feed for one chain tip, and the M8 bids of each block it read.
type activityCache struct {
	mu       sync.Mutex
	tipHash  string
	response *pb.ListDrivechainActivityResponse
	bids     map[string][]*bmmpb.BlockBid
}

// activitySidechain is one active sidechain.
type activitySidechain struct {
	slot             uint32
	name             string
	activationHeight uint32
}

// activityInput is everything the feed is made from.
type activityInput struct {
	tipHeight uint32
	tipHash   string
	// times holds the unix time of each block in the read window, by height.
	times map[uint32]int64

	sidechains []activitySidechain
	// pegData holds the two-way peg data of each sidechain, by slot.
	pegData map[uint32][]*validatorpb.GetTwoWayPegDataResponse_ResponseItem
	// bundleVotes holds the bundles that wait for votes, by slot.
	bundleVotes map[uint32][]*validatorpb.GetWithdrawalBundleProposalsResponse_ResponseItem
	proposals   []*pb.SidechainProposal

	withdrawalThreshold    uint32
	withdrawalMaxAge       uint32
	activityWindowStartsAt uint32
}

// drivechainActivity merges the peg data, the bundle votes and the proposals into one feed, newest first.
func drivechainActivity(in activityInput) ([]*pb.DrivechainEvent, error) {
	names := make(map[uint32]string, len(in.sidechains))
	for _, sc := range in.sidechains {
		names[sc.slot] = sc.name
	}
	name := func(slot uint32) string {
		if n, ok := names[slot]; ok && n != "" {
			return n
		}
		return fmt.Sprintf("Slot %d", slot)
	}

	var events []*pb.DrivechainEvent
	for _, sc := range in.sidechains {
		for _, block := range in.pegData[sc.slot] {
			blockEvents, err := pegDataEvents(sc.slot, name(sc.slot), block, in.withdrawalThreshold)
			if err != nil {
				return nil, fmt.Errorf("slot %d: %w", sc.slot, err)
			}
			events = append(events, blockEvents...)
		}

		for _, vote := range in.bundleVotes[sc.slot] {
			proposalHeight := vote.GetProposalHeight().GetValue()
			age := in.tipHeight - min(proposalHeight, in.tipHeight)
			events = append(events, &pb.DrivechainEvent{
				Kind:          pb.DrivechainEventKind_DRIVECHAIN_EVENT_KIND_WITHDRAWAL_VOTE,
				Slot:          sc.slot,
				SidechainName: name(sc.slot),
				BlockHeight:   in.tipHeight,
				BlockHash:     in.tipHash,
				M6Id:          vote.GetM6Id().GetHex().GetValue(),
				Acks:          vote.GetVoteCount().GetValue(),
				AckThreshold:  in.withdrawalThreshold,
				BlocksLeft:    in.withdrawalMaxAge - min(age, in.withdrawalMaxAge),
				Age:           age,
			})
		}

		if sc.activationHeight >= in.activityWindowStartsAt && sc.activationHeight <= in.tipHeight {
			events = append(events, &pb.DrivechainEvent{
				Kind:          pb.DrivechainEventKind_DRIVECHAIN_EVENT_KIND_SIDECHAIN_ACTIVATED,
				Slot:          sc.slot,
				SidechainName: name(sc.slot),
				BlockHeight:   sc.activationHeight,
				Title:         sc.name,
			})
		}
	}

	for _, p := range in.proposals {
		events = append(events, &pb.DrivechainEvent{
			Kind:          pb.DrivechainEventKind_DRIVECHAIN_EVENT_KIND_SIDECHAIN_PROPOSAL,
			Slot:          p.Slot,
			SidechainName: p.Title,
			BlockHeight:   p.ProposalHeight,
			Title:         p.Title,
			Acks:          p.VoteCount,
			AckThreshold:  p.ActivationThreshold,
			Age:           p.ProposalAge,
		})
	}

	for _, e := range events {
		e.BlockTime = in.times[e.BlockHeight]
	}
	slices.SortStableFunc(events, func(a, b *pb.DrivechainEvent) int {
		return cmp.Or(
			cmp.Compare(b.BlockHeight, a.BlockHeight),
			cmp.Compare(a.Kind, b.Kind),
			cmp.Compare(a.Slot, b.Slot),
		)
	})
	return events, nil
}

// pegDataEvents reads the deposits, the bundle events and the BMM commitment of one block of one sidechain.
func pegDataEvents(
	slot uint32,
	name string,
	block *validatorpb.GetTwoWayPegDataResponse_ResponseItem,
	withdrawalThreshold uint32,
) ([]*pb.DrivechainEvent, error) {
	header := block.GetBlockHeaderInfo()
	info := block.GetBlockInfo()
	if header == nil || info == nil {
		return nil, nil
	}
	at := func(kind pb.DrivechainEventKind) *pb.DrivechainEvent {
		return &pb.DrivechainEvent{
			Kind:          kind,
			Slot:          slot,
			SidechainName: name,
			BlockHeight:   header.GetHeight(),
			BlockHash:     header.GetBlockHash().GetHex().GetValue(),
		}
	}

	var events []*pb.DrivechainEvent
	for _, event := range info.GetEvents() {
		if deposit := event.GetDeposit(); deposit != nil {
			e := at(pb.DrivechainEventKind_DRIVECHAIN_EVENT_KIND_DEPOSIT)
			e.AmountSatoshi = int64(deposit.GetOutput().GetValueSats().GetValue())
			e.Address = depositAddress(deposit.GetOutput().GetAddress().GetHex().GetValue())
			e.Txid = deposit.GetOutpoint().GetTxid().GetHex().GetValue()
			events = append(events, e)
			continue
		}

		bundle := event.GetWithdrawalBundle()
		if bundle == nil {
			continue
		}
		m6id := bundle.GetM6Id().GetHex().GetValue()
		switch ev := bundle.GetEvent().GetEvent().(type) {
		case *validatorpb.WithdrawalBundleEvent_Event_Submitted_:
			e := at(pb.DrivechainEventKind_DRIVECHAIN_EVENT_KIND_WITHDRAWAL_PROPOSED)
			e.M6Id = m6id
			e.AckThreshold = withdrawalThreshold
			events = append(events, e)
		case *validatorpb.WithdrawalBundleEvent_Event_Failed_:
			e := at(pb.DrivechainEventKind_DRIVECHAIN_EVENT_KIND_WITHDRAWAL_FAILED)
			e.M6Id = m6id
			e.AckThreshold = withdrawalThreshold
			events = append(events, e)
		case *validatorpb.WithdrawalBundleEvent_Event_Succeeded_:
			e := at(pb.DrivechainEventKind_DRIVECHAIN_EVENT_KIND_WITHDRAWAL_PAID)
			e.M6Id = m6id
			e.Acks = withdrawalThreshold
			e.AckThreshold = withdrawalThreshold
			if txHex := ev.Succeeded.GetTransaction().GetHex().GetValue(); txHex != "" {
				payout, err := parseBundlePayout(txHex)
				if err != nil {
					return nil, fmt.Errorf("bundle %s: %w", m6id, err)
				}
				e.Txid = payout.txid
				e.AmountSatoshi = payout.totalSats
				e.PayoutCount = payout.count
			}
			events = append(events, e)
		}
	}

	if commitment := info.GetBmmCommitment().GetHex().GetValue(); commitment != "" {
		e := at(pb.DrivechainEventKind_DRIVECHAIN_EVENT_KIND_BMM_BLOCK)
		e.BmmCommitment = commitment
		events = append(events, e)
	}
	return events, nil
}

// bmmBlocksToRead names the blocks of the newest bmmFeeBlocks BMM blocks that bids does not hold, newest first.
func bmmBlocksToRead(events []*pb.DrivechainEvent, bids map[string][]*bmmpb.BlockBid) []string {
	seen := map[string]bool{}
	var hashes []string
	for _, e := range events {
		if e.Kind != pb.DrivechainEventKind_DRIVECHAIN_EVENT_KIND_BMM_BLOCK || e.BlockHash == "" || seen[e.BlockHash] {
			continue
		}
		seen[e.BlockHash] = true
		if len(seen) > bmmFeeBlocks || len(hashes) == bmmFeeReadsPerCall {
			break
		}
		if _, ok := bids[e.BlockHash]; !ok {
			hashes = append(hashes, e.BlockHash)
		}
	}
	return hashes
}

// withBmmFees sets the M8 and its fee on each BMM event whose block bids holds.
func withBmmFees(events []*pb.DrivechainEvent, bids map[string][]*bmmpb.BlockBid) {
	for _, e := range events {
		blockBids, ok := bids[e.BlockHash]
		if e.Kind != pb.DrivechainEventKind_DRIVECHAIN_EVENT_KIND_BMM_BLOCK || !ok {
			continue
		}
		bid, _ := lo.Find(blockBids, func(b *bmmpb.BlockBid) bool {
			return b.GetSlot() == e.Slot && b.GetCriticalHash() == e.BmmCommitment
		})
		e.Txid = bid.GetTxid()
		e.BmmFeeSats = proto.Int64(bid.GetBidSats())
	}
}

// readBlockBids reads the M8 bids of each block of hashes.
func readBlockBids(ctx context.Context, reader blockBidsReader, hashes []string) (map[string][]*bmmpb.BlockBid, error) {
	type blockBids struct {
		hash string
		bids []*bmmpb.BlockBid
		err  error
	}
	p := pool.NewWithResults[blockBids]().WithMaxGoroutines(4)
	for _, hash := range hashes {
		p.Go(func() blockBids {
			resp, err := reader.ListBlockBids(ctx, &bmmpb.ListBlockBidsRequest{BlockHash: hash})
			if err != nil {
				return blockBids{hash: hash, err: fmt.Errorf("list the bids of block %s: %w", hash, err)}
			}
			return blockBids{hash: hash, bids: resp.GetBids()}
		})
	}
	read := make(map[string][]*bmmpb.BlockBid, len(hashes))
	var errs []error
	for _, b := range p.Wait() {
		if b.err != nil {
			errs = append(errs, b.err)
			continue
		}
		read[b.hash] = b.bids
	}
	return read, errors.Join(errs...)
}

type bundlePayout struct {
	txid      string
	count     uint32
	totalSats int64
}

// parseBundlePayout reads the payouts of an M6 transaction: each output after the treasury output at index 0, except OP_RETURN outputs.
func parseBundlePayout(txHex string) (bundlePayout, error) {
	raw, err := hex.DecodeString(txHex)
	if err != nil {
		return bundlePayout{}, fmt.Errorf("decode M6 hex: %w", err)
	}
	var tx wire.MsgTx
	if err := tx.Deserialize(bytes.NewReader(raw)); err != nil {
		return bundlePayout{}, fmt.Errorf("parse M6: %w", err)
	}
	out := bundlePayout{txid: tx.TxHash().String()}
	for i, o := range tx.TxOut {
		if i == 0 || (len(o.PkScript) > 0 && o.PkScript[0] == 0x6a) {
			continue
		}
		out.count++
		out.totalSats += o.Value
	}
	return out, nil
}

// depositAddress gives the sidechain address of a deposit as text, or the hex when the bytes are not printable.
func depositAddress(addressHex string) string {
	raw, err := hex.DecodeString(addressHex)
	if err != nil || len(raw) == 0 {
		return addressHex
	}
	for _, r := range string(raw) {
		if r > unicode.MaxASCII || !unicode.IsPrint(r) {
			return addressHex
		}
	}
	return string(raw)
}

// ListDrivechainActivity implements drivechainv1connect.DrivechainServiceHandler.
func (s *Server) ListDrivechainActivity(
	ctx context.Context,
	_ *pb.ListDrivechainActivityRequest,
) (*pb.ListDrivechainActivityResponse, error) {
	enforcer, tip, err := s.chainTip(ctx)
	if err != nil {
		return nil, err
	}
	tipHash := tip.GetBlockHash().GetHex().GetValue()

	s.activity.mu.Lock()
	defer s.activity.mu.Unlock()
	if s.activity.tipHash != tipHash || s.activity.response == nil {
		response, err := s.readDrivechainActivity(ctx, enforcer, tip)
		if err != nil {
			return nil, err
		}
		s.activity.tipHash = tipHash
		s.activity.response = response
		hashes := lo.Map(response.Events, func(e *pb.DrivechainEvent, _ int) string { return e.BlockHash })
		s.activity.bids = lo.PickByKeys(s.activity.bids, hashes)
	}

	read, feeErr := readBlockBids(ctx, s.blockBids, bmmBlocksToRead(s.activity.response.Events, s.activity.bids))
	maps.Copy(s.activity.bids, read)
	return activityResponse(s.activity.response, s.activity.bids, feeErr), nil
}

// activityResponse gives a copy of base with the BMM fees of bids, and the fee read error, if any.
func activityResponse(
	base *pb.ListDrivechainActivityResponse,
	bids map[string][]*bmmpb.BlockBid,
	feeErr error,
) *pb.ListDrivechainActivityResponse {
	response := proto.CloneOf(base)
	withBmmFees(response.Events, bids)
	if feeErr != nil {
		response.BmmFeeError = feeErr.Error()
	}
	return response
}

// readDrivechainActivity reads the feed of the chain that ends at tip.
func (s *Server) readDrivechainActivity(
	ctx context.Context,
	enforcer validatorrpc.ValidatorServiceClient,
	tip *validatorpb.BlockHeaderInfo,
) (*pb.ListDrivechainActivityResponse, error) {
	tipHash := tip.GetBlockHash().GetHex().GetValue()

	chainInfo, err := enforcer.GetChainInfo(ctx, &validatorpb.GetChainInfoRequest{})
	if err != nil {
		return nil, fmt.Errorf("get chain info: %w", err)
	}
	constants := chainInfo.GetBip300Constants()

	sidechains, err := s.ListSidechains(ctx, &pb.ListSidechainsRequest{})
	if err != nil {
		return nil, fmt.Errorf("list sidechains: %w", err)
	}
	proposals, err := s.ListSidechainProposals(ctx, &pb.ListSidechainProposalsRequest{})
	if err != nil {
		return nil, fmt.Errorf("list sidechain proposals: %w", err)
	}

	ancestors := min(activityWindow, tip.GetHeight())
	headers, err := enforcer.GetBlockHeaderInfo(ctx, &validatorpb.GetBlockHeaderInfoRequest{
		BlockHash:    tip.GetBlockHash(),
		MaxAncestors: &ancestors,
	})
	if err != nil {
		return nil, fmt.Errorf("get block headers: %w", err)
	}
	times := make(map[uint32]int64, len(headers.GetHeaderInfos()))
	hashes := make(map[uint32]string, len(headers.GetHeaderInfos()))
	for _, h := range headers.GetHeaderInfos() {
		times[h.GetHeight()] = int64(h.GetTimestamp())
		hashes[h.GetHeight()] = h.GetBlockHash().GetHex().GetValue()
	}
	windowStart := tip.GetHeight() - ancestors

	in := activityInput{
		tipHeight:              tip.GetHeight(),
		tipHash:                tipHash,
		times:                  times,
		pegData:                map[uint32][]*validatorpb.GetTwoWayPegDataResponse_ResponseItem{},
		bundleVotes:            map[uint32][]*validatorpb.GetWithdrawalBundleProposalsResponse_ResponseItem{},
		proposals:              proposals.GetProposals(),
		withdrawalThreshold:    constants.GetWithdrawalBundleInclusionThreshold(),
		withdrawalMaxAge:       constants.GetWithdrawalBundleMaxAge(),
		activityWindowStartsAt: windowStart,
	}
	for _, sc := range sidechains.GetSidechains() {
		if sc.GetActivationHeight() == 0 || sc.GetActivationHeight() > tip.GetHeight() {
			continue
		}
		in.sidechains = append(in.sidechains, activitySidechain{
			slot:             sc.GetSlot(),
			name:             sc.GetTitle(),
			activationHeight: sc.GetActivationHeight(),
		})

		startHash, ok := hashes[max(windowStart, sc.GetActivationHeight())]
		if !ok {
			return nil, connect.Errorf(connect.CodeInternal, "no block hash at height %d", max(windowStart, sc.GetActivationHeight()))
		}
		pegData, err := enforcer.GetTwoWayPegData(ctx, &validatorpb.GetTwoWayPegDataRequest{
			SidechainId:    wrapperspb.UInt32(sc.GetSlot()),
			StartBlockHash: &commonpb.ReverseHex{Hex: wrapperspb.String(startHash)},
			EndBlockHash:   &commonpb.ReverseHex{Hex: wrapperspb.String(tipHash)},
		})
		if err != nil {
			return nil, fmt.Errorf("get two-way peg data of slot %d: %w", sc.GetSlot(), err)
		}
		in.pegData[sc.GetSlot()] = pegData.GetBlocks()

		votes, err := enforcer.GetWithdrawalBundleProposals(ctx, &validatorpb.GetWithdrawalBundleProposalsRequest{
			SidechainId: wrapperspb.UInt32(sc.GetSlot()),
		})
		if err != nil {
			return nil, fmt.Errorf("get withdrawal bundle proposals of slot %d: %w", sc.GetSlot(), err)
		}
		in.bundleVotes[sc.GetSlot()] = votes.GetProposals()
	}

	events, err := drivechainActivity(in)
	if err != nil {
		return nil, err
	}
	return &pb.ListDrivechainActivityResponse{Events: events, TipHeight: tip.GetHeight()}, nil
}
