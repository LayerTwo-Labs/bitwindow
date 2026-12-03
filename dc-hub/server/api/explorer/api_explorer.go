package explorer

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"time"

	connectv1 "connectrpc.com/connect"
	"connectrpc.com/connect/v2"
	btcpb "github.com/barebitcoin/btc-buf/gen/bitcoin/bitcoind/v1alpha"
	"github.com/barebitcoin/btc-buf/gen/bitcoin/bitcoind/v1alpha/bitcoindv1alphaconnect"
	"github.com/rs/zerolog"
	"github.com/samber/lo"
	"github.com/sourcegraph/conc/pool"

	"github.com/LayerTwo-Labs/sidesail/dc-hub/server/connector"
	validatorpb "github.com/LayerTwo-Labs/sidesail/dc-hub/server/gen/cusf/mainchain/v1"
	validatorrpc "github.com/LayerTwo-Labs/sidesail/dc-hub/server/gen/cusf/mainchain/v1/mainchainv1connect"
	pb "github.com/LayerTwo-Labs/sidesail/dc-hub/server/gen/explorer/v1"
	rpc "github.com/LayerTwo-Labs/sidesail/dc-hub/server/gen/explorer/v1/explorerv1connect"
	"github.com/LayerTwo-Labs/sidesail/dc-hub/server/jsonrpc"
)

// Sidechain slot numbers (the BIP300 sidechain number) for each chain we know
// about. These are what the enforcer reports as activated.
const (
	slotBitnames  = 2
	slotBitassets = 4
	slotThunder   = 9
	slotTruthcoin = 13
	slotZside     = 98
	slotPhoton    = 99
	slotCoinshift = 255
)

// sidechain is one chain dc-hub has a node for. This table is the one place a
// new sidechain is added; clients read name and repo from GetChainTips.
type sidechain struct {
	slot   uint32
	name   string
	repo   string
	client *jsonrpc.Client
	// The pre-list response field, kept for clients that read it.
	legacy func(*pb.GetChainTipsResponse, *pb.ChainTip)
}

var _ rpc.ExplorerServiceHandler = new(Server)

// RpcClients holds a client per sidechain node; nil means this dc-hub runs no
// node for that sidechain.
type RpcClients struct {
	Thunder   *jsonrpc.Client
	BitAssets *jsonrpc.Client
	BitNames  *jsonrpc.Client
	Zside     *jsonrpc.Client
	CoinShift *jsonrpc.Client
	Photon    *jsonrpc.Client
	Truthcoin *jsonrpc.Client
}

// New builds the explorer service. Answers are shared for cacheTTL: every
// GetChainTips fans out to bitcoind, the enforcer and each sidechain node, so
// without it node load grows with the number of open explorer pages. Zero
// still merges concurrent identical calls but keeps nothing.
func New(
	mainchain bitcoindv1alphaconnect.BitcoinServiceClient,
	rpcClients *RpcClients,
	validator *connector.Service[validatorrpc.ValidatorServiceClient],
	cacheTTL time.Duration,
) *Server {
	return &Server{
		mainchain: mainchain,
		validator: validator,
		sidechains: []sidechain{
			{slotBitnames, "BitNames", "https://github.com/LayerTwo-Labs/plain-bitnames", rpcClients.BitNames,
				func(r *pb.GetChainTipsResponse, t *pb.ChainTip) { r.Bitnames = t }},
			{slotBitassets, "BitAssets", "https://github.com/LayerTwo-Labs/plain-bitassets", rpcClients.BitAssets,
				func(r *pb.GetChainTipsResponse, t *pb.ChainTip) { r.Bitassets = t }},
			{slotThunder, "Thunder", "https://github.com/LayerTwo-Labs/thunder-rust", rpcClients.Thunder,
				func(r *pb.GetChainTipsResponse, t *pb.ChainTip) { r.Thunder = t }},
			{slotTruthcoin, "Truthcoin", "https://github.com/LayerTwo-Labs/truthcoin-dc", rpcClients.Truthcoin,
				func(r *pb.GetChainTipsResponse, t *pb.ChainTip) { r.Truthcoin = t }},
			{slotZside, "zSide", "https://github.com/iwakura-rein/thunder-orchard", rpcClients.Zside,
				func(r *pb.GetChainTipsResponse, t *pb.ChainTip) { r.Zside = t }},
			{slotPhoton, "Photon", "https://github.com/LayerTwo-Labs/photon", rpcClients.Photon,
				func(r *pb.GetChainTipsResponse, t *pb.ChainTip) { r.Photon = t }},
			{slotCoinshift, "CoinShift", "https://github.com/LayerTwo-Labs/coinshift-rs", rpcClients.CoinShift,
				func(r *pb.GetChainTipsResponse, t *pb.ChainTip) { r.Coinshift = t }},
		},
		tips:  cache[*pb.GetChainTipsResponse]{ttl: cacheTTL},
		lists: cache[*pb.ListSidechainsResponse]{ttl: cacheTTL},
	}
}

type Server struct {
	mainchain  bitcoindv1alphaconnect.BitcoinServiceClient
	validator  *connector.Service[validatorrpc.ValidatorServiceClient]
	sidechains []sidechain // ordered by slot

	tips  cache[*pb.GetChainTipsResponse]
	lists cache[*pb.ListSidechainsResponse]
}

func (s *Server) GetChainTips(ctx context.Context, req *pb.GetChainTipsRequest) (*pb.GetChainTipsResponse, error) {
	return s.tips.get(ctx, s.getChainTips)
}

func (s *Server) getChainTips(ctx context.Context) (*pb.GetChainTipsResponse, error) {
	info, err := s.mainchain.GetBlockchainInfo(
		ctx, connectv1.NewRequest(&btcpb.GetBlockchainInfoRequest{}),
	)
	if err != nil {
		return nil, fmt.Errorf("get blockchain info: %w", err)
	}

	zerolog.Ctx(ctx).Debug().
		Msgf("fetching best mainchain block: %q", info.Msg.BestBlockHash)

	bestMainchainBlock, err := s.mainchain.GetBlock(ctx, connectv1.NewRequest(&btcpb.GetBlockRequest{
		Hash:      info.Msg.BestBlockHash,
		Verbosity: btcpb.GetBlockRequest_VERBOSITY_BLOCK_INFO,
	}))
	if err != nil {
		return nil, fmt.Errorf(
			"get best mainchain block %q: %w", info.Msg.BestBlockHash, err,
		)
	}

	zerolog.Ctx(ctx).
		Info().Msgf("best mainchain block: %s", bestMainchainBlock.Msg)

	res := &pb.GetChainTipsResponse{
		Mainchain: &pb.ChainTip{
			Status:    pb.ChainTipStatus_CHAIN_TIP_STATUS_ACTIVE,
			Height:    uint64(bestMainchainBlock.Msg.Height),
			Hash:      bestMainchainBlock.Msg.Hash,
			Timestamp: bestMainchainBlock.Msg.Time,
		},
	}

	isActivated, err := s.sidechainActivation(ctx)
	if err != nil {
		return nil, fmt.Errorf("get sidechain activation: %w", err)
	}

	// On-chain proposals still accumulating ACKs. Best-effort: on error we just
	// fall back to NOT_ACTIVATED rather than failing the whole request.
	proposals, err := s.sidechainProposals(ctx)
	if err != nil {
		zerolog.Ctx(ctx).Warn().Err(err).Msg("could not fetch sidechain proposal")
		proposals = map[uint32]proposalStatus{}
	}

	// Each goroutine writes only its own index.
	tips := make([]*pb.ChainTip, len(s.sidechains))
	p := pool.New().WithContext(ctx)
	for i, sc := range s.sidechains {
		set := func(t *pb.ChainTip) { tips[i] = t }
		p.Go(func(ctx context.Context) error {
			// If the enforcer told us the slot isn't activated, there's no point
			// hitting the node.
			if !isActivated(sc.slot) {
				// Distinguish "proposed, voting" from "no proposal at all".
				if ps, ok := proposals[sc.slot]; ok {
					set(&pb.ChainTip{
						Status:                  pb.ChainTipStatus_CHAIN_TIP_STATUS_PROPOSED,
						VoteCount:               ps.voteCount,
						AckThreshold:            ps.ackThreshold,
						ProposalBlocksRemaining: ps.blocksRemaining,
					})
				} else {
					set(&pb.ChainTip{Status: pb.ChainTipStatus_CHAIN_TIP_STATUS_NOT_ACTIVATED})
				}
				return nil
			}

			if sc.client == nil {
				set(&pb.ChainTip{Status: pb.ChainTipStatus_CHAIN_TIP_STATUS_NOT_MONITORED})
				return nil
			}

			fetched, err := s.getSidechainTip(ctx, lo.T2(sc.name, sc.client), bestMainchainBlock.Msg)
			if err != nil {
				return fmt.Errorf("get %s tip: %w", sc.name, err)
			}
			set(fetched)
			return nil
		})
	}

	// Avoid erroring out here. Just log, and continue. Don't want a single bad
	// sidechain cause the entire request to fail.
	if err := p.Wait(); err != nil {
		zerolog.Ctx(ctx).Err(err).Msg("failed to get sidechain tips")
	}

	for i, sc := range s.sidechains {
		sc.legacy(res, tips[i])
		res.Sidechains = append(res.Sidechains, &pb.SidechainTip{
			Slot: sc.slot, Name: sc.name, RepoUrl: sc.repo, Tip: tips[i],
		})
	}
	return res, nil
}

// ListSidechains reports BIP300 sidechain slot proposals that are still being
// voted on, plus the sidechains that are currently activated. Everything is
// sourced from the CUSF mainchain enforcer.
func (s *Server) ListSidechains(ctx context.Context, req *pb.ListSidechainsRequest) (*pb.ListSidechainsResponse, error) {
	return s.lists.get(ctx, s.listSidechains)
}

func (s *Server) listSidechains(ctx context.Context) (*pb.ListSidechainsResponse, error) {
	validator, err := s.validator.Get(ctx)
	if err != nil {
		return nil, fmt.Errorf("connect to enforcer: %w", err)
	}

	// Consensus constants (activation thresholds) are network-specific and the
	// enforcer is the source of truth. Older enforcer builds don't report them;
	// in that case we leave the threshold as zero ("unknown") rather than
	// guessing.
	var consts *validatorpb.GetChainInfoResponse_Bip300Constants
	if info, err := validator.GetChainInfo(ctx, &validatorpb.GetChainInfoRequest{}); err != nil {
		return nil, fmt.Errorf("get chain info from enforcer: %w", err)
	} else {
		consts = info.GetBip300Constants()
	}

	activeResp, err := validator.GetSidechains(ctx, &validatorpb.GetSidechainsRequest{})
	if err != nil {
		return nil, fmt.Errorf("list active sidechains from enforcer: %w", err)
	}

	proposalsResp, err := validator.GetSidechainProposals(ctx, &validatorpb.GetSidechainProposalsRequest{})
	if err != nil {
		return nil, fmt.Errorf("list sidechain proposals from enforcer: %w", err)
	}

	res := &pb.ListSidechainsResponse{}

	activeSlots := make(map[uint32]bool, len(activeResp.GetSidechains()))
	for _, sc := range activeResp.GetSidechains() {
		slot := sc.GetSidechainNumber().GetValue()
		activeSlots[slot] = true
		res.Active = append(res.Active, &pb.ActiveSidechain{
			SidechainNumber:  slot,
			Title:            declarationTitle(sc.GetDeclaration()),
			ProposalHeight:   sc.GetProposalHeight().GetValue(),
			ActivationHeight: sc.GetActivationHeight().GetValue(),
			VoteCount:        sc.GetVoteCount().GetValue(),
		})
	}

	for _, p := range proposalsResp.GetSidechainProposals() {
		slot := p.GetSidechainNumber().GetValue()
		var description string
		if v0 := p.GetDeclaration().GetV0(); v0 != nil {
			description = v0.GetDescription().GetValue()
		}
		res.Proposals = append(res.Proposals, &pb.SidechainProposal{
			SidechainNumber:     slot,
			Title:               declarationTitle(p.GetDeclaration()),
			Description:         description,
			DescriptionHash:     p.GetDescriptionSha256DHash().GetHex().GetValue(),
			VoteCount:           p.GetVoteCount().GetValue(),
			ProposalHeight:      p.GetProposalHeight().GetValue(),
			ProposalAge:         p.GetProposalAge().GetValue(),
			ActivationThreshold: activationThreshold(consts, activeSlots[slot]),
		})
	}

	return res, nil
}

// activationThreshold returns the number of ACKs a proposal needs to activate.
// A proposal for a slot that is currently occupied (a replacement) uses the
// "used slot" threshold; a proposal for an empty slot uses the "unused slot"
// threshold. Returns 0 if the enforcer didn't report consensus constants.
func activationThreshold(consts *validatorpb.GetChainInfoResponse_Bip300Constants, slotInUse bool) uint32 {
	if consts == nil {
		return 0
	}
	if slotInUse {
		return consts.GetUsedSidechainSlotActivationThreshold()
	}
	return consts.GetUnusedSidechainSlotActivationThreshold()
}

// declarationTitle pulls the human-readable title out of an M1 declaration,
// tolerating nil declarations and unknown declaration versions.
func declarationTitle(d *validatorpb.SidechainDeclaration) string {
	return d.GetV0().GetTitle().GetValue()
}

// sidechainActivation asks the enforcer which sidechain slots are currently
// activated on L1 and returns a predicate reporting activation per slot.
func (s *Server) sidechainActivation(ctx context.Context) (func(slot uint32) bool, error) {
	validator, err := s.validator.Get(ctx)
	if err != nil {
		return nil, fmt.Errorf("connect to enforcer: %w", err)
	}

	sidechains, err := validator.GetSidechains(ctx, &validatorpb.GetSidechainsRequest{})
	if err != nil {
		return nil, fmt.Errorf("list active sidechains from enforcer: %w", err)
	}

	active := lo.SliceToMap(sidechains.Sidechains, func(sc *validatorpb.GetSidechainsResponse_SidechainInfo) (uint32, bool) {
		return sc.GetSidechainNumber().GetValue(), true
	})

	return func(slot uint32) bool { return active[slot] }, nil
}

// proposalStatus captures how far a pending on-chain proposal is toward
// activation and how much of its voting window is left.
type proposalStatus struct {
	voteCount       uint32 // ACKs accumulated so far
	ackThreshold    uint32 // ACKs needed to activate (0 = enforcer didn't report)
	blocksRemaining uint32 // chances left before the proposal expires
}

// sidechainProposals asks the enforcer for on-chain sidechain M1 proposals that
// have not yet activated, returning per-slot activation progress. A slot absent
// from the map has no pending proposal. The thresholds/window come from the
// enforcer's network constants; these proposals target inactive slots, so the
// "unused slot" thresholds apply.
func (s *Server) sidechainProposals(ctx context.Context) (map[uint32]proposalStatus, error) {
	validator, err := s.validator.Get(ctx)
	if err != nil {
		return nil, fmt.Errorf("connect to enforcer: %w", err)
	}

	var consts *validatorpb.GetChainInfoResponse_Bip300Constants
	if info, err := validator.GetChainInfo(ctx, &validatorpb.GetChainInfoRequest{}); err != nil {
		return nil, fmt.Errorf("get chain info from enforcer: %w", err)
	} else {
		consts = info.GetBip300Constants()
	}

	proposals, err := validator.GetSidechainProposals(ctx, &validatorpb.GetSidechainProposalsRequest{})
	if err != nil {
		return nil, fmt.Errorf("list sidechain proposals from enforcer: %w", err)
	}

	threshold := activationThreshold(consts, false /* slot is inactive here */)
	maxAge := proposalMaxAge(consts, false)

	out := make(map[uint32]proposalStatus, len(proposals.GetSidechainProposals()))
	for _, p := range proposals.GetSidechainProposals() {
		var remaining uint32
		if age := p.GetProposalAge().GetValue(); maxAge > age {
			remaining = maxAge - age
		}
		out[p.GetSidechainNumber().GetValue()] = proposalStatus{
			voteCount:       p.GetVoteCount().GetValue(),
			ackThreshold:    threshold,
			blocksRemaining: remaining,
		}
	}
	return out, nil
}

// proposalMaxAge is the number of blocks a proposal has to accumulate enough
// ACKs before it expires. Mirrors activationThreshold. Returns 0 if the
// enforcer didn't report consensus constants.
func proposalMaxAge(consts *validatorpb.GetChainInfoResponse_Bip300Constants, slotInUse bool) uint32 {
	if consts == nil {
		return 0
	}
	if slotInUse {
		return consts.GetUsedSidechainSlotProposalMaxAge()
	}
	return consts.GetUnusedSidechainSlotProposalMaxAge()
}

func (s *Server) getSidechainTip(ctx context.Context, sidechain lo.Tuple2[string, *jsonrpc.Client], bestMainchainBlock *btcpb.GetBlockResponse) (*pb.ChainTip, error) {
	name, client := sidechain.Unpack()

	// This call doubles as a reachability probe: a transport error means we
	// can't reach the node at all. Whether the sidechain is _activated_ is
	// decided by the enforcer in GetChainTips, not here.
	rawBestSidechainHash, err := client.Call(ctx, "get_best_sidechain_block_hash")
	if err != nil {
		zerolog.Ctx(ctx).Warn().Err(err).
			Msgf("could not reach %s sidechain, marking unreachable", name)
		return &pb.ChainTip{
			Status: pb.ChainTipStatus_CHAIN_TIP_STATUS_UNREACHABLE,
		}, nil
	}

	var bestSidechainHash string

	// No blocks on the sidechain means the best sidechain block hash is null.
	if !bytes.Equal(rawBestSidechainHash, []byte("null")) {
		if err := json.Unmarshal(rawBestSidechainHash, &bestSidechainHash); err != nil {
			return nil, fmt.Errorf("unmarshal best sidechain block hash: %w", err)
		}
	}

	bestSidechainMainchainBlock, err := s.getBestSidechainMainchainBlock(
		ctx, sidechain, bestMainchainBlock,
	)
	if err != nil {
		return nil, fmt.Errorf("best mainchain block as seen by sidechain: %w", err)
	}

	rawHeight, err := client.Call(ctx, "getblockcount")
	if err != nil {
		return nil, fmt.Errorf("get sidechain block count: %w", err)
	}

	var height int
	if err := json.Unmarshal(rawHeight, &height); err != nil {
		return nil, err
	}
	if height > 0 {
		height--
	}

	// All three mainchain fields are unset when the sidechain has no blocks.
	return &pb.ChainTip{
		Status:               pb.ChainTipStatus_CHAIN_TIP_STATUS_ACTIVE,
		Height:               uint64(height),
		Hash:                 bestSidechainHash,
		Timestamp:            bestSidechainMainchainBlock.GetTime(),
		MainchainBlockHash:   bestSidechainMainchainBlock.GetHash(),
		MainchainBlockHeight: uint64(bestSidechainMainchainBlock.GetHeight()),
	}, nil
}

// Fetch the best mainchain block, as seen by the sidechain
func (s *Server) getBestSidechainMainchainBlock(
	ctx context.Context, sidechain lo.Tuple2[string, *jsonrpc.Client],
	bestMainchainBlock *btcpb.GetBlockResponse,
) (*btcpb.GetBlockResponse, error) {
	name, client := sidechain.Unpack()

	rawHash, err := client.Call(ctx, "get_best_mainchain_block_hash")
	if err != nil {
		return nil, err
	}

	// If there are no blocks on the sidechain, this is what we get
	if bytes.Equal(rawHash, []byte("null")) {
		return nil, nil
	}

	var hash string
	if err := json.Unmarshal(rawHash, &hash); err != nil {
		return nil, err
	}

	if hash == "" {
		return nil, fmt.Errorf("best mainchain block hash returned by sidechain is empty: %s", rawHash)
	}

	zerolog.Ctx(ctx).Debug().
		Msgf("best sidechain mainchain block seen from %s: %q", name, hash)

	if hash == bestMainchainBlock.Hash {
		return bestMainchainBlock, nil
	}

	fetched, err := s.mainchain.GetBlock(ctx, connectv1.NewRequest(&btcpb.GetBlockRequest{
		Hash:      hash,
		Verbosity: btcpb.GetBlockRequest_VERBOSITY_BLOCK_INFO,
	}))
	if err != nil {
		return nil, err
	}

	return fetched.Msg, nil
}

func forwardError(ctx context.Context, info *connect.CallInfo, err error) error {
	if err == nil {
		return nil
	}
	if result, ok := connect.CallInfoForServerContext(ctx); ok {
		for key, values := range info.ResponseHeader().All() {
			result.ResponseHeader().SetValues(key, values)
		}
		for key, values := range info.ResponseTrailer().All() {
			result.ResponseTrailer().SetValues(key, values)
		}
	}
	var bitcoinError *connectv1.Error
	if !errors.As(err, &bitcoinError) {
		return connector.ForwardError(err)
	}
	result := connect.NewError(connect.Code(bitcoinError.Code()), bitcoinError.Message()).WithCause(err)
	for _, detail := range bitcoinError.Details() {
		result = result.WithDetail(&connect.ErrorDetail{Type: detail.Type(), Value: detail.Bytes()})
	}
	if info, ok := connect.CallInfoForServerContext(ctx); ok {
		for key, values := range bitcoinError.Meta() {
			info.ResponseHeader().SetValues(key, values)
		}
	}
	return result
}
