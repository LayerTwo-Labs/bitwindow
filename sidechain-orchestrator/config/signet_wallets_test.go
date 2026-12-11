package config

import (
	"encoding/binary"
	"os"
	"path/filepath"
	"testing"

	"github.com/rs/zerolog"
	"github.com/stretchr/testify/require"
)

const (
	catalogSignetMagic = 0x855620c3
	oldSignetMagic     = 0x13182df0
)

func TestSignetMessageStart(t *testing.T) {
	for challenge, want := range map[string]uint32{
		"001442016c7be29dcc0f977f93e70fb5acccbb90bd2c": catalogSignetMagic,
		"00148835832e28c816b7acd8fdb19772ab2199603a56": oldSignetMagic,
	} {
		got, err := SignetMessageStart(challenge)
		require.NoError(t, err)
		require.Equal(t, want, got, challenge)
	}
}

func writeSQLiteWallet(t *testing.T, path string, appID uint32) {
	t.Helper()
	header := make([]byte, 512)
	copy(header, sqliteHeader)
	binary.BigEndian.PutUint32(header[68:72], appID)
	require.NoError(t, os.MkdirAll(filepath.Dir(path), 0o755))
	require.NoError(t, os.WriteFile(path, header, 0o600))
}

func TestParkForeignSignetWallets(t *testing.T) {
	netDir := t.TempDir()
	walletDir := filepath.Join(netDir, "wallets")
	retired := walletDir + "-retired"

	writeSQLiteWallet(t, filepath.Join(walletDir, "foreign", "wallet.dat"), oldSignetMagic)
	writeSQLiteWallet(t, filepath.Join(walletDir, "clash", "wallet.dat"), oldSignetMagic)
	writeSQLiteWallet(t, filepath.Join(walletDir, "current", "wallet.dat"), catalogSignetMagic)
	require.NoError(t, os.MkdirAll(filepath.Join(walletDir, "bdb"), 0o755))
	require.NoError(t, os.WriteFile(filepath.Join(walletDir, "bdb", "wallet.dat"), make([]byte, 4096), 0o600))
	require.NoError(t, os.MkdirAll(filepath.Join(retired, "clash-13182df0"), 0o755))

	require.NoError(t, parkForeignSQLiteWallets(walletDir, retired, catalogSignetMagic, zerolog.Nop()))

	require.NoDirExists(t, filepath.Join(walletDir, "foreign"))
	require.FileExists(t, filepath.Join(retired, "foreign-13182df0", "wallet.dat"))
	require.NoDirExists(t, filepath.Join(walletDir, "clash"))
	require.FileExists(t, filepath.Join(retired, "clash-13182df0-1", "wallet.dat"))
	require.FileExists(t, filepath.Join(walletDir, "current", "wallet.dat"))
	require.FileExists(t, filepath.Join(walletDir, "bdb", "wallet.dat"))
}

func TestParkForeignSignetRootWallet(t *testing.T) {
	netDir := t.TempDir()
	writeSQLiteWallet(t, filepath.Join(netDir, "wallet.dat"), oldSignetMagic)
	require.NoError(t, os.WriteFile(filepath.Join(netDir, "wallet.dat-journal"), []byte("j"), 0o600))

	walletDir, err := coreWalletDir(netDir, "")
	require.NoError(t, err)
	require.Equal(t, netDir, walletDir)

	retired := walletDir + "-retired"
	require.NoError(t, parkForeignSQLiteWallets(walletDir, retired, catalogSignetMagic, zerolog.Nop()))

	require.NoFileExists(t, filepath.Join(netDir, "wallet.dat"))
	require.FileExists(t, filepath.Join(retired, "default-13182df0", "wallet.dat"))
	require.FileExists(t, filepath.Join(retired, "default-13182df0", "wallet.dat-journal"))
}
