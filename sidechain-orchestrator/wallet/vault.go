package wallet

import (
	"errors"
	"fmt"

	"github.com/btcsuite/btcd/chaincfg"
)

// VaultDelayMenu is the withdrawal delays the UI offers, in blocks.
var VaultDelayMenu = []uint32{144, 1008, 2016, 4032}

// DefaultVaultRecoveryAddress is the wallet's first BIP86 receive address,
// the Key #2 a vault uses unless the user picks another.
func DefaultVaultRecoveryAddress(w *WalletData, net *chaincfg.Params) (string, error) {
	if w.Master.SeedHex == "" {
		return "", errors.New("the wallet holds no seed")
	}
	d, err := DescriptorFor(w, ScriptTaproot, net)
	if err != nil {
		return "", err
	}
	ds, _, err := d.DeriveScript(false, 0, net)
	if err != nil {
		return "", fmt.Errorf("derive the vault recovery address: %w", err)
	}
	return ds.address.EncodeAddress(), nil
}

// VaultDefaults returns the default Key #2 of the wallet the sidechains load
// and that wallet's id.
func (s *Service) VaultDefaults(net *chaincfg.Params) (string, string, error) {
	s.mu.RLock()
	w := s.sidechainWallet()
	s.mu.RUnlock()
	if w == nil {
		return "", "", errors.New("no wallet holds a seed")
	}
	addr, err := DefaultVaultRecoveryAddress(w, net)
	return addr, w.ID, err
}

// VaultConfig returns the vault recorded for a wallet, nil when none is.
func (s *Service) VaultConfig(walletID string) *VaultConfig {
	s.mu.RLock()
	defer s.mu.RUnlock()
	for _, w := range s.wallets {
		if w.ID == walletID && w.Vault != nil {
			cfg := *w.Vault
			return &cfg
		}
	}
	return nil
}

// SetVaultConfig records a wallet's vault.
func (s *Service) SetVaultConfig(walletID string, cfg VaultConfig) error {
	s.mu.Lock()
	defer s.mu.Unlock()
	for i := range s.wallets {
		if s.wallets[i].ID == walletID {
			s.wallets[i].Vault = &cfg
			return s.saveWalletFile()
		}
	}
	return fmt.Errorf("wallet %s not found", walletID)
}
