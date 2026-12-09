package wallet

import (
	"context"
	"strings"
	"testing"
	"time"

	"github.com/btcsuite/btcd/chaincfg"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

func watchTestCosigner(t *testing.T, mnemonic string, account uint32, held bool) MultisigCosigner {
	t.Helper()
	d, err := DeriveKeystore(context.Background(), KeystoreSource{Mnemonic: mnemonic}, "wsh", true, account, "", &chaincfg.RegressionNetParams)
	require.NoError(t, err)
	c := MultisigCosigner{Xpub: d.Xpub, Fingerprint: d.Fingerprint, OriginPath: d.OriginPath}
	if held {
		c.Mnemonic = mnemonic
	}
	return c
}

func TestMultisigWatchImportsWatchTheWalletAddresses(t *testing.T) {
	net := &chaincfg.RegressionNetParams
	const held = "legal winner thank year wave sausage worth useful legal winner thank yellow"
	const pasted = "abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about"
	w := &WalletData{
		ScriptType: "wsh",
		Imported:   true,
		Multisig: &MultisigWalletData{M: 2, N: 2, Cosigners: []MultisigCosigner{
			watchTestCosigner(t, held, 0, true),
			watchTestCosigner(t, pasted, 1, false),
		}},
	}

	imports, err := MultisigWatchImports(w, net)
	require.NoError(t, err)
	require.Len(t, imports, 2)
	assert.False(t, imports[0].Internal)
	assert.True(t, imports[1].Internal)

	for _, imp := range imports {
		assert.NotContains(t, imp.Desc, "prv", "a watch descriptor holds no private key")
		assert.NotContains(t, imp.Desc, "'", "a ' ends a single-quoted shell argument")
		assert.Equal(t, int64(0), imp.Timestamp, "keys of unknown age scan from genesis")
		for _, c := range w.Multisig.Cosigners {
			assert.Contains(t, imp.Desc, "["+c.Fingerprint+"/"+strings.ReplaceAll(c.OriginPath, "'", "h")+"]")
		}
	}
	receive, err := stripDescriptorChecksum(imports[0].Desc)
	require.NoError(t, err)
	change, err := stripDescriptorChecksum(imports[1].Desc)
	require.NoError(t, err)
	assert.Equal(t, strings.ReplaceAll(receive, "/0/*", "/1/*"), change)

	watched, err := ParseDescriptor(imports[0].Desc)
	require.NoError(t, err)
	signing, err := multisigDescriptor(w, "", net)
	require.NoError(t, err)
	for _, isChange := range []bool{false, true} {
		for index := uint32(0); index < 3; index++ {
			got, _, err := watched.DeriveScript(isChange, index, net)
			require.NoError(t, err)
			want, _, err := signing.DeriveScript(isChange, index, net)
			require.NoError(t, err)
			assert.Equal(t, want.address.EncodeAddress(), got.address.EncodeAddress())
		}
	}
}

func TestMultisigWatchImportsScanFromTheBirthOfMintedKeys(t *testing.T) {
	born := time.Unix(1_700_000_000, 0)
	w := &WalletData{
		ScriptType: "wsh",
		CreatedAt:  born,
		Multisig: &MultisigWalletData{M: 1, N: 1, Cosigners: []MultisigCosigner{
			watchTestCosigner(t, "legal winner thank year wave sausage worth useful legal winner thank yellow", 0, true),
		}},
	}
	imports, err := MultisigWatchImports(w, &chaincfg.RegressionNetParams)
	require.NoError(t, err)
	for _, imp := range imports {
		assert.Equal(t, born.Unix(), imp.Timestamp)
	}
}
