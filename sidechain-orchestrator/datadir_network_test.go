package orchestrator

import (
	"context"
	"encoding/hex"
	"os"
	"path/filepath"
	"runtime"
	"testing"

	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/config"
	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/config/netcatalog"
	"github.com/stretchr/testify/require"
)

// fullModeInstall builds an install that runs Core. Full mode is the one mode
// that reads these blocks, so it is the mode where a mismatch counts.
func fullModeInstall(t *testing.T) *Orchestrator {
	t.Helper()
	o := parkInstall(t)
	for _, network := range config.AllNetworks() {
		require.NoError(t, WriteNodeMode(o.BitwindowDir, network, NodeModeFull))
	}
	return o
}

// writeBlockFile puts one record of a network magic into a blocks directory.
func writeBlockFile(t *testing.T, root, magic string) {
	t.Helper()
	writeBlockFileAs(t, root, "blk00000.dat", magic)
}

func writeBlockFileAs(t *testing.T, root, name, magic string) {
	t.Helper()
	blocks := filepath.Join(root, "blocks")
	require.NoError(t, os.MkdirAll(blocks, 0o700))
	header, err := hex.DecodeString(magic)
	require.NoError(t, err)
	record := append(header, 80, 0, 0, 0)
	record = append(record, make([]byte, 80)...)
	require.NoError(t, os.WriteFile(filepath.Join(blocks, name), record, 0o600))
}

// The blocks name the chain, so a datadir from another network says so before a
// rollback throws the balance away.
func TestReadDatadirNetworkNamesTheBlocks(t *testing.T) {
	cat := netcatalog.Embedded()
	bitcoin, ok := cat.ByID("bitcoin")
	require.True(t, ok)

	o := fullModeInstall(t)
	o.setNetwork(string(config.NetworkECash))
	o.BitcoinConf.Network = config.NetworkECash
	o.Catalog = cat
	writeBlockFile(t, o.BitcoinConf.DataDir(), bitcoin.NetworkMagic)

	out, err := o.ReadDatadirNetwork(context.Background())
	require.NoError(t, err)
	require.Equal(t, bitcoin.NetworkMagic, out.Magic)
	require.Equal(t, "bitcoin", out.DetectedID)
	require.Equal(t, netcatalog.ECashID, out.SelectedID)
	require.True(t, out.Mismatch)
}

// The blocks of the network the app runs report no mismatch.
func TestReadDatadirNetworkAgreesWithThePick(t *testing.T) {
	cat := netcatalog.Embedded()
	ecash, ok := cat.ByID(netcatalog.ECashID)
	require.True(t, ok)

	o := fullModeInstall(t)
	o.setNetwork(string(config.NetworkECash))
	o.BitcoinConf.Network = config.NetworkECash
	o.Catalog = cat
	writeBlockFile(t, o.BitcoinConf.DataDir(), ecash.NetworkMagic)

	out, err := o.ReadDatadirNetwork(context.Background())
	require.NoError(t, err)
	require.False(t, out.Mismatch)
	require.Equal(t, netcatalog.ECashID, out.DetectedID)
}

// The slot and its catalog row carry different names. A mainnet install must
// not read its own blocks as another network.
func TestReadDatadirNetworkAcceptsMainnetBlocks(t *testing.T) {
	cat := netcatalog.Embedded()
	bitcoin, ok := cat.ByID("bitcoin")
	require.True(t, ok)

	o := fullModeInstall(t)
	o.setNetwork(string(config.NetworkMainnet))
	o.BitcoinConf.Network = config.NetworkMainnet
	o.Catalog = cat
	writeBlockFile(t, o.BitcoinConf.DataDir(), bitcoin.NetworkMagic)

	out, err := o.ReadDatadirNetwork(context.Background())
	require.NoError(t, err)
	require.Equal(t, "bitcoin", out.DetectedID)
	require.False(t, out.Mismatch, "mainnet blocks under a mainnet pick agree")
}

// Core keeps the blocks of every other network under that network's directory.
func TestReadDatadirNetworkReadsTheNetworkDirectory(t *testing.T) {
	cat := netcatalog.Embedded()
	bitcoin, ok := cat.ByID("bitcoin")
	require.True(t, ok)

	o := fullModeInstall(t)
	o.setNetwork(string(config.NetworkSignet))
	o.BitcoinConf.Network = config.NetworkSignet
	o.Catalog = cat
	writeBlockFile(t, o.BitcoinConf.DataDir(), bitcoin.NetworkMagic)

	out, err := o.ReadDatadirNetwork(context.Background())
	require.NoError(t, err)
	require.Equal(t, "bitcoin", out.DetectedID, "the walk must read <root>/signet/blocks")
	require.True(t, out.Mismatch, "mainnet blocks under a signet pick disagree")
}

// Core adds the network subdirectory under an explicit blocksdir, so the walk
// must read <blocksdir>/signet/blocks.
func TestReadDatadirNetworkObeysBlocksdir(t *testing.T) {
	cat := netcatalog.Embedded()
	bitcoin, ok := cat.ByID("bitcoin")
	require.True(t, ok)

	o := fullModeInstall(t)
	o.setNetwork(string(config.NetworkSignet))
	o.BitcoinConf.Network = config.NetworkSignet
	o.Catalog = cat
	blocksdir := t.TempDir()
	o.BitcoinConf.Config.SetSetting("blocksdir", blocksdir, "signet")
	writeBlockFile(t, filepath.Join(blocksdir, "signet"), bitcoin.NetworkMagic)

	out, err := o.ReadDatadirNetwork(context.Background())
	require.NoError(t, err)
	require.Equal(t, "bitcoin", out.DetectedID)
}

// A datadir with no blocks names no network, so the answer carries no mismatch
// and the app clears whatever it said before.
func TestReadDatadirNetworkReportsAnEmptyDatadir(t *testing.T) {
	o := fullModeInstall(t)
	o.setNetwork(string(config.NetworkECash))
	o.BitcoinConf.Network = config.NetworkECash
	o.Catalog = netcatalog.Embedded()
	require.NoError(t, os.MkdirAll(filepath.Join(o.BitcoinConf.DataDir(), "blocks"), 0o700))

	out, err := o.ReadDatadirNetwork(context.Background())
	require.NoError(t, err)
	require.Empty(t, out.Magic)
	require.Empty(t, out.DetectedID)
	require.False(t, out.Mismatch)
}

// A user can point two datadir groups at one place through a link, and the
// names then differ although Core reads the same blocks.
func TestSameDirReadsThroughALink(t *testing.T) {
	if runtime.GOOS == "windows" {
		t.Skip("a link needs a privilege on windows")
	}
	real := t.TempDir()
	link := filepath.Join(t.TempDir(), "blocks")
	require.NoError(t, os.Symlink(real, link))

	require.True(t, sameDir(real, link))
	require.True(t, sameDir(real, real))
	require.False(t, sameDir(real, t.TempDir()))
	require.False(t, sameDir(real, filepath.Join(real, "nothing")), "a path that is absent stays apart")
}

// The catalog lists no regtest row, because nothing is deployed for it. The
// picker offers regtest, so its blocks name it.
func TestReadDatadirNetworkNamesRegtestBlocks(t *testing.T) {
	o := fullModeInstall(t)
	o.setNetwork(string(config.NetworkSignet))
	o.BitcoinConf.Network = config.NetworkSignet
	o.Catalog = netcatalog.Embedded()
	writeBlockFile(t, o.BitcoinConf.DataDir(), regtestMagic)

	out, err := o.ReadDatadirNetwork(context.Background())
	require.NoError(t, err)
	require.Equal(t, "regtest", out.DetectedID)
	require.Equal(t, "Regtest", out.DetectedName)
	require.True(t, out.Mismatch)
}

// A regtest install reads its own blocks, so it gets no warning.
func TestReadDatadirNetworkAgreesWithRegtest(t *testing.T) {
	o := fullModeInstall(t)
	o.setNetwork(string(config.NetworkRegtest))
	o.BitcoinConf.Network = config.NetworkRegtest
	o.Catalog = netcatalog.Embedded()
	writeBlockFile(t, o.BitcoinConf.DataDir(), regtestMagic)

	out, err := o.ReadDatadirNetwork(context.Background())
	require.NoError(t, err)
	require.Equal(t, "regtest", out.SelectedID)
	require.False(t, out.Mismatch)
}

// Core keeps one blocks directory per chain, so a switch to another chain
// reads another one and leaves these blocks where they are.
func TestReadDatadirNetworkReportsAnUnreadableSwitch(t *testing.T) {
	cat := netcatalog.Embedded()
	bitcoin, ok := cat.ByID("bitcoin")
	require.True(t, ok)

	o := fullModeInstall(t)
	o.setNetwork(string(config.NetworkSignet))
	o.BitcoinConf.Network = config.NetworkSignet
	o.Catalog = cat
	writeBlockFile(t, o.BitcoinConf.DataDir(), bitcoin.NetworkMagic)

	out, err := o.ReadDatadirNetwork(context.Background())
	require.NoError(t, err)
	require.True(t, out.Mismatch)
	require.False(t, out.SwitchReadsBlocks, "bitcoin reads <root>/blocks, and these sit under signet")
}

// A datadir with no blocks directory names no network, so the app shows no
// warning and the caller reads an empty answer.
func TestReadDatadirNetworkAcceptsAnAbsentBlocksDir(t *testing.T) {
	o := fullModeInstall(t)
	o.setNetwork(string(config.NetworkECash))
	o.BitcoinConf.Network = config.NetworkECash
	o.Catalog = netcatalog.Embedded()

	out, err := o.ReadDatadirNetwork(context.Background())
	require.NoError(t, err)
	require.False(t, out.Mismatch)
	require.Empty(t, out.DetectedID)
}

// One end carries a magic no network in hand names. The published catalog names
// the networks that came after this build, so the caller asks again rather than
// warn about a directory it cannot describe.
func TestReadDatadirNetworkKeepsQuietOnAnUnknownEnd(t *testing.T) {
	cat := netcatalog.Embedded()
	ecash, ok := cat.ByID(netcatalog.ECashID)
	require.True(t, ok)

	o := fullModeInstall(t)
	o.setNetwork(string(config.NetworkECash))
	o.BitcoinConf.Network = config.NetworkECash
	o.Catalog = cat
	writeBlockFileAs(t, o.BitcoinConf.DataDir(), "blk00000.dat", "eca5ff04")
	writeBlockFileAs(t, o.BitcoinConf.DataDir(), "blk00001.dat", ecash.NetworkMagic)

	out, err := o.ReadDatadirNetwork(context.Background())
	require.NoError(t, err)
	require.False(t, out.Mixed)
	require.False(t, out.Mismatch)
	// The caller reads the empty name beside the magic and asks again.
	require.Equal(t, "eca5ff04", out.FirstMagic)
	require.Empty(t, out.FirstID)
}

// Core never starts in light mode, so no process reads these blocks and the
// balance comes from the remote chain source. A switch there moves the pick and
// leaves the files, by design, so a warning about them helps nobody.
func TestReadDatadirNetworkKeepsQuietInLightMode(t *testing.T) {
	cat := netcatalog.Embedded()
	bitcoin, ok := cat.ByID("bitcoin")
	require.True(t, ok)

	o := parkInstall(t)
	o.setNetwork(string(config.NetworkECash))
	o.BitcoinConf.Network = config.NetworkECash
	o.Catalog = cat
	writeBlockFile(t, o.BitcoinConf.DataDir(), bitcoin.NetworkMagic)

	require.NoError(t, WriteNodeMode(o.BitwindowDir, config.Network(o.CurrentNetwork()), NodeModeLight))
	out, err := o.ReadDatadirNetwork(context.Background())
	require.NoError(t, err)
	require.False(t, out.Mismatch, "no node reads these blocks")
	require.Equal(t, "bitcoin", out.DetectedID, "the facts stay")
	require.Equal(t, netcatalog.ECashID, out.SelectedID)

	// A fresh install has no mode file, and it boots nothing while it asks the
	// user, so the warning waits for that answer.
	require.NoError(t, os.Remove(filepath.Join(o.BitwindowDir, "node_mode")))
	require.Equal(t, NodeModeUnset, o.NodeMode())
	out, err = o.ReadDatadirNetwork(context.Background())
	require.NoError(t, err)
	require.False(t, out.Mismatch)

	// Full mode reads them, so the warning stands there.
	require.NoError(t, WriteNodeMode(o.BitwindowDir, config.Network(o.CurrentNetwork()), NodeModeFull))
	out, err = o.ReadDatadirNetwork(context.Background())
	require.NoError(t, err)
	require.True(t, out.Mismatch)
}
