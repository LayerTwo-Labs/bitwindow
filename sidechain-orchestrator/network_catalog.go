package orchestrator

import (
	"context"
	"net"
	"strconv"
	"strings"
	"time"

	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/config"
	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/config/netcatalog"
)

// ecashPlaceholder is expanded to the eCash network id wherever it appears in
// chains_config.json.
const ecashPlaceholder = "{ecash}"

// ResolveNetworkCatalog adopts the compiled-in catalog, then refreshes it from
// the published document. Neither copy is held on disk, and no start waits on
// the endpoint.
func (o *Orchestrator) ResolveNetworkCatalog(ctx context.Context) {
	// No I/O: this runs before the RPC listener binds, so anything slow here
	// delays every caller.
	current := netcatalog.Embedded()
	o.seedToldNetworks(current)
	netcatalog.RemoveLegacyFiles(o.BitwindowDir)
	o.adoptCatalog(current)

	// The fetch is network I/O and must never gate startup, so it runs detached.
	go o.refreshNetworkCatalog(ctx)
}

// refreshNetworkCatalog fetches the published document and takes it in memory.
// A failed fetch is never fatal: the compiled-in document stays in force.
func (o *Orchestrator) refreshNetworkCatalog(ctx context.Context) {
	delay := catalogRetryDelay
	var fetched netcatalog.Catalog
	for {
		var err error
		if fetched, err = netcatalog.Fetch(ctx, o.publishedCatalogURL()); err == nil {
			break
		}
		o.log.Warn().Err(err).Dur("retry_in", delay).Msg("network catalog refresh failed, using the compiled-in document")
		select {
		case <-ctx.Done():
			return
		case <-time.After(delay):
		}
		delay = min(2*delay, catalogRetryMaxDelay)
	}
	o.mu.RLock()
	current := o.Catalog
	o.mu.RUnlock()

	// The picker lists every entry and the endpoints come from their backends,
	// so an id-only compare drops a refresh that adds a network.
	if fetched.SameAs(current) {
		return
	}
	o.adoptCatalogRows(fetched)
	o.log.Info().Msg("took the published network catalog")
}

// A failed refresh tries again, so one bad start does not hide a new network
// until the next launch.
var (
	catalogRetryDelay    = time.Minute
	catalogRetryMaxDelay = 15 * time.Minute
)

// publishedCatalogURL is where the document is fetched from.
func (o *Orchestrator) publishedCatalogURL() string {
	if o.catalogURL == "" {
		return netcatalog.DefaultURL
	}
	return o.catalogURL
}

// adoptCatalog stores the catalog and writes the eCash [main] section from it.
// Only safe before the RPC server is accepting requests: it writes state that
// the handlers then read without a shared lock.
func (o *Orchestrator) adoptCatalog(c netcatalog.Catalog) {
	o.adoptCatalogRows(c)

	o.mu.RLock()
	conf := o.BitcoinConf
	o.mu.RUnlock()
	if conf == nil || config.NetworkFromString(o.Network) != config.NetworkECash {
		return
	}
	// The catalog peer can change after the conf was written.
	if err := conf.RefreshMainSectionDefaults(); err != nil {
		o.log.Warn().Err(err).Msg("could not rewrite the eCash section of bitcoin.conf")
	}
}

// adoptCatalogRows takes a document in memory: the picker rows, their endpoints
// and their fork heights. It writes no conf, so a refresh can call it live.
func (o *Orchestrator) adoptCatalogRows(c netcatalog.Catalog) {
	o.mu.Lock()
	o.Catalog = c
	o.mu.Unlock()

	// Fork heights ride along in the catalog, so the fork activates without a
	// release.
	for _, n := range c.Networks {
		net, ok := config.NetworkForCatalogEntry(n)
		if !ok {
			continue
		}
		config.SetForkHeight(net, n.ForkHeight)
		config.SetNetworkDisplayName(net, n.DisplayName)
		if net == config.NetworkECash {
			config.SetECashEndpoints(n)
		} else {
			config.SetNetworkEndpoints(net, n)
		}
	}
}

// expandECashPlaceholder replaces the eCash placeholder throughout a binary's
// Core variants: the base URL takes the release channel, the rest the network
// id. It is applied on every path that installs configs, including the
// chains_config.json watcher, because a reload otherwise reinstates the
// unexpanded placeholder.
func expandECashPlaceholder(cfg BinaryConfig) BinaryConfig {
	if len(cfg.Variants) == 0 {
		return cfg
	}
	variants := make(map[string]CoreVariantSpec, len(cfg.Variants))
	for vID, v := range cfg.Variants {
		v.Subfolder = strings.ReplaceAll(v.Subfolder, ecashPlaceholder, netcatalog.ECashID)
		v.BaseURL = strings.ReplaceAll(v.BaseURL, ecashPlaceholder, config.ECashReleaseChannel())
		files := make(map[string]string, len(v.Files))
		for platform, file := range v.Files {
			files[platform] = strings.ReplaceAll(file, ecashPlaceholder, netcatalog.ECashID)
		}
		v.Files = files
		variants[vID] = v
	}
	cfg.Variants = variants
	return cfg
}

// coreRPCReachable reports whether something is already listening on Bitcoin
// Core's RPC port. The process manager only knows about daemons it started or
// adopted from a PID file, so a Core the user launched themselves is invisible
// to it — and renaming blocks out from under a live node corrupts it. A refused
// connection is the common case and returns immediately.
func (o *Orchestrator) coreRPCReachable() bool {
	if o.coreReachable != nil {
		return o.coreReachable()
	}
	return o.dialCoreRPC()
}

func (o *Orchestrator) dialCoreRPC() bool {
	if o.BitcoinConf == nil {
		return false
	}
	addr := net.JoinHostPort(o.BitcoinConf.GetRPCHost(), strconv.Itoa(o.BitcoinConf.GetRPCPort()))
	conn, err := net.DialTimeout("tcp", addr, 300*time.Millisecond)
	if err != nil {
		return false
	}
	_ = conn.Close()
	return true
}

// NetworkOption is one row of the network picker.
type NetworkOption struct {
	ID           string
	DisplayName  string
	Network      config.Network
	IsCurrent    bool
	ExplorerHost string
	// SolanaSiteURL is the web site of the Solana sidechain, empty for none.
	SolanaSiteURL string
}

// regtestOption is the local-only row. The published catalog never lists
// regtest — nothing is deployed for it — but the app still runs it.
var regtestOption = NetworkOption{ID: "regtest", DisplayName: "Regtest", Network: config.NetworkRegtest}

// regtestMagic is what Core writes into a regtest block file. The catalog
// lists no regtest row, so a lookup by magic misses it.
const regtestMagic = "fabfb5da"

// ListNetworks returns the networks the user can pick: every catalog entry the
// app runs, in document order, plus regtest.
func (o *Orchestrator) ListNetworks() []NetworkOption {
	o.mu.RLock()
	cat := o.Catalog
	o.mu.RUnlock()

	active := config.NetworkFromString(o.Network)
	options := make([]NetworkOption, 0, len(cat.Networks)+1)
	for _, n := range cat.Networks {
		slot, ok := config.NetworkForCatalogEntry(n)
		if !ok {
			continue
		}
		options = append(options, NetworkOption{
			ID:            n.ID,
			DisplayName:   n.DisplayName,
			Network:       slot,
			IsCurrent:     slot == active,
			ExplorerHost:  n.ExplorerHost(),
			SolanaSiteURL: n.Services.Solana.SiteURL,
		})
	}
	regtest := regtestOption
	regtest.IsCurrent = active == config.NetworkRegtest
	return append(options, regtest)
}

// RemoteEnforcerNetworks names every network in the live catalog that has a
// published or a user enforcer URL. Light mode serves sidechains on these only.
func (o *Orchestrator) RemoteEnforcerNetworks() []string {
	o.mu.RLock()
	cat := o.Catalog
	o.mu.RUnlock()

	var names []string
	for _, n := range cat.Networks {
		slot, ok := config.NetworkForCatalogEntry(n)
		if !ok {
			continue
		}
		if n.Services.Enforcer.URL() == "" && o.RemoteEnforcerOverride(slot) == "" {
			continue
		}
		names = append(names, n.DisplayName)
	}
	return names
}

// NetworkForOption resolves a picker id to the slot it runs in. It accepts a
// catalog id ("bitcoin") and a bare slot name ("mainnet"), so a caller that
// only knows the slot still works.
func (o *Orchestrator) NetworkForOption(id string) (config.Network, bool) {
	o.mu.RLock()
	cat := o.Catalog
	o.mu.RUnlock()
	return catalogSlot(cat, id)
}

// catalogSlot resolves a catalog id, or a bare slot name, to the slot it runs in.
func catalogSlot(cat netcatalog.Catalog, id string) (config.Network, bool) {
	if entry, ok := cat.ByID(id); ok {
		return config.NetworkForCatalogEntry(entry)
	}
	return config.LookupNetwork(id)
}

// seedToldNetworks records what this install already knew, once, from the
// catalog it booted with — an upgrade from an older build therefore reads every
// network published since as new, and says so.
func (o *Orchestrator) seedToldNetworks(booted netcatalog.Catalog) {
	if o.Settings == nil || o.Settings.SeenNetworkIDs() != nil {
		return
	}
	// Regtest is never published, so it must go in or every call reports it.
	told := []string{regtestOption.ID}
	for _, n := range booted.Networks {
		told = append(told, n.ID)
	}
	if err := o.Settings.SetSeenNetworkIDs(told); err != nil {
		o.log.Warn().Err(err).Msg("could not record the told networks")
	}
}

// TakeNewNetworks returns the catalog rows this install did not tell the user
// about yet, and records them as told. The baseline comes from the catalog on
// disk at boot, so an install that upgrades from an older build hears about
// every network published since — and a fresh install hears about none.
func (o *Orchestrator) TakeNewNetworks() []NetworkOption {
	if o.Settings == nil {
		return nil
	}
	seen := o.Settings.SeenNetworkIDs()
	told := make(map[string]bool, len(seen))
	for _, id := range seen {
		told[id] = true
	}

	var fresh []NetworkOption
	for _, opt := range o.ListNetworks() {
		if told[opt.ID] {
			continue
		}
		told[opt.ID] = true
		seen = append(seen, opt.ID)
		fresh = append(fresh, opt)
	}
	if len(fresh) == 0 {
		return nil
	}
	if err := o.Settings.SetSeenNetworkIDs(seen); err != nil {
		// Reporting a network we could not record repeats the notice next tick.
		o.log.Warn().Err(err).Msg("could not record the told networks")
		return nil
	}
	return fresh
}
