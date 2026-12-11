package drivechain

import (
	"context"
	"testing"

	"github.com/stretchr/testify/require"
	"google.golang.org/protobuf/types/known/wrapperspb"

	pb "github.com/LayerTwo-Labs/sidesail/bitwindow/server/gen/drivechain/v1"
	service "github.com/LayerTwo-Labs/sidesail/bitwindow/server/service"
	commonpb "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/cusf/common/v1"
	v1 "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/cusf/mainchain/v1"
	validatorrpc "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/cusf/mainchain/v1/mainchainv1connect"
)

// fakeValidator stubs the RPCs that ListSidechainProposals reads. The embedded
// interface covers the rest, which this test never calls.
type fakeValidator struct {
	validatorrpc.ValidatorServiceClient
	chainTipCalls int
	proposalCalls int
}

func (f *fakeValidator) GetChainTip(context.Context, *v1.GetChainTipRequest) (*v1.GetChainTipResponse, error) {
	f.chainTipCalls++
	return &v1.GetChainTipResponse{
		BlockHeaderInfo: &v1.BlockHeaderInfo{
			BlockHash: &commonpb.ReverseHex{Hex: wrapperspb.String("deadbeef")},
		},
	}, nil
}

func (f *fakeValidator) GetSidechainProposals(context.Context, *v1.GetSidechainProposalsRequest) (*v1.GetSidechainProposalsResponse, error) {
	f.proposalCalls++
	return &v1.GetSidechainProposalsResponse{}, nil
}

func (f *fakeValidator) GetChainInfo(context.Context, *v1.GetChainInfoRequest) (*v1.GetChainInfoResponse, error) {
	return &v1.GetChainInfoResponse{}, nil
}

func (f *fakeValidator) GetSidechains(context.Context, *v1.GetSidechainsRequest) (*v1.GetSidechainsResponse, error) {
	return &v1.GetSidechainsResponse{}, nil
}

func TestListSidechainProposalsReadsTheEnforcer(t *testing.T) {
	fake := &fakeValidator{}
	s := &Server{
		enforcer: service.New("test-enforcer", func(context.Context) (validatorrpc.ValidatorServiceClient, error) {
			return fake, nil
		}),
	}

	resp, err := s.ListSidechainProposals(t.Context(), &pb.ListSidechainProposalsRequest{})
	require.NoError(t, err)
	require.NotNil(t, resp)
	require.Empty(t, resp.Proposals)
	require.Equal(t, 1, fake.chainTipCalls)
	require.Equal(t, 1, fake.proposalCalls)
}
