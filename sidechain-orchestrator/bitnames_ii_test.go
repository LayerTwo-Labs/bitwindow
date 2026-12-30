package orchestrator

import (
	"os"
	"path/filepath"
	"testing"

	"github.com/rs/zerolog"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/config"
)

func bitNamesIIOrchestrator(t *testing.T, network config.Network) *Orchestrator {
	t.Helper()
	useTempHome(t)
	dir := t.TempDir()
	cfg, ok := BinaryConfigByName("bitnames")
	require.True(t, ok)
	return &Orchestrator{
		log:     zerolog.Nop(),
		Network: string(network),
		process: NewProcessManager(dir, NewPidFileManager(dir, zerolog.Nop()), zerolog.Nop()),
		configs: map[string]BinaryConfig{"bitnames": cfg},
	}
}

func setBitNamesIIBuild(t *testing.T) string {
	t.Helper()
	path := filepath.Join(t.TempDir(), "plain_bitnames_app")
	require.NoError(t, os.WriteFile(path, nil, 0o755))
	t.Setenv("ORCHESTRATOR_BITNAMES_II_BIN", path)
	return path
}

func TestBitNamesIIRunsTheLocalBuildUntilTheUserStopsIt(t *testing.T) {
	o := bitNamesIIOrchestrator(t, config.NetworkRegtest)
	path := setBitNamesIIBuild(t)
	oldDirs, _ := dirConfigOf(o.Configs()["bitnames"])
	require.NoError(t, o.selectBitNamesII())

	cfg, err := o.getConfig("bitnames")
	require.NoError(t, err)
	assert.Equal(t, "bitnames", cfg.Name)
	assert.Equal(t, 2, cfg.Slot)
	assert.Equal(t, cfg, o.Configs()["bitnames"])
	assert.False(t, cfg.Downloadable())
	bin, pid := o.process.resolvePaths(cfg, true)
	assert.Equal(t, path, bin)
	assert.Equal(t, BitNamesII, pid)
	dirs, ok := dirConfigOf(cfg)
	require.True(t, ok)
	assert.Equal(t, oldDirs.RootDir()+"_ii", dirs.RootDir())

	require.NoError(t, o.StopByUser(t.Context(), "bitnames", false))
	cfg, err = o.getConfig("bitnames")
	require.NoError(t, err)
	assert.Equal(t, "bitnames", cfg.BinaryName)
}

func TestBitNamesIIOpensItsOwnWindowOnItsOwnDatadir(t *testing.T) {
	o := bitNamesIIOrchestrator(t, config.NetworkRegtest)
	setBitNamesIIBuild(t)
	args := func() []string {
		cfg, err := o.getConfig("bitnames")
		require.NoError(t, err)
		opts := StartOpts{ForceBackend: true, TargetArgs: []string{"--zmq-addr=127.0.0.1:38002"}}
		require.NoError(t, o.appendSidechainArgs(t.Context(), cfg, &opts))
		return opts.TargetArgs
	}
	assert.Equal(t, []string{"--zmq-addr=127.0.0.1:38002", "--headless"}, args())
	require.NoError(t, o.selectBitNamesII())
	assert.Equal(t, []string{"--zmq-addr=127.0.0.1:26002", "--datadir=" + bitNamesIIDirs().RootDir()}, args())
}

func TestBitNamesIINeedsRegtestAndABuild(t *testing.T) {
	o := bitNamesIIOrchestrator(t, config.NetworkRegtest)
	t.Setenv("ORCHESTRATOR_BITNAMES_II_BIN", "")
	_, err := o.StartWithL1(t.Context(), BitNamesII, StartOpts{})
	require.ErrorContains(t, err, "ORCHESTRATOR_BITNAMES_II_BIN")
	t.Setenv("ORCHESTRATOR_BITNAMES_II_BIN", filepath.Join(t.TempDir(), "gone"))
	require.ErrorIs(t, o.selectBitNamesII(), os.ErrNotExist)

	setBitNamesIIBuild(t)
	signet := bitNamesIIOrchestrator(t, config.NetworkSignet)
	require.ErrorContains(t, signet.selectBitNamesII(), "only on regtest")
	assert.False(t, signet.bitNamesII.Load())
}
