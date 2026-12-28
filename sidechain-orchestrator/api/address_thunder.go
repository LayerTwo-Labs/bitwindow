package api

import (
	"context"
	"encoding/json"
	"fmt"

	"connectrpc.com/connect/v2"

	pb "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/orchestrator/v1"
	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/rpc"
	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/sidechain/thunder"
)

// maxThunderTxBytes is the largest Thunder transaction JSON a call takes.
const maxThunderTxBytes = 1 << 20

// ThunderNode is the Thunder node RPC that AddressHandler forwards to.
type ThunderNode interface {
	CallRaw(ctx context.Context, method string, params any) (json.RawMessage, error)
}

// ImmatureDeposits gives each deposit outpoint, as "txid:vout", that the
// sidechain does not let a wallet spend yet.
type ImmatureDeposits interface {
	Immature(ctx context.Context) (map[string]bool, error)
}

// SetThunder sets the Thunder node and its deposit maturity for the Thunder
// calls. Call it before the handler serves.
func (h *AddressHandler) SetThunder(node ThunderNode, deposits ImmatureDeposits) {
	h.thunder = node
	h.thunderDeposits = deposits
}

func (h *AddressHandler) thunderCall(ctx context.Context, method string, params any) (json.RawMessage, error) {
	if h.thunder == nil {
		return nil, connect.NewError(connect.CodeUnavailable, "thunder is not configured")
	}
	raw, err := h.thunder.CallRaw(ctx, method, params)
	if err == nil {
		return raw, nil
	}
	if _, rejected := rpc.ErrorCode(err); rejected {
		return nil, connect.Errorf(connect.CodeUnknown, "thunder %s: %v", method, err).WithCause(err)
	}
	return nil, connect.Errorf(connect.CodeUnavailable, "thunder %s: %v", method, err).WithCause(err)
}

func (h *AddressHandler) ListThunderUtxos(ctx context.Context, req *pb.ListThunderUtxosRequest) (*pb.ListThunderUtxosResponse, error) {
	addresses := req.GetAddresses()
	if len(addresses) == 0 {
		return nil, connect.NewError(connect.CodeInvalidArgument, "no addresses")
	}
	if len(addresses) > maxAddressesPerCall {
		return nil, connect.Errorf(connect.CodeInvalidArgument, "%d addresses, the limit is %d", len(addresses), maxAddressesPerCall)
	}
	unique := make([]string, 0, len(addresses))
	seen := make(map[string]bool, len(addresses))
	for _, address := range addresses {
		if address == "" {
			return nil, connect.NewError(connect.CodeInvalidArgument, "empty address")
		}
		if !seen[address] {
			seen[address] = true
			unique = append(unique, address)
		}
	}

	raw, err := h.thunderCall(ctx, "get_utxos", []any{unique})
	if err != nil {
		return nil, err
	}
	utxos, err := thunder.ParseUtxos(raw)
	if err != nil {
		return nil, connect.Errorf(connect.CodeInternal, "%v", err).WithCause(err)
	}
	var immature map[string]bool
	out := &pb.ListThunderUtxosResponse{Utxos: make([]*pb.ThunderUtxo, len(utxos))}
	for i, u := range utxos {
		if u.Kind == "Deposit" && immature == nil {
			if immature, err = h.thunderDeposits.Immature(ctx); err != nil {
				return nil, connect.Errorf(connect.CodeUnavailable, "read deposit maturity: %v", err).WithCause(err)
			}
		}
		out.Utxos[i] = &pb.ThunderUtxo{
			Immature:     u.Kind == "Deposit" && immature[fmt.Sprintf("%s:%d", u.Txid, u.Vout)],
			Json:         string(u.JSON),
			OutpointKind: u.Kind,
			Txid:         u.Txid,
			Vout:         u.Vout,
			ValueSats:    uint64(u.ValueSats),
			Address:      u.Address,
		}
	}
	return out, nil
}

func (h *AddressHandler) SubmitThunderTransaction(ctx context.Context, req *pb.SubmitThunderTransactionRequest) (*pb.SubmitThunderTransactionResponse, error) {
	tx := req.GetTransactionJson()
	if len(tx) > maxThunderTxBytes {
		return nil, connect.Errorf(connect.CodeInvalidArgument, "transaction is larger than %d bytes", maxThunderTxBytes)
	}
	var obj map[string]json.RawMessage
	if err := json.Unmarshal([]byte(tx), &obj); err != nil {
		return nil, connect.Errorf(connect.CodeInvalidArgument, "transaction is not a JSON object: %v", err)
	}

	raw, err := h.thunderCall(ctx, "submit_transaction", []any{json.RawMessage(tx)})
	if err != nil {
		return nil, err
	}
	var txid string
	if err := json.Unmarshal(raw, &txid); err != nil {
		return nil, connect.Errorf(connect.CodeInternal, "decode thunder txid %s: %v", raw, err).WithCause(err)
	}
	return &pb.SubmitThunderTransactionResponse{Txid: txid}, nil
}
