package api

import (
	"context"
	"errors"

	"connectrpc.com/connect/v2"
	"github.com/samber/lo"

	pb "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/walletmanager/v1"
	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/wallet"
)

func (h *WalletHandler) ExploreSeed(
	ctx context.Context,
	req *pb.ExploreSeedRequest,
) (*pb.ExploreSeedResponse, error) {
	if err := h.requireEngine(); err != nil {
		return nil, connect.NewError(connect.CodeFailedPrecondition, err.Error()).WithCause(err)
	}
	if req.WalletId != "" {
		return h.exploreWallet(ctx, req)
	}
	out, err := wallet.ExploreSeed(req.Mnemonic, req.Passphrase, req.BasePath, req.StartIndex, req.Count, h.engine.Network())
	if err != nil {
		return nil, connect.NewError(connect.CodeInvalidArgument, err.Error()).WithCause(err)
	}
	return exploredResponse(out), nil
}

func (h *WalletHandler) exploreWallet(ctx context.Context, req *pb.ExploreSeedRequest) (*pb.ExploreSeedResponse, error) {
	if req.Mnemonic != "" || req.Passphrase != "" {
		return nil, connect.Errorf(connect.CodeInvalidArgument, "give a wallet_id or a mnemonic, not both")
	}
	for _, w := range h.svc.GetAllWallets() {
		if w.ID != req.WalletId {
			continue
		}
		legacyTwin, err := h.svc.LegacyTwin(&w)
		if err != nil {
			return nil, connect.NewError(connect.CodeInternal, err.Error()).WithCause(err)
		}
		out, err := wallet.ExploreWallet(&w, legacyTwin, req.BasePath, req.StartIndex, req.Count, h.engine.Network())
		if errors.Is(err, wallet.ErrNoSingleSeed) {
			return nil, connect.NewError(connect.CodeFailedPrecondition, err.Error()).WithCause(err)
		}
		if err != nil {
			return nil, connect.NewError(connect.CodeInvalidArgument, err.Error()).WithCause(err)
		}
		resp := exploredResponse(out)
		resp.Mnemonic = w.Master.Mnemonic
		if out.WalletChain && len(resp.Keys) > 0 {
			resp.WalletTracksKeys = true
			if err := h.fillKeyUse(ctx, w.ID, resp.Keys); err != nil {
				resp.UseError = err.Error()
			}
		}
		return resp, nil
	}
	return nil, connect.Errorf(connect.CodeNotFound, "wallet %s not found", req.WalletId)
}

// fillKeyUse sets the use and the balance of each key that the wallet watches.
func (h *WalletHandler) fillKeyUse(ctx context.Context, walletID string, keys []*pb.ExploredKey) error {
	addresses := lo.Map(keys, func(k *pb.ExploredKey, _ int) string { return k.Address })
	uses, err := h.engine.Backend().KeyUse(ctx, walletID, addresses)
	if err != nil {
		return err
	}
	for _, k := range keys {
		use, ok := uses[k.Address]
		k.UseKnown = ok
		k.Used = use.Used
		k.BalanceSats = use.BalanceSats
	}
	return nil
}

func exploredResponse(out wallet.SeedExplorer) *pb.ExploreSeedResponse {
	keys := make([]*pb.ExploredKey, 0, len(out.Keys))
	for _, k := range out.Keys {
		keys = append(keys, &pb.ExploredKey{Path: k.Path, Address: k.Address, PublicKey: k.PublicKey, Wif: k.WIF})
	}
	return &pb.ExploreSeedResponse{
		SeedHex:          out.SeedHex,
		Xprv:             out.Xprv,
		Xpub:             out.Xpub,
		Bip47PaymentCode: out.PaymentCode,
		BasePath:         out.BasePath,
		WatchDescriptor:  out.WatchDescriptor,
		Keys:             keys,
	}
}

func (h *WalletHandler) GenerateMnemonic(
	ctx context.Context,
	_ *pb.GenerateMnemonicRequest,
) (*pb.GenerateMnemonicResponse, error) {
	mnemonic, err := wallet.GenerateMnemonic()
	if err != nil {
		return nil, rpcError(err)
	}
	return &pb.GenerateMnemonicResponse{Mnemonic: mnemonic}, nil
}

func (h *WalletHandler) ValidateMnemonic(
	ctx context.Context,
	req *pb.ValidateMnemonicRequest,
) (*pb.ValidateMnemonicResponse, error) {
	kind := pb.MnemonicKind_MNEMONIC_KIND_INVALID
	switch {
	case wallet.IsBIP39Mnemonic(req.Mnemonic):
		kind = pb.MnemonicKind_MNEMONIC_KIND_BIP39
	case wallet.IsElectrumSeed(req.Mnemonic):
		kind = pb.MnemonicKind_MNEMONIC_KIND_ELECTRUM
	}
	return &pb.ValidateMnemonicResponse{Kind: kind}, nil
}
