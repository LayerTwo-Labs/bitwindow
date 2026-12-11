package wallet

import (
	"bytes"
	"encoding/json"
	"maps"
	"slices"
)

// walletState is the part of the service that wallet.json holds.
type walletState struct {
	wallets         []WalletData
	activeWalletID  string
	starterWalletID string
}

// stateLocked returns a deep copy of the wallet state. Must be called with mu held.
func (s *Service) stateLocked() walletState {
	return walletState{
		wallets:         cloneWallets(s.wallets),
		activeWalletID:  s.activeWalletID,
		starterWalletID: s.starterWalletID,
	}
}

// revertOnErrLocked puts back before when err is set, so memory never holds a
// change that wallet.json does not. Must be called with mu held.
func (s *Service) revertOnErrLocked(before walletState, err error) error {
	if err == nil {
		return nil
	}
	s.wallets = before.wallets
	s.activeWalletID = before.activeWalletID
	s.starterWalletID = before.starterWalletID
	return err
}

func cloneWallets(wallets []WalletData) []WalletData {
	if wallets == nil {
		return nil
	}
	out := make([]WalletData, len(wallets))
	for i, w := range wallets {
		w.Sidechains = slices.Clone(w.Sidechains)
		w.Gradient = json.RawMessage(bytes.Clone(w.Gradient))
		w.WatchOnly = json.RawMessage(bytes.Clone(w.WatchOnly))
		w.Bip47NotificationImported = maps.Clone(w.Bip47NotificationImported)
		if w.Multisig != nil {
			multisig := *w.Multisig
			multisig.Cosigners = slices.Clone(multisig.Cosigners)
			w.Multisig = &multisig
		}
		out[i] = w
	}
	return out
}
