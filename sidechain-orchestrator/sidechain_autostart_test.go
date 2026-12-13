package orchestrator

import (
	"context"
	"errors"
	"os"
	"path/filepath"
	"slices"
	"sync"
	"sync/atomic"
	"testing"
	"time"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

// fakeSidechainStarts records the starts the auto-start asks for, and fails
// the names in fail.
type fakeSidechainStarts struct {
	mu      sync.Mutex
	started []string
	fail    map[string]error
}

func (f *fakeSidechainStarts) start(_ context.Context, name string) error {
	f.mu.Lock()
	defer f.mu.Unlock()
	f.started = append(f.started, name)
	return f.fail[name]
}

func (f *fakeSidechainStarts) names() []string {
	f.mu.Lock()
	defer f.mu.Unlock()
	names := slices.Clone(f.started)
	slices.Sort(names)
	return names
}

func enforcerSynced(context.Context) error { return nil }

func downloadSidechain(t *testing.T, o *Orchestrator, name string) {
	t.Helper()
	cfg, err := o.getConfig(name)
	require.NoError(t, err)
	path := BinaryPath(o.DataDir, cfg.BinaryName)
	require.NoError(t, os.MkdirAll(filepath.Dir(path), 0o755))
	require.NoError(t, os.WriteFile(path, []byte("daemon"), 0o755))
}

func TestAutoStartSidechainsStartsOnlyDownloaded(t *testing.T) {
	o := newTestOrchestrator(t)
	downloadSidechain(t, o, "thunder")
	downloadSidechain(t, o, "bitnames")
	starts := &fakeSidechainStarts{}

	require.NoError(t, o.autoStartSidechains(t.Context(), enforcerSynced, starts.start, time.Millisecond))

	assert.Equal(t, []string{"bitnames", "thunder"}, starts.names())
}

func TestAutoStartSidechainsWaitsForSyncedEnforcer(t *testing.T) {
	o := newTestOrchestrator(t)
	downloadSidechain(t, o, "thunder")
	starts := &fakeSidechainStarts{}
	var reads atomic.Int32
	syncedOnThirdRead := func(context.Context) error {
		if reads.Add(1) < 3 {
			if len(starts.names()) > 0 {
				t.Error("a sidechain started before the enforcer was synced")
			}
			return errors.New("enforcer is still syncing")
		}
		return nil
	}

	require.NoError(t, o.autoStartSidechains(t.Context(), syncedOnThirdRead, starts.start, time.Millisecond))

	assert.Equal(t, int32(3), reads.Load())
	assert.Equal(t, []string{"thunder"}, starts.names())
}

func TestAutoStartSidechainsStartsNothingWhileEnforcerSyncs(t *testing.T) {
	o := newTestOrchestrator(t)
	downloadSidechain(t, o, "thunder")
	starts := &fakeSidechainStarts{}
	ctx, cancel := context.WithTimeout(t.Context(), 50*time.Millisecond)
	defer cancel()
	syncing := func(context.Context) error { return errors.New("enforcer is still syncing") }

	err := o.autoStartSidechains(ctx, syncing, starts.start, time.Millisecond)

	require.ErrorIs(t, err, context.DeadlineExceeded)
	assert.Empty(t, starts.names())
}

func TestAutoStartSidechainsSkipsUserStopped(t *testing.T) {
	o := newTestOrchestrator(t)
	downloadSidechain(t, o, "thunder")
	downloadSidechain(t, o, "bitnames")
	require.NoError(t, o.StopByUser(t.Context(), "thunder", false))
	starts := &fakeSidechainStarts{}

	require.NoError(t, o.autoStartSidechains(t.Context(), enforcerSynced, starts.start, time.Millisecond))

	assert.Equal(t, []string{"bitnames"}, starts.names())
}

func TestAutoStartSidechainsSettingOff(t *testing.T) {
	o := newTestOrchestrator(t)
	downloadSidechain(t, o, "thunder")
	require.NoError(t, o.Settings.SetSidechainAutoStart(false))
	starts := &fakeSidechainStarts{}

	require.NoError(t, o.autoStartSidechains(t.Context(), enforcerSynced, starts.start, time.Millisecond))

	assert.Empty(t, starts.names())
}

func TestAutoStartSidechainsFailureDoesNotStopOthers(t *testing.T) {
	o := newTestOrchestrator(t)
	downloadSidechain(t, o, "thunder")
	downloadSidechain(t, o, "bitnames")
	starts := &fakeSidechainStarts{fail: map[string]error{"thunder": errors.New("thunder exited")}}

	err := o.autoStartSidechains(t.Context(), enforcerSynced, starts.start, time.Millisecond)

	require.ErrorContains(t, err, "start thunder: thunder exited")
	assert.Equal(t, []string{"bitnames", "thunder"}, starts.names())
}

func TestStartSidechainInBackgroundShowsRefusedStart(t *testing.T) {
	o := newTestOrchestrator(t)
	cfg, err := o.getConfig("thunder")
	require.NoError(t, err)
	cfg.External = true
	o.UpdateConfigs([]BinaryConfig{cfg})

	err = o.startSidechainInBackground(t.Context(), "thunder")

	require.ErrorContains(t, err, "runs outside the orchestrator")
	assert.Contains(t, o.Status("thunder").ConnectionError, "runs outside the orchestrator")
}

func TestSidechainAutoStartSettingDefaultsOn(t *testing.T) {
	dir := t.TempDir()
	require.NoError(t, os.WriteFile(SettingsPath(dir), []byte(`{"core_variant":"core"}`), 0o644))

	store, err := NewSettingsStore(dir)
	require.NoError(t, err)
	assert.True(t, store.SidechainAutoStart())

	require.NoError(t, store.SetSidechainAutoStart(false))
	reloaded, err := NewSettingsStore(dir)
	require.NoError(t, err)
	assert.False(t, reloaded.SidechainAutoStart())
}

func TestBallotAutoRevealSettingDefaultsOn(t *testing.T) {
	dir := t.TempDir()
	require.NoError(t, os.WriteFile(SettingsPath(dir), []byte(`{"core_variant":"core"}`), 0o644))

	store, err := NewSettingsStore(dir)
	require.NoError(t, err)
	assert.True(t, store.BallotAutoReveal())

	require.NoError(t, store.SetBallotAutoReveal(false))
	reloaded, err := NewSettingsStore(dir)
	require.NoError(t, err)
	assert.False(t, reloaded.BallotAutoReveal())
}

func TestStopByUserCancelsPendingAutoStart(t *testing.T) {
	o := newTestOrchestrator(t)
	downloadSidechain(t, o, "thunder")
	waiting := make(chan struct{})
	blockedOnWallet := func(ctx context.Context, _ string) error {
		close(waiting)
		<-ctx.Done()
		return ctx.Err()
	}
	done := make(chan error, 1)
	go func() {
		done <- o.autoStartSidechains(t.Context(), enforcerSynced, blockedOnWallet, time.Millisecond)
	}()
	<-waiting

	require.NoError(t, o.StopByUser(t.Context(), "thunder", false))

	select {
	case err := <-done:
		require.NoError(t, err)
	case <-time.After(5 * time.Second):
		t.Fatal("the user stop did not cancel the pending start")
	}
}
