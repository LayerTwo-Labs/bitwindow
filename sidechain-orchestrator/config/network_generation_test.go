package config

import (
	"testing"

	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/config/netcatalog"
)

// The endpoints come from the published backends.
func TestECashURLsFollowTheCatalog(t *testing.T) {
	original := ECashEndpoints()
	t.Cleanup(func() { SetECashEndpoints(original) })

	SetECashEndpoints(netcatalog.Network{
		ID: netcatalog.ECashID,
		Backends: []netcatalog.Backend{
			{Kind: "esplora", URL: "https://esplora.example"},
			{Kind: "electrum", URL: "ssl://electrum.example:50012"},
		},
		ExplorerTxTemplate: "https://explorer.example/tx/{txid}",
	})

	urls := EsploraURLsForNetwork(NetworkECash)
	if len(urls) != 1 || urls[0] != "https://esplora.example" {
		t.Errorf("EsploraURLsForNetwork(eCash) = %v, want the published esplora backend", urls)
	}
	host, port := ElectrumHostPortForNetwork(NetworkECash)
	if host != "ssl://electrum.example" || port != 50012 {
		t.Errorf("ElectrumHostPortForNetwork(eCash) = %q, %d, want the published electrum backend", host, port)
	}
	if got := ECashExplorerHost(); got != "explorer.example" {
		t.Errorf("ECashExplorerHost() = %q, want the published explorer host", got)
	}
}

// An eCash network that publishes no electrum backend must yield no host, so
// the enforcer fallback skips it instead of dialling a made-up name.
func TestECashWithoutElectrumBackendYieldsNoHost(t *testing.T) {
	original := ECashEndpoints()
	t.Cleanup(func() { SetECashEndpoints(original) })

	SetECashEndpoints(netcatalog.Network{ID: netcatalog.ECashID})
	if host, port := ElectrumHostPortForNetwork(NetworkECash); host != "" || port != 0 {
		t.Errorf("ElectrumHostPortForNetwork(eCash) = %q, %d, want no host", host, port)
	}
}
