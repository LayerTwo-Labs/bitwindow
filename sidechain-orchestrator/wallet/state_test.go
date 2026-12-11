package wallet

import (
	"encoding/json"
	"os"
	"testing"

	"github.com/rs/zerolog"
	"github.com/stretchr/testify/require"
)

// readOnlyWalletDir makes every later wallet.json write fail.
func readOnlyWalletDir(t *testing.T, dir string) {
	t.Helper()
	if os.Geteuid() == 0 {
		t.Skip("root writes to a read-only directory")
	}
	require.NoError(t, os.Chmod(dir, 0o500))
	t.Cleanup(func() { _ = os.Chmod(dir, 0o700) })
}

func TestFailedSaveKeepsTheSavedWalletState(t *testing.T) {
	dir := t.TempDir()
	svc := NewService(dir, zerolog.Nop())
	require.NoError(t, svc.Init())
	t.Cleanup(svc.Close)

	first, err := svc.GenerateWallet("First", "", "", nil)
	require.NoError(t, err)
	second, err := svc.GenerateWallet("Second", "", "", nil)
	require.NoError(t, err)
	readOnlyWalletDir(t, dir)

	_, err = svc.GenerateWallet("Ghost", "", "", nil)
	require.Error(t, err)
	require.Equal(t, []string{"First", "Second"}, walletNames(svc), "a wallet that never reached the disk is gone after a restart")
	require.Equal(t, second.ID, svc.ActiveWalletID())

	err = svc.CreateWatchOnlyWallet("Ghost watch",
		"xpub6CUGRUonZSQ4TWtTMmzXdrXDtypWKiKrhko4egpiMZbpiaQL2jkwSB1icqYh2cfDfVxdx4df189oLKnC5fSwqPfgyP3hooxujYzAu3fDVmz",
		`{"background_svg":""}`)
	require.ErrorContains(t, err, "save descriptor wallet")
	require.Equal(t, []string{"First", "Second"}, walletNames(svc))
	require.Equal(t, second.ID, svc.ActiveWalletID())

	require.Error(t, svc.SwitchWallet(first.ID))
	require.Equal(t, second.ID, svc.ActiveWalletID(), "the backend must serve the wallet the app still shows")

	require.Error(t, svc.UpdateWalletMetadata(first.ID, "Renamed", json.RawMessage(`{"background_svg":"x"}`)))
	require.Equal(t, []string{"First", "Second"}, walletNames(svc))
	require.Nil(t, svc.GetWalletByID(first.ID).Gradient)

	require.Error(t, svc.DeleteWallet(first.ID))
	require.Equal(t, []string{"First", "Second"}, walletNames(svc))

	require.Error(t, svc.MarkBip47NotificationImported(first.ID, "regtest"))
	require.Empty(t, svc.GetWalletByID(first.ID).Bip47NotificationImported)
}

func TestLockWalletNeedsEncryption(t *testing.T) {
	svc := newTestService(t)
	w, err := svc.GenerateWallet("Plain", "", "", nil)
	require.NoError(t, err)

	require.ErrorIs(t, svc.LockWallet(), ErrNotEncrypted)
	require.Equal(t, StateUnlocked, svc.State(), "no password can load the wallets of an unencrypted file again")
	require.Equal(t, w.ID, svc.ActiveWalletID())
	require.Len(t, svc.GetAllWallets(), 1)
}

func TestLockedWalletRefusesSwitchAndRename(t *testing.T) {
	svc := newTestService(t)
	w, err := svc.GenerateWallet("Enc", "", "", nil)
	require.NoError(t, err)
	require.NoError(t, svc.EncryptWallet("pw"))
	require.NoError(t, svc.LockWallet())

	require.ErrorIs(t, svc.SwitchWallet(w.ID), ErrLocked)
	require.ErrorIs(t, svc.UpdateWalletMetadata(w.ID, "New", nil), ErrLocked)
}

func TestCloneWalletsCopiesNestedData(t *testing.T) {
	orig := []WalletData{{
		Sidechains:                []SidechainWallet{{Slot: 9, Mnemonic: "a"}},
		Gradient:                  json.RawMessage(`{"a":1}`),
		Bip47NotificationImported: map[string]bool{"regtest": true},
		Multisig:                  &MultisigWalletData{M: 1, N: 1, Cosigners: []MultisigCosigner{{Xpub: "x"}}},
	}}
	clone := cloneWallets(orig)
	orig[0].Sidechains[0].Mnemonic = "b"
	orig[0].Gradient[2] = 'b'
	orig[0].Bip47NotificationImported["signet"] = true
	orig[0].Multisig.Cosigners[0].Xpub = "y"

	require.Equal(t, "a", clone[0].Sidechains[0].Mnemonic)
	require.JSONEq(t, `{"a":1}`, string(clone[0].Gradient))
	require.Len(t, clone[0].Bip47NotificationImported, 1)
	require.Equal(t, "x", clone[0].Multisig.Cosigners[0].Xpub)
	require.Nil(t, cloneWallets([]WalletData{{}})[0].Gradient)
}
