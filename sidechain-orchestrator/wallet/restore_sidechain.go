package wallet

import (
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"fmt"
	"strings"

	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/walletfile"
)

// ErrAlreadyLoaded reports words that the sidechain loads already.
var ErrAlreadyLoaded = errors.New("the sidechain uses these words already")

// restoredMark separates a wallet ID from the fingerprint of restored words.
const restoredMark = "+"

// SidechainWalletKey names the wallet.mdb that the sidechain on slot loads: the
// ID of a wallet, with a fingerprint when the user restored words on that slot.
// Empty before any seeded wallet exists.
func (s *Service) SidechainWalletKey(slot int) string {
	s.mu.RLock()
	defer s.mu.RUnlock()
	w := s.sidechainWallet()
	if w == nil {
		return ""
	}
	return sidechainKey(w, slot)
}

// WalletIDOfKey returns the wallet ID in a key of SidechainWalletKey.
func WalletIDOfKey(key string) string {
	id, _, _ := strings.Cut(key, restoredMark)
	return id
}

// HoldsRestoredWords reports whether key names a wallet.mdb of restored words.
func HoldsRestoredWords(key string) bool {
	return strings.Contains(key, restoredMark)
}

// RestoreSidechainWallet makes the sidechain on slot load the wallet of
// mnemonic. The words BitWindow derived for the slot stay in the wallet file,
// and the files from before the change go to a local backup.
func (s *Service) RestoreSidechainWallet(slot int, slotName, mnemonic string) error {
	words, err := ParseMnemonic(mnemonic)
	if err != nil {
		return err
	}
	return s.setRestoredWords(slot, slotName, words)
}

// ResetSidechainWallet makes the sidechain on slot load the wallet that
// BitWindow derives for it again.
func (s *Service) ResetSidechainWallet(slot int, slotName string) error {
	return s.setRestoredWords(slot, slotName, "")
}

func (s *Service) setRestoredWords(slot int, slotName, words string) error {
	s.mu.Lock()
	defer s.mu.Unlock()

	if s.locked() {
		return ErrLocked
	}
	w := s.sidechainWallet()
	if w == nil {
		return errors.New("create a BitWindow wallet first")
	}
	own, err := s.getOrDeriveSidechainStarter(w, slot, slotName)
	if err != nil {
		return err
	}
	if words == own {
		words = ""
	}
	if restoredWords(w, slot) == words {
		return ErrAlreadyLoaded
	}
	if err := walletfile.Snapshot(s.bitwindowDir); err != nil {
		return fmt.Errorf("back up the current wallet: %w", err)
	}

	before := s.stateLocked()
	for i := range w.Sidechains {
		if w.Sidechains[i].Slot == slot {
			w.Sidechains[i].RestoredMnemonic = words
		}
	}
	if err := s.revertOnErrLocked(before, s.saveWalletFile()); err != nil {
		return fmt.Errorf("save the restored sidechain wallet: %w", err)
	}
	s.log.Info().Int("slot", slot).Bool("restored", words != "").Msg("changed the wallet of a sidechain")
	return nil
}

func restoredWords(w *WalletData, slot int) string {
	for _, sc := range w.Sidechains {
		if sc.Slot == slot {
			return sc.RestoredMnemonic
		}
	}
	return ""
}

func sidechainKey(w *WalletData, slot int) string {
	words := restoredWords(w, slot)
	if words == "" {
		return w.ID
	}
	sum := sha256.Sum256(append([]byte("bitwindow restored sidechain wallet\n"), MnemonicToSeed(words, "")...))
	return w.ID + restoredMark + hex.EncodeToString(sum[:8])
}
