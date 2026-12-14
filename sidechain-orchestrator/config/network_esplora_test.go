package config

import "testing"

// A wallet reads its thunder history from the hosted index, so a wrong URL
// leaves the history empty with no other sign.
func TestThunderEsploraURLForNetwork(t *testing.T) {
	if got := ThunderEsploraURLForNetwork(NetworkECash); got != "https://seed.ecash.eu.com/thunder" {
		t.Errorf("ecash index = %q", got)
	}
	if got := ThunderEsploraURLForNetwork(NetworkSignet); got != "https://signet.ecash.eu.com/thunder" {
		t.Errorf("signet index = %q", got)
	}
	for _, n := range []Network{NetworkMainnet, NetworkRegtest} {
		if got := ThunderEsploraURLForNetwork(n); got != "" {
			t.Errorf("%s index = %q, want none hosted yet", n, got)
		}
	}
}

// The address explorer reads these chains from a hosted index, so a wrong URL
// leaves the address empty with no other sign.
func TestSidechainEsploraURLForNetwork(t *testing.T) {
	for _, chain := range []string{"thunder", "bitnames", "bitassets", "photon", "coinshift", "truthcoin", "zside"} {
		if got, want := SidechainEsploraURLForNetwork(chain, NetworkECash), "https://seed.ecash.eu.com/"+chain; got != want {
			t.Errorf("%s ecash index = %q, want %q", chain, got, want)
		}
		for _, n := range []Network{NetworkMainnet, NetworkRegtest} {
			if got := SidechainEsploraURLForNetwork(chain, n); got != "" {
				t.Errorf("%s %s index = %q, want none hosted yet", chain, n, got)
			}
		}
	}
}

// A chain with no hosted index must answer empty, or the explorer would read
// another chain's coins.
func TestSidechainEsploraURLRefusesAnUnhostedChain(t *testing.T) {
	for _, chain := range []string{"bbc", ""} {
		if got := SidechainEsploraURLForNetwork(chain, NetworkECash); got != "" {
			t.Errorf("%q index = %q, want none hosted", chain, got)
		}
	}
}

func TestDrivechainIndexURLForNetwork(t *testing.T) {
	if got := DrivechainIndexURLForNetwork(NetworkECash); got != "https://seed.ecash.eu.com/drivechain" {
		t.Errorf("ecash escrow index = %q", got)
	}
	for _, n := range []Network{NetworkSignet, NetworkMainnet, NetworkRegtest} {
		if got := DrivechainIndexURLForNetwork(n); got != "" {
			t.Errorf("%s escrow index = %q, want none hosted", n, got)
		}
	}
}

// The esplora URLs come from the catalog backends, best priority first.
func TestECashEsploraURLsComeFromCatalogBackends(t *testing.T) {
	if got := EsploraURLsForNetwork(NetworkECash); len(got) != 1 || got[0] != "https://esplora.ecash.ninja" {
		t.Errorf("ecash esplora = %q, want the priority 0 backend", got)
	}
}

// The split engine reads drivechain's own BTC explorer first, and the public
// explorers only when it fails.
func TestSplitCheckEsploraURLsReadDrivechainFirst(t *testing.T) {
	want := []string{
		"https://explorer.mainnet.drivechain.info/api",
		"https://mempool.space/api",
		"https://blockstream.info/api",
	}
	got := SplitCheckEsploraURLs()
	if len(got) != len(want) {
		t.Fatalf("split servers = %q, want %q", got, want)
	}
	for i := range want {
		if got[i] != want[i] {
			t.Errorf("split server %d = %q, want %q", i, got[i], want[i])
		}
	}
}

// The signet seed host runs an index only for some chains. A URL for any other
// chain would answer 404, and the explorer would show an empty address.
func TestSidechainEsploraURLOnSignet(t *testing.T) {
	for chain, want := range map[string]string{
		"truthcoin": "https://signet.ecash.eu.com/truthcoin",
		"coinshift": "https://signet.ecash.eu.com/coinshift",
		"thunder":   "https://signet.ecash.eu.com/thunder",
		"bitnames":  "",
		"bitassets": "",
		"photon":    "",
		"zside":     "",
		"bbc":       "",
	} {
		if got := SidechainEsploraURLForNetwork(chain, NetworkSignet); got != want {
			t.Errorf("%s signet index = %q, want %q", chain, got, want)
		}
	}
}
