package api

import (
	"context"
	"fmt"
	"testing"
	"time"

	"connectrpc.com/connect/v2"
	"github.com/btcsuite/btcd/chaincfg"
	"github.com/rs/zerolog"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	pb "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/walletmanager/v1"
	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/wallet"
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
		require.NoError(t, h.svc.DeleteWallet(resp.WalletId))
	}
}

func TestGenerateWalletRefusesASeedThatIsAWalletAlready(t *testing.T) {
	h, _, _, _, _ := newRoutedHandler(t)
	before := len(h.svc.ListWallets())
	mnemonic := "abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about"
	_, err := h.GenerateWallet(context.Background(), &pb.GenerateWalletRequest{Name: "First", CustomMnemonic: mnemonic})
	require.NoError(t, err)

	_, err = h.GenerateWallet(context.Background(), &pb.GenerateWalletRequest{Name: "Second", CustomMnemonic: mnemonic})
	require.Error(t, err)
	assert.Equal(t, connect.CodeAlreadyExists, connect.CodeOf(err))
	assert.Equal(t, `wallet "First" has these keys already`, err.(*connect.Error).Message())
	assert.Len(t, h.svc.ListWallets(), before+1)
}

func newRegtestHandler(t *testing.T) *WalletHandler {
	t.Helper()
	log := zerolog.New(zerolog.NewTestWriter(t))
	svc := wallet.NewService(t.TempDir(), log)
	require.NoError(t, svc.Init())
	t.Cleanup(func() { svc.Close() })
	router := wallet.NewBackendRouter(svc, &recordingProvider{}, &recordingProvider{})
	h := NewWalletHandler(svc)
	h.SetEngine(wallet.NewWalletEngine(svc, router, wallet.StaticParams(&chaincfg.RegressionNetParams), log))
	return h
}

func createMultisigFrom(t *testing.T, h *WalletHandler, mnemonics ...string) *pb.CreateMultisigWalletResponse {
	t.Helper()
	cosigners := make([]*pb.MultisigCosignerInput, len(mnemonics))
	for i, m := range mnemonics {
		cosigners[i] = &pb.MultisigCosignerInput{Mnemonic: m, OriginPath: fmt.Sprintf("48h/1h/%dh/2h", i)}
	}
	resp, err := h.CreateMultisigWallet(context.Background(), &pb.CreateMultisigWalletRequest{
		Name:       "Multisig",
		M:          2,
		N:          uint32(len(mnemonics)),
		ScriptType: "wsh",
		WalletType: pb.WalletType_WALLET_TYPE_BITCOIN_CORE,
		Cosigners:  cosigners,
	})
	require.NoError(t, err)
	return resp
}

func TestMultisigOfMintedSeedsScansFromTheOldestMint(t *testing.T) {
	h := newRegtestHandler(t)

	before := time.Now()
	first, err := h.PreviewWalletFromEntropy(context.Background(), &pb.PreviewWalletFromEntropyRequest{})
	require.NoError(t, err)
	time.Sleep(20 * time.Millisecond)
	second, err := h.PreviewWalletFromEntropy(context.Background(), &pb.PreviewWalletFromEntropyRequest{})
	require.NoError(t, err)
	time.Sleep(20 * time.Millisecond)

	w := h.svc.GetWalletByID(createMultisigFrom(t, h, first.Mnemonic, second.Mnemonic).WalletId)
	assert.False(t, w.Imported)
	assert.False(t, w.CreatedAt.Before(before))
	assert.True(t, w.CreatedAt.Before(time.Now().Add(-30*time.Millisecond)))
}

func TestMultisigWithAKeyOfUnknownAgeIsImported(t *testing.T) {
	h := newRegtestHandler(t)

	minted, err := h.PreviewWalletFromEntropy(context.Background(), &pb.PreviewWalletFromEntropyRequest{})
	require.NoError(t, err)
	restored := "abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about"

	w := h.svc.GetWalletByID(createMultisigFrom(t, h, minted.Mnemonic, restored).WalletId)
	assert.True(t, w.Imported)
}

func TestCreateMultisigReturnsTheWatchExport(t *testing.T) {
	h := newRegtestHandler(t)

	minted, err := h.PreviewWalletFromEntropy(context.Background(), &pb.PreviewWalletFromEntropyRequest{})
	require.NoError(t, err)
	pasted, err := wallet.DeriveKeystore(context.Background(), wallet.KeystoreSource{
		Mnemonic: "abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about",
	}, "wsh", true, 1, "", &chaincfg.RegressionNetParams)
	require.NoError(t, err)

	resp, err := h.CreateMultisigWallet(context.Background(), &pb.CreateMultisigWalletRequest{
		Name:       "Multisig",
		M:          2,
		N:          2,
		ScriptType: "wsh",
		WalletType: pb.WalletType_WALLET_TYPE_BITCOIN_CORE,
		Cosigners: []*pb.MultisigCosignerInput{
			{Mnemonic: minted.Mnemonic, OriginPath: "48h/1h/0h/2h"},
			{Xpub: pasted.Xpub, Fingerprint: pasted.Fingerprint, OriginPath: pasted.OriginPath},
		},
	})
	require.NoError(t, err)
	assert.Equal(t, int64(0), resp.RescanFrom, "a key of unknown age can hold coins of any age")
	assert.Contains(t, resp.ReceiveDescriptor, "[73c5da0a/48h/1h/1h/2h]tpub")
	assert.Contains(t, resp.ReceiveDescriptor, "/0/*")
	assert.Contains(t, resp.ChangeDescriptor, "/1/*")
	assert.NotContains(t, resp.ReceiveDescriptor+resp.ChangeDescriptor, "prv")
	_, err = wallet.ParseDescriptor(resp.ReceiveDescriptor)
	require.NoError(t, err)
}

func TestCreateMultisigOfMintedSeedsRescansFromTheMint(t *testing.T) {
	h := newRegtestHandler(t)

	first, err := h.PreviewWalletFromEntropy(context.Background(), &pb.PreviewWalletFromEntropyRequest{})
	require.NoError(t, err)
	second, err := h.PreviewWalletFromEntropy(context.Background(), &pb.PreviewWalletFromEntropyRequest{})
	require.NoError(t, err)

	resp := createMultisigFrom(t, h, first.Mnemonic, second.Mnemonic)
	assert.Equal(t, h.svc.GetWalletByID(resp.WalletId).CreatedAt.Unix(), resp.RescanFrom)
	assert.NotZero(t, resp.RescanFrom)
}
