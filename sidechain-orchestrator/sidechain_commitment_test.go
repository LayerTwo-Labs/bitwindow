package orchestrator

import (
	"context"
	"fmt"
	"testing"

	commonv1 "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/cusf/common/v1"
	enforcerpb "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/cusf/mainchain/v1"
	enforcerrpc "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/cusf/mainchain/v1/mainchainv1connect"
	"github.com/stretchr/testify/require"
	"google.golang.org/protobuf/types/known/wrapperspb"
)

type commitmentChain struct {
	enforcerrpc.ValidatorServiceClient
	tip       uint32
	committed map[uint32]string
	largest   uint32
}

func chainHash(height uint32) *commonv1.ReverseHex {
	return &commonv1.ReverseHex{Hex: wrapperspb.String(fmt.Sprintf("m%d", height))}
}

func (c *commitmentChain) height(hash *commonv1.ReverseHex) uint32 {
	var height uint32
	if _, err := fmt.Sscanf(hash.GetHex().GetValue(), "m%d", &height); err != nil {
		panic(err)
	}
	return height
}

func (c *commitmentChain) GetBlockHeaderInfo(
	_ context.Context, req *enforcerpb.GetBlockHeaderInfoRequest,
) (*enforcerpb.GetBlockHeaderInfoResponse, error) {
	c.largest = max(c.largest, req.GetMaxAncestors())
	var out []*enforcerpb.BlockHeaderInfo
	for h := int64(c.height(req.GetBlockHash())); h >= 0 && uint32(len(out)) <= req.GetMaxAncestors(); h-- {
		out = append(out, &enforcerpb.BlockHeaderInfo{
			BlockHash: chainHash(uint32(h)), PrevBlockHash: chainHash(uint32(h - 1)), Height: uint32(h),
		})
	}
	return &enforcerpb.GetBlockHeaderInfoResponse{HeaderInfos: out}, nil
}

func (c *commitmentChain) commitment(height uint32) *commonv1.ConsensusHex {
	if value, ok := c.committed[height]; ok {
		return &commonv1.ConsensusHex{Hex: wrapperspb.String(value)}
	}
	return nil
}

func (c *commitmentChain) GetBmmHStarCommitment(
	_ context.Context, req *enforcerpb.GetBmmHStarCommitmentRequest,
) (*enforcerpb.GetBmmHStarCommitmentResponse, error) {
	c.largest = max(c.largest, req.GetMaxAncestors())
	start := c.height(req.GetBlockHash())
	found := &enforcerpb.GetBmmHStarCommitmentResponse_Commitment{Commitment: c.commitment(start)}
	for h := int64(start) - 1; h >= 0 && uint32(len(found.AncestorCommitments)) < req.GetMaxAncestors(); h-- {
		found.AncestorCommitments = append(found.AncestorCommitments,
			&enforcerpb.GetBmmHStarCommitmentResponse_OptionalCommitment{Commitment: c.commitment(uint32(h))})
	}
	return &enforcerpb.GetBmmHStarCommitmentResponse{
		Result: &enforcerpb.GetBmmHStarCommitmentResponse_Commitment_{Commitment: found},
	}, nil
}

func TestNewestCommitmentReadsPagesBackToTheCommitment(t *testing.T) {
	chain := &commitmentChain{tip: 2500, committed: map[uint32]string{600: "old", 100: "older"}}

	got, err := newestCommitment(context.Background(), chain, chainHash(chain.tip), 9)
	require.NoError(t, err)
	require.Equal(t, "old", got)
	require.Less(t, chain.largest, uint32(commitmentPage))
}

func TestNewestCommitmentStopsAtGenesis(t *testing.T) {
	chain := &commitmentChain{tip: 2500}

	got, err := newestCommitment(context.Background(), chain, chainHash(chain.tip), 9)
	require.NoError(t, err)
	require.Empty(t, got)
	require.Less(t, chain.largest, uint32(commitmentPage))
}
