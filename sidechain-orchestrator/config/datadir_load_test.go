package config

import (
	"fmt"
	"os"
	"path/filepath"
	"testing"

	"github.com/stretchr/testify/require"
)

// TestLoadConfig_LeavesTheDataDirToTheCoreStart keeps a light-mode app quiet:
// only a Core start makes the datadir, so a reload never touches it.
func TestLoadConfig_LeavesTheDataDirToTheCoreStart(t *testing.T) {
	home := t.TempDir()
	t.Setenv("HOME", home)
	t.Setenv("USERPROFILE", home)
	picked := t.TempDir()
	dir := filepath.Join(picked, "ecash")

	m := newTestConfManager(t)
	conf := fmt.Sprintf("# bitwindow-bitcoin-conf-version=%d\n\ndatadir=%s\n", BitcoinConfMigrationsVersion, dir)
	require.NoError(t, os.WriteFile(m.getBitWindowConfigPath(), []byte(conf), 0o644))
	require.NoError(t, m.LoadConfig(true))

	require.Equal(t, dir, m.DetectedDataDir)
	require.NoDirExists(t, dir)
}
