package truthcoin

import (
	"context"
	"encoding/json"
	"fmt"

	pb "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/truthcoin/v1"
)

func jsonField(name, text string) (json.RawMessage, error) {
	if !json.Valid([]byte(text)) {
		return nil, fmt.Errorf("%s is no JSON", name)
	}
	return json.RawMessage(text), nil
}

func (h *Handler) ChannelListMine(ctx context.Context, req *pb.ChannelListMineRequest) (*pb.ChannelListMineResponse, error) {
	raw, err := h.proxy.Client.CallRaw(ctx, "channel_list_mine", nil)
	if err != nil {
		return nil, err
	}
	return &pb.ChannelListMineResponse{ResultJson: string(raw)}, nil
}

func (h *Handler) ChannelOpen(ctx context.Context, req *pb.ChannelOpenRequest) (*pb.ChannelOpenResponse, error) {
	opening, err := jsonField("opening", req.OpeningJson)
	if err != nil {
		return nil, err
	}
	request := map[string]any{
		"market_id": req.MarketId,
		"parties":   req.Parties,
		"opening":   opening,
		"window":    req.Window,
		"fee_rate":  req.FeeRate,
	}
	raw, err := h.proxy.Client.CallRaw(ctx, "channel_open", []any{request})
	if err != nil {
		return nil, err
	}
	return &pb.ChannelOpenResponse{ResultJson: string(raw)}, nil
}

func (h *Handler) ChannelSignActor(ctx context.Context, req *pb.ChannelSignActorRequest) (*pb.ChannelSignActorResponse, error) {
	transaction, err := jsonField("transaction", req.TransactionJson)
	if err != nil {
		return nil, err
	}
	balance, err := jsonField("balance", req.BalanceJson)
	if err != nil {
		return nil, err
	}
	raw, err := h.proxy.Client.CallRaw(ctx, "channel_sign_actor", []any{transaction, req.Party, balance})
	if err != nil {
		return nil, err
	}
	return &pb.ChannelSignActorResponse{ProofJson: string(raw)}, nil
}

func (h *Handler) ChannelSendOpen(ctx context.Context, req *pb.ChannelSendOpenRequest) (*pb.ChannelSendOpenResponse, error) {
	proof, err := jsonField("proof", req.ProofJson)
	if err != nil {
		return nil, err
	}
	var txid string
	if err := h.proxy.Client.Call(ctx, "channel_send_open", []any{req.ChannelId, proof}, &txid); err != nil {
		return nil, err
	}
	return &pb.ChannelSendOpenResponse{Txid: txid}, nil
}

func (h *Handler) ChannelForget(ctx context.Context, req *pb.ChannelForgetRequest) (*pb.ChannelForgetResponse, error) {
	if _, err := h.proxy.Client.CallRaw(ctx, "channel_forget", []any{req.ChannelId}); err != nil {
		return nil, err
	}
	return &pb.ChannelForgetResponse{}, nil
}

func (h *Handler) ChannelExport(ctx context.Context, req *pb.ChannelExportRequest) (*pb.ChannelExportResponse, error) {
	raw, err := h.proxy.Client.CallRaw(ctx, "channel_export", nil)
	if err != nil {
		return nil, err
	}
	return &pb.ChannelExportResponse{RecordsJson: string(raw)}, nil
}

func (h *Handler) ChannelImport(ctx context.Context, req *pb.ChannelImportRequest) (*pb.ChannelImportResponse, error) {
	records, err := jsonField("records", req.RecordsJson)
	if err != nil {
		return nil, err
	}
	var imported int64
	if err := h.proxy.Client.Call(ctx, "channel_import", []any{records}, &imported); err != nil {
		return nil, err
	}
	return &pb.ChannelImportResponse{Imported: imported}, nil
}

func (h *Handler) ChannelPropose(ctx context.Context, req *pb.ChannelProposeRequest) (*pb.ChannelProposeResponse, error) {
	trade, err := jsonField("trade", req.TradeJson)
	if err != nil {
		return nil, err
	}
	raw, err := h.proxy.Client.CallRaw(ctx, "channel_propose", []any{req.ChannelId, req.Party, trade})
	if err != nil {
		return nil, err
	}
	return &pb.ChannelProposeResponse{ResultJson: string(raw)}, nil
}

func (h *Handler) ChannelSign(ctx context.Context, req *pb.ChannelSignRequest) (*pb.ChannelSignResponse, error) {
	state, err := jsonField("state", req.StateJson)
	if err != nil {
		return nil, err
	}
	raw, err := h.proxy.Client.CallRaw(ctx, "channel_sign", []any{state, req.Signer})
	if err != nil {
		return nil, err
	}
	return &pb.ChannelSignResponse{SignedJson: string(raw)}, nil
}

func (h *Handler) ChannelStore(ctx context.Context, req *pb.ChannelStoreRequest) (*pb.ChannelStoreResponse, error) {
	signed, err := jsonField("signed state", req.SignedStateJson)
	if err != nil {
		return nil, err
	}
	var guilty bool
	if err := h.proxy.Client.Call(ctx, "channel_store", []any{signed}, &guilty); err != nil {
		return nil, err
	}
	return &pb.ChannelStoreResponse{Guilty: guilty}, nil
}

func (h *Handler) ChannelClose(ctx context.Context, req *pb.ChannelCloseRequest) (*pb.ChannelCloseResponse, error) {
	var state json.RawMessage
	if req.StateJson != nil {
		parsed, err := jsonField("state", *req.StateJson)
		if err != nil {
			return nil, err
		}
		state = parsed
	}
	request := map[string]any{
		"channel_id": req.ChannelId,
		"closer":     req.Closer,
		"state":      state,
		"accept":     req.Accept,
		"fee_rate":   req.FeeRate,
	}
	var txid string
	if err := h.proxy.Client.Call(ctx, "channel_close", []any{request}, &txid); err != nil {
		return nil, err
	}
	return &pb.ChannelCloseResponse{Txid: txid}, nil
}
