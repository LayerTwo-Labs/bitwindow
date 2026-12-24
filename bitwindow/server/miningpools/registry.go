package miningpools

import (
	"context"
	"fmt"
	"io"
	"net/http"
	"os"
	"path/filepath"
	"strings"
	"sync"
	"time"

	"github.com/rs/zerolog"

	"github.com/LayerTwo-Labs/sidesail/bitwindow/server/config"
	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/config/netcatalog"
)

const (
	ttl          = time.Hour
	fetchTimeout = 5 * time.Second
	maxBodyBytes = 1 << 20

	drivechainRegistry = "https://pool.drivechain.info/networks/%s/pools.json"
	mempoolRegistry    = "https://raw.githubusercontent.com/mempool/mining-pools/master/pools-v2.json"
)

// Fetch downloads a registry document.
type Fetch func(ctx context.Context, url string) ([]byte, error)

// DefaultFetch is a plain HTTP GET with a short timeout and a size cap. A
// file:// URL is read from disk.
func DefaultFetch(ctx context.Context, url string) ([]byte, error) {
	if path, ok := strings.CutPrefix(url, "file://"); ok {
		return os.ReadFile(path)
	}
	ctx, cancel := context.WithTimeout(ctx, fetchTimeout)
	defer cancel()

	req, err := http.NewRequestWithContext(ctx, http.MethodGet, url, nil)
	if err != nil {
		return nil, fmt.Errorf("build registry request: %w", err)
	}
	resp, err := http.DefaultClient.Do(req)
	if err != nil {
		return nil, fmt.Errorf("fetch registry: %w", err)
	}
	defer resp.Body.Close() //nolint:errcheck // read-only body

	if resp.StatusCode != http.StatusOK {
		return nil, fmt.Errorf("fetch registry: unexpected status %s", resp.Status)
	}
	body, err := io.ReadAll(io.LimitReader(resp.Body, maxBodyBytes))
	if err != nil {
		return nil, fmt.Errorf("read registry body: %w", err)
	}
	return body, nil
}

// RegtestFile is the registry a regtest datadir can contain, for a local stack
// that plays several pools.
const RegtestFile = "mining-pools.json"

// source is where a network's registry lives and how to read it.
func source(network config.Network, datadir string) (string, Parse) {
	switch network {
	case config.NetworkECash:
		return fmt.Sprintf(drivechainRegistry, netcatalog.EmbeddedECash().ReleaseChannelOrID()), ParseRegistry
	case config.NetworkMainnet:
		return mempoolRegistry, ParseMempool
	case config.NetworkRegtest:
		path := filepath.Join(datadir, RegtestFile)
		if datadir == "" {
			return "", nil
		}
		if _, err := os.Stat(path); err != nil {
			return "", nil
		}
		return "file://" + path, ParseRegistry
	case config.NetworkSignet, config.NetworkTestnet:
		return "", nil
	}
	return "", nil
}

// Registry serves a network's pool list. It refreshes from the network in the
// background on a TTL, so no caller ever waits on a fetch; a failed refresh
// keeps the last good list.
type Registry struct {
	url   string
	parse Parse
	fetch Fetch
	ctx   context.Context

	mu         sync.Mutex
	pools      []Pool
	source     string
	expires    time.Time
	refreshing bool
}

// Resolved is a pool list with where it came from.
type Resolved struct {
	Pools     []Pool
	Source    string
	Available bool
}

// New serves the registry of a network. A nil fetch uses DefaultFetch.
func New(ctx context.Context, network config.Network, datadir string, fetch Fetch) *Registry {
	if fetch == nil {
		fetch = DefaultFetch
	}
	url, parse := source(network, datadir)
	r := &Registry{
		url:   url,
		parse: parse,
		fetch: fetch,
		ctx:   zerolog.Ctx(ctx).With().Str("registry", url).Logger().WithContext(context.WithoutCancel(ctx)),
	}
	if r.url != "" {
		r.startRefresh()
	}
	return r
}

// Available reports whether the network has a registry at all.
func (r *Registry) Available() bool {
	return r != nil && r.url != ""
}

// Pools returns the current list at once and, past the TTL, refreshes it in
// the background for later calls.
func (r *Registry) Pools() Resolved {
	if !r.Available() {
		return Resolved{}
	}
	r.mu.Lock()
	defer r.mu.Unlock()

	if !r.refreshing && !time.Now().Before(r.expires) {
		r.startRefresh()
	}
	return Resolved{Pools: r.pools, Source: r.source, Available: true}
}

// startRefresh needs the lock held, or a Registry no one else sees yet.
func (r *Registry) startRefresh() {
	r.refreshing = true
	r.expires = time.Now().Add(ttl)
	go r.refresh()
}

func (r *Registry) refresh() {
	pools, err := r.read()
	r.mu.Lock()
	defer r.mu.Unlock()
	r.refreshing = false
	if err != nil {
		zerolog.Ctx(r.ctx).Warn().Err(err).Str("source", r.source).Msg("refresh mining pool registry: keep the last list")
		return
	}
	r.pools, r.source = pools, r.url
}

func (r *Registry) read() ([]Pool, error) {
	body, err := r.fetch(r.ctx, r.url)
	if err != nil {
		return nil, err
	}
	return r.parse(body)
}
