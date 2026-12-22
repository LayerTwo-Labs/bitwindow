package orchestrator

import (
	"context"
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"testing"
	"time"

	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/config"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

// fakeEnforcer refuses a validator database that holds an "old" file, with the
// wrapped text of enforcer 1.1.0, and serves when there is none.
const fakeEnforcer = `#!/bin/sh
echo run >> "$HOME_DIR/runs"
[ -f "$HOME_DIR/slow" ] && sleep 1
if [ -f "$HOME_DIR/$CHAIN/validator/old" ] || [ -f "$HOME_DIR/always" ]; then
  cat >&2 <<EOF
Error:   × validator database at '/Users/u/Library/Application Support/
  │ bip300301_enforcer/$CHAIN/validator/bitcoin.mdb' is
  │ incompatible; delete it and re-sync from scratch

EOF
  exit 1
fi
exec sleep 30
`

type fakeEnforcerRun struct {
	o         *Orchestrator
	root      string
	validator string
	wallet    string
}

func newFakeEnforcerRun(t *testing.T) fakeEnforcerRun {
	t.Helper()
	if runtime.GOOS == "windows" {
		t.Skip("the fake enforcer is a shell script")
	}
	o := newTestOrchestrator(t)
	t.Cleanup(func() {
		_ = o.process.StopAll(context.Background(), true)
		o.process.WaitForExit("enforcer", 5*time.Second)
	})
	cfg, err := o.getConfig("enforcer")
	require.NoError(t, err)
	cfg.DownloadURLs = nil
	cfg.Files = nil
	o.UpdateConfigs([]BinaryConfig{cfg})
	o.getOrCreateMonitor("enforcer", &mockChecker{}, enforcerStartupPatterns)

	root := config.EnforcerDirs.RootDir()
	chain := config.EnforcerChainDir(config.NetworkFromString(o.CurrentNetwork()))
	run := fakeEnforcerRun{
		o:         o,
		root:      root,
		validator: filepath.Join(root, chain, "validator"),
		wallet:    filepath.Join(root, chain, "wallet"),
	}
	for _, dir := range []string{run.validator, run.wallet} {
		require.NoError(t, os.MkdirAll(dir, 0o755))
		require.NoError(t, os.WriteFile(filepath.Join(dir, "old"), nil, 0o644))
	}

	binPath := BinaryPath(o.DataDir, cfg.BinaryName)
	require.NoError(t, os.MkdirAll(filepath.Dir(binPath), 0o755))
	script := "#!/bin/sh\nHOME_DIR='" + root + "'\nCHAIN='" + chain + "'\n" + fakeEnforcer
	require.NoError(t, os.WriteFile(binPath, []byte(script), 0o755))
	return run
}

func (r fakeEnforcerRun) start(t *testing.T) error {
	t.Helper()
	prefetched := make(chan error)
	close(prefetched)
	ctx, cancel := context.WithTimeout(context.Background(), 20*time.Second)
	defer cancel()
	return r.o.startEnforcerWhenReady(ctx, StartOpts{}, prefetched)
}

// runs returns one line per start. It is empty before the first one.
func (r fakeEnforcerRun) runs() string {
	raw, err := os.ReadFile(filepath.Join(r.root, "runs"))
	if err != nil {
		return ""
	}
	return string(raw)
}

func (r fakeEnforcerRun) requireRebuilt(t *testing.T) {
	t.Helper()
	require.Eventually(t, func() bool {
		return r.runs() == "run\nrun\n" && r.o.process.IsRunning("enforcer") &&
			!strings.Contains(r.o.monitor("enforcer").ConnectionError(), "validator database")
	}, 15*time.Second, 20*time.Millisecond)
	assert.NoFileExists(t, filepath.Join(r.validator, "old"))
	assert.FileExists(t, filepath.Join(r.wallet, "old"))
}

func TestStartEnforcerWhenReadyRebuildsARefusedDatabase(t *testing.T) {
	r := newFakeEnforcerRun(t)
	require.NoError(t, r.start(t))
	r.requireRebuilt(t)
}

func TestStartEnforcerWhenReadyRebuildsAfterALateRefusal(t *testing.T) {
	r := newFakeEnforcerRun(t)
	require.NoError(t, os.WriteFile(filepath.Join(r.root, "slow"), nil, 0o644))
	require.NoError(t, r.start(t))
	r.requireRebuilt(t)
}

func TestStartEnforcerWhenReadyRebuildsOneTime(t *testing.T) {
	r := newFakeEnforcerRun(t)
	require.NoError(t, os.WriteFile(filepath.Join(r.root, "always"), nil, 0o644))

	if err := r.start(t); err != nil {
		require.ErrorContains(t, err, "validator database at")
	}
	require.Eventually(t, func() bool {
		return r.runs() == "run\nrun\n" && !r.o.process.IsRunning("enforcer")
	}, 15*time.Second, 20*time.Millisecond)
	require.Never(t, func() bool { return r.runs() != "run\nrun\n" }, time.Second, 50*time.Millisecond)
}

// A refusal on one network must not delete the database of the next one.
func TestStartKeepsTheDatabaseOfAnotherNetwork(t *testing.T) {
	r := newFakeEnforcerRun(t)
	require.NoError(t, os.WriteFile(filepath.Join(r.root, "always"), nil, 0o644))
	if err := r.start(t); err != nil {
		require.ErrorContains(t, err, "validator database at")
	}
	require.Eventually(t, func() bool {
		return r.runs() == "run\nrun\n" && !r.o.process.IsRunning("enforcer")
	}, 15*time.Second, 20*time.Millisecond)

	other := filepath.Join(r.root, config.EnforcerChainDir(config.NetworkECash), "validator")
	require.NoError(t, os.MkdirAll(other, 0o755))
	r.o.setNetwork(string(config.NetworkECash))
	require.NoError(t, r.o.wipeRefusedEnforcerDB())
	assert.DirExists(t, other)
}

func TestRefusesEnforcerDB(t *testing.T) {
	wrapped := filepath.FromSlash("Error:   × validator database at `/Users/u/Library/Application Support/\n  │ bip300301_enforcer/ecash/mainnet/validator/bitcoin.mdb` is incompatible;\n  │ delete it and re-sync from scratch")
	split := filepath.FromSlash("Error:   × validator database at `/home/u/bip300301_enforcer/ecash/mainnet/validator/\n  │ bitcoin.mdb` is\n  │ incompatible; delete it and re-sync from scratch")
	assert.True(t, refusesEnforcerDB(wrapped, config.NetworkECash))
	assert.True(t, refusesEnforcerDB(split, config.NetworkECash))
	assert.False(t, refusesEnforcerDB(wrapped, config.NetworkMainnet))
	assert.False(t, refusesEnforcerDB(wrapped, config.NetworkSignet))
	assert.False(t, refusesEnforcerDB("Error: Bitcoin Core version is incompatible", config.NetworkECash))
}
