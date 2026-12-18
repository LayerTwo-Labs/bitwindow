package wallet

import (
	"encoding/hex"
	"fmt"
	"testing"

	"github.com/btcsuite/btcd/btcec/v2"
	"github.com/btcsuite/btcd/btcec/v2/schnorr"
	"github.com/btcsuite/btcd/btcutil"
	"github.com/btcsuite/btcd/btcutil/hdkeychain"
	"github.com/btcsuite/btcd/chaincfg"
	"github.com/btcsuite/btcd/txscript"
	"github.com/stretchr/testify/require"

	"github.com/LayerTwo-Labs/sidesail/bitwindow/server/engines"
)

const testSeedHex = "0329e77e27d1e24336be53d25a897e92e67b5ec7e88eca7529b14e3ffd9168a247b6906469fb8a79ecb25ec077e033f6b567d5d9b0ae334f1e33457ae6bb1364"

// signingWallet is a wallet at the given account override and stored
// script type.
func signingWallet(accountIndex uint32, derivationPath, scriptType string) *engines.WalletInfo {
	return &engines.WalletInfo{AccountIndex: accountIndex, DerivationPath: derivationPath, ScriptType: scriptType}
}

// deriveAddressKey walks m/84'/coin'/account'/0/index for the test to compare against.
func deriveAddressKey(t *testing.T, chainParams *chaincfg.Params, coin, account, index uint32) *hdkeychain.ExtendedKey {
	t.Helper()

	seed, err := hex.DecodeString(testSeedHex)
	require.NoError(t, err)

	key, err := hdkeychain.NewMaster(seed, chainParams)
	require.NoError(t, err)

	const h = hdkeychain.HardenedKeyStart
	for _, child := range []uint32{h + 84, h + coin, h + account, 0, index} {
		key, err = key.Derive(child)
		require.NoError(t, err)
	}
	return key
}

func addressOf(t *testing.T, key *hdkeychain.ExtendedKey, chainParams *chaincfg.Params) string {
	t.Helper()

	pubKey, err := key.ECPubKey()
	require.NoError(t, err)

	addr, err := btcutil.NewAddressWitnessPubKeyHash(btcutil.Hash160(pubKey.SerializeCompressed()), chainParams)
	require.NoError(t, err)

	return addr.EncodeAddress()
}

// A signature only proves ownership of the address it was made with, so signing
// has to use the key behind the requested address - not the wallet's first one.
func TestDeriveMessageSigningPrivateKey(t *testing.T) {
	t.Parallel()

	chainParams := &chaincfg.SigNetParams

	for _, index := range []uint32{0, 3, addressScanDepth, 5000} {
		expected := deriveAddressKey(t, chainParams, 1, 0, index)

		privKey, err := deriveMessageSigningPrivateKey(testSeedHex,
			signingWallet(0, "", ""), chainParams, addressOf(t, expected, chainParams), fmt.Sprintf("m/84h/1h/0h/0/%d", index),
		)
		require.NoError(t, err)

		expectedKey, err := expected.ECPrivKey()
		require.NoError(t, err)
		require.Equal(t, expectedKey.Serialize(), privKey.Serialize())
	}

	// A path that names another key, or an address from another wallet
	// entirely, has no key here - signing it would be a lie.
	third := deriveAddressKey(t, chainParams, 1, 0, 3)
	_, err := deriveMessageSigningPrivateKey(testSeedHex,
		signingWallet(0, "", ""), chainParams, addressOf(t, third, chainParams), "m/84h/1h/0h/0/4",
	)
	require.ErrorContains(t, err, "does not derive from the wallet")

	// Mainnet uses coin type 0, so the same index is a different address entirely
	mainnetAddr := addressOf(t, deriveAddressKey(t, &chaincfg.MainNetParams, 0, 0, 0), &chaincfg.MainNetParams)
	_, err = deriveMessageSigningPrivateKey(testSeedHex, signingWallet(0, "", ""), chainParams, mainnetAddr, "m/84h/0h/0h/0/0")
	require.ErrorContains(t, err, "does not derive from the wallet")
}

// Wallets imported at a non-standard account own addresses under that account,
// so signing must derive from it too.
func TestDeriveMessageSigningPrivateKeyHonorsAccount(t *testing.T) {
	t.Parallel()

	chainParams := &chaincfg.SigNetParams
	account5 := deriveAddressKey(t, chainParams, 1, 5, 0)
	address := addressOf(t, account5, chainParams)

	for _, wallet := range []*engines.WalletInfo{
		signingWallet(5, "", ""),
		signingWallet(0, "m/84'/1'/5'", ""),
	} {
		privKey, err := deriveMessageSigningPrivateKey(testSeedHex, wallet, chainParams, address, "m/84h/1h/5h/0/0")
		require.NoError(t, err)

		expected, err := account5.ECPrivKey()
		require.NoError(t, err)
		require.Equal(t, expected.Serialize(), privKey.Serialize())
	}

	// The default-account wallet does not own that address
	_, err := deriveMessageSigningPrivateKey(testSeedHex, signingWallet(0, "", ""), chainParams, address, "m/84h/1h/5h/0/0")
	require.ErrorContains(t, err, "does not derive from the wallet")
}

// Default wallets import BIP84 and BIP86 descriptors, and the receive UI hands
// out both, so a taproot address must be signable too.
func TestDeriveMessageSigningPrivateKeyHandlesTaproot(t *testing.T) {
	t.Parallel()

	chainParams := &chaincfg.SigNetParams

	key := deriveKeyAtPurpose(t, chainParams, 86, 1, 0, 0)
	tapKey := txscript.ComputeTaprootKeyNoScript(pubKeyOf(t, key))
	taproot, err := btcutil.NewAddressTaproot(schnorr.SerializePubKey(tapKey), chainParams)
	require.NoError(t, err)

	expected, err := key.ECPrivKey()
	require.NoError(t, err)

	// The key must be tweaked: an untweaked internal key signs for a pubkey the
	// address does not commit to, so the signature proves nothing about it.
	tweaked := txscript.TweakTaprootPrivKey(*expected, []byte{})
	require.NotEqual(t, hex.EncodeToString(expected.Serialize()), hex.EncodeToString(tweaked.Serialize()))
	require.Equal(t, taproot.ScriptAddress(), schnorr.SerializePubKey(tweaked.PubKey()))

	for _, wallet := range []*engines.WalletInfo{
		signingWallet(0, "", ""),                   // taproot comes alongside segwit off one seed
		signingWallet(0, "m/86'/1'/0'", "taproot"), // a taproot wallet on an explicit m/86' path
	} {
		privKey, err := deriveMessageSigningPrivateKey(testSeedHex, wallet, chainParams, taproot.EncodeAddress(), "m/86h/1h/0h/0/0")
		require.NoError(t, err)
		require.Equal(t, tweaked.Serialize(), privKey.Serialize())
	}
}

// deriveKeyAtPurpose walks m/purpose'/coin'/account'/0/index.
func deriveKeyAtPurpose(t *testing.T, chainParams *chaincfg.Params, purpose, coin, account, index uint32) *hdkeychain.ExtendedKey {
	t.Helper()

	seed, err := hex.DecodeString(testSeedHex)
	require.NoError(t, err)

	key, err := hdkeychain.NewMaster(seed, chainParams)
	require.NoError(t, err)

	const h = hdkeychain.HardenedKeyStart
	for _, child := range []uint32{h + purpose, h + coin, h + account, 0, index} {
		key, err = key.Derive(child)
		require.NoError(t, err)
	}
	return key
}

func pubKeyOf(t *testing.T, key *hdkeychain.ExtendedKey) *btcec.PublicKey {
	t.Helper()

	pubKey, err := key.ECPubKey()
	require.NoError(t, err)
	return pubKey
}

// A legacy or nested segwit wallet stores its script type, and signs for the
// addresses of that type. A default wallet also hands out legacy addresses, so
// it signs for those, but it does not own nested segwit addresses.
func TestDeriveMessageSigningPrivateKeyHandlesLegacyAndNested(t *testing.T) {
	t.Parallel()

	chainParams := &chaincfg.SigNetParams

	for _, tc := range []struct {
		purpose           uint32
		path              string
		scriptType        string
		defaultWalletOwns bool
		address           func(*testing.T, *btcec.PublicKey) string
	}{
		{44, "m/44'/1'/0'", "legacy", true, func(t *testing.T, pub *btcec.PublicKey) string {
			addr, err := btcutil.NewAddressPubKeyHash(btcutil.Hash160(pub.SerializeCompressed()), chainParams)
			require.NoError(t, err)
			return addr.EncodeAddress()
		}},
		{49, "m/49'/1'/0'", "nested-segwit", false, func(t *testing.T, pub *btcec.PublicKey) string {
			witness, err := btcutil.NewAddressWitnessPubKeyHash(btcutil.Hash160(pub.SerializeCompressed()), chainParams)
			require.NoError(t, err)
			redeem, err := txscript.PayToAddrScript(witness)
			require.NoError(t, err)
			addr, err := btcutil.NewAddressScriptHash(redeem, chainParams)
			require.NoError(t, err)
			return addr.EncodeAddress()
		}},
	} {
		key := deriveKeyAtPurpose(t, chainParams, tc.purpose, 1, 0, 0)
		address := tc.address(t, pubKeyOf(t, key))

		expected, err := key.ECPrivKey()
		require.NoError(t, err)

		for _, wallet := range []*engines.WalletInfo{signingWallet(0, "", tc.scriptType), signingWallet(0, tc.path, tc.scriptType)} {
			privKey, err := deriveMessageSigningPrivateKey(testSeedHex, wallet, chainParams, address, tc.path+"/0/0")
			require.NoError(t, err)
			require.Equal(t, expected.Serialize(), privKey.Serialize())
		}

		privKey, err := deriveMessageSigningPrivateKey(testSeedHex, signingWallet(0, "", ""), chainParams, address, tc.path+"/0/0")
		if !tc.defaultWalletOwns {
			require.ErrorContains(t, err, "does not derive from the wallet")
			continue
		}
		require.NoError(t, err)
		require.Equal(t, expected.Serialize(), privKey.Serialize())
	}
}
