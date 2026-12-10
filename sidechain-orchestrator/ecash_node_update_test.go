package orchestrator

import (
	"context"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"sync/atomic"
	"testing"
	"time"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

type ecashNodeServer struct {
	*httptest.Server
	published time.Time
	gets      atomic.Int32
	fail      atomic.Bool
	onGet     func()
}

func newECashNodeServer(t *testing.T, published time.Time) *ecashNodeServer {
	t.Helper()
	s := &ecashNodeServer{published: published}
	s.Server = httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Path != "/ecash.zip" {
			http.NotFound(w, r)
			return
		}
		if r.Method == http.MethodGet && s.fail.Load() {
			http.Error(w, "unavailable", http.StatusServiceUnavailable)
			return
		}
		body := variantArchive(t, "new-ecash-node")
		w.Header().Set("Last-Modified", s.published.Format(http.TimeFormat))
		w.Header().Set("Content-Length", fmt.Sprintf("%d", len(body)))
		if r.Method != http.MethodGet {
			return
		}
		s.gets.Add(1)
		if s.onGet != nil {
			s.onGet()
		}
		_, _ = w.Write(body)
	}))
	t.Cleanup(s.Close)
	return s
}

type ecashNodeFixture struct {
	o       *Orchestrator
	server  *ecashNodeServer
	binPath string
	stops   atomic.Int32
	boots   atomic.Int32
}

// newECashNodeFixture installs an eCash node build that is older than the
// published one, so an update is waiting.
func newECashNodeFixture(t *testing.T, network string) *ecashNodeFixture {
	t.Helper()
	published := time.Date(2026, 12, 10, 17, 0, 0, 0, time.UTC)
	server := newECashNodeServer(t, published)

	o := newIntegrationOrchestrator(t, network, server.URL+"/", "", "")
	cfg := o.configs["bitcoind"]
	cfg.Variants = map[string]CoreVariantSpec{
		"ecash": {
			ID:                "ecash",
			Subfolder:         "ecash-node",
			BaseURL:           server.URL + "/",
			Files:             map[string]string{currentPlatform(): "ecash.zip"},
			AvailableNetworks: []string{"ecash"},
		},
		"core": {
			ID:                "core",
			Subfolder:         "bitcoin",
			BaseURL:           server.URL + "/",
			Files:             map[string]string{currentPlatform(): "ecash.zip"},
			AvailableNetworks: []string{"mainnet", "signet", "testnet", "regtest"},
		},
	}
	o.UpdateConfigs([]BinaryConfig{cfg})
	_, err := o.Settings.SetCoreVariant("ecash")
	require.NoError(t, err)

	f := &ecashNodeFixture{o: o, server: server}
	variant := "ecash"
	if network != "ecash" {
		variant = "core"
	}
	f.binPath = variantBinary(o.DataDir, cfg.Variants[variant])
	require.NoError(t, os.MkdirAll(filepath.Dir(f.binPath), 0o755))
	require.NoError(t, os.WriteFile(f.binPath, []byte("old-ecash-node"), 0o755))
	old := published.Add(-24 * time.Hour)
	require.NoError(t, os.Chtimes(f.binPath, old, old))

	o.stopBinary = func(_ context.Context, name string, _ bool, _ ...StopOptions) error {
		require.Equal(t, "bitcoind", name)
		f.stops.Add(1)
		o.process.Remove("bitcoind")
		return nil
	}
	o.bootBitcoindForVariantSwap = func(_ context.Context) <-chan StartupProgress {
		f.boots.Add(1)
		ch := make(chan StartupProgress, 1)
		ch <- StartupProgress{Done: true}
		close(ch)
		return ch
	}
	o.releases.Refresh(context.Background(), o.Configs()["bitcoind"], network)
	return f
}

// runNode registers a node that this run started.
func (f *ecashNodeFixture) runNode() {
	f.adoptNode()
	f.o.process.mu.Lock()
	f.o.process.processes["bitcoind"].Adopted = false
	f.o.process.mu.Unlock()
}

func (f *ecashNodeFixture) adoptNode() {
	f.o.process.AdoptProcess(f.o.configs["bitcoind"], 1)
}

func (f *ecashNodeFixture) binary(t *testing.T) string {
	t.Helper()
	data, err := os.ReadFile(f.binPath)
	require.NoError(t, err)
	return string(data)
}

func TestUpdateECashNode_ReplacesARunningNode(t *testing.T) {
	f := newECashNodeFixture(t, "ecash")
	f.runNode()

	require.NoError(t, f.o.UpdateECashNode(context.Background()))

	assert.Equal(t, "new-ecash-node", f.binary(t))
	assert.Equal(t, int32(1), f.stops.Load())
	assert.Equal(t, int32(1), f.boots.Load())
	assert.Equal(t, int32(1), f.server.gets.Load())

	// The new build is newer than the published time, so a second pass does nothing.
	require.NoError(t, f.o.UpdateECashNode(context.Background()))
	assert.Equal(t, int32(1), f.server.gets.Load())
	assert.Equal(t, int32(1), f.boots.Load())
}

func TestUpdateECashNode_StoppedNodeStaysStopped(t *testing.T) {
	f := newECashNodeFixture(t, "ecash")

	require.NoError(t, f.o.UpdateECashNode(context.Background()))

	assert.Equal(t, "new-ecash-node", f.binary(t))
	assert.Equal(t, int32(0), f.stops.Load())
	assert.Equal(t, int32(0), f.boots.Load())
}

func TestUpdateECashNode_CurrentBuildIsLeftAlone(t *testing.T) {
	f := newECashNodeFixture(t, "ecash")
	newer := f.server.published.Add(time.Hour)
	require.NoError(t, os.Chtimes(f.binPath, newer, newer))
	f.runNode()

	require.NoError(t, f.o.UpdateECashNode(context.Background()))

	assert.Equal(t, "old-ecash-node", f.binary(t))
	assert.Equal(t, int32(0), f.stops.Load())
	assert.Equal(t, int32(0), f.server.gets.Load())
}

func TestUpdateECashNode_OtherNetworksAreLeftAlone(t *testing.T) {
	f := newECashNodeFixture(t, "signet")
	f.runNode()

	require.NoError(t, f.o.UpdateECashNode(context.Background()))

	assert.Equal(t, "old-ecash-node", f.binary(t))
	assert.Equal(t, int32(0), f.stops.Load())
	assert.Equal(t, int32(0), f.server.gets.Load())
}

func TestUpdateECashNode_FailedDownloadStartsTheOldBuild(t *testing.T) {
	f := newECashNodeFixture(t, "ecash")
	f.runNode()
	f.server.fail.Store(true)

	err := f.o.UpdateECashNode(context.Background())

	require.Error(t, err)
	assert.Contains(t, err.Error(), "download eCash node")
	assert.Equal(t, "old-ecash-node", f.binary(t))
	assert.Equal(t, int32(1), f.stops.Load())
	assert.Equal(t, int32(1), f.boots.Load(), "the node must run its old build again")
}

func TestUpdateECashNode_NodeStartedDuringTheDownloadIsRestarted(t *testing.T) {
	f := newECashNodeFixture(t, "ecash")
	f.server.onGet = func() { f.runNode() }

	require.NoError(t, f.o.UpdateECashNode(context.Background()))

	assert.Equal(t, "new-ecash-node", f.binary(t))
	assert.Equal(t, int32(1), f.stops.Load())
	assert.Equal(t, int32(1), f.boots.Load(), "the node must load the new build")
}

func TestUpdateECashNode_LeavesANodeItDoesNotOwn(t *testing.T) {
	f := newECashNodeFixture(t, "ecash")
	f.adoptNode()

	require.NoError(t, f.o.UpdateECashNode(context.Background()))

	assert.Equal(t, "old-ecash-node", f.binary(t))
	assert.Equal(t, int32(0), f.stops.Load())
	assert.Equal(t, int32(0), f.server.gets.Load())
}

func TestUpdateECashNode_ReplacesAnOwnedOrphan(t *testing.T) {
	f := newECashNodeFixture(t, "ecash")
	ownThisInstall(t, f.o)
	f.adoptNode()
	f.o.process.mu.Lock()
	f.o.process.processes["bitcoind"].Orphan = true
	f.o.process.mu.Unlock()

	require.NoError(t, f.o.UpdateECashNode(context.Background()))

	assert.Equal(t, "new-ecash-node", f.binary(t))
	assert.Equal(t, int32(1), f.stops.Load())
	assert.Equal(t, int32(1), f.boots.Load())
}

func TestUpdateECashNode_ForeignNodeStartedDuringTheDownloadKeepsRunning(t *testing.T) {
	f := newECashNodeFixture(t, "ecash")
	f.server.onGet = f.adoptNode

	require.NoError(t, f.o.UpdateECashNode(context.Background()))

	assert.Equal(t, "new-ecash-node", f.binary(t))
	assert.Equal(t, int32(0), f.stops.Load())
	assert.Equal(t, int32(0), f.boots.Load())
}
