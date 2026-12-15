package wallet

import (
	"encoding/hex"
	"fmt"
	"testing"

	"connectrpc.com/connect/v2"
	"github.com/btcsuite/btcd/chaincfg"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

func requireSameKeys(t *testing.T, err error, name string) {
	t.Helper()
	require.Error(t, err)
	assert.Equal(t, connect.CodeAlreadyExists, connect.CodeOf(err))
	assert.Contains(t, err.Error(), fmt.Sprintf("wallet %q has these keys already", name))
}

func testAccountKeys(t *testing.T) (xprv, xpub string) {
	t.Helper()
	seedHex := hex.EncodeToString(MnemonicToSeed(testMnemonic, ""))
	xprv, xpub, err := DeriveAccountXprv(seedHex, "m/84'/1'/0'", &chaincfg.RegressionNetParams)
	require.NoError(t, err)
	return xprv, xpub
}

func TestASeedThatIsAWalletAlreadyMakesNoSecondWallet(t *testing.T) {
	svc := newTestService(t)
	_, err := svc.GenerateWallet("First", testMnemonic, "", nil)
	require.NoError(t, err)

	_, err = svc.GenerateWallet("Second", testMnemonic, "", nil)
	requireSameKeys(t, err, "First")
	_, err = svc.CreateElectrumWallet("Second", nil, nil, testMnemonic, "", "", "native-segwit", 0, "")
	requireSameKeys(t, err, "First")
	_, err = svc.GenerateWalletWithPath("Taproot", testMnemonic, "", 0, "", "taproot", nil)
	requireSameKeys(t, err, "First")
	_, err = svc.GenerateWalletWithPath("Explicit", testMnemonic, "", 0, "m/84'/1'/0'", "", nil)
	requireSameKeys(t, err, "First")
	xprv, xpub := testAccountKeys(t)
	_, err = svc.CreateDescriptorWallet("Account key", nil, "wpkh("+xprv+"/0/*)", WalletTypeBitcoinCore)
	requireSameKeys(t, err, "First")
	assert.Len(t, svc.ListWallets(), 1)
	_, err = svc.CreateElectrumWallet("Watch", nil, nil, "", "", xpub, "", 0, "")
	require.NoError(t, err, "a watch-only copy holds no key")

	_, err = svc.GenerateWallet("Passphrase", testMnemonic, "TREZOR", nil)
	require.NoError(t, err, "a passphrase makes other keys")
	_, err = svc.GenerateWalletWithPath("Account 1", testMnemonic, "", 1, "", "", nil)
	require.NoError(t, err, "another account holds other coins")
	_, err = svc.GenerateWalletWithPath("Legacy", testMnemonic, "", 0, "", "legacy", nil)
	require.NoError(t, err, "another address type holds other coins")
	_, err = svc.GenerateWalletWithPath("Nested", testMnemonic, "", 0, "", "nested-segwit", nil)
	require.NoError(t, err, "another address type holds other coins")
	assert.Len(t, svc.ListWallets(), 6)
}

func TestALegacyTwinTakesTheLegacyChain(t *testing.T) {
	svc := newTestService(t)
	first, err := svc.GenerateWallet("First", testMnemonic, "", nil)
	require.NoError(t, err)
	twin, err := svc.LegacyTwin(first)
	require.NoError(t, err)
	assert.Equal(t, []ScriptKind{ScriptNativeSegwit, ScriptTaproot, ScriptLegacy}, ReceiveKinds(first, twin))

	_, err = svc.GenerateWalletWithPath("Legacy 1", testMnemonic, "", 1, "", "legacy", nil)
	require.NoError(t, err)
	twin, err = svc.LegacyTwin(first)
	require.NoError(t, err)
	assert.False(t, twin, "a legacy wallet on another account holds other coins")

	legacy, err := svc.GenerateWalletWithPath("Legacy", testMnemonic, "", 0, "", "legacy", nil)
	require.NoError(t, err)
	twin, err = svc.LegacyTwin(first)
	require.NoError(t, err)
	assert.Equal(t, []ScriptKind{ScriptNativeSegwit, ScriptTaproot}, ReceiveKinds(first, twin))
	twin, err = svc.LegacyTwin(legacy)
	require.NoError(t, err)
	assert.Equal(t, []ScriptKind{ScriptLegacy}, ReceiveKinds(legacy, twin))
}

func TestALegacyAccountKeyIsALegacyTwin(t *testing.T) {
	svc := newTestService(t)
	first, err := svc.GenerateWallet("First", testMnemonic, "", nil)
	require.NoError(t, err)
	seedHex := hex.EncodeToString(MnemonicToSeed(testMnemonic, ""))
	xprv, xpub, err := DeriveAccountXprv(seedHex, "m/44'/1'/0'", &chaincfg.RegressionNetParams)
	require.NoError(t, err)

	_, err = svc.CreateElectrumWallet("Watch", nil, nil, "", "", "pkh("+xpub+"/0/*)", "", 0, "")
	require.NoError(t, err)
	twin, err := svc.LegacyTwin(first)
	require.NoError(t, err)
	assert.False(t, twin, "a watch-only copy cannot sign for the legacy chain")

	_, err = svc.CreateDescriptorWallet("Account key", nil, "pkh("+xprv+"/0/*)", WalletTypeElectrum)
	require.NoError(t, err)
	twin, err = svc.LegacyTwin(first)
	require.NoError(t, err)
	assert.True(t, twin)
}

func TestAWatchOnlyKeyThatIsAWalletAlreadyMakesNoSecondWallet(t *testing.T) {
	svc := newTestService(t)
	xprv, xpub := testAccountKeys(t)
	_, err := svc.CreateElectrumWallet("Watch", nil, nil, "", "", xpub, "", 0, "")
	require.NoError(t, err)

	_, err = svc.CreateElectrumWallet("Again", nil, nil, "", "", "wpkh("+xpub+"/0/*)", "", 0, "")
	requireSameKeys(t, err, "Watch")
	_, err = svc.CreateElectrumWallet("Taproot", nil, nil, "", "", "tr("+xpub+"/0/*)", "", 0, "")
	require.NoError(t, err, "another address type holds other coins")

	_, err = svc.CreateDescriptorWallet("Signer", nil, "wpkh("+xprv+"/0/*)", WalletTypeElectrum)
	require.NoError(t, err, "the private key signs, which the watch-only wallet cannot")
	_, err = svc.CreateDescriptorWallet("Signer again", nil, "wpkh("+xprv+"/0/*)", WalletTypeElectrum)
	requireSameKeys(t, err, "Signer")
	_, err = svc.CreateElectrumWallet("Watch again", nil, nil, "", "", xpub, "", 0, "")
	requireSameKeys(t, err, "Watch")
	assert.Len(t, svc.ListWallets(), 3)
}

func TestAHardwareWalletIsNotACopyOfAWatchOnlyWallet(t *testing.T) {
	svc := newTestService(t)
	_, xpub := testAccountKeys(t)
	_, err := svc.CreateElectrumWallet("Watch", nil, nil, "", "", xpub, "", 0, "")
	require.NoError(t, err)

	device, err := svc.CreateHardwareWallet("Device", nil, xpub, "", "trezor", "73c5da0a")
	require.NoError(t, err, "the device signs, which the watch-only wallet cannot")
	assert.Equal(t, "trezor", device.HardwareDeviceType())
	_, err = svc.CreateHardwareWallet("Device again", nil, xpub, "", "trezor", "73c5da0a")
	requireSameKeys(t, err, "Device")
	assert.Len(t, svc.ListWallets(), 2)
}

func TestAMultisigThatIsAWalletAlreadyMakesNoSecondWallet(t *testing.T) {
	svc := newTestService(t)
	net := &chaincfg.RegressionNetParams
	watch := []MultisigCosigner{
		multisigTestCosigner(t, net, 0, false),
		multisigTestCosigner(t, net, 1, false),
		multisigTestCosigner(t, net, 2, false),
	}
	_, err := svc.CreateMultisig(WalletTypeElectrum, "Group", nil, 2, 3, "wsh", watch)
	require.NoError(t, err)

	reordered := []MultisigCosigner{watch[2], watch[0], watch[1]}
	_, err = svc.CreateMultisig(WalletTypeBitcoinCore, "Again", nil, 2, 3, "wsh", reordered)
	requireSameKeys(t, err, "Group")
	_, err = svc.CreateMultisig(WalletTypeElectrum, "One of three", nil, 1, 3, "wsh", watch)
	require.NoError(t, err, "another threshold holds other coins")

	held := []MultisigCosigner{multisigTestCosigner(t, net, 0, true), watch[1], watch[2]}
	_, err = svc.CreateMultisig(WalletTypeElectrum, "Signer", nil, 2, 3, "wsh", held)
	require.NoError(t, err, "a held cosigner signs, which the watch-only group cannot")
	_, err = svc.CreateMultisig(WalletTypeElectrum, "Signer again", nil, 2, 3, "wsh", held)
	requireSameKeys(t, err, "Signer")

	device := []MultisigCosigner{watch[0], watch[1], watch[2]}
	device[2].HardwareDeviceType = "ledger"
	_, err = svc.CreateMultisig(WalletTypeElectrum, "Device", nil, 2, 3, "wsh", device)
	require.NoError(t, err, "a hardware cosigner signs, which the watch-only group cannot")
	assert.Len(t, svc.ListWallets(), 4)
}
