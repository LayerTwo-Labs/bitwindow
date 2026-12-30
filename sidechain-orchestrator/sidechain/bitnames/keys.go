package bitnames

import (
	"bytes"
	"crypto/sha256"
	"fmt"
	"strings"

	"github.com/btcsuite/btcd/btcutil/base58"
	"github.com/btcsuite/btcd/btcutil/bech32"
)

// xpubkeyPrefix is the base58check version of a BitNames xpubkey ("BNsXPub…").
var xpubkeyPrefix = []byte{0x24, 0x16, 0x69, 0x9f, 0x0e, 0xc6}

const (
	publicKeyHRP  = "bn-cpk"
	publicKeySize = 32
	chaincodeSize = 32
)

// PublicKeyOf returns the bech32m public key ("bn-cpk1…") of an xpubkey, or a public key as it is.
func PublicKeyOf(key string) (string, error) {
	key = strings.TrimSpace(key)
	if strings.HasPrefix(key, publicKeyHRP+"1") {
		return key, nil
	}
	raw := base58.Decode(key)
	want := len(xpubkeyPrefix) + publicKeySize + chaincodeSize + 4
	if len(raw) != want {
		return "", fmt.Errorf("key %q is neither an xpubkey (BNsXPub…) nor a public key (%s1…)", key, publicKeyHRP)
	}
	payload, checksum := raw[:len(raw)-4], raw[len(raw)-4:]
	first := sha256.Sum256(payload)
	second := sha256.Sum256(first[:])
	if !bytes.Equal(second[:4], checksum) {
		return "", fmt.Errorf("xpubkey %q has a bad checksum", key)
	}
	if !bytes.Equal(payload[:len(xpubkeyPrefix)], xpubkeyPrefix) {
		return "", fmt.Errorf("key %q is not a BitNames xpubkey", key)
	}
	pubkey := payload[len(xpubkeyPrefix) : len(xpubkeyPrefix)+publicKeySize]
	words, err := bech32.ConvertBits(pubkey, 8, 5, true)
	if err != nil {
		return "", fmt.Errorf("convert public key: %w", err)
	}
	return bech32.EncodeM(publicKeyHRP, words)
}
