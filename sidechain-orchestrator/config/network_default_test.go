package config

import (
	"os"
	"path/filepath"
	"testing"

	"github.com/rs/zerolog"
	"github.com/stretchr/testify/require"
)

func isolateHome(t *testing.T) {
	t.Helper()
	SetHomeDir(t.TempDir())
	t.Cleanup(func() { SetHomeDir("") })
}

func writeBitwindowConf(t *testing.T, dir, content string) {
	t.Helper()
	require.NoError(t, os.WriteFile(filepath.Join(dir, bitwindowBitcoinConfFilename), []byte(content), 0o644))
}

// bootNetwork starts a conf manager the way drivechaind does and returns the
// network it runs, plus the network bitwindowd reads from the same file.
func bootNetwork(t *testing.T, dir string) (Network, Network) {
	t.Helper()
	m, err := NewBitcoinConfManager(dir, Network(DefaultNetwork), zerolog.Nop())
	require.NoError(t, err)
	resolved, err := ResolveNetwork(dir)
	require.NoError(t, err)
	return m.Network, resolved
}

func TestBootWithNoConfSelectsECash(t *testing.T) {
	isolateHome(t)
	dir := t.TempDir()

	booted, resolved := bootNetwork(t, dir)

	require.Equal(t, NetworkECash, booted)
	require.Equal(t, NetworkECash, resolved)
}

func TestBootWithNoStoredNetworkSelectsECash(t *testing.T) {
	isolateHome(t)
	dir := t.TempDir()
	writeBitwindowConf(t, dir, "# bitwindow-bitcoin-conf-version=15\nserver=1\n")

	booted, resolved := bootNetwork(t, dir)

	require.Equal(t, NetworkECash, booted)
	require.Equal(t, NetworkECash, resolved)
}

func TestBootWithUnreadableStoredNetworkSelectsECash(t *testing.T) {
	isolateHome(t)
	dir := t.TempDir()
	writeBitwindowConf(t, dir, "# bitwindow-bitcoin-conf-version=15\nchain=nosuchchain\n")

	booted, resolved := bootNetwork(t, dir)

	require.Equal(t, NetworkECash, booted)
	require.Equal(t, NetworkECash, resolved)
}

// The release before the catalog id switch marked an eCash conf with
// "ecash-<catalog id>" in [main].
func TestBootKeepsECashFromThePreviousRelease(t *testing.T) {
	isolateHome(t)
	dir := t.TempDir()
	writeBitwindowConf(t, dir, `# bitwindow-bitcoin-conf-version=15
uacomment=BitWindow-0.2
chain=main # current network

[main]
port=8301
rpcport=18302
uacomment=ecash-ecash
assumevalid=0000000000000000000000000000000000000000000000000000000000000000
minimumchainwork=0x00
listenonion=0
drivechain=1
fallbackfee=0.00021
`)

	booted, resolved := bootNetwork(t, dir)

	require.Equal(t, NetworkECash, booted)
	require.Equal(t, NetworkECash, resolved)
	saved, err := os.ReadFile(filepath.Join(dir, bitwindowBitcoinConfFilename))
	require.NoError(t, err)
	require.Equal(t, ECashUAComment, ParseBitcoinConfig(string(saved)).GetSetting("uacomment", "main"), "the migration writes the eCash marker back")
}

func TestBitwindowdReadsECashBeforeTheMigration(t *testing.T) {
	isolateHome(t)
	dir := t.TempDir()
	writeBitwindowConf(t, dir, `# bitwindow-bitcoin-conf-version=15
uacomment=BitWindow-0.2
chain=main # current network

[main]
port=8301
rpcport=18302
uacomment=ecash-ecash
drivechain=1
`)

	resolved, err := ResolveNetwork(dir)
	require.NoError(t, err)
	require.Equal(t, NetworkECash, resolved, "bitwindowd reads the conf before drivechaind migrates it")
	m, err := NewBitcoinConfManager(dir, Network(DefaultNetwork), zerolog.Nop())
	require.NoError(t, err)
	require.Equal(t, NetworkECash, m.Network)
}

func TestSelectedNetworkStaysAfterRestart(t *testing.T) {
	for _, n := range AllNetworks() {
		t.Run(string(n), func(t *testing.T) {
			isolateHome(t)
			dir := t.TempDir()
			m, err := NewBitcoinConfManager(dir, Network(DefaultNetwork), zerolog.Nop())
			require.NoError(t, err)
			if n != m.Network {
				require.NoError(t, m.UpdateNetwork(n))
			}

			booted, resolved := bootNetwork(t, dir)

			require.Equal(t, n, booted)
			require.Equal(t, n, resolved)
		})
	}
}
