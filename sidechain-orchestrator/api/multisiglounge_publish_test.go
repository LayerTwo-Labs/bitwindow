package api

import (
	"context"
	"testing"

	"github.com/btcsuite/btcd/chaincfg"
	"github.com/rs/zerolog"
	"github.com/stretchr/testify/require"

	pb "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/multisiglounge/v1"
	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/wallet"
)

// publishBackend shows one receive address and issues fresh ones after it.
type publishBackend struct {
	wallet.Backend
	sends []wallet.SendRequest
}

func (b *publishBackend) NextReceiveAddress(context.Context, string, wallet.ScriptKind) (wallet.DerivedAddress, error) {
	return wallet.DerivedAddress{Address: "shown-receive-address"}, nil
}

func (b *publishBackend) IssueReceiveAddress(context.Context, string, wallet.ScriptKind) (wallet.DerivedAddress, error) {
	return wallet.DerivedAddress{Address: "fresh-address"}, nil
}

func (b *publishBackend) Send(_ context.Context, _ string, req wallet.SendRequest) (string, error) {
	b.sends = append(b.sends, req)
	return "publish-txid", nil
}

func TestPublishGroupPaysAFreshAddress(t *testing.T) {
	h, walletID, group := newGroupImportHandler(t, "m/48'/1'/0'/2'")
	backend := &publishBackend{}
	h.SetEngine(wallet.NewWalletEngine(h.svc, backend, wallet.StaticParams(&chaincfg.SigNetParams), zerolog.Nop()))

	resp, err := h.PublishGroup(t.Context(), &pb.PublishGroupRequest{
		WalletId: walletID,
		Group:    groupDataToProto(group),
	})
	require.NoError(t, err)
	require.Equal(t, "publish-txid", resp.Txid)

	require.Len(t, backend.sends, 1)
	require.Equal(t, map[string]int64{"fresh-address": multisigGroupFundingSats}, backend.sends[0].DestinationsSats,
		"the group funding must not pay the receive address the user shows")
}
