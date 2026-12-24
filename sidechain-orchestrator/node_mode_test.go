package orchestrator

import (
	"os"
	"path/filepath"
	"testing"

	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/config"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

// A fresh install has no file, so the app must ask before it boots anything.
func TestNodeModeStartsUnset(t *testing.T) {
	assert.Equal(t, NodeModeUnset, ReadNodeMode(t.TempDir(), config.NetworkSignet))
}

func TestNodeModeRoundTrips(t *testing.T) {
	dir := t.TempDir()
	require.NoError(t, WriteNodeMode(dir, config.NetworkSignet, NodeModeLight))
	assert.Equal(t, NodeModeLight, ReadNodeMode(dir, config.NetworkSignet))

	require.NoError(t, WriteNodeMode(dir, config.NetworkSignet, NodeModeFull))
	assert.Equal(t, NodeModeFull, ReadNodeMode(dir, config.NetworkSignet))
}

func TestNodeModeIsPerNetwork(t *testing.T) {
	dir := t.TempDir()
	require.NoError(t, WriteNodeMode(dir, config.NetworkECash, NodeModeLight))
	require.NoError(t, WriteNodeMode(dir, config.NetworkSignet, NodeModeFull))

	assert.Equal(t, NodeModeLight, ReadNodeMode(dir, config.NetworkECash))
	assert.Equal(t, NodeModeFull, ReadNodeMode(dir, config.NetworkSignet))
	assert.Equal(t, NodeModeUnset, ReadNodeMode(dir, config.NetworkMainnet))
}

// A present install keeps its one mode on every network, and a pick on one
// network leaves the others on it.
func TestOldNodeModeFileHoldsEveryNetwork(t *testing.T) {
	dir := t.TempDir()
	require.NoError(t, os.WriteFile(filepath.Join(dir, nodeModeFileName), []byte("light"), 0o644))
	for _, network := range config.AllNetworks() {
		assert.Equal(t, NodeModeLight, ReadNodeMode(dir, network), network)
	}

	require.NoError(t, WriteNodeMode(dir, config.NetworkSignet, NodeModeFull))
	assert.Equal(t, NodeModeFull, ReadNodeMode(dir, config.NetworkSignet))
	assert.Equal(t, NodeModeLight, ReadNodeMode(dir, config.NetworkECash))
	assert.Equal(t, NodeModeLight, ReadNodeMode(dir, config.NetworkMainnet))
}

func TestWriteNodeModeRejectsUnset(t *testing.T) {
	require.Error(t, WriteNodeMode(t.TempDir(), config.NetworkSignet, NodeModeUnset))
	require.Error(t, WriteNodeMode(t.TempDir(), config.NetworkSignet, NodeMode("half")))
}

// A damaged file must make the app ask again, not boot the wrong stack.
func TestDamagedNodeModeReadsAsUnset(t *testing.T) {
	dir := t.TempDir()
	require.NoError(t, os.WriteFile(filepath.Join(dir, nodeModeFileName), []byte("garbage"), 0o644))
	assert.Equal(t, NodeModeUnset, ReadNodeMode(dir, config.NetworkSignet))
}

func TestNodeModeFollowsTheCurrentNetwork(t *testing.T) {
	setTestHome(t)
	o := New(t.TempDir(), "signet", t.TempDir(), AllDefaults(), testLogger(t))
	require.NoError(t, WriteNodeMode(o.BitwindowDir, config.NetworkECash, NodeModeLight))
	require.NoError(t, WriteNodeMode(o.BitwindowDir, config.NetworkSignet, NodeModeFull))
	assert.Equal(t, NodeModeFull, o.NodeMode())

	o.setNetwork("ecash")
	assert.Equal(t, NodeModeLight, o.NodeMode())
}

// Regtest serves no Esplora, so the stored mode never applies there. An unset
// mode must read as full too, or the app asks a question regtest cannot answer.
func TestNodeModeForNetworkForcesFullWhereNoEsplora(t *testing.T) {
	assert.Equal(t, NodeModeFull, NodeModeForNetwork(NodeModeLight, config.NetworkRegtest))
	assert.Equal(t, NodeModeFull, NodeModeForNetwork(NodeModeLight, config.NetworkTestnet))
	assert.Equal(t, NodeModeFull, NodeModeForNetwork(NodeModeUnset, config.NetworkRegtest))
	assert.Equal(t, NodeModeFull, NodeModeForNetwork(NodeModeUnset, config.NetworkTestnet))
	assert.Equal(t, NodeModeLight, NodeModeForNetwork(NodeModeLight, config.NetworkMainnet))
	assert.Equal(t, NodeModeUnset, NodeModeForNetwork(NodeModeUnset, config.NetworkMainnet))
}
