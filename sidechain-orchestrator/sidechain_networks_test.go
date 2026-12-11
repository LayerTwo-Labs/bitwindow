package orchestrator

import (
	"context"
	"errors"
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

const bitassetsHelp = `Usage: bitassets [OPTIONS]

Options:
      --net-addr <NET_ADDR>
          Socket address to use for P2P networking [default: 0.0.0.0:4004]
      --network <NETWORK>
          Set the network. Setting this may affect other defaults [default: betanet] [possible values: betanet, forknet, regtest, signet]
      --network-magic <NETWORK_MAGIC>
          Manually provide the network magic bytes
      --private-rpc-host <PRIVATE_RPC_HOST>
          Host for the private RPC server. Defaults to the RPC host
`

const thunderHelp = `Options:
      --network <NETWORK>
          Set the network. Setting this may affect other defaults [default: mainnet] [possible values: forknet, mainnet, regtest, signet]
      --network-magic <NETWORK_MAGIC>
          Manually provide the network magic bytes
  -p, --private-rpc-addr <PRIVATE_RPC_ADDR>
`

const magicFirstHelp = `Options:
      --network-magic <NETWORK_MAGIC>
          Manually provide the network magic bytes [possible values: a, b]
  -n, --network <NETWORK>
          Set the network

          [default: signet]
          [possible values: signet, regtest, forknet]
  -h, --help
`

const longFormHelp = `Options:
      --network <NETWORK>
          Set the network

          Possible values:
          - signet:  The default test network
          - regtest: A local test network
          - mainnet

  -h, --help
          Print help
`

func TestParseCliNetworks(t *testing.T) {
	tests := []struct {
		name  string
		help  string
		want  []string
		known bool
	}{
		{"one-line clap help", bitassetsHelp, []string{"betanet", "forknet", "regtest", "signet"}, true},
		{"a build with mainnet", thunderHelp, []string{"forknet", "mainnet", "regtest", "signet"}, true},
		{"network-magic before network, values on their own line", magicFirstHelp, []string{"signet", "regtest", "forknet"}, true},
		{"long form with one value per line", longFormHelp, []string{"signet", "regtest", "mainnet"}, true},
		{"no network option", "Options:\n  -h, --help\n          Print help\n", nil, false},
		{"network option with free text", "Options:\n      --network <NETWORK>\n          A network name\n", nil, false},
		{"a Flutter app prints no clap help", "", nil, false},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			got, known := parseCliNetworks(tt.help)
			assert.Equal(t, tt.known, known)
			assert.Equal(t, tt.want, got)
		})
	}
}

func TestCliNetworkFlagValue(t *testing.T) {
	assert.Equal(t, "mainnet", cliNetworkFlagValue([]string{"--datadir=/x", "--network=mainnet"}))
	assert.Equal(t, "signet", cliNetworkFlagValue([]string{"--network", "signet"}))
	assert.Equal(t, "", cliNetworkFlagValue([]string{"--network-magic=abcd"}))
	assert.Equal(t, "", cliNetworkFlagValue(nil))
}

func TestUnsupportedNetworkReason(t *testing.T) {
	networks := []string{"betanet", "forknet", "regtest", "signet"}
	tests := []struct {
		name     string
		wanted   string
		networks []string
		known    bool
		want     string
	}{
		{"the build has no mainnet", "mainnet", networks, true, "BitAssets has no build for eCash yet."},
		{"the build has the network", "signet", networks, true, ""},
		{"no network flag", "", networks, true, ""},
		{"the build lists no networks", "mainnet", nil, false, ""},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			assert.Equal(t, tt.want, unsupportedNetworkReason("BitAssets", "eCash", tt.wanted, tt.networks, tt.known))
		})
	}
}

func TestCliNetworkCache_RunsHelpOncePerBuild(t *testing.T) {
	path := filepath.Join(t.TempDir(), "bitassets")
	require.NoError(t, os.WriteFile(path, []byte("old"), 0o755))
	runs := 0
	cache := cliNetworkCache{help: func(context.Context, string) (string, error) {
		runs++
		return bitassetsHelp, nil
	}}

	for range 3 {
		networks, known, err := cache.Networks(context.Background(), path)
		require.NoError(t, err)
		assert.True(t, known)
		assert.Contains(t, networks, "signet")
	}
	assert.Equal(t, 1, runs)

	// A new build on disk gets a new probe.
	require.NoError(t, os.WriteFile(path, []byte("newer build"), 0o755))
	later := time.Now().Add(time.Hour)
	require.NoError(t, os.Chtimes(path, later, later))
	_, _, err := cache.Networks(context.Background(), path)
	require.NoError(t, err)
	assert.Equal(t, 2, runs)
}

func TestCliNetworkCache_ABuildThatFailsHelpListsNoNetworks(t *testing.T) {
	path := filepath.Join(t.TempDir(), "broken")
	require.NoError(t, os.WriteFile(path, []byte("x"), 0o755))
	runs := 0
	cache := cliNetworkCache{help: func(context.Context, string) (string, error) {
		runs++
		return "", errors.New("exit status 127")
	}}
	for range 2 {
		networks, known, err := cache.Networks(context.Background(), path)
		require.NoError(t, err)
		assert.False(t, known)
		assert.Nil(t, networks)
	}
	assert.Equal(t, 1, runs)
}

func TestUpdateBeforeStart(t *testing.T) {
	published := time.Date(2026, 12, 10, 12, 0, 0, 0, time.UTC)
	stale := ReleaseCheck{Remote: published, Local: published.Add(-24 * time.Hour)}
	current := ReleaseCheck{Remote: published, Local: published.Add(time.Hour)}
	sidechain := BinaryConfig{Name: "bitnames", ChainLayer: 2}
	enforcer := BinaryConfig{Name: "enforcer", ChainLayer: 1}

	tests := []struct {
		name    string
		cfg     BinaryConfig
		running bool
		check   ReleaseCheck
		checked bool
		want    bool
	}{
		{"a stopped sidechain with a newer build", sidechain, false, stale, true, true},
		{"a running sidechain keeps its build", sidechain, true, stale, true, false},
		{"the build on disk is current", sidechain, false, current, true, false},
		{"no release check yet", sidechain, false, ReleaseCheck{}, false, false},
		{"a layer-1 binary", enforcer, false, stale, true, false},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			assert.Equal(t, tt.want, updateBeforeStart(tt.cfg, tt.running, tt.check, tt.checked))
		})
	}
}

// An old build refuses the flags the launch path gives it, so a start installs
// the newest build first.
func TestUpdateStaleSidechain_DownloadsTheNewBuildBeforeTheStart(t *testing.T) {
	published := time.Date(2026, 12, 10, 12, 0, 0, 0, time.UTC)
	var gets atomic.Int32
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		body := makeZipBytes(t, map[string][]byte{"thunder": []byte("new-thunder")})
		w.Header().Set("Last-Modified", published.Format(http.TimeFormat))
		w.Header().Set("Content-Length", fmt.Sprintf("%d", len(body)))
		if r.Method != http.MethodGet {
			return
		}
		gets.Add(1)
		_, _ = w.Write(body)
	}))
	t.Cleanup(server.Close)

	o := newIntegrationOrchestrator(t, "signet", server.URL+"/", "", "")
	cfg := releaseTestConfig(server.URL + "/")
	cfg.DisplayName = "Thunder"
	cfg.ChainLayer = 2
	o.UpdateConfigs([]BinaryConfig{cfg})

	binPath := BinaryPath(o.DataDir, cfg.BinaryName)
	require.NoError(t, os.MkdirAll(filepath.Dir(binPath), 0o755))
	require.NoError(t, os.WriteFile(binPath, []byte("old-thunder"), 0o755))
	old := published.Add(-24 * time.Hour)
	require.NoError(t, os.Chtimes(binPath, old, old))
	o.releases.Refresh(context.Background(), cfg, "signet")

	start := func() []StartupProgress {
		ch := make(chan StartupProgress, 64)
		require.NoError(t, o.updateStaleSidechain(context.Background(), cfg, StartOpts{ForceBackend: true}, ch))
		close(ch)
		var got []StartupProgress
		for p := range ch {
			got = append(got, p)
		}
		return got
	}

	progress := start()
	data, err := os.ReadFile(binPath)
	require.NoError(t, err)
	assert.Equal(t, "new-thunder", string(data))
	assert.Equal(t, int32(1), gets.Load())
	require.NotEmpty(t, progress)
	assert.Equal(t, "updating Thunder...", progress[0].Message)

	// The new build is newer than the release, so a second start downloads nothing.
	o.releases.Refresh(context.Background(), cfg, "signet")
	assert.Empty(t, start())
	assert.Equal(t, int32(1), gets.Load())
}

func TestCheckSidechainBuild_StopsABuildWithoutTheNetwork(t *testing.T) {
	o := newIntegrationOrchestrator(t, "signet", "http://127.0.0.1:1/", "", "")
	cfg := BinaryConfig{Name: "bitassets", DisplayName: "BitAssets", BinaryName: "bitassets", ChainLayer: 2}
	binPath := BinaryPath(o.DataDir, cfg.BinaryName)
	require.NoError(t, os.MkdirAll(filepath.Dir(binPath), 0o755))
	require.NoError(t, os.WriteFile(binPath, []byte("bitassets"), 0o755))
	o.cliNetworks.help = func(context.Context, string) (string, error) { return bitassetsHelp, nil }

	err := o.checkSidechainBuild(context.Background(), cfg, []string{"--network=mainnet"}, true)
	var noBuild errSidechainNoBuild
	require.ErrorAs(t, err, &noBuild)
	assert.Contains(t, noBuild.Error(), "BitAssets has no build for")

	require.NoError(t, o.checkSidechainBuild(context.Background(), cfg, []string{"--network=signet"}, true))
	require.NoError(t, o.checkSidechainBuild(context.Background(), cfg, nil, true))
}
