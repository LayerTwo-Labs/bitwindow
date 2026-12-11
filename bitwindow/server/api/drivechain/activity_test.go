package drivechain

import (
	"bytes"
	"context"
	"encoding/hex"
	"errors"
	"fmt"
	"testing"

	"github.com/btcsuite/btcd/wire"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
	"google.golang.org/protobuf/types/known/wrapperspb"

	pb "github.com/LayerTwo-Labs/sidesail/bitwindow/server/gen/drivechain/v1"
	bmmpb "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/bmm/v1"
	commonpb "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/cusf/common/v1"
	validatorpb "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/cusf/mainchain/v1"
)

func reverseHex(v string) *commonpb.ReverseHex {
	return &commonpb.ReverseHex{Hex: wrapperspb.String(v)}
}

func consensusHex(v string) *commonpb.ConsensusHex {
	return &commonpb.ConsensusHex{Hex: wrapperspb.String(v)}
}

func pegBlock(height uint32, commitment string, events ...*validatorpb.BlockInfo_Event) *validatorpb.GetTwoWayPegDataResponse_ResponseItem {
	info := &validatorpb.BlockInfo{Events: events}
	if commitment != "" {
		info.BmmCommitment = consensusHex(commitment)
	}
	return &validatorpb.GetTwoWayPegDataResponse_ResponseItem{
		BlockHeaderInfo: &validatorpb.BlockHeaderInfo{Height: height, BlockHash: reverseHex("hash")},
		BlockInfo:       info,
	}
}

func depositEvent(sats uint64, address string) *validatorpb.BlockInfo_Event {
	return &validatorpb.BlockInfo_Event{Event: &validatorpb.BlockInfo_Event_Deposit{Deposit: &validatorpb.Deposit{
		Outpoint: &validatorpb.OutPoint{Txid: reverseHex("deposit-txid"), Vout: wrapperspb.UInt32(0)},
		Output: &validatorpb.Deposit_Output{
			Address:   &commonpb.Hex{Hex: wrapperspb.String(hex.EncodeToString([]byte(address)))},
			ValueSats: wrapperspb.UInt64(sats),
		},
	}}}
}

func bundleEvent(m6id string, event *validatorpb.WithdrawalBundleEvent_Event) *validatorpb.BlockInfo_Event {
	return &validatorpb.BlockInfo_Event{Event: &validatorpb.BlockInfo_Event_WithdrawalBundle{
		WithdrawalBundle: &validatorpb.WithdrawalBundleEvent{M6Id: consensusHex(m6id), Event: event},
	}}
}

func failed() *validatorpb.WithdrawalBundleEvent_Event {
	return &validatorpb.WithdrawalBundleEvent_Event{Event: &validatorpb.WithdrawalBundleEvent_Event_Failed_{
		Failed: &validatorpb.WithdrawalBundleEvent_Event_Failed{},
	}}
}

func submitted() *validatorpb.WithdrawalBundleEvent_Event {
	return &validatorpb.WithdrawalBundleEvent_Event{Event: &validatorpb.WithdrawalBundleEvent_Event_Submitted_{
		Submitted: &validatorpb.WithdrawalBundleEvent_Event_Submitted{},
	}}
}

func succeeded(txHex string) *validatorpb.WithdrawalBundleEvent_Event {
	return &validatorpb.WithdrawalBundleEvent_Event{Event: &validatorpb.WithdrawalBundleEvent_Event_Succeeded_{
		Succeeded: &validatorpb.WithdrawalBundleEvent_Event_Succeeded{Transaction: consensusHex(txHex)},
	}}
}

// m6Hex is an M6 with a treasury output, two payouts and an OP_RETURN.
func m6Hex(t *testing.T) (string, string) {
	t.Helper()
	tx := wire.NewMsgTx(2)
	tx.AddTxIn(wire.NewTxIn(&wire.OutPoint{}, nil, nil))
	tx.AddTxOut(wire.NewTxOut(900_000_000, []byte{0xb4}))
	tx.AddTxOut(wire.NewTxOut(150_000_000, []byte{0x00, 0x14}))
	tx.AddTxOut(wire.NewTxOut(60_000_000, []byte{0x00, 0x14}))
	tx.AddTxOut(wire.NewTxOut(0, []byte{0x6a, 0x01}))
	var buf bytes.Buffer
	require.NoError(t, tx.Serialize(&buf))
	return hex.EncodeToString(buf.Bytes()), tx.TxHash().String()
}

func TestDrivechainActivity(t *testing.T) {
	t.Parallel()

	paidHex, paidTxid := m6Hex(t)
	base := func() activityInput {
		return activityInput{
			tipHeight:              1000,
			tipHash:                "tip",
			times:                  map[uint32]int64{1000: 1_700_000_900, 990: 1_700_000_100},
			sidechains:             []activitySidechain{{slot: 9, name: "Thunder", activationHeight: 10}},
			pegData:                map[uint32][]*validatorpb.GetTwoWayPegDataResponse_ResponseItem{},
			bundleVotes:            map[uint32][]*validatorpb.GetWithdrawalBundleProposalsResponse_ResponseItem{},
			withdrawalThreshold:    13150,
			withdrawalMaxAge:       26300,
			activityWindowStartsAt: 0,
		}
	}

	tests := []struct {
		name  string
		input func() activityInput
		want  []*pb.DrivechainEvent
	}{
		{
			name:  "no sidechains and no proposals give no events",
			input: func() activityInput { in := base(); in.sidechains = nil; return in },
			want:  nil,
		},
		{
			name: "a deposit gives its amount, its text address and its txid",
			input: func() activityInput {
				in := base()
				in.activityWindowStartsAt = 500
				in.pegData[9] = []*validatorpb.GetTwoWayPegDataResponse_ResponseItem{
					pegBlock(990, "", depositEvent(50_000_000, "s9_addr")),
				}
				return in
			},
			want: []*pb.DrivechainEvent{{
				Kind: pb.DrivechainEventKind_DRIVECHAIN_EVENT_KIND_DEPOSIT, Slot: 9, SidechainName: "Thunder",
				BlockHeight: 990, BlockHash: "hash", BlockTime: 1_700_000_100,
				AmountSatoshi: 50_000_000, Address: "s9_addr", Txid: "deposit-txid",
			}},
		},
		{
			name: "a paid bundle counts the payouts after the treasury output and skips OP_RETURN",
			input: func() activityInput {
				in := base()
				in.activityWindowStartsAt = 500
				in.pegData[9] = []*validatorpb.GetTwoWayPegDataResponse_ResponseItem{
					pegBlock(990, "", bundleEvent("m6", succeeded(paidHex))),
				}
				return in
			},
			want: []*pb.DrivechainEvent{{
				Kind: pb.DrivechainEventKind_DRIVECHAIN_EVENT_KIND_WITHDRAWAL_PAID, Slot: 9, SidechainName: "Thunder",
				BlockHeight: 990, BlockHash: "hash", BlockTime: 1_700_000_100, M6Id: "m6",
				Acks: 13150, AckThreshold: 13150, Txid: paidTxid, AmountSatoshi: 210_000_000, PayoutCount: 2,
			}},
		},
		{
			name: "a failed bundle gives no ack count, because the enforcer event holds none",
			input: func() activityInput {
				in := base()
				in.activityWindowStartsAt = 500
				in.pegData[9] = []*validatorpb.GetTwoWayPegDataResponse_ResponseItem{
					pegBlock(990, "", bundleEvent("m6-failed", failed())),
				}
				return in
			},
			want: []*pb.DrivechainEvent{{
				Kind: pb.DrivechainEventKind_DRIVECHAIN_EVENT_KIND_WITHDRAWAL_FAILED, Slot: 9, SidechainName: "Thunder",
				BlockHeight: 990, BlockHash: "hash", BlockTime: 1_700_000_100, M6Id: "m6-failed",
			}},
		},
		{
			name: "a bundle that waits for votes gives a vote row at the tip, newest first",
			input: func() activityInput {
				in := base()
				in.activityWindowStartsAt = 500
				in.pegData[9] = []*validatorpb.GetTwoWayPegDataResponse_ResponseItem{
					pegBlock(990, "", bundleEvent("m6", submitted())),
				}
				in.bundleVotes[9] = []*validatorpb.GetWithdrawalBundleProposalsResponse_ResponseItem{{
					M6Id: consensusHex("m6"), VoteCount: wrapperspb.UInt32(1412), ProposalHeight: wrapperspb.UInt32(990),
				}}
				return in
			},
			want: []*pb.DrivechainEvent{
				{
					Kind: pb.DrivechainEventKind_DRIVECHAIN_EVENT_KIND_WITHDRAWAL_VOTE, Slot: 9, SidechainName: "Thunder",
					BlockHeight: 1000, BlockHash: "tip", BlockTime: 1_700_000_900, M6Id: "m6",
					Acks: 1412, AckThreshold: 13150, BlocksLeft: 26290, Age: 10,
				},
				{
					Kind: pb.DrivechainEventKind_DRIVECHAIN_EVENT_KIND_WITHDRAWAL_PROPOSED, Slot: 9, SidechainName: "Thunder",
					BlockHeight: 990, BlockHash: "hash", BlockTime: 1_700_000_100, M6Id: "m6",
				},
			},
		},
		{
			name: "a block with a BMM commitment gives a BMM row",
			input: func() activityInput {
				in := base()
				in.activityWindowStartsAt = 500
				in.pegData[9] = []*validatorpb.GetTwoWayPegDataResponse_ResponseItem{pegBlock(1000, "4c1e9a07")}
				return in
			},
			want: []*pb.DrivechainEvent{{
				Kind: pb.DrivechainEventKind_DRIVECHAIN_EVENT_KIND_BMM_BLOCK, Slot: 9, SidechainName: "Thunder",
				BlockHeight: 1000, BlockHash: "hash", BlockTime: 1_700_000_900, BmmCommitment: "4c1e9a07",
			}},
		},
		{
			name: "a proposal shows its votes against its activation threshold",
			input: func() activityInput {
				in := base()
				in.activityWindowStartsAt = 500
				in.proposals = []*pb.SidechainProposal{
					{Slot: 14, Title: "Photon", VoteCount: 1802, ProposalHeight: 600, ProposalAge: 400, ActivationThreshold: 2016},
					{Slot: 9, Title: "Thunder 2", VoteCount: 3, ProposalHeight: 990, ProposalAge: 10, ActivationThreshold: 13150},
				}
				return in
			},
			want: []*pb.DrivechainEvent{
				{
					Kind: pb.DrivechainEventKind_DRIVECHAIN_EVENT_KIND_SIDECHAIN_PROPOSAL, Slot: 9, SidechainName: "Thunder 2",
					BlockHeight: 990, BlockTime: 1_700_000_100, Title: "Thunder 2", Acks: 3, AckThreshold: 13150, Age: 10,
				},
				{
					Kind: pb.DrivechainEventKind_DRIVECHAIN_EVENT_KIND_SIDECHAIN_PROPOSAL, Slot: 14, SidechainName: "Photon",
					BlockHeight: 600, Title: "Photon", Acks: 1802, AckThreshold: 2016, Age: 400,
				},
			},
		},
		{
			name: "a sidechain activated in the window gives an activation row",
			input: func() activityInput {
				in := base()
				in.activityWindowStartsAt = 5
				return in
			},
			want: []*pb.DrivechainEvent{{
				Kind: pb.DrivechainEventKind_DRIVECHAIN_EVENT_KIND_SIDECHAIN_ACTIVATED, Slot: 9, SidechainName: "Thunder",
				BlockHeight: 10, Title: "Thunder",
			}},
		},
	}

	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			t.Parallel()
			got, err := drivechainActivity(tt.input())
			require.NoError(t, err)
			require.Len(t, got, len(tt.want))
			for i := range tt.want {
				assert.Equal(t, tt.want[i].String(), got[i].String(), "event %d", i)
			}
		})
	}
}

func TestDrivechainActivityRejectsABrokenM6(t *testing.T) {
	t.Parallel()

	_, err := drivechainActivity(activityInput{
		tipHeight:  1000,
		sidechains: []activitySidechain{{slot: 9, name: "Thunder", activationHeight: 10}},
		pegData: map[uint32][]*validatorpb.GetTwoWayPegDataResponse_ResponseItem{
			9: {pegBlock(990, "", bundleEvent("m6", succeeded("00ff")))},
		},
	})
	require.ErrorContains(t, err, "bundle m6")
}

func TestDepositAddress(t *testing.T) {
	t.Parallel()

	assert.Equal(t, "s9_addr", depositAddress(hex.EncodeToString([]byte("s9_addr"))))
	assert.Equal(t, "00ff", depositAddress("00ff"))
	assert.Equal(t, "zz", depositAddress("zz"))
}

func bmmEvent(slot uint32, blockHash, commitment string) *pb.DrivechainEvent {
	return &pb.DrivechainEvent{
		Kind:          pb.DrivechainEventKind_DRIVECHAIN_EVENT_KIND_BMM_BLOCK,
		Slot:          slot,
		BlockHash:     blockHash,
		BmmCommitment: commitment,
	}
}

func TestBmmBlocksToRead(t *testing.T) {
	t.Parallel()

	events := []*pb.DrivechainEvent{
		bmmEvent(9, "b3", "h9"),
		bmmEvent(2, "b3", "h2"),
		{Kind: pb.DrivechainEventKind_DRIVECHAIN_EVENT_KIND_DEPOSIT, BlockHash: "b2"},
		bmmEvent(9, "b1", "h9"),
		bmmEvent(9, "b0", "h9"),
	}
	assert.Equal(t, []string{"b3", "b0"}, bmmBlocksToRead(events, map[string][]*bmmpb.BlockBid{"b1": nil}),
		"each block once, newest first, less the blocks already read")

	var many []*pb.DrivechainEvent
	for i := range bmmFeeBlocks + 5 {
		many = append(many, bmmEvent(9, fmt.Sprintf("b%d", i), "h9"))
	}
	assert.Len(t, bmmBlocksToRead(many, nil), bmmFeeReadsPerCall)

	read := map[string][]*bmmpb.BlockBid{}
	for i := range bmmFeeBlocks - 1 {
		read[fmt.Sprintf("b%d", i)] = nil
	}
	assert.Equal(t, []string{fmt.Sprintf("b%d", bmmFeeBlocks-1)}, bmmBlocksToRead(many, read),
		"a block older than the newest bmmFeeBlocks is not read")
}

func TestWithBmmFees(t *testing.T) {
	t.Parallel()

	paid := bmmEvent(9, "b1", "h9")
	noBid := bmmEvent(2, "b1", "h2")
	otherHash := bmmEvent(4, "b1", "h4")
	unread := bmmEvent(9, "b0", "h9")
	deposit := &pb.DrivechainEvent{Kind: pb.DrivechainEventKind_DRIVECHAIN_EVENT_KIND_DEPOSIT, BlockHash: "b1", Txid: "d"}

	withBmmFees([]*pb.DrivechainEvent{paid, noBid, otherHash, unread, deposit}, map[string][]*bmmpb.BlockBid{
		"b1": {
			{Slot: 9, CriticalHash: "h9", Txid: "m8", BidSats: 2012},
			{Slot: 4, CriticalHash: "other", Txid: "m8-other", BidSats: 99},
		},
	})

	assert.Equal(t, "m8", paid.Txid)
	assert.Equal(t, int64(2012), paid.GetBmmFeeSats())
	require.NotNil(t, noBid.BmmFeeSats, "a block read with no M8 for the slot paid nothing")
	assert.Equal(t, int64(0), noBid.GetBmmFeeSats())
	assert.Empty(t, noBid.Txid)
	assert.Equal(t, int64(0), otherHash.GetBmmFeeSats(), "an M8 for another sidechain block is not the bid")
	assert.Nil(t, unread.BmmFeeSats, "the fee of a block not read is unknown")
	assert.Nil(t, deposit.BmmFeeSats)
	assert.Equal(t, "d", deposit.Txid)
}

type fakeBlockBids map[string][]*bmmpb.BlockBid

func (f fakeBlockBids) ListBlockBids(_ context.Context, req *bmmpb.ListBlockBidsRequest) (*bmmpb.ListBlockBidsResponse, error) {
	bids, ok := f[req.GetBlockHash()]
	if !ok {
		return nil, errors.New("hosted index is down")
	}
	return &bmmpb.ListBlockBidsResponse{Bids: bids}, nil
}

func TestReadBlockBids(t *testing.T) {
	t.Parallel()

	reader := fakeBlockBids{"b1": {{Slot: 9, BidSats: 2012}}, "b2": nil}
	read, err := readBlockBids(t.Context(), reader, []string{"b1", "b2"})
	require.NoError(t, err)
	require.Len(t, read, 2)
	assert.Equal(t, int64(2012), read["b1"][0].GetBidSats())
	assert.Contains(t, read, "b2")

	read, err = readBlockBids(t.Context(), reader, []string{"b1", "b3"})
	require.ErrorContains(t, err, "hosted index is down")
	assert.Equal(t, int64(2012), read["b1"][0].GetBidSats(), "a failed block keeps the bids of the others")
	assert.NotContains(t, read, "b3")
}

func TestActivityResponseKeepsTheFeedWhenAFeeReadFails(t *testing.T) {
	base := &pb.ListDrivechainActivityResponse{Events: []*pb.DrivechainEvent{
		{Kind: pb.DrivechainEventKind_DRIVECHAIN_EVENT_KIND_BMM_BLOCK, BlockHash: "b1"},
	}}

	got := activityResponse(base, nil, errors.New("index down"))

	require.Len(t, got.Events, 1)
	require.Nil(t, got.Events[0].BmmFeeSats)
	require.Equal(t, "index down", got.BmmFeeError)
	require.Empty(t, base.BmmFeeError)
}
