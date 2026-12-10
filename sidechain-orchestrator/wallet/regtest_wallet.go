package wallet

import (
	"crypto/sha256"

	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/config"
	"github.com/tyler-smith/go-bip39"
)

// RegtestWalletName names the wallet made for a regtest launch with no wallet.
const RegtestWalletName = "Regtest Wallet"

// RegtestMnemonic is the fixed regtest seed: the first 16 bytes of sha256("0").
func RegtestMnemonic() (string, error) {
	e := sha256.Sum256([]byte("0"))
	return bip39.NewMnemonic(e[:16])
}

// EnsureRegtestWallet creates the fixed regtest wallet on regtest when no wallet exists.
func (s *Service) EnsureRegtestWallet(slots []SidechainSlot) (bool, error) {
	s.dbMu.RLock()
	network := s.network
	s.dbMu.RUnlock()
	if network != string(config.NetworkRegtest) || s.State() != StateNoWallet {
		return false, nil
	}
	m, err := RegtestMnemonic()
	if err != nil {
		return false, err
	}
	if _, err := s.GenerateWalletWithPath(RegtestWalletName, m, "", 0, "", "", slots); err != nil {
		return false, err
	}
	return true, nil
}
