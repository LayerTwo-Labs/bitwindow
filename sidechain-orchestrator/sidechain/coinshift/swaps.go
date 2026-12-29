package coinshift

import (
	"context"
	"encoding/binary"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"strings"

	"connectrpc.com/connect/v2"

	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/config"
	pb "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/coinshift/v1"
)

// Mainchain is the L1 node that the swap payments go to.
type Mainchain interface {
	CallCore(ctx context.Context, method string, params ...any) (json.RawMessage, error)
}

type parentChain string

const (
	parentChainBTC     parentChain = "BTC"
	parentChainSignet  parentChain = "Signet"
	parentChainRegtest parentChain = "Regtest"
)

func parentChainFor(network config.Network) (parentChain, error) {
	switch network {
	case config.NetworkECash:
		return parentChainBTC, nil
	case config.NetworkSignet:
		return parentChainSignet, nil
	case config.NetworkRegtest:
		return parentChainRegtest, nil
	default:
		return "", fmt.Errorf("coinshift swaps: no parent chain for network %q", network)
	}
}

func (c parentChain) acceptExpirationBlocks() (uint32, error) {
	switch c {
	case parentChainBTC:
		return 144, nil
	case parentChainSignet:
		return 72, nil
	case parentChainRegtest:
		return 20, nil
	default:
		return 0, fmt.Errorf("coinshift swaps: no reservation window for parent chain %q", c)
	}
}

type swapID [32]byte

func parseSwapID(text string) (swapID, error) {
	var id swapID
	raw, err := hex.DecodeString(text)
	if err != nil || len(raw) != len(id) {
		return id, connect.NewError(connect.CodeInvalidArgument, "swap id must be 64 hex characters")
	}
	copy(id[:], raw)
	return id, nil
}

func (id swapID) String() string {
	return hex.EncodeToString(id[:])
}

type nodeSwapState string

func (s *nodeSwapState) UnmarshalJSON(raw []byte) error {
	var name string
	if len(raw) > 0 && raw[0] == '"' {
		if err := json.Unmarshal(raw, &name); err != nil {
			return fmt.Errorf("decode swap state: %w", err)
		}
		*s = nodeSwapState(name)
		return nil
	}
	var tagged map[string]json.RawMessage
	if err := json.Unmarshal(raw, &tagged); err != nil {
		return fmt.Errorf("decode swap state: %w", err)
	}
	if len(tagged) != 1 {
		return fmt.Errorf("decode swap state: %d variants", len(tagged))
	}
	for name := range tagged {
		*s = nodeSwapState(name)
	}
	return nil
}

func (s nodeSwapState) proto() (pb.SwapState, error) {
	switch s {
	case "Pending", "WaitingConfirmations", "ReadyToClaim":
		return pb.SwapState_SWAP_STATE_PENDING, nil
	case "Completed":
		return pb.SwapState_SWAP_STATE_COMPLETED, nil
	case "Cancelled":
		return pb.SwapState_SWAP_STATE_CANCELLED, nil
	default:
		return pb.SwapState_SWAP_STATE_UNSPECIFIED, fmt.Errorf("unknown swap state %q", string(s))
	}
}

type nodeSwapTxid struct {
	Hash32 *[32]byte `json:"Hash32"`
}

// hex is empty when the node recorded no L1 payment.
func (t nodeSwapTxid) hex() (string, error) {
	if t.Hash32 == nil {
		return "", errors.New("swap L1 txid is not 32 bytes")
	}
	if *t.Hash32 == [32]byte{} {
		return "", nil
	}
	return hex.EncodeToString(t.Hash32[:]), nil
}

type nodeSwap struct {
	ID                    swapID        `json:"id"`
	ParentChain           parentChain   `json:"parent_chain"`
	L1Txid                nodeSwapTxid  `json:"l1_txid"`
	RequiredConfirmations uint32        `json:"required_confirmations"`
	State                 nodeSwapState `json:"state"`
	L2Recipient           *string       `json:"l2_recipient"`
	L2Amount              int64         `json:"l2_amount"`
	L1RecipientAddress    string        `json:"l1_recipient_address"`
	L1Amount              int64         `json:"l1_amount"`
	L2ClaimerAddress      *string       `json:"l2_claimer_address"`
	CreatedAtHeight       uint32        `json:"created_at_height"`
	ExpiresAtHeight       *uint32       `json:"expires_at_height"`
	L2CreatorAddress      *string       `json:"l2_creator_address"`
}

type nodeReservation struct {
	Claimer          string `json:"claimer"`
	AcceptedAtHeight uint32 `json:"accepted_at_height"`
}

func deref[T any](v *T) T {
	var zero T
	if v == nil {
		return zero
	}
	return *v
}

func optionalAddress(address string) any {
	if address == "" {
		return nil
	}
	return address
}

func (h *Handler) ListSwaps(ctx context.Context, req *pb.ListSwapsRequest) (*pb.ListSwapsResponse, error) {
	var swaps []nodeSwap
	if err := h.proxy.Client.Call(ctx, "list_swaps", nil, &swaps); err != nil {
		return nil, err
	}
	sidechainHeight, err := h.proxy.GetBlockCount(ctx)
	if err != nil {
		return nil, err
	}
	mainchainHeight, err := h.mainchainHeight(ctx)
	if err != nil {
		return nil, err
	}
	out := make([]*pb.Swap, 0, len(swaps))
	for _, swap := range swaps {
		converted, err := h.swapProto(ctx, swap, uint32(sidechainHeight))
		if err != nil {
			return nil, fmt.Errorf("swap %s: %w", swap.ID, err)
		}
		out = append(out, converted)
	}
	return &pb.ListSwapsResponse{
		Swaps:           out,
		SidechainHeight: uint32(sidechainHeight),
		MainchainHeight: mainchainHeight,
	}, nil
}

func (h *Handler) swapProto(ctx context.Context, swap nodeSwap, tip uint32) (*pb.Swap, error) {
	state, err := swap.State.proto()
	if err != nil {
		return nil, err
	}
	// The node cancels an expired swap only when the next block connects.
	if state == pb.SwapState_SWAP_STATE_PENDING && swap.ExpiresAtHeight != nil && tip >= *swap.ExpiresAtHeight {
		state = pb.SwapState_SWAP_STATE_CANCELLED
	}
	out := &pb.Swap{
		Id:                    swap.ID.String(),
		State:                 state,
		L1RecipientAddress:    swap.L1RecipientAddress,
		L1AmountSats:          swap.L1Amount,
		L2AmountSats:          swap.L2Amount,
		RequiredConfirmations: swap.RequiredConfirmations,
		CreatorAddress:        deref(swap.L2CreatorAddress),
		RecipientAddress:      deref(swap.L2Recipient),
		CreatedAtHeight:       swap.CreatedAtHeight,
		ExpiresAtHeight:       deref(swap.ExpiresAtHeight),
	}
	if state == pb.SwapState_SWAP_STATE_PENDING && swap.L2Recipient == nil {
		reservation, err := h.reservation(ctx, swap)
		if err != nil {
			return nil, err
		}
		out.Reservation = reservation
	}
	txid, err := swap.L1Txid.hex()
	if err != nil {
		return nil, err
	}
	if txid != "" {
		confirmations, err := h.l1Confirmations(ctx, txid)
		if err != nil {
			return nil, err
		}
		out.Payment = &pb.SwapPayment{
			Txid:           txid,
			ClaimerAddress: deref(swap.L2ClaimerAddress),
			Confirmations:  confirmations,
		}
	}
	return out, nil
}

func (h *Handler) reservation(ctx context.Context, swap nodeSwap) (*pb.SwapReservation, error) {
	var reservation *nodeReservation
	if err := h.proxy.Client.Call(ctx, "get_swap_reservation", []any{swap.ID}, &reservation); err != nil {
		return nil, err
	}
	if reservation == nil {
		return nil, nil
	}
	blocks, err := swap.ParentChain.acceptExpirationBlocks()
	if err != nil {
		return nil, err
	}
	return &pb.SwapReservation{
		ClaimerAddress:   reservation.Claimer,
		AcceptedAtHeight: reservation.AcceptedAtHeight,
		ExpiresAtHeight:  reservation.AcceptedAtHeight + blocks,
	}, nil
}

func (h *Handler) mainchainHeight(ctx context.Context) (uint32, error) {
	raw, err := h.mainchain.CallCore(ctx, "getblockcount")
	if err != nil {
		return 0, err
	}
	var height uint32
	if err := json.Unmarshal(raw, &height); err != nil {
		return 0, fmt.Errorf("decode getblockcount: %w", err)
	}
	return height, nil
}

func (h *Handler) l1Confirmations(ctx context.Context, txid string) (uint32, error) {
	raw, err := h.mainchain.CallCore(ctx, "getrawtransaction", txid, true)
	// A replaced or evicted payment is gone from Core: it has no confirmations.
	if err != nil && strings.Contains(err.Error(), "RPC error -5") {
		return 0, nil
	}
	if err != nil {
		return 0, err
	}
	var tx struct {
		Confirmations uint32 `json:"confirmations"`
	}
	if err := json.Unmarshal(raw, &tx); err != nil {
		return 0, fmt.Errorf("decode getrawtransaction: %w", err)
	}
	return tx.Confirmations, nil
}

func (h *Handler) CreateSwap(ctx context.Context, req *pb.CreateSwapRequest) (*pb.CreateSwapResponse, error) {
	chain, err := parentChainFor(h.network())
	if err != nil {
		return nil, err
	}
	var confirmations any
	if req.RequiredConfirmations > 0 {
		confirmations = req.RequiredConfirmations
	}
	params := []any{chain, req.L1RecipientAddress, req.L1AmountSats, nil, req.L2AmountSats, confirmations, req.FeeSats}
	var result []json.RawMessage
	if err := h.proxy.Client.Call(ctx, "create_swap", params, &result); err != nil {
		return nil, err
	}
	if len(result) != 2 {
		return nil, fmt.Errorf("decode create_swap: %d values, want 2", len(result))
	}
	var id swapID
	if err := json.Unmarshal(result[0], &id); err != nil {
		return nil, fmt.Errorf("decode create_swap swap id: %w", err)
	}
	var txid string
	if err := json.Unmarshal(result[1], &txid); err != nil {
		return nil, fmt.Errorf("decode create_swap txid: %w", err)
	}
	return &pb.CreateSwapResponse{SwapId: id.String(), Txid: txid}, nil
}

// AcceptSwap lets the node pick the claimer: a SwapAccept must spend a coin
// of its claimer, so the node takes the address of the coin it spends.
func (h *Handler) AcceptSwap(ctx context.Context, req *pb.AcceptSwapRequest) (*pb.AcceptSwapResponse, error) {
	id, err := parseSwapID(req.SwapId)
	if err != nil {
		return nil, err
	}
	var txid string
	if err := h.proxy.Client.Call(ctx, "accept_swap", []any{id, nil, req.FeeSats}, &txid); err != nil {
		return nil, err
	}
	var tx *struct {
		Tx struct {
			Data struct {
				SwapAccept *struct {
					L2ClaimerAddress string `json:"l2_claimer_address"`
				} `json:"SwapAccept"`
			} `json:"data"`
		} `json:"tx"`
	}
	if err := h.proxy.Client.Call(ctx, "get_transaction", []any{txid}, &tx); err != nil {
		return nil, fmt.Errorf("read accept transaction %s: %w", txid, err)
	}
	if tx == nil || tx.Tx.Data.SwapAccept == nil {
		return nil, fmt.Errorf("read accept transaction %s: node has no swap accept", txid)
	}
	return &pb.AcceptSwapResponse{Txid: txid, ClaimerAddress: tx.Tx.Data.SwapAccept.L2ClaimerAddress}, nil
}

func (h *Handler) GetSwapPaymentCommitment(ctx context.Context, req *pb.GetSwapPaymentCommitmentRequest) (*pb.GetSwapPaymentCommitmentResponse, error) {
	id, err := parseSwapID(req.SwapId)
	if err != nil {
		return nil, err
	}
	var commitment string
	if err := h.proxy.Client.Call(ctx, "l1_payment_commitment", []any{id, req.ClaimerAddress}, &commitment); err != nil {
		return nil, err
	}
	return &pb.GetSwapPaymentCommitmentResponse{OpReturnHex: commitment}, nil
}

func (h *Handler) SetSwapPayment(ctx context.Context, req *pb.SetSwapPaymentRequest) (*pb.SetSwapPaymentResponse, error) {
	id, err := parseSwapID(req.SwapId)
	if err != nil {
		return nil, err
	}
	params := []any{id, req.L1Txid, 0, optionalAddress(req.ClaimerAddress)}
	if err := h.proxy.Client.Call(ctx, "update_swap_l1_txid", params, nil); err != nil {
		return nil, err
	}
	return &pb.SetSwapPaymentResponse{}, nil
}

func (h *Handler) ClaimSwap(ctx context.Context, req *pb.ClaimSwapRequest) (*pb.ClaimSwapResponse, error) {
	id, err := parseSwapID(req.SwapId)
	if err != nil {
		return nil, err
	}
	proof, err := h.l1PaymentProof(ctx, req.L1Txid)
	if err != nil {
		return nil, err
	}
	var txid string
	params := []any{id, optionalAddress(req.ClaimerAddress), proof}
	if err := h.proxy.Client.Call(ctx, "claim_swap", params, &txid); err != nil {
		return nil, err
	}
	return &pb.ClaimSwapResponse{Txid: txid}, nil
}

// l1PaymentProof is the hex of a borsh L1PaymentProof.
func (h *Handler) l1PaymentProof(ctx context.Context, txid string) (string, error) {
	merkleBlock, err := h.coreHex(ctx, "gettxoutproof", []string{txid})
	if err != nil {
		return "", err
	}
	rawTx, err := h.coreHex(ctx, "getrawtransaction", txid, false)
	if err != nil {
		return "", err
	}
	return hex.EncodeToString(borshPaymentProof(merkleBlock, rawTx)), nil
}

func borshPaymentProof(merkleBlock, rawTx []byte) []byte {
	out := make([]byte, 0, 1+4+len(merkleBlock)+4+len(rawTx))
	out = append(out, 0)
	out = binary.LittleEndian.AppendUint32(out, uint32(len(merkleBlock)))
	out = append(out, merkleBlock...)
	out = binary.LittleEndian.AppendUint32(out, uint32(len(rawTx)))
	return append(out, rawTx...)
}

func (h *Handler) coreHex(ctx context.Context, method string, params ...any) ([]byte, error) {
	raw, err := h.mainchain.CallCore(ctx, method, params...)
	if err != nil {
		return nil, err
	}
	var text string
	if err := json.Unmarshal(raw, &text); err != nil {
		return nil, fmt.Errorf("decode %s: %w", method, err)
	}
	decoded, err := hex.DecodeString(text)
	if err != nil {
		return nil, fmt.Errorf("decode %s hex: %w", method, err)
	}
	return decoded, nil
}

func (h *Handler) CancelSwap(ctx context.Context, req *pb.CancelSwapRequest) (*pb.CancelSwapResponse, error) {
	id, err := parseSwapID(req.SwapId)
	if err != nil {
		return nil, err
	}
	var txid *string
	if err := h.proxy.Client.Call(ctx, "cancel_swap", []any{id}, &txid); err != nil {
		return nil, err
	}
	return &pb.CancelSwapResponse{Txid: deref(txid)}, nil
}
