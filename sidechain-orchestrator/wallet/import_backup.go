package wallet

import (
	"encoding/base64"
	"encoding/json"
	"errors"
	"fmt"
	"strings"

	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/walletfile"
	"github.com/samber/lo"
)

var (
	// ErrBackupPasswordRequired reports a backup that opens only with a password.
	ErrBackupPasswordRequired = errors.New("the backup needs a password")
)

// BackupImport is what ImportWalletBackup did.
type BackupImport struct {
	// Added holds the IDs of the added wallets. Empty when every wallet is here.
	Added []string
	// SameKeys maps the ID of a backup wallet to the wallet here with its keys.
	SameKeys map[string]string
}

// ImportWalletBackup adds the wallets of a backup wallet file to the wallets of
// this install. A wallet whose ID or keys are here already stays as it is.
// Before a change, the current wallet files go to a new local backup. The
// first added wallet becomes the active one. encryptionJSON and password open
// a backup that has a password.
func (s *Service) ImportWalletBackup(walletJSON, encryptionJSON []byte, password string) (BackupImport, error) {
	s.mu.Lock()
	defer s.mu.Unlock()

	if s.locked() {
		return BackupImport{}, fmt.Errorf("wallet is locked, unlock before restoring a backup")
	}

	backup, err := s.readBackupWalletFile(walletJSON, encryptionJSON, password)
	if err != nil {
		return BackupImport{}, err
	}
	if len(backup.Wallets) == 0 {
		return BackupImport{}, errors.New("the backup holds no wallet")
	}

	before := s.wallets
	beforeActive, beforeStarter := s.activeWalletID, s.starterWalletID
	wallets := append([]WalletData(nil), s.wallets...)
	result := BackupImport{SameKeys: map[string]string{}}
	for _, w := range backup.Wallets {
		if w.ID == "" || containsWalletID(wallets, w.ID) {
			continue
		}
		// An enforcer or untyped wallet stays for its migration.
		if w.WalletType != "" && w.WalletType != WalletTypeEnforcer {
			have, err := s.walletWithKeys(&w, wallets, func(have *WalletData) bool { return takesOver(have, &w) })
			if err != nil {
				return BackupImport{}, err
			}
			if have != nil {
				result.SameKeys[w.ID] = have.ID
				continue
			}
		}
		w.Name = freeWalletName(w.Name, wallets)
		wallets = append(wallets, w)
		result.Added = append(result.Added, w.ID)
	}
	if len(result.Added) == 0 {
		return result, nil
	}
	if err := walletfile.Snapshot(s.bitwindowDir); err != nil {
		return BackupImport{}, fmt.Errorf("back up the current wallet: %w", err)
	}

	s.wallets = wallets
	s.activeWalletID = result.Added[0]
	_, err = s.normalizeWallets()
	if err == nil {
		err = s.saveWalletFile()
	}
	if err != nil {
		s.wallets, s.activeWalletID, s.starterWalletID = before, beforeActive, beforeStarter
		return BackupImport{}, fmt.Errorf("add the wallets of the backup: %w", err)
	}
	s.log.Info().Int("added", len(result.Added)).Int("same_keys", len(result.SameKeys)).Int("in_backup", len(backup.Wallets)).Msg("added the wallets of a backup")
	return result, nil
}

// readBackupWalletFile decodes the wallet file of a backup. A backup with no
// encryption metadata of its own opens with the key of this install. Must be
// called with mu held.
func (s *Service) readBackupWalletFile(walletJSON, encryptionJSON []byte, password string) (*WalletFile, error) {
	plain := string(walletJSON)
	if !isPlaintextWalletFile(walletJSON) {
		key := s.encryptionKey
		if len(encryptionJSON) > 0 {
			if password == "" {
				return nil, ErrBackupPasswordRequired
			}
			meta, err := UnmarshalEncryptionMetadata(encryptionJSON)
			if err != nil {
				return nil, fmt.Errorf("read the encryption metadata of the backup: %w", err)
			}
			salt, err := base64.StdEncoding.DecodeString(meta.Salt)
			if err != nil {
				return nil, fmt.Errorf("decode the salt of the backup: %w", err)
			}
			key = DeriveKey(password, salt, meta.Iterations)
		}
		if key == nil {
			return nil, errors.New("the backup is not a wallet file")
		}
		decrypted, err := Decrypt(plain, key)
		if err != nil {
			if len(encryptionJSON) > 0 {
				return nil, ErrIncorrectPassword
			}
			return nil, errors.New("the backup is not a wallet file")
		}
		plain = decrypted
	}

	var wf WalletFile
	if err := json.Unmarshal([]byte(plain), &wf); err != nil {
		return nil, fmt.Errorf("parse the wallet file of the backup: %w", err)
	}
	return &wf, nil
}

// takesOver reports whether have can stand in for the backup wallet w: it
// holds each key of w, and its cheque keys derive from the same account path.
// An enforcer or untyped wallet stays for its migration.
func takesOver(have, w *WalletData) bool {
	if w.WalletType == "" || w.WalletType == WalletTypeEnforcer ||
		have.Master.SeedHex != w.Master.SeedHex ||
		have.L1.Mnemonic != w.L1.Mnemonic ||
		have.DerivationPath != w.DerivationPath ||
		HotScriptKind(have.ScriptType) != HotScriptKind(w.ScriptType) ||
		have.AccountIndex != w.AccountIndex {
		return false
	}
	for _, sc := range w.Sidechains {
		if sc.Mnemonic != "" && starterOf(have, sc.Slot) != sc.Mnemonic {
			return false
		}
	}
	return true
}

// starterOf returns the sidechain starter that w stores or derives for slot.
func starterOf(w *WalletData, slot int) string {
	for _, sc := range w.Sidechains {
		if sc.Slot == slot && sc.Mnemonic != "" {
			return sc.Mnemonic
		}
	}
	derived, err := DeriveStarter(w.Master.SeedHex, fmt.Sprintf("m/44'/0'/%d'", slot))
	if err != nil {
		return ""
	}
	return derived
}

func containsWalletID(wallets []WalletData, id string) bool {
	for i := range wallets {
		if wallets[i].ID == id {
			return true
		}
	}
	return false
}

// freeWalletName returns name, or the first free "walletN" when name is blank
// or another wallet has it.
func freeWalletName(name string, wallets []WalletData) string {
	if strings.TrimSpace(name) != "" && !walletNameTaken(name, wallets, "") {
		return strings.TrimSpace(name)
	}
	for i := 1; ; i++ {
		candidate := fmt.Sprintf("wallet%d", i)
		if !walletNameTaken(candidate, wallets, "") {
			return candidate
		}
	}
}

// walletNameTaken reports whether a wallet other than exceptID has name,
// trimmed and case-folded.
func walletNameTaken(name string, wallets []WalletData, exceptID string) bool {
	return lo.ContainsBy(wallets, func(w WalletData) bool {
		return w.ID != exceptID && strings.EqualFold(strings.TrimSpace(w.Name), strings.TrimSpace(name))
	})
}
