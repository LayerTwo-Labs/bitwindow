package wallet

import (
	"crypto/ed25519"
	"crypto/hmac"
	"crypto/sha512"
	"encoding/binary"
	"encoding/hex"
	"errors"
	"fmt"

	"github.com/btcsuite/btcd/btcutil/base58"
)

// SolanaAccount is the account N of m/44'/501'/N'/0' for every wallet. A
// wallet gets its sidechain keys from its own seed, with no account index.
const SolanaAccount uint32 = 0

// slip10Ed25519 derives the ed25519 private key at the hardened path from a
// BIP39 seed, as SLIP-10 defines it.
func slip10Ed25519(seed []byte, path []uint32) []byte {
	mac := hmac.New(sha512.New, []byte("ed25519 seed"))
	mac.Write(seed)
	sum := mac.Sum(nil)
	key, chainCode := sum[:32], sum[32:]
	for _, index := range path {
		data := make([]byte, 0, 37)
		data = append(data, 0)
		data = append(data, key...)
		data = binary.BigEndian.AppendUint32(data, index|hardenedKey)
		mac = hmac.New(sha512.New, chainCode)
		mac.Write(data)
		sum = mac.Sum(nil)
		key, chainCode = sum[:32], sum[32:]
	}
	return key
}

// SolanaAddress returns the base58 Solana address at m/44'/501'/account'/0'
// of a BIP39 seed.
func SolanaAddress(seed []byte, account uint32) string {
	key := slip10Ed25519(seed, []uint32{44, 501, account, 0})
	public := ed25519.NewKeyFromSeed(key).Public().(ed25519.PublicKey)
	return base58.Encode(public)
}

// ErrNoSolanaKey is the answer for a wallet that holds no seed.
var ErrNoSolanaKey = errors.New("the wallet holds no seed, so it has no Solana address")

// SolanaAddress returns the Solana address of the wallet walletID, or of the
// active wallet when walletID is empty.
func (s *Service) SolanaAddress(walletID string) (string, error) {
	s.mu.RLock()
	defer s.mu.RUnlock()
	w := s.activeWallet()
	if walletID != "" {
		w = nil
		for i := range s.wallets {
			if s.wallets[i].ID == walletID {
				w = &s.wallets[i]
			}
		}
	}
	if w == nil {
		return "", fmt.Errorf("no wallet %q", walletID)
	}
	if w.IsWatchOnly() || w.Multisig != nil || w.Master.SeedHex == "" {
		return "", ErrNoSolanaKey
	}
	seed, err := hex.DecodeString(w.Master.SeedHex)
	if err != nil {
		return "", fmt.Errorf("decode the seed of wallet %s: %w", w.ID, err)
	}
	return SolanaAddress(seed, SolanaAccount), nil
}
