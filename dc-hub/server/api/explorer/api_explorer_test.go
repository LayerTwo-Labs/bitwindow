package explorer

import (
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"testing"
	"time"

	"connectrpc.com/connect/v2"
	"connectrpc.com/connect/v2/connecthttp"
	btcpb "github.com/barebitcoin/btc-buf/gen/bitcoin/bitcoind/v1"
	btcrpc "github.com/barebitcoin/btc-buf/gen/bitcoin/bitcoind/v1/bitcoindv1connect"
	"github.com/samber/lo"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
	"google.golang.org/protobuf/types/known/timestamppb"
	"google.golang.org/protobuf/types/known/wrapperspb"

	"github.com/LayerTwo-Labs/sidesail/dc-hub/server/connector"
	"github.com/LayerTwo-Labs/sidesail/dc-hub/server/dial"
	validatorpb "github.com/LayerTwo-Labs/sidesail/dc-hub/server/gen/cusf/mainchain/v1"
	"github.com/LayerTwo-Labs/sidesail/dc-hub/server/gen/cusf/mainchain/v1/mainchainv1connect"
	pb "github.com/LayerTwo-Labs/sidesail/dc-hub/server/gen/explorer/v1"
	"github.com/LayerTwo-Labs/sidesail/dc-hub/server/jsonrpc"
)

func TestSidechainTipHeight(t *testing.T) {
	t.Parallel()

	for _, tt := range []struct {
		name   string
		count  uint64
		height uint64
	}{
		{name: "empty chain", count: 0, height: 0},
		{name: "one block", count: 1, height: 0},
		{name: "multiple blocks", count: 42, height: 41},
	} {
		t.Run(tt.name, func(t *testing.T) {
			t.Parallel()

			mainchain := &btcpb.GetBlockResponse{
				Hash: "mainchain-tip",
				Time: timestamppb.New(time.Unix(1234567890, 0)),
			}
			server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
				var request jsonrpc.Request
				if !assert.NoError(t, json.NewDecoder(r.Body).Decode(&request)) {
					return
				}
				var result any
				switch request.Method {
				case "get_best_sidechain_block_hash":
					if tt.count > 0 {
						result = "sidechain-tip"
					}
				case "get_best_mainchain_block_hash":
					if tt.count > 0 {
						result = mainchain.Hash
					}
				case "getblockcount":
					result = tt.count
				default:
					t.Errorf("unexpected method %s", request.Method)
				}
				assert.NoError(t, json.NewEncoder(w).Encode(map[string]any{
					"jsonrpc": "2.0", "id": request.ID, "result": result,
				}))
			}))
			defer server.Close()

			s := &Server{}
			tip, err := s.getSidechainTip(t.Context(), lo.T2("Thunder", jsonrpc.NewClient(server.URL, "", "")), mainchain)
			require.NoError(t, err)
			assert.Equal(t, pb.ChainTipStatus_CHAIN_TIP_STATUS_ACTIVE, tip.Status)
			assert.Equal(t, tt.height, tip.Height)
			if tt.count == 0 {
				assert.Empty(t, tip.Hash)
				assert.Nil(t, tip.Timestamp)
				assert.Empty(t, tip.MainchainBlockHash)
			} else {
				assert.Equal(t, "sidechain-tip", tip.Hash)
				assert.Equal(t, mainchain.Time, tip.Timestamp)
				assert.Equal(t, mainchain.Hash, tip.MainchainBlockHash)
			}
		})
	}
}

// GetChainTips against fake bitcoind, enforcer and Thunder nodes: Thunder
// (slot 9) is active and one block behind L1, BitAssets (slot 4) is proposed,
// zSide (slot 98) is active with no node configured, and nothing serves the
// other slots.
func TestGetChainTipsBySlot(t *testing.T) {
	t.Parallel()

	blocks := map[string]*btcpb.GetBlockResponse{
		"l1-tip":  {Hash: "l1-tip", Height: 100, Time: timestamppb.New(time.Unix(1_700_000_600, 0))},
		"l1-prev": {Hash: "l1-prev", Height: 99, Time: timestamppb.New(time.Unix(1_700_000_000, 0))},
	}
	coreServer := httptest.NewServer(serve(func(server *connect.Server) {
		btcrpc.RegisterBitcoinServiceHandler(server, fakeCore{blocks: blocks})
	}))
	t.Cleanup(coreServer.Close)

	// The enforcer is dialled over gRPC, which needs HTTP/2.
	enforcerServer := httptest.NewUnstartedServer(serve(func(server *connect.Server) {
		mainchainv1connect.RegisterValidatorServiceHandler(server, fakeEnforcer{})
	}))
	enforcerServer.Config.Protocols = new(http.Protocols)
	enforcerServer.Config.Protocols.SetHTTP1(true)
	enforcerServer.Config.Protocols.SetUnencryptedHTTP2(true)
	enforcerServer.Start()
	t.Cleanup(enforcerServer.Close)

	thunder := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		var request jsonrpc.Request
		if !assert.NoError(t, json.NewDecoder(r.Body).Decode(&request)) {
			return
		}
		result := map[string]any{
			"get_best_sidechain_block_hash": "thunder-tip",
			"get_best_mainchain_block_hash": "l1-prev",
			"getblockcount":                 5,
		}[request.Method]
		assert.NoError(t, json.NewEncoder(w).Encode(map[string]any{
			"jsonrpc": "2.0", "id": request.ID, "result": result,
		}))
	}))
	t.Cleanup(thunder.Close)

	validator := connector.New("enforcer", func(ctx context.Context) (mainchainv1connect.ValidatorServiceClient, error) {
		return dial.EnforcerValidator(ctx, enforcerServer.URL)
	})
	unserved := jsonrpc.NewClient("http://127.0.0.1:1", "", "")
	s := New(btcrpc.NewBitcoinServiceClient(connect.NewClient(connecthttp.NewTransport(coreServer.Client(), coreServer.URL))), &RpcClients{
		Thunder: jsonrpc.NewClient(thunder.URL, "", ""), BitAssets: unserved, BitNames: unserved,
		CoinShift: unserved, Photon: unserved, Truthcoin: unserved,
	}, validator, 0)

	res, err := s.GetChainTips(t.Context(), &pb.GetChainTipsRequest{})
	require.NoError(t, err)

	slots := lo.Map(res.Sidechains, func(sc *pb.SidechainTip, _ int) uint32 { return sc.Slot })
	assert.Equal(t, []uint32{2, 4, 9, 13, 98, 99, 255}, slots)

	bySlot := lo.SliceToMap(res.Sidechains, func(sc *pb.SidechainTip) (uint32, *pb.SidechainTip) { return sc.Slot, sc })
	thunderTip := bySlot[slotThunder]
	assert.Equal(t, "Thunder", thunderTip.Name)
	assert.Equal(t, "https://github.com/LayerTwo-Labs/thunder-rust", thunderTip.RepoUrl)
	assert.Equal(t, pb.ChainTipStatus_CHAIN_TIP_STATUS_ACTIVE, thunderTip.Tip.Status)
	assert.Equal(t, "thunder-tip", thunderTip.Tip.Hash)
	assert.EqualValues(t, 4, thunderTip.Tip.Height)
	assert.Equal(t, "l1-prev", thunderTip.Tip.MainchainBlockHash)
	assert.EqualValues(t, 99, thunderTip.Tip.MainchainBlockHeight)
	assert.Equal(t, blocks["l1-prev"].Time.AsTime(), thunderTip.Tip.Timestamp.AsTime())
	assert.Same(t, thunderTip.Tip, res.Thunder, "the named field carries the same tip")

	bitassets := bySlot[slotBitassets].Tip
	assert.Equal(t, pb.ChainTipStatus_CHAIN_TIP_STATUS_PROPOSED, bitassets.Status)
	assert.EqualValues(t, 10, bitassets.VoteCount)
	assert.EqualValues(t, 1008, bitassets.AckThreshold)
	assert.EqualValues(t, 2000, bitassets.ProposalBlocksRemaining)
	assert.Same(t, bitassets, res.Bitassets)

	assert.Equal(t, pb.ChainTipStatus_CHAIN_TIP_STATUS_NOT_ACTIVATED, bySlot[slotBitnames].Tip.Status)
	assert.Equal(t, pb.ChainTipStatus_CHAIN_TIP_STATUS_NOT_MONITORED, bySlot[slotZside].Tip.Status,
		"an active slot with no node configured is not dialled")
	assert.Equal(t, "zSide", bySlot[slotZside].Name)
	assert.Empty(t, res.Mainchain.MainchainBlockHash, "L1 has no mainchain block of its own")
}

func serve(register func(*connect.Server)) http.Handler {
	server := connect.NewServer()
	register(server)
	mux := http.NewServeMux()
	connecthttp.Mount(mux, server)
	return mux
}

type fakeCore struct {
	btcrpc.UnimplementedBitcoinServiceHandler
	blocks map[string]*btcpb.GetBlockResponse
}

func (fakeCore) GetBlockchainInfo(context.Context, *btcpb.GetBlockchainInfoRequest) (*btcpb.GetBlockchainInfoResponse, error) {
	return &btcpb.GetBlockchainInfoResponse{BestBlockHash: "l1-tip"}, nil
}

func (f fakeCore) GetBlock(_ context.Context, req *btcpb.GetBlockRequest) (*btcpb.GetBlockResponse, error) {
	return f.blocks[req.Hash], nil
}

type fakeEnforcer struct {
	mainchainv1connect.UnimplementedValidatorServiceHandler
}

func (fakeEnforcer) GetSidechains(context.Context, *validatorpb.GetSidechainsRequest) (*validatorpb.GetSidechainsResponse, error) {
	return &validatorpb.GetSidechainsResponse{
		Sidechains: []*validatorpb.GetSidechainsResponse_SidechainInfo{
			{SidechainNumber: wrapperspb.UInt32(slotThunder)},
			{SidechainNumber: wrapperspb.UInt32(slotZside)},
		},
	}, nil
}

func (fakeEnforcer) GetChainInfo(context.Context, *validatorpb.GetChainInfoRequest) (*validatorpb.GetChainInfoResponse, error) {
	return &validatorpb.GetChainInfoResponse{
		Bip300Constants: &validatorpb.GetChainInfoResponse_Bip300Constants{
			UnusedSidechainSlotActivationThreshold: 1008,
			UnusedSidechainSlotProposalMaxAge:      2016,
		},
	}, nil
}

func (fakeEnforcer) GetSidechainProposals(context.Context, *validatorpb.GetSidechainProposalsRequest) (*validatorpb.GetSidechainProposalsResponse, error) {
	return &validatorpb.GetSidechainProposalsResponse{
		SidechainProposals: []*validatorpb.GetSidechainProposalsResponse_SidechainProposal{{
			SidechainNumber: wrapperspb.UInt32(slotBitassets),
			VoteCount:       wrapperspb.UInt32(10),
			ProposalAge:     wrapperspb.UInt32(16),
		}},
	}, nil
}
