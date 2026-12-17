package config

import (
	"fmt"
	"net/url"
	"slices"
	"strconv"
	"strings"
	"sync"

	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/config/netcatalog"
	"github.com/btcsuite/btcd/chaincfg"
	"github.com/samber/lo"
)

// Network represents the Bitcoin network type.
type Network string

const (
	NetworkMainnet Network = "mainnet"
	NetworkECash   Network = "ecash"
	NetworkSignet  Network = "signet"
	NetworkRegtest Network = "regtest"
	NetworkTestnet Network = "testnet"
)

// DefaultNetwork is the network an install runs with no saved config and no
// --network/ORCHESTRATOR_NETWORK override. Every binary reads this one value,
// so the daemon and the control CLI cannot target different networks. Variant
// builds override it at link time:
//
//	go build -ldflags "-X <this package>.DefaultNetwork=signet"
var DefaultNetwork = string(NetworkECash)

// AllNetworks lists every network the app can run.
func AllNetworks() []Network {
	return []Network{
		NetworkMainnet, NetworkECash,
		NetworkSignet, NetworkRegtest, NetworkTestnet,
	}
}

// DatadirGroup partitions networks by which folder bitcoind writes to.
// eCash runs on chain=main and writes to the root of datadir, where it collides
// with mainnet, so it takes its own group. The four "default" networks share one
// datadir because Bitcoin Core auto-partitions them via chain subdirectories
// (signet/, testnet3/, regtest/, blocks/ for mainnet).
type DatadirGroup string

const (
	DatadirGroupDefault DatadirGroup = "default"
	DatadirGroupECash   DatadirGroup = "ecash"
)

// The catalog refreshes on a background goroutine, so these values take a lock.
var (
	ecashMu        sync.RWMutex
	forkHeights    = map[Network]int{}
	displayNames   = map[Network]string{}
	ecashEndpoints netcatalog.Network
	published      = map[Network]netcatalog.Network{}
)

// ECashReleaseChannel returns the release folder the eCash L1 build comes from.
func ECashReleaseChannel() string {
	return netcatalog.EmbeddedECash().ReleaseChannelOrID()
}

// SetNetworkDisplayName records a network's published name ("ECash 4"), so the
// UI names the fork that is actually coming.
func SetNetworkDisplayName(network Network, name string) {
	ecashMu.Lock()
	defer ecashMu.Unlock()
	if name != "" {
		displayNames[network] = name
	}
}

// PublishedDisplayName returns a network's catalog name, empty when unset.
func PublishedDisplayName(network Network) string {
	ecashMu.RLock()
	defer ecashMu.RUnlock()
	return displayNames[network]
}

// SetForkHeight records a network's published fork height. Called once the
// catalog is loaded, before anything counts down to it.
func SetForkHeight(network Network, height int) {
	ecashMu.Lock()
	defer ecashMu.Unlock()
	if height > 0 {
		forkHeights[network] = height
	}
}

// PublishedForkHeight returns a network's catalog fork height, 0 when the
// catalog carried none.
func PublishedForkHeight(network Network) int {
	ecashMu.RLock()
	defer ecashMu.RUnlock()
	return forkHeights[network]
}

// SetECashEndpoints records the endpoints the catalog publishes for the live
// eCash network. Called once the network catalog is loaded, before anything
// dials.
func SetECashEndpoints(n netcatalog.Network) {
	ecashMu.Lock()
	defer ecashMu.Unlock()
	ecashEndpoints = n
}

// ECashEndpoints returns the live eCash network's published endpoints,
// falling back to the copy compiled into the binary so the URLs resolve before
// the catalog has been read.
func ECashEndpoints() netcatalog.Network {
	ecashMu.RLock()
	n := ecashEndpoints
	ecashMu.RUnlock()
	if n.ID != "" {
		return n
	}
	return netcatalog.EmbeddedECash()
}

// ECashReplayLockTime returns the replay locktime of the eCash network.
func ECashReplayLockTime() (uint32, error) {
	n := ECashEndpoints()
	if n.ID != netcatalog.ECashID {
		return 0, fmt.Errorf("the network catalog has no %s entry, so the replay locktime is unknown", netcatalog.ECashID)
	}
	return n.ReplayLockTimeOrDefault(), nil
}

// SetNetworkEndpoints records the entry the catalog publishes for a network.
// Called once the network catalog is adopted, before anything dials. The
// compiled-in copy is adopted at startup, so no read falls in a gap.
func SetNetworkEndpoints(network Network, n netcatalog.Network) {
	ecashMu.Lock()
	defer ecashMu.Unlock()
	published[network] = n
}

// PublishedEndpoints returns the entry the catalog publishes for a network,
// zero when it lists none.
func PublishedEndpoints(network Network) netcatalog.Network {
	if network == NetworkECash {
		return ECashEndpoints()
	}
	ecashMu.RLock()
	defer ecashMu.RUnlock()
	return published[network]
}

// ECashExplorerHost is the host BitWindow links block, transaction and address
// pages at for the live eCash network, empty when it publishes no explorer.
func ECashExplorerHost() string {
	return ECashEndpoints().ExplorerHost()
}

// DatadirGroupForNetwork returns the datadir group a network belongs to.
func DatadirGroupForNetwork(n Network) DatadirGroup {
	switch n {
	case NetworkECash:
		return DatadirGroupECash
	default:
		return DatadirGroupDefault
	}
}

// RPCPortForNetwork returns the default RPC port for a given network.
func RPCPortForNetwork(n Network) int {
	switch n {
	case NetworkMainnet:
		return 8332
	case NetworkECash:
		return 18302
	case NetworkTestnet:
		return 18332
	case NetworkSignet:
		return 38332
	case NetworkRegtest:
		return 18443
	default:
		return 38332 // fallback to signet
	}
}

// EsploraURLsForNetwork returns the esplora API URLs for a network, primary
// first. The URL is the esplora backend the catalog publishes, else the one the
// compiled-in catalog publishes. No public esplora exists for regtest, so it
// returns the self-hosted server of SetRegtestEndpoints, or nil.
func EsploraURLsForNetwork(n Network) []string {
	if n == NetworkRegtest {
		if url := CurrentRegtestEndpoints().EsploraURL; url != "" {
			return []string{url}
		}
		return nil
	}
	if url := PublishedEndpoints(n).BackendURL("esplora"); url != "" {
		return []string{url}
	}
	// PublishedEndpoints already falls back to the compiled-in eCash entry.
	if n == NetworkECash {
		return nil
	}
	if entry, ok := netcatalog.Embedded().ForNetwork(string(n)); ok {
		if url := entry.BackendURL("esplora"); url != "" {
			return []string{url}
		}
	}
	return nil
}

// FeeExplorerURLForNetwork names a mempool.space style explorer that reports
// what the next blocks pay, or an empty string when a network hosts none.
//
// Core's own estimator reads the mempool it holds, and a chain whose mempool
// carries transactions no miner takes pushes that estimate far over what the
// blocks really pay. The explorer reads the blocks, so it answers the market.
func FeeExplorerURLForNetwork(n Network) string {
	if n != NetworkECash {
		return ""
	}
	host := ECashExplorerHost()
	if host == "" {
		return ""
	}
	return "https://" + host
}

// DrivechainIndexURLForNetwork names the index that reads the sidechain escrow
// for a network.
//
// The escrow belongs to the mainchain, not to any one sidechain, so it does not
// sit under a chain path. A network with no index answers empty, and a light
// install there reads no sidechains.
func DrivechainIndexURLForNetwork(n Network) string {
	host := ecashIndexHost(n)
	if host == "" {
		return ""
	}
	return host + "/drivechain"
}

// ecashIndexHost names the host that serves the eCash address indexes.
func ecashIndexHost(n Network) string {
	if n != NetworkECash {
		return ""
	}
	return "https://seed.ecash.eu.com"
}

// indexedSidechains names every chain with a hosted address index. A node of
// these chains keeps no address history of its own, so a wallet reads it here
// instead.
var indexedSidechains = []string{
	"thunder", "bitnames", "bitassets", "photon", "coinshift", "truthcoin", "zside",
}

// signetIndexedSidechains names the chains whose index the signet seed host
// runs.
var signetIndexedSidechains = []string{"coinshift", "thunder", "truthcoin"}

// signetSeedHost runs a node of every seeded chain on its default port.
const signetSeedHost = "signet.ecash.eu.com"

// seededSidechains names every chain the signet seed host runs whose node
// takes --add-peer.
var seededSidechains = []string{
	"thunder", "bitnames", "bitassets", "coinshift", "truthcoin", "zside",
}

// SidechainSeedPeerForNetwork returns the host:port of the seed node a
// sidechain dials on a network, or an empty string when none runs.
func SidechainSeedPeerForNetwork(chain string, n Network) string {
	if n != NetworkSignet || !slices.Contains(seededSidechains, chain) {
		return ""
	}
	spec, ok := KnownSidechainSpecs[chain]
	if !ok {
		return ""
	}
	return fmt.Sprintf("%s:%d", signetSeedHost, spec.netPort(0))
}

// SidechainEsploraURLForNetwork returns the address index hosted for one
// sidechain on a network, or an empty string when none is hosted.
func SidechainEsploraURLForNetwork(chain string, n Network) string {
	if n == NetworkSignet {
		if !slices.Contains(signetIndexedSidechains, chain) {
			return ""
		}
		return "https://" + signetSeedHost + "/" + chain
	}
	if !slices.Contains(indexedSidechains, chain) {
		return ""
	}
	host := ecashIndexHost(n)
	if host == "" {
		return ""
	}
	return host + "/" + chain
}

// ThunderEsploraURLForNetwork returns the thunder address index for a network.
func ThunderEsploraURLForNetwork(n Network) string {
	return SidechainEsploraURLForNetwork("thunder", n)
}

// SplitCheckEsploraURLs returns the BTC-mainnet esplora servers the split
// engine reads, primary first.
func SplitCheckEsploraURLs() []string {
	return []string{
		"https://explorer.mainnet.drivechain.info/api",
		"https://mempool.space/api",
		"https://blockstream.info/api",
	}
}

// IsEcashFork reports whether the network is a fork of BTC mainnet, so its
// pre-fork outpoints also exist on BTC.
func IsEcashFork(n Network) bool {
	return n == NetworkECash
}

// WalletChainSourceURLsForNetwork returns the endpoints the electrum wallet
// reads chain data from, best first. The catalog decides which networks read
// an Electrum-protocol server: where it publishes one, the whole published list
// applies, so the Fulcrum server serves the wallet and the Esplora stays as the
// fallback. The rest keep the built-in endpoints. Mainnet's built-in one is the
// drivechain Electrum server (ssl://), because its public HTTP is a
// mempool.space API that lacks the /address/:a/utxo and /fee-estimates
// endpoints the wallet needs. The scheme (ssl/tcp vs https) selects the client.
// This is deliberately separate from EsploraURLForNetwork, which feeds the
// enforcer's BDK sync and must stay an HTTP Esplora URL.
func WalletChainSourceURLsForNetwork(n Network) []string {
	if entry := PublishedEndpoints(n); entry.ElectrumURL() != "" {
		return entry.ChainSourceURLs()
	}
	switch n {
	case NetworkMainnet:
		return []string{"ssl://explorer.mainnet.drivechain.info:50002"}
	default:
		return EsploraURLsForNetwork(n)
	}
}

// EsploraURLForNetwork returns a network's primary esplora API URL (or "" when
// none exists), for callers that take a single endpoint such as the enforcer's
// wallet-sync-source.
func EsploraURLForNetwork(n Network) string {
	urls := EsploraURLsForNetwork(n)
	if len(urls) == 0 {
		return ""
	}
	return urls[0]
}

// ElectrumHostPortForNetwork returns a network's electrum server, or an empty
// host when none exists. The ssl:// prefix selects TLS in the enforcer client.
func ElectrumHostPortForNetwork(n Network) (string, uint16) {
	switch n {
	case NetworkMainnet:
		return "ssl://explorer.mainnet.drivechain.info", 50002
	case NetworkECash:
		return splitElectrumURL(ECashEndpoints().ElectrumURL())
	default:
		return "", 0
	}
}

// splitElectrumURL splits a published electrum backend ("ssl://host:50002")
// into the scheme-qualified host and its port. Anything unparsable, or without
// a port, yields an empty host — the caller treats that as "no electrum".
func splitElectrumURL(raw string) (string, uint16) {
	if raw == "" {
		return "", 0
	}
	u, err := url.Parse(raw)
	if err != nil || u.Scheme == "" || u.Hostname() == "" {
		return "", 0
	}
	port, err := strconv.ParseUint(u.Port(), 10, 16)
	if err != nil {
		return "", 0
	}
	return u.Scheme + "://" + u.Hostname(), uint16(port)
}

// PublicExplorerNetwork reports whether drivechain.info hosts a chain-tip
// explorer for a network. eCash lives on drivechain.dev under a per-generation
// host and publishes no tip endpoint, so a poll there dials a name that never
// existed.
func PublicExplorerNetwork(n Network) bool {
	return n == NetworkSignet
}

// ElectrumWalletSupportedForNetwork reports whether a network can run electrum
// wallets. The wallet signs and broadcasts over Esplora, so an Esplora backend
// is all it needs. Drivechain reads (sidechains, BIP300) come from a local
// enforcer, and a network with no local stack answers none of them.
func ElectrumWalletSupportedForNetwork(n Network) bool {
	return EsploraURLForNetwork(n) != ""
}

// CoreSection returns the Bitcoin Core config section name for this network.
func (n Network) CoreSection() string {
	return CoreSectionForNetwork(n)
}

// CoreSectionForNetwork returns the Bitcoin Core config section name for a network.
// Mainnet and eCash both use "main" since eCash runs on mainnet params.
func CoreSectionForNetwork(n Network) string {
	switch n {
	case NetworkMainnet, NetworkECash:
		return "main"
	case NetworkTestnet:
		return "test"
	case NetworkSignet:
		return "signet"
	case NetworkRegtest:
		return "regtest"
	default:
		return "unknown"
	}
}

// NetworkForCatalogEntry maps a published catalog entry onto the slot it runs
// in. A signet entry runs in the signet slot, whatever its family. The rest are
// named after the slot itself. false means the app cannot run that entry.
func NetworkForCatalogEntry(n netcatalog.Network) (Network, bool) {
	if n.Chain == "signet" {
		return NetworkSignet, true
	}
	return LookupNetwork(n.ID)
}

// SignetEntry is the catalog entry the signet slot runs: the published one,
// else the compiled-in one.
func SignetEntry() netcatalog.Network {
	if n := PublishedEndpoints(NetworkSignet); n.ID != "" {
		return n
	}
	n, _ := netcatalog.Embedded().ForNetwork(string(NetworkSignet))
	return n
}

// SignetChallenge is the signetchallenge the signet slot writes. The
// compiled-in value applies only when the published entry carries none.
func SignetChallenge() string {
	if c := SignetEntry().SignetChallenge; c != "" {
		return c
	}
	n, _ := netcatalog.Embedded().ForNetwork(string(NetworkSignet))
	return n.SignetChallenge
}

// SignetPeer is the seed node the signet slot connects to. The compiled-in
// address applies only when the published entry carries none.
func SignetPeer() string {
	if a := SignetEntry().P2P.Address; a != "" {
		return a
	}
	n, _ := netcatalog.Embedded().ForNetwork(string(NetworkSignet))
	return n.P2P.Address
}

// ECashUAComment marks a generated eCash bitcoin.conf. It does not depend on a
// port, so a user can change ports and keep the network.
const ECashUAComment = "ecash"

// oldECashUAComment is the eCash marker of the release before. Migration 16
// rewrites it, but bitwindowd can read the file before drivechaind migrates it.
const oldECashUAComment = "ecash-" + netcatalog.ECashID

// IsECashConfig reports whether a chain=main config is an eCash config.
func IsECashConfig(conf *BitcoinConfig) bool {
	switch conf.GetEffectiveSetting("uacomment", "main") {
	case ECashUAComment, oldECashUAComment:
		return true
	default:
		return false
	}
}

// NetworkFromConfig detects the network from a parsed BitcoinConfig. eCash runs
// on chain=main, and the eCash uacomment in [main] tells it apart from mainnet.
// fallback is returned when the config names no network it knows: the default
// network for our own managed conf, but the network the file was found under
// for a user's private bitcoin.conf.
func NetworkFromConfig(conf *BitcoinConfig, fallback Network) Network {
	chainSetting := conf.GetSetting("chain")
	if chainSetting != "" {
		switch strings.ToLower(chainSetting) {
		case "main", "mainnet":
			if IsECashConfig(conf) {
				return NetworkECash
			}
			return NetworkMainnet
		case "test", "testnet":
			return NetworkTestnet
		case "signet":
			return NetworkSignet
		case "regtest":
			return NetworkRegtest
		default:
			return fallback
		}
	}

	// Legacy format: check individual flags
	if conf.GetSetting("testnet") == "1" {
		return NetworkTestnet
	}
	if conf.GetSetting("signet") == "1" {
		return NetworkSignet
	}
	if conf.GetSetting("regtest") == "1" {
		return NetworkRegtest
	}

	return fallback
}

// NetworkFromString converts a known network name to a Network value. It
// panics on any other name; use LookupNetwork for input.
func NetworkFromString(s string) Network {
	n, ok := LookupNetwork(s)
	if !ok {
		panic(fmt.Sprintf("unknown network %q", s))
	}
	return n
}

// LookupNetwork converts a string to a Network value and reports whether it
// named one.
func LookupNetwork(s string) (Network, bool) {
	switch strings.ToLower(s) {
	case "mainnet", "main", "bitcoin":
		return NetworkMainnet, true
	case "ecash":
		return NetworkECash, true
	case "testnet", "test", "testnet4":
		return NetworkTestnet, true
	case "signet":
		return NetworkSignet, true
	case "regtest":
		return NetworkRegtest, true
	default:
		return NetworkSignet, false
	}
}

// ChainParamsFor gives the address encoding and coin type a network takes.
// Every Network value has params; a value outside the set is a programming
// error, and a guess here is a wrong address.
func ChainParamsFor(n Network) *chaincfg.Params {
	switch n {
	// eCash runs on mainnet params: same encoding, same coin type.
	case NetworkMainnet, NetworkECash:
		return &chaincfg.MainNetParams
	case NetworkTestnet:
		return &chaincfg.TestNet3Params
	case NetworkSignet:
		return &chaincfg.SigNetParams
	case NetworkRegtest:
		return &chaincfg.RegressionNetParams
	}
	panic(fmt.Sprintf("no chain params for network %q", n))
}

// SupportsLightMode reports whether a network can run without a local node.
// Light mode reads the chain from Esplora, so a network with no Esplora server
// — testnet, and regtest with no self-hosted server — runs in full mode only.
func SupportsLightMode(n Network) bool {
	return EsploraURLForNetwork(n) != ""
}

// LightModeNetworks lists the networks light mode can serve.
func LightModeNetworks() []Network {
	return lo.Filter(AllNetworks(), func(n Network, _ int) bool { return SupportsLightMode(n) })
}
