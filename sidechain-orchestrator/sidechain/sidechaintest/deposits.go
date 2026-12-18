// Package sidechaintest holds fakes for sidechain handler tests.
package sidechaintest

import (
	"context"
	"fmt"
	"slices"
	"strings"

	commonpb "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/cusf/common/v1"
	enforcerpb "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/cusf/mainchain/v1"
	enforcerrpc "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/cusf/mainchain/v1/mainchainv1connect"
	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/sidechain"
	"google.golang.org/protobuf/types/known/wrapperspb"
)

// Mainchain is a fake enforcer validator. Deposits maps a deposit outpoint,
// as "txid:vout", to the height of its mainchain block.
type Mainchain struct {
	enforcerrpc.ValidatorServiceClient
	Slot     uint32
	Tip      uint32
	Deposits map[string]uint32
}

// DepositMaturity reads the deposits of this fake mainchain.
func (m *Mainchain) DepositMaturity(blocks uint32) *sidechain.DepositMaturity {
	return sidechain.NewDepositMaturity(
		func() (enforcerrpc.ValidatorServiceClient, error) { return m, nil },
		m.Slot,
		func() uint32 { return blocks },
	)
}

func blockHash(height uint32) *commonpb.ReverseHex {
	return &commonpb.ReverseHex{Hex: wrapperspb.String(fmt.Sprintf("main-%d", height))}
}

func (m *Mainchain) GetChainTip(context.Context, *enforcerpb.GetChainTipRequest) (*enforcerpb.GetChainTipResponse, error) {
	return &enforcerpb.GetChainTipResponse{BlockHeaderInfo: &enforcerpb.BlockHeaderInfo{BlockHash: blockHash(m.Tip), Height: m.Tip}}, nil
}

func (m *Mainchain) GetBlockInfo(_ context.Context, req *enforcerpb.GetBlockInfoRequest) (*enforcerpb.GetBlockInfoResponse, error) {
	if req.GetSidechainId().GetValue() != m.Slot {
		return nil, fmt.Errorf("wrong sidechain slot %d", req.GetSidechainId().GetValue())
	}
	var height uint32
	if _, err := fmt.Sscanf(req.GetBlockHash().GetHex().GetValue(), "main-%d", &height); err != nil {
		return nil, err
	}
	var infos []*enforcerpb.GetBlockInfoResponse_Info
	for range req.GetMaxAncestors() + 1 {
		info := &enforcerpb.GetBlockInfoResponse_Info{
			HeaderInfo: &enforcerpb.BlockHeaderInfo{BlockHash: blockHash(height), PrevBlockHash: blockHash(height - 1), Height: height},
			BlockInfo:  &enforcerpb.BlockInfo{},
		}
		for point, depositHeight := range m.Deposits {
			if depositHeight != height {
				continue
			}
			txid, vout, ok := strings.Cut(point, ":")
			if !ok {
				return nil, fmt.Errorf("deposit %q has no vout", point)
			}
			var index uint32
			if _, err := fmt.Sscanf(vout, "%d", &index); err != nil {
				return nil, err
			}
			info.BlockInfo.Events = append(info.BlockInfo.Events, &enforcerpb.BlockInfo_Event{Event: &enforcerpb.BlockInfo_Event_Deposit{Deposit: &enforcerpb.Deposit{
				Outpoint: &enforcerpb.OutPoint{Txid: &commonpb.ReverseHex{Hex: wrapperspb.String(txid)}, Vout: wrapperspb.UInt32(index)},
			}}})
		}
		infos = append(infos, info)
		if height == 0 {
			break
		}
		height--
	}
	slices.Reverse(infos)
	return &enforcerpb.GetBlockInfoResponse{Infos: infos}, nil
}
