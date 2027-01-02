package wallet

import (
	"crypto/ed25519"
	"encoding/hex"
	"testing"
)

// SLIP-10 test vector 1 for ed25519.
func TestSlip10Ed25519MatchesTheTestVector(t *testing.T) {
	seed, _ := hex.DecodeString("000102030405060708090a0b0c0d0e0f")
	for _, tc := range []struct {
		path    []uint32
		private string
		public  string
	}{
		{nil, "2b4be7f19ee27bbf30c667b642d5f4aa69fd169872f8fc3059c08ebae2eb19e7", "a4b2856bfec510abab89753fac1ac0e1112364e7d250545963f135f2a33188ed"},
		{[]uint32{0}, "68e0fe46dfb67e368c75379acec591dad19df3cde26e63b93a8e704f1dade7a3", "8c8a13df77a28f3445213a0f432fde644acaa215fc72dcdf300d5efaa85d350c"},
		{[]uint32{0, 1, 2, 2, 1000000000}, "8f94d394a8e8fd6b1bc2f3f49f5c47e385281d5c17e65324b0f62483e37e8793", "3c24da049451555d51a7014a37337aa4e12d41e485abccfa46b47dfb2af54b7a"},
	} {
		key := slip10Ed25519(seed, tc.path)
		if got := hex.EncodeToString(key); got != tc.private {
			t.Errorf("path %v: private key %s, want %s", tc.path, got, tc.private)
		}
		public := ed25519.NewKeyFromSeed(key).Public().(ed25519.PublicKey)
		if got := hex.EncodeToString(public); got != tc.public {
			t.Errorf("path %v: public key %s, want %s", tc.path, got, tc.public)
		}
	}
}

// The addresses that solana-keygen and Phantom give for this mnemonic.
func TestSolanaAddressOfTheAbandonMnemonic(t *testing.T) {
	seed := MnemonicToSeed("abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about", "")
	if got := SolanaAddress(seed, 0); got != "HAgk14JpMQLgt6rVgv7cBQFJWFto5Dqxi472uT3DKpqk" {
		t.Errorf("account 0: %s", got)
	}
	if got := SolanaAddress(seed, 1); got != "Hh8QwFUA6MtVu1qAoq12ucvFHNwCcVTV7hpWjeY1Hztb" {
		t.Errorf("account 1: %s", got)
	}
}
