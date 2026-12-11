package api

import (
	"context"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"math"

	"connectrpc.com/connect/v2"

	orchestrator "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator"
	bmmpb "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/bmm/v1"
)

// blockSource reads mainchain blocks and the fees of their transactions.
type blockSource interface {
	rawBlock(ctx context.Context, hash string) ([]byte, error)
	txFee(ctx context.Context, txid, blockHash string) (int64, error)
}

// ListBlockBids reads the M8 bids a mainchain block holds, with the fee each one paid.
func (h *BMMHandler) ListBlockBids(
	ctx context.Context, req *bmmpb.ListBlockBidsRequest,
) (*bmmpb.ListBlockBidsResponse, error) {
	if raw, err := hex.DecodeString(req.GetBlockHash()); err != nil || len(raw) != 32 {
		return nil, connect.Errorf(connect.CodeInvalidArgument, "block hash %q is not 32 bytes of hex", req.GetBlockHash())
	}
	var src blockSource = hostedBlocks{h: h}
	if h.runsLocalCore() {
		src = coreBlocks{h: h}
	}
	bids, err := blockBids(ctx, src, req.GetBlockHash())
	if err != nil {
		return nil, err
	}
	return &bmmpb.ListBlockBidsResponse{Bids: bids}, nil
}

func blockBids(ctx context.Context, src blockSource, hash string) ([]*bmmpb.BlockBid, error) {
	raw, err := src.rawBlock(ctx, hash)
	if err != nil {
		return nil, connect.NewError(connect.CodeUnavailable, fmt.Errorf("read block %s: %w", hash, err).Error())
	}
	m8s, err := orchestrator.ParseBlockBids(raw)
	if err != nil {
		return nil, connect.NewError(connect.CodeInternal, fmt.Errorf("block %s: %w", hash, err).Error())
	}
	bids := make([]*bmmpb.BlockBid, 0, len(m8s))
	for _, m8 := range m8s {
		fee, err := src.txFee(ctx, m8.Txid, hash)
		if err != nil {
			return nil, connect.NewError(connect.CodeUnavailable, fmt.Errorf("read the fee of %s: %w", m8.Txid, err).Error())
		}
		bids = append(bids, &bmmpb.BlockBid{
			Slot:         uint32(m8.Request.Slot),
			CriticalHash: m8.Request.CriticalHash,
			Txid:         m8.Txid,
			BidSats:      fee,
		})
	}
	return bids, nil
}

type coreBlocks struct{ h *BMMHandler }

func (c coreBlocks) rawBlock(ctx context.Context, hash string) ([]byte, error) {
	res, err := c.h.coreCall(ctx, "getblock", fmt.Sprintf("[%q,0]", hash))
	if err != nil {
		return nil, err
	}
	var blockHex string
	if err := json.Unmarshal(res, &blockHex); err != nil {
		return nil, fmt.Errorf("decode getblock: %w", err)
	}
	return hex.DecodeString(blockHex)
}

func (c coreBlocks) txFee(ctx context.Context, txid, blockHash string) (int64, error) {
	res, err := c.h.coreCall(ctx, "getrawtransaction", fmt.Sprintf("[%q,2,%q]", txid, blockHash))
	if err != nil {
		return 0, err
	}
	return parseCoreTxFee(res)
}

// parseCoreTxFee reads the fee of a getrawtransaction answer at verbosity 2.
// Core leaves it out when the block has no undo data.
func parseCoreTxFee(res json.RawMessage) (int64, error) {
	var tx struct {
		Fee *float64 `json:"fee"`
	}
	if err := json.Unmarshal(res, &tx); err != nil {
		return 0, fmt.Errorf("decode getrawtransaction: %w", err)
	}
	if tx.Fee == nil {
		return 0, fmt.Errorf("bitcoind gave no fee")
	}
	return int64(math.Round(*tx.Fee * 1e8)), nil
}

type hostedBlocks struct{ h *BMMHandler }

func (s hostedBlocks) rawBlock(ctx context.Context, hash string) ([]byte, error) {
	return s.h.orch.HostedRawBlock(ctx, hash)
}

func (s hostedBlocks) txFee(ctx context.Context, txid, _ string) (int64, error) {
	return s.h.orch.HostedTxFee(ctx, txid)
}
