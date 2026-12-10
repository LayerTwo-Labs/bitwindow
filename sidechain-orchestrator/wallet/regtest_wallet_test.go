package wallet

import (
	"testing"

	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/config"
	"github.com/btcsuite/btcd/chaincfg"
	"github.com/rs/zerolog"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

func regtestService(t *testing.T, dir string, network config.Network) *Service {
	t.Helper()
	svc := NewService(dir, zerolog.Nop())
	svc.SetNetwork(string(network))
	require.NoError(t, svc.Init())
	t.Cleanup(svc.Close)
	return svc
}

func TestRegtestMnemonicIsTheHashOfZero(t *testing.T) {
	m, err := RegtestMnemonic()
	require.NoError(t, err)
	assert.Equal(t, "garment guard super zebra manage organ grab excuse hockey hero force vessel", m)
}

func TestEnsureRegtestWalletCreatesOnRegtestWithNoWallet(t *testing.T) {
	svc := regtestService(t, t.TempDir(), config.NetworkRegtest)

	made, err := svc.EnsureRegtestWallet(nil)
	require.NoError(t, err)
	assert.True(t, made)
	assert.Equal(t, StateUnlocked, svc.State())
	w := svc.GetWalletByID(svc.ActiveWalletID())
	require.NotNil(t, w)
	assert.Equal(t, RegtestWalletName, w.Name)
	m, _ := RegtestMnemonic()
	assert.Equal(t, m, w.Master.Mnemonic)
	recipient, err := svc.CoinbaseRecipient(&chaincfg.RegressionNetParams)
	require.NoError(t, err)
	assert.Regexp(t, "^bcrt1", recipient)

	made, err = svc.EnsureRegtestWallet(nil)
	require.NoError(t, err)
	assert.False(t, made)
	assert.Len(t, svc.ListWallets(), 1)
}

func TestEnsureRegtestWalletSkipsOtherNetworks(t *testing.T) {
	for _, n := range []config.Network{config.NetworkSignet, config.NetworkMainnet, config.NetworkTestnet} {
		svc := regtestService(t, t.TempDir(), n)
		made, err := svc.EnsureRegtestWallet(nil)
		require.NoError(t, err)
		assert.False(t, made, n)
		assert.Equal(t, StateNoWallet, svc.State(), n)
	}
}

func TestEnsureRegtestWalletKeepsAnExistingWallet(t *testing.T) {
	dir := t.TempDir()
	first := regtestService(t, dir, config.NetworkSignet)
	_, err := first.GenerateWalletWithPath("Mine", "", "", 0, "", "", nil)
	require.NoError(t, err)
	first.Close()

	svc := regtestService(t, dir, config.NetworkRegtest)
	made, err := svc.EnsureRegtestWallet(nil)
	require.NoError(t, err)
	assert.False(t, made)
	require.Len(t, svc.ListWallets(), 1)
	assert.Equal(t, "Mine", svc.ListWallets()[0].Name)
}

func TestEnsureRegtestWalletKeepsALockedWallet(t *testing.T) {
	dir := t.TempDir()
	first := regtestService(t, dir, config.NetworkSignet)
	_, err := first.GenerateWalletWithPath("Mine", "", "", 0, "", "", nil)
	require.NoError(t, err)
	require.NoError(t, first.EncryptWallet("pw"))
	first.Close()

	svc := regtestService(t, dir, config.NetworkRegtest)
	require.Equal(t, StateLocked, svc.State())
	made, err := svc.EnsureRegtestWallet(nil)
	require.NoError(t, err)
	assert.False(t, made)
	assert.Equal(t, StateLocked, svc.State())
}
