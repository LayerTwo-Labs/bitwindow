package wallet

import (
	"os"
	"path/filepath"
	"testing"

	"github.com/stretchr/testify/require"
)

const (
	keyToolWords12 = "risk scheme quiz bulk brother vivid agree chimney tattoo uniform mass elbow"
	keyToolWords24 = "risk scheme quiz bulk brother vivid agree chimney tattoo uniform mass electric " +
		"ability radio mixture seed kind toss aerobic yard busy abandon find prepare"
)

func TestRestoredWordsReplaceAndGiveBackTheOwnOnes(t *testing.T) {
	svc := newTestService(t)
	w, err := svc.GenerateWallet("A", "", "", []SidechainSlot{{Slot: 3, Name: "BitNames II"}, {Slot: 9, Name: "Thunder"}})
	require.NoError(t, err)
	own := svc.GetSidechainMnemonic(3)
	thunder := svc.GetSidechainMnemonic(9)
	words := func(key string) string {
		path, err := svc.WriteSidechainStarterFor(key, 3)
		require.NoError(t, err)
		raw, err := os.ReadFile(path)
		require.NoError(t, err)
		return string(raw)
	}
	require.Equal(t, w.ID, svc.SidechainWalletKey(3))

	require.NoError(t, svc.RestoreSidechainWallet(3, "BitNames II", "  Risk scheme quiz bulk brother vivid\nagree chimney tattoo uniform mass elbow "))
	key12 := svc.SidechainWalletKey(3)
	require.NotEqual(t, w.ID, key12)
	require.Equal(t, w.ID, WalletIDOfKey(key12))
	require.Equal(t, keyToolWords12, words(key12))
	require.Equal(t, own, words(w.ID), "the own words stay")
	require.ErrorIs(t, svc.RestoreSidechainWallet(3, "BitNames II", keyToolWords12), ErrAlreadyLoaded)

	require.NoError(t, svc.RestoreSidechainWallet(3, "BitNames II", keyToolWords24))
	key24 := svc.SidechainWalletKey(3)
	require.NotEqual(t, key12, key24)
	require.Equal(t, keyToolWords24, words(key24))
	_, err = svc.WriteSidechainStarterFor(key12, 3)
	require.ErrorContains(t, err, "changed during the start")

	// A new process reads the same from disk.
	again := NewService(svc.bitwindowDir, svc.log)
	require.NoError(t, again.Init())
	t.Cleanup(again.Close)
	require.Equal(t, key24, again.SidechainWalletKey(3))

	require.Equal(t, w.ID, svc.SidechainWalletKey(9), "other sidechains keep their wallet")
	require.Equal(t, thunder, svc.GetSidechainMnemonic(9))

	require.NoError(t, svc.ResetSidechainWallet(3, "BitNames II"))
	require.Equal(t, w.ID, svc.SidechainWalletKey(3))
	require.Equal(t, own, svc.GetSidechainMnemonic(3))
	require.ErrorIs(t, svc.ResetSidechainWallet(3, "BitNames II"), ErrAlreadyLoaded)

	require.Error(t, svc.RestoreSidechainWallet(3, "BitNames II", "risk risk risk"))
	require.Equal(t, w.ID, svc.SidechainWalletKey(3))
	require.NoError(t, svc.RestoreSidechainWallet(3, "BitNames II", keyToolWords12))
	require.NoError(t, svc.RestoreSidechainWallet(3, "BitNames II", own), "the own words are no restore")
	require.Equal(t, w.ID, svc.SidechainWalletKey(3))

	backups, err := filepath.Glob(filepath.Join(svc.bitwindowDir, "wallet_backups", "*"))
	require.NoError(t, err)
	require.NotEmpty(t, backups)
}

func TestABackupWithRestoredWordsIsNotTheSameWallet(t *testing.T) {
	svc := newTestService(t)
	w, err := svc.GenerateWallet("A", "", "", []SidechainSlot{{Slot: 3, Name: "BitNames II"}})
	require.NoError(t, err)
	backup := cloneWallets([]WalletData{*w})[0]
	require.True(t, takesOver(w, &backup))
	backup.Sidechains[0].RestoredMnemonic = keyToolWords12
	require.False(t, takesOver(w, &backup))
}
