package wallet

import (
	"encoding/hex"
	"fmt"
	"slices"
	"strings"

	"connectrpc.com/connect/v2"
	"github.com/btcsuite/btcd/btcutil/hdkeychain"
	"github.com/btcsuite/btcd/chaincfg"

	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/config"
)

// walletKeys holds the descriptors a wallet watches, and for each account key
// whether the wallet signs with it, from a held key or a hardware device.
type walletKeys struct {
	coins []string
	held  map[string]bool
}

func keysOf(w *WalletData, net *chaincfg.Params) (walletKeys, error) {
	descs, err := WalletDescriptors(w, net)
	if err != nil {
		return walletKeys{}, err
	}
	out := walletKeys{held: map[string]bool{}}
	for _, desc := range descs {
		var keys []string
		for _, k := range desc.Keys {
			key, err := extendedKeyID(k.Account)
			if err != nil {
				return walletKeys{}, err
			}
			keys = append(keys, key)
			out.held[key] = out.held[key] || k.Account.IsPrivate() || w.HardwareDeviceType() != ""
		}
		slices.Sort(keys)
		out.coins = append(out.coins, fmt.Sprintf("%s %d %s", desc.Kind, desc.Threshold, strings.Join(keys, ",")))
	}
	if w.Multisig != nil {
		for _, c := range w.Multisig.Cosigners {
			if c.HardwareDeviceType == "" {
				continue
			}
			key, err := hdkeychain.NewKeyFromString(c.Xpub)
			if err != nil {
				return walletKeys{}, fmt.Errorf("cosigner key: %w", err)
			}
			id, err := extendedKeyID(key)
			if err != nil {
				return walletKeys{}, err
			}
			out.held[id] = true
		}
	}
	return out, nil
}

// copies reports whether a wallet with keys k watches only coins that have
// watches, and signs for them as have does.
func (k walletKeys) copies(have walletKeys) bool {
	for _, c := range k.coins {
		if !slices.Contains(have.coins, c) {
			return false
		}
	}
	for key, held := range k.held {
		if have.held[key] != held {
			return false
		}
	}
	return true
}

// keyParams gives the coin type of the seeds of this install. With no network
// set, any params give one identity for every wallet of the install.
func (s *Service) keyParams() *chaincfg.Params {
	if n, ok := config.LookupNetwork(s.network); ok {
		return config.ChainParamsFor(n)
	}
	return &chaincfg.TestNet3Params
}

// extendedKeyID is the public key and chain code, the same for an xprv and its
// xpub on every network.
func extendedKeyID(key *hdkeychain.ExtendedKey) (string, error) {
	pub, err := key.ECPubKey()
	if err != nil {
		return "", err
	}
	return hex.EncodeToString(pub.SerializeCompressed()) + hex.EncodeToString(key.ChainCode()), nil
}

// checkNewKeys refuses a new wallet that copies an existing one. Must be called
// with mu held.
func (s *Service) checkNewKeys(w *WalletData) error {
	have, err := s.walletWithKeys(w, s.wallets, func(*WalletData) bool { return true })
	if err != nil {
		return err
	}
	if have != nil {
		return connect.NewError(connect.CodeAlreadyExists, fmt.Sprintf("wallet %q has these keys already", have.Name))
	}
	return nil
}

// walletWithKeys returns the first wallet of wallets that w copies and that
// fits, or nil.
func (s *Service) walletWithKeys(w *WalletData, wallets []WalletData, fits func(*WalletData) bool) (*WalletData, error) {
	net := s.keyParams()
	next, err := keysOf(w, net)
	if err != nil {
		return nil, fmt.Errorf("read the keys of wallet %q: %w", w.Name, err)
	}
	for i := range wallets {
		have, err := keysOf(&wallets[i], net)
		if err != nil {
			return nil, fmt.Errorf("read the keys of wallet %q: %w", wallets[i].Name, err)
		}
		if next.copies(have) && fits(&wallets[i]) {
			return &wallets[i], nil
		}
	}
	return nil, nil
}
