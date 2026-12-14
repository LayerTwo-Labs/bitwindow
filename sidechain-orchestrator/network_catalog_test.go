package orchestrator

import (
	"testing"

	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/config"
)

func ecashVariantConfig() BinaryConfig {
	return BinaryConfig{
		Name:          "bitcoind",
		IsBitcoinCore: true,
		ChainLayer:    1,
		Variants: map[string]CoreVariantSpec{
			"ecash": {
				ID:        "ecash",
				Subfolder: "{ecash}",
				BaseURL:   "https://releases.ecash.com/L1-ecash-bitcoin/{ecash}/latest/",
				Files: map[string]string{
					"linux-x86_64": "L1-ecash-bitcoin-{ecash}-x86_64-unknown-linux-gnu.zip",
					"macos-arm64":  "L1-ecash-bitcoin-{ecash}-aarch64-apple-darwin.zip",
				},
			},
			"patched": {ID: "patched", Subfolder: "drivechain-patched", Files: map[string]string{"linux-x86_64": "patched.zip"}},
		},
	}
}

func TestExpandECashPlaceholder(t *testing.T) {
	got := expandECashPlaceholder(ecashVariantConfig())

	v := got.Variants["ecash"]
	if v.Subfolder != "ecash" {
		t.Errorf("subfolder = %q, want ecash", v.Subfolder)
	}
	if want := "https://releases.ecash.com/L1-ecash-bitcoin/" + config.ECashReleaseChannel() + "/latest/"; v.BaseURL != want {
		t.Errorf("base URL = %q, want %q", v.BaseURL, want)
	}
	if want := "L1-ecash-bitcoin-ecash-x86_64-unknown-linux-gnu.zip"; v.Files["linux-x86_64"] != want {
		t.Errorf("linux file = %q, want %q", v.Files["linux-x86_64"], want)
	}
	if want := "L1-ecash-bitcoin-ecash-aarch64-apple-darwin.zip"; v.Files["macos-arm64"] != want {
		t.Errorf("macos file = %q, want %q", v.Files["macos-arm64"], want)
	}
	if p := got.Variants["patched"]; p.Subfolder != "drivechain-patched" || p.Files["linux-x86_64"] != "patched.zip" {
		t.Errorf("non-ecash variant changed: %+v", p)
	}
}

func TestUpdateConfigsExpandsPlaceholder(t *testing.T) {
	o := &Orchestrator{configs: map[string]BinaryConfig{}}
	o.UpdateConfigs([]BinaryConfig{ecashVariantConfig()})

	if got := o.configs["bitcoind"].Variants["ecash"].Subfolder; got != "ecash" {
		t.Errorf("subfolder after UpdateConfigs = %q, want ecash", got)
	}
}
