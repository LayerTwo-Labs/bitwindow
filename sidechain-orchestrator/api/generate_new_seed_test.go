package api

import (
	"context"
	"testing"
	"time"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	pb "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/walletmanager/v1"
)

func generateFrom(t *testing.T, h *WalletHandler, preview *pb.PreviewWalletFromEntropyRequest) bool {
	t.Helper()
	p, err := h.PreviewWalletFromEntropy(context.Background(), preview)
	require.NoError(t, err)
	resp, err := h.GenerateWallet(context.Background(), &pb.GenerateWalletRequest{
		Name:           "Generated",
		CustomMnemonic: p.Mnemonic,
	})
	require.NoError(t, err)
	return h.svc.GetWalletByID(resp.WalletId).Imported
}

func TestGenerateWalletFromMintedEntropyIsNotImported(t *testing.T) {
	h, _, _, _, _ := newRoutedHandler(t)

	minted, err := h.PreviewWalletFromEntropy(context.Background(), &pb.PreviewWalletFromEntropyRequest{})
	require.NoError(t, err)

	cases := []struct {
		name     string
		preview  *pb.PreviewWalletFromEntropyRequest
		imported bool
	}{
		{"minted words", &pb.PreviewWalletFromEntropyRequest{SourceText: minted.EntropyHex}, false},
		{"minted hex with mouse samples", &pb.PreviewWalletFromEntropyRequest{SourceText: minted.EntropyHex + "k3j"}, false},
		{"minted hex as 24 words", &pb.PreviewWalletFromEntropyRequest{SourceText: minted.EntropyHex + "k3j", WordCount: 24}, false},
		{"minted 24 words", &pb.PreviewWalletFromEntropyRequest{WordCount: 24}, false},
		{"own text", &pb.PreviewWalletFromEntropyRequest{SourceText: "my own dice rolls 6 1 4 2"}, true},
		{"minted hex cut short", &pb.PreviewWalletFromEntropyRequest{SourceText: minted.EntropyHex[1:]}, true},
		{"raw entropy", &pb.PreviewWalletFromEntropyRequest{Entropy: make([]byte, 16)}, true},
	}
	for _, c := range cases {
		t.Run(c.name, func(t *testing.T) {
			assert.Equal(t, c.imported, generateFrom(t, h, c.preview))
		})
	}
}

func TestGenerateWalletFromAPastedSeedIsImported(t *testing.T) {
	h, _, _, _, _ := newRoutedHandler(t)

	resp, err := h.GenerateWallet(context.Background(), &pb.GenerateWalletRequest{
		Name:           "Restored",
		CustomMnemonic: "abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about",
	})
	require.NoError(t, err)
	assert.True(t, h.svc.GetWalletByID(resp.WalletId).Imported)
}

func TestGenerateWalletFromMintedWordsScansFromTheMint(t *testing.T) {
	h, _, _, _, _ := newRoutedHandler(t)

	before := time.Now()
	p, err := h.PreviewWalletFromEntropy(context.Background(), &pb.PreviewWalletFromEntropyRequest{})
	require.NoError(t, err)
	minted := time.Now()
	time.Sleep(20 * time.Millisecond)
	for range 2 {
		resp, err := h.GenerateWallet(context.Background(), &pb.GenerateWalletRequest{Name: "Same", CustomMnemonic: p.Mnemonic})
		require.NoError(t, err)
		w := h.svc.GetWalletByID(resp.WalletId)
		assert.False(t, w.Imported)
		assert.False(t, w.CreatedAt.Before(before))
		assert.False(t, w.CreatedAt.After(minted))
	}
}
