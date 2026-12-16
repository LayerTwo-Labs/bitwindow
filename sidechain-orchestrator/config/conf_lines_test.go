package config

import (
	"os"
	"path/filepath"
	"testing"

	"github.com/rs/zerolog"
	"github.com/stretchr/testify/require"
)

func TestCleanDataDir(t *testing.T) {
	abs := filepath.Join(t.TempDir(), "chain")
	for _, tc := range []struct {
		name, in, want string
		ok             bool
	}{
		{"empty", "  ", "", true},
		{"clean absolute", abs, abs, true},
		{"escaped space", filepath.Join(abs, `my\ chain`), filepath.Join(abs, "my chain"), true},
		{"line feed", abs + "\nblocknotify=touch /tmp/x", "", false},
		{"carriage return", abs + "\rx", "", false},
		{"nul", abs + "\x00", "", false},
		{"tab", abs + "\tx", "", false},
		{"relative", "chain", "", false},
		{"dot dot", abs + "/../x", "", false},
		{"trailing slash", abs + "/", "", false},
	} {
		t.Run(tc.name, func(t *testing.T) {
			got, err := CleanDataDir(tc.in)
			if !tc.ok {
				require.Error(t, err)
				return
			}
			require.NoError(t, err)
			require.Equal(t, tc.want, got)
		})
	}
}

func TestUpdateDataDirRefusesALineBreak(t *testing.T) {
	tmpDir := t.TempDir()
	m := newTestManager(tmpDir)
	m.Network = NetworkMainnet
	m.Config.SetSetting("chain", "main")
	require.NoError(t, m.SaveConfig())
	before, err := os.ReadFile(m.getBitWindowConfigPath())
	require.NoError(t, err)

	require.Error(t, m.UpdateDataDir(tmpDir+"\nblocknotify=touch /tmp/x", NetworkMainnet))

	after, err := os.ReadFile(m.getBitWindowConfigPath())
	require.NoError(t, err)
	require.Equal(t, string(before), string(after))
	require.NotContains(t, string(after), "blocknotify")
}

func TestConfWritersRefuseAControlCharacter(t *testing.T) {
	tmpDir := t.TempDir()

	m := newTestManager(tmpDir)
	m.Config.SetSetting("datadir", "/x\nblocknotify=touch /tmp/x")
	require.Error(t, m.SaveConfig())
	m.Config = NewBitcoinConfig()
	m.Config.SetSetting("rpcuser\nblocknotify", "x", "main")
	require.Error(t, m.SaveConfig())
	m.Config = NewBitcoinConfig()
	m.Config.SetGroupDatadir(DatadirGroupDefault, "/x\ry")
	require.Error(t, m.SaveConfig())
	_, err := os.Stat(m.getBitWindowConfigPath())
	require.ErrorIs(t, err, os.ErrNotExist)

	enforcer := &EnforcerConfManager{ConfigDir: tmpDir, Config: NewEnforcerConfig(), log: zerolog.Nop()}
	enforcer.Config.SetSetting("node-rpc-pass", "x\nwallet-auto-create=true")
	require.Error(t, enforcer.SaveConfig())

	sidechain := &SidechainConfManager{Config: NewGenericAppConfig(), log: zerolog.Nop()}
	sidechain.Config.SetSetting("datadir", "x\x00y")
	require.Error(t, sidechain.saveConfig())
}
