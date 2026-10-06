package wallet

import (
	"crypto/hmac"
	"crypto/sha512"
	"encoding/hex"
	"errors"
	"fmt"

	"github.com/btcsuite/btcd/btcutil/hdkeychain"
	"github.com/btcsuite/btcd/chaincfg"
)

// P2qhRoot is the secret the BIP360+ enforcer derives every post-quantum
// key and vault Key #1 from.
type P2qhRoot [32]byte

// bip85Purpose is BIP 85's purpose level, 83696968'.
const bip85Purpose = 83696968

// bip85Application is this project's BIP 85 application number: the BIP it
// serves.
const bip85Application = 360

// bip85Entropy is BIP 85's entropy from a derived private key k:
// HMAC-SHA512(key = "bip-entropy-from-k", msg = k).
func bip85Entropy(key *hdkeychain.ExtendedKey) ([]byte, error) {
	priv, err := key.ECPrivKey()
	if err != nil {
		return nil, fmt.Errorf("private key: %w", err)
	}
	mac := hmac.New(sha512.New, []byte("bip-entropy-from-k"))
	mac.Write(priv.Serialize())
	return mac.Sum(nil), nil
}

// bip85Derive derives the key at a fully hardened path below the master.
func bip85Derive(master *hdkeychain.ExtendedKey, path ...uint32) (*hdkeychain.ExtendedKey, error) {
	key := master
	for _, index := range path {
		var err error
		if key, err = key.Derive(hdkeychain.HardenedKeyStart + index); err != nil {
			return nil, fmt.Errorf("derive %d': %w", index, err)
		}
	}
	return key, nil
}

// P2qhRootSecret derives the root from a wallet's BIP39 seed with BIP 85 at
// m/83696968'/360'/<coin type>'/<account>'. Every level is hardened and no
// public key on the path is ever exported, so nothing quantum-vulnerable
// leaks for the post-quantum branch. The coin type keeps mainnet and test
// networks apart; the account follows the wallet's.
func P2qhRootSecret(seedHex string, params *chaincfg.Params, account uint32) (P2qhRoot, error) {
	var root P2qhRoot
	seed, err := hex.DecodeString(seedHex)
	if err != nil {
		return root, fmt.Errorf("decode seed: %w", err)
	}
	if params == nil {
		return root, errors.New("no chain params")
	}
	master, err := hdkeychain.NewMaster(seed, params)
	if err != nil {
		return root, fmt.Errorf("master key: %w", err)
	}
	key, err := bip85Derive(master, bip85Purpose, bip85Application, params.HDCoinType, account)
	if err != nil {
		return root, err
	}
	entropy, err := bip85Entropy(key)
	if err != nil {
		return root, err
	}
	copy(root[:], entropy[:32])
	return root, nil
}

// P2qhRoot returns the root for the wallet the sidechains load (the active
// wallet when it holds a seed, else the starter wallet) and that wallet's id.
// Fails when no wallet holds a seed.
func (s *Service) P2qhRoot(params *chaincfg.Params) (P2qhRoot, string, error) {
	s.mu.RLock()
	w := s.sidechainWallet()
	s.mu.RUnlock()
	if w == nil || w.Master.SeedHex == "" {
		return P2qhRoot{}, "", errors.New("no wallet holds a seed")
	}
	root, err := P2qhRootSecret(w.Master.SeedHex, params, w.AccountIndex)
	if err != nil {
		return P2qhRoot{}, "", err
	}
	return root, w.ID, nil
}
