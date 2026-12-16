package wallet

import (
	"testing"

	"github.com/rs/zerolog"
	"github.com/stretchr/testify/require"
)

func TestCheckPassword(t *testing.T) {
	svc := NewService(t.TempDir(), zerolog.New(zerolog.NewTestWriter(t)))
	require.NoError(t, svc.Init())
	t.Cleanup(svc.Close)
	_, err := svc.GenerateWallet("Check", "", "", testSlots)
	require.NoError(t, err)

	require.ErrorIs(t, svc.CheckPassword("pass"), ErrNotEncrypted)

	require.NoError(t, svc.EncryptWallet("pass"))
	require.NoError(t, svc.CheckPassword("pass"))
	require.ErrorIs(t, svc.CheckPassword("wrong"), ErrIncorrectPassword)
	require.Equal(t, StateUnlocked, svc.State())
}
