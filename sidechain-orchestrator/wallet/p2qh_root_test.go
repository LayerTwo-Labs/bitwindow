package wallet

import (
	"encoding/hex"
	"testing"

	"github.com/btcsuite/btcd/btcutil/hdkeychain"
	"github.com/btcsuite/btcd/chaincfg"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

// BIP 85's published test vectors for the entropy step.
func TestBip85Entropy(t *testing.T) {
	master, err := hdkeychain.NewKeyFromString(
		"xprv9s21ZrQH143K2LBWUUQRFXhucrQqBpKdRRxNVq2zBqsx8HVqFk2uYo8kmbaLLHRdqtQpUm98uKfu3vca1LqdGhUtyoFnCNkfmXRyPXLjbKb",
	)
	require.NoError(t, err)
	for _, tc := range []struct {
		index   uint32
		entropy string
	}{
		{0, "efecfbccffea313214232d29e71563d941229afb4338c21f9517c41aaa0d16f00b83d2a09ef747e7a64e8e2bd5a14869e693da66ce94ac2da570ab7ee48618f7"},
		{1, "70c6e3e8ebee8dc4c0dbba66076819bb8c09672527c4277ca8729532ad711872218f826919f6b67218adde99018a6df9095ab2b58d803b5b93ec9802085a690e"},
	} {
		key, err := bip85Derive(master, bip85Purpose, 0, tc.index)
		require.NoError(t, err)
		entropy, err := bip85Entropy(key)
		require.NoError(t, err)
		assert.Equal(t, tc.entropy, hex.EncodeToString(entropy), "m/83696968'/0'/%d'", tc.index)
	}
}

func TestP2qhRootSecret(t *testing.T) {
	// The BIP 39 seed of "abandon ... about" with no passphrase.
	const seed = "5eb00bbddcf069084889a8ab9155568165f5c453ccb85e70811aaed6f6da5fc19a5ac40b389cd370d086206dec8aa6c43daea6690f20ad3d8d48b2d2ce9e38e4"

	root, err := P2qhRootSecret(seed, &chaincfg.RegressionNetParams, 0)
	require.NoError(t, err)
	// Pinned: changing this breaks recovery of every derived P2QH coin.
	assert.Equal(t, "12e1fe930671da516ba6ba4acb4ad1080d85561719b50de63af09082acd6d0b1", hex.EncodeToString(root[:]))

	signet, err := P2qhRootSecret(seed, &chaincfg.SigNetParams, 0)
	require.NoError(t, err)
	assert.Equal(t, root, signet, "signet and regtest share coin type 1")

	mainnet, err := P2qhRootSecret(seed, &chaincfg.MainNetParams, 0)
	require.NoError(t, err)
	assert.NotEqual(t, root, mainnet, "coin type separates mainnet roots")

	account, err := P2qhRootSecret(seed, &chaincfg.RegressionNetParams, 1)
	require.NoError(t, err)
	assert.NotEqual(t, root, account, "accounts get their own roots")

	_, err = P2qhRootSecret("", &chaincfg.MainNetParams, 0)
	assert.Error(t, err)
	_, err = P2qhRootSecret("zz", &chaincfg.MainNetParams, 0)
	assert.Error(t, err)
}
