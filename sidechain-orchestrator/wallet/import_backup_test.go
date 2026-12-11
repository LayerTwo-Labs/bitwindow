package wallet

import (
	"encoding/json"
	"os"
	"path/filepath"
	"testing"

	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/walletfile"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

// backupOf makes a service with one wallet and returns its wallet file, its
// encryption metadata (nil with no password) and the ID of the wallet.
func backupOf(t *testing.T, name, password string) (walletJSON, encryptionJSON []byte, id string) {
	t.Helper()
	svc := newTestService(t)
	w, err := svc.GenerateWallet(name, "", "", testSlots)
	require.NoError(t, err)
	if password != "" {
		require.NoError(t, svc.EncryptWallet(password))
		encryptionJSON, err = os.ReadFile(svc.metadataFilePath())
		require.NoError(t, err)
	}
	walletJSON, err = os.ReadFile(svc.walletFilePath())
	require.NoError(t, err)
	return walletJSON, encryptionJSON, w.ID
}

func walletNames(svc *Service) []string {
	var names []string
	for _, w := range svc.ListWallets() {
		names = append(names, w.Name)
	}
	return names
}

func TestImportWalletBackupKeepsTheWalletsOfTheInstall(t *testing.T) {
	backup, _, backupID := backupOf(t, "old", "")

	svc := newTestService(t)
	first, err := svc.GenerateWallet("first", "", "", testSlots)
	require.NoError(t, err)
	_, err = svc.GenerateWallet("second", "", "", testSlots)
	require.NoError(t, err)

	result, err := svc.ImportWalletBackup(backup, nil, "")
	require.NoError(t, err)

	assert.Equal(t, []string{backupID}, result.Added)
	assert.Equal(t, []string{"first", "second", "old"}, walletNames(svc))
	assert.Equal(t, backupID, svc.ActiveWalletID())
	assert.Equal(t, first.ID, svc.StarterWalletID())

	reloaded := NewService(svc.bitwindowDir, svc.log)
	require.NoError(t, reloaded.Init())
	t.Cleanup(reloaded.Close)
	assert.Equal(t, []string{"first", "second", "old"}, walletNames(reloaded))
}

func TestImportWalletBackupSkipsAWalletThatIsHere(t *testing.T) {
	svc := newTestService(t)
	_, err := svc.GenerateWallet("first", "", "", testSlots)
	require.NoError(t, err)
	own, err := os.ReadFile(svc.walletFilePath())
	require.NoError(t, err)

	result, err := svc.ImportWalletBackup(own, nil, "")

	require.NoError(t, err)
	assert.Empty(t, result.Added)
	assert.Empty(t, result.SameKeys)
	assert.Equal(t, []string{"first"}, walletNames(svc))
	after, err := os.ReadFile(svc.walletFilePath())
	require.NoError(t, err)
	assert.Equal(t, own, after)
}

func TestImportWalletBackupGivesAFreeNameToATakenName(t *testing.T) {
	backup, _, _ := backupOf(t, "wallet1", "")

	svc := newTestService(t)
	_, err := svc.GenerateWallet("Wallet1", "", "", testSlots)
	require.NoError(t, err)

	_, err = svc.ImportWalletBackup(backup, nil, "")
	require.NoError(t, err)

	assert.Equal(t, []string{"Wallet1", "wallet2"}, walletNames(svc))
}

func TestImportWalletBackupOpensABackupWithItsPassword(t *testing.T) {
	backup, encryption, backupID := backupOf(t, "old", "backup horse")

	svc := newTestService(t)
	_, err := svc.GenerateWallet("first", "", "", testSlots)
	require.NoError(t, err)
	require.NoError(t, svc.EncryptWallet("install horse"))
	before, err := os.ReadFile(svc.walletFilePath())
	require.NoError(t, err)

	_, err = svc.ImportWalletBackup(backup, encryption, "")
	require.ErrorIs(t, err, ErrBackupPasswordRequired)
	_, err = svc.ImportWalletBackup(backup, encryption, "wrong horse")
	require.ErrorIs(t, err, ErrIncorrectPassword)
	after, err := os.ReadFile(svc.walletFilePath())
	require.NoError(t, err)
	assert.Equal(t, before, after)

	result, err := svc.ImportWalletBackup(backup, encryption, "backup horse")
	require.NoError(t, err)
	assert.Equal(t, []string{backupID}, result.Added)

	// The install keeps its own password.
	require.NoError(t, svc.LockWallet())
	require.ErrorIs(t, svc.UnlockWallet("backup horse"), ErrIncorrectPassword)
	require.NoError(t, svc.UnlockWallet("install horse"))
	assert.Equal(t, []string{"first", "old"}, walletNames(svc))
}

func TestImportWalletBackupRefusesWhileLocked(t *testing.T) {
	backup, _, _ := backupOf(t, "old", "")

	svc := newTestService(t)
	_, err := svc.GenerateWallet("first", "", "", testSlots)
	require.NoError(t, err)
	require.NoError(t, svc.EncryptWallet("install horse"))
	require.NoError(t, svc.LockWallet())

	_, err = svc.ImportWalletBackup(backup, nil, "")

	require.ErrorContains(t, err, "wallet is locked")
}

func snapshotsOf(t *testing.T, svc *Service) []string {
	t.Helper()
	entries, err := os.ReadDir(filepath.Join(svc.bitwindowDir, walletfile.SnapshotDir))
	if os.IsNotExist(err) {
		return nil
	}
	require.NoError(t, err)
	var names []string
	for _, e := range entries {
		names = append(names, e.Name())
	}
	return names
}

func TestImportWalletBackupBacksUpOnlyBeforeAChange(t *testing.T) {
	backup, encryption, _ := backupOf(t, "old", "pw-right")

	svc := newTestService(t)
	_, err := svc.GenerateWallet("first", "", "", testSlots)
	require.NoError(t, err)
	before, err := os.ReadFile(svc.walletFilePath())
	require.NoError(t, err)

	_, err = svc.ImportWalletBackup(backup, encryption, "")
	require.ErrorIs(t, err, ErrBackupPasswordRequired)
	_, err = svc.ImportWalletBackup(backup, encryption, "pw-wrong")
	require.ErrorIs(t, err, ErrIncorrectPassword)
	result, err := svc.ImportWalletBackup(before, nil, "")
	require.NoError(t, err)
	assert.Empty(t, result.Added)
	assert.Empty(t, snapshotsOf(t, svc))

	_, err = svc.ImportWalletBackup(backup, encryption, "pw-right")
	require.NoError(t, err)
	snapshots := snapshotsOf(t, svc)
	require.Len(t, snapshots, 1)
	saved, err := os.ReadFile(filepath.Join(svc.bitwindowDir, walletfile.SnapshotDir, snapshots[0], walletfile.Name))
	require.NoError(t, err)
	assert.Equal(t, before, saved)
}

func TestImportWalletBackupSkipsAWalletWithKeysThatAreHere(t *testing.T) {
	old := newTestService(t)
	oldCopy, err := old.GenerateWallet("old copy", testMnemonic, "", nil)
	require.NoError(t, err)
	other, err := old.GenerateWallet("other", testMnemonic, "TREZOR", nil)
	require.NoError(t, err)
	backup, err := os.ReadFile(old.walletFilePath())
	require.NoError(t, err)

	svc := newTestService(t)
	pasted, err := svc.GenerateWallet("pasted again", testMnemonic, "", nil)
	require.NoError(t, err)

	result, err := svc.ImportWalletBackup(backup, nil, "")
	require.NoError(t, err)
	assert.Equal(t, []string{other.ID}, result.Added)
	assert.Equal(t, map[string]string{oldCopy.ID: pasted.ID}, result.SameKeys)
	assert.Equal(t, []string{"pasted again", "other"}, walletNames(svc))

	result, err = svc.ImportWalletBackup(backup, nil, "")
	require.NoError(t, err)
	assert.Empty(t, result.Added)
	assert.Equal(t, map[string]string{oldCopy.ID: pasted.ID}, result.SameKeys)
	assert.Equal(t, []string{"pasted again", "other"}, walletNames(svc))
}

func TestImportWalletBackupAddsOneWalletOfTwoWithTheSameKeys(t *testing.T) {
	first := newTestService(t)
	a, err := first.GenerateWallet("a", testMnemonic, "", nil)
	require.NoError(t, err)
	second := newTestService(t)
	_, err = second.GenerateWallet("b", testMnemonic, "", nil)
	require.NoError(t, err)

	var wf WalletFile
	for _, svc := range []*Service{first, second} {
		raw, err := os.ReadFile(svc.walletFilePath())
		require.NoError(t, err)
		var one WalletFile
		require.NoError(t, json.Unmarshal(raw, &one))
		wf.Wallets = append(wf.Wallets, one.Wallets...)
	}
	backup, err := json.Marshal(wf)
	require.NoError(t, err)

	svc := newTestService(t)
	result, err := svc.ImportWalletBackup(backup, nil, "")
	require.NoError(t, err)
	assert.Equal(t, []string{a.ID}, result.Added)
	assert.Len(t, result.SameKeys, 1)
	assert.Equal(t, []string{"a"}, walletNames(svc))
}

func TestImportWalletBackupKeepsASameKeysWalletOnAnotherAccountPath(t *testing.T) {
	old := newTestService(t)
	taproot, err := old.GenerateWalletWithPath("taproot", testMnemonic, "", 0, "", "taproot", nil)
	require.NoError(t, err)
	backup, err := json.Marshal(WalletFile{Wallets: []WalletData{*taproot}})
	require.NoError(t, err)

	svc := newTestService(t)
	_, err = svc.GenerateWallet("segwit", testMnemonic, "", nil)
	require.NoError(t, err)

	result, err := svc.ImportWalletBackup(backup, nil, "")
	require.NoError(t, err)
	assert.Equal(t, []string{taproot.ID}, result.Added)
	assert.Empty(t, result.SameKeys)
}

func TestImportWalletBackupKeepsAnEnforcerWalletForItsMigration(t *testing.T) {
	svc := newTestService(t)
	here, err := svc.GenerateWallet("here", testMnemonic, "", nil)
	require.NoError(t, err)
	enforcer := *here
	enforcer.ID = "old-enforcer"
	enforcer.WalletType = WalletTypeEnforcer
	backup, err := json.Marshal(WalletFile{Wallets: []WalletData{enforcer}})
	require.NoError(t, err)

	result, err := svc.ImportWalletBackup(backup, nil, "")
	require.NoError(t, err)
	assert.Equal(t, []string{"old-enforcer"}, result.Added)
	assert.Empty(t, result.SameKeys)
}

func TestImportWalletBackupKeepsAWalletWithKeysThatAreNotHere(t *testing.T) {
	svc := newTestService(t)
	here, err := svc.GenerateWallet("here", testMnemonic, "", testSlots)
	require.NoError(t, err)

	oldStarter := *here
	oldStarter.ID = "old-starter"
	oldStarter.Sidechains = append([]SidechainWallet(nil), here.Sidechains...)
	oldStarter.Sidechains[0].Mnemonic = "legal winner thank year wave sausage worth useful legal winner thank yellow"
	noSeed := *here
	noSeed.Master.SeedHex = ""
	assert.False(t, takesOver(&noSeed, here), "a wallet with no seed cannot open the cheques of a seed")
	assert.True(t, takesOver(here, here))
	backup, err := json.Marshal(WalletFile{Wallets: []WalletData{oldStarter}})
	require.NoError(t, err)

	result, err := svc.ImportWalletBackup(backup, nil, "")
	require.NoError(t, err)
	assert.Equal(t, []string{"old-starter"}, result.Added)
	assert.Empty(t, result.SameKeys)

	unstored := *here
	unstored.Sidechains = nil
	assert.True(t, takesOver(&unstored, here), "a starter that the seed derives is held")
}

func TestImportWalletBackupKeepsAnUntypedWalletForItsMigration(t *testing.T) {
	svc := newTestService(t)
	_, err := svc.GenerateWallet("here", testMnemonic, "", nil)
	require.NoError(t, err)
	untyped := WalletData{ID: "untyped", Master: MasterWallet{Mnemonic: testMnemonic}}
	backup, err := json.Marshal(WalletFile{Wallets: []WalletData{untyped}})
	require.NoError(t, err)

	result, err := svc.ImportWalletBackup(backup, nil, "")
	require.NoError(t, err)
	assert.Contains(t, result.Added, "untyped")
	assert.Empty(t, result.SameKeys)
}

func TestImportWalletBackupUsesTheWalletThatTakesOver(t *testing.T) {
	svc := newTestService(t)
	first, err := svc.GenerateWallet("first", testMnemonic, "", testSlots)
	require.NoError(t, err)
	svc.mu.Lock()
	other := svc.wallets[0]
	other.ID = "other-starters"
	other.Name = "other starters"
	other.Sidechains = append([]SidechainWallet(nil), first.Sidechains...)
	other.Sidechains[0].Mnemonic = "legal winner thank year wave sausage worth useful legal winner thank yellow"
	svc.wallets = append([]WalletData{other}, svc.wallets...)
	svc.mu.Unlock()

	copied := *first
	copied.ID = "copied"
	backup, err := json.Marshal(WalletFile{Wallets: []WalletData{copied}})
	require.NoError(t, err)

	result, err := svc.ImportWalletBackup(backup, nil, "")
	require.NoError(t, err)
	assert.Empty(t, result.Added)
	assert.Equal(t, map[string]string{"copied": first.ID}, result.SameKeys)
}
