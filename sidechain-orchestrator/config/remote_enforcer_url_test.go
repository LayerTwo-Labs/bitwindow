package config

import (
	"errors"
	"testing"
)

func TestParseRemoteEnforcerURL(t *testing.T) {
	for raw, want := range map[string]string{
		"http://127.0.0.1:50051":             "http://127.0.0.1:50051",
		" https://enforcer.example:443 ":     "https://enforcer.example:443",
		"https://seed.ecash.eu.com/enforcer": "https://seed.ecash.eu.com/enforcer",
		"http://[::1]:8080":                  "http://[::1]:8080",
	} {
		got, err := ParseRemoteEnforcerURL(raw)
		if err != nil {
			t.Fatalf("ParseRemoteEnforcerURL(%q) failed: %v", raw, err)
		}
		if got != want {
			t.Fatalf("ParseRemoteEnforcerURL(%q) = %q, want %q", raw, got, want)
		}
	}
	for _, raw := range []string{
		"",
		"enforcer.example:50051",
		"ftp://enforcer.example:21",
		"http://:50051",
		"http://enforcer.example:0",
		"http://enforcer.example:70000",
		"http://enforcer.example:port",
		"http://user:pass@enforcer.example:50051",
		"http://enforcer.example:50051?a=b",
	} {
		if _, err := ParseRemoteEnforcerURL(raw); !errors.Is(err, ErrInvalidRemoteEnforcerURL) {
			t.Fatalf("ParseRemoteEnforcerURL(%q) error = %v, want ErrInvalidRemoteEnforcerURL", raw, err)
		}
	}
}

func TestRemoteEnforcerURLPrefersTheUserURL(t *testing.T) {
	const userURL = "http://127.0.0.1:50051"
	if got := RemoteEnforcerURL(NetworkMainnet, userURL); got != userURL {
		t.Fatalf("user URL = %q, want %q", got, userURL)
	}
	if got := RemoteEnforcerURL(NetworkMainnet, ""); got != RemoteEnforcerURLForNetwork(NetworkMainnet) {
		t.Fatalf("no user URL = %q, want the published URL", got)
	}
}
