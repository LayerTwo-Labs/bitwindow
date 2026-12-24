package config

import (
	"errors"
	"fmt"
	"net/url"
	"strconv"
	"strings"

	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/config/netcatalog"
)

// ErrInvalidRemoteEnforcerURL marks a remote enforcer URL that the orchestrator rejects.
var ErrInvalidRemoteEnforcerURL = errors.New("invalid remote enforcer URL")

// ParseRemoteEnforcerURL returns raw without the outer spaces when it is an
// http or https URL with a host and an optional port.
func ParseRemoteEnforcerURL(raw string) (string, error) {
	trimmed := strings.TrimSpace(raw)
	u, err := url.Parse(trimmed)
	if err != nil {
		return "", fmt.Errorf("%w: %v", ErrInvalidRemoteEnforcerURL, err)
	}
	if u.Scheme != "http" && u.Scheme != "https" {
		return "", fmt.Errorf("%w: start it with http:// or https://", ErrInvalidRemoteEnforcerURL)
	}
	if u.Hostname() == "" {
		return "", fmt.Errorf("%w: give a host", ErrInvalidRemoteEnforcerURL)
	}
	if port := u.Port(); port != "" {
		if n, err := strconv.Atoi(port); err != nil || n < 1 || n > 65535 {
			return "", fmt.Errorf("%w: use a port from 1 to 65535", ErrInvalidRemoteEnforcerURL)
		}
	}
	if u.User != nil || u.RawQuery != "" || u.Fragment != "" {
		return "", fmt.Errorf("%w: remove the user, query and fragment", ErrInvalidRemoteEnforcerURL)
	}
	return trimmed, nil
}

// RemoteEnforcerURL returns userURL when it is set, else the published URL of network.
func RemoteEnforcerURL(network Network, userURL string) string {
	if userURL != "" {
		return userURL
	}
	return RemoteEnforcerURLForNetwork(network)
}

// RemoteEnforcerURLForNetwork returns the published validator URL, or an empty string.
func RemoteEnforcerURLForNetwork(network Network) string {
	if network == NetworkRegtest {
		return CurrentRegtestEndpoints().EnforcerURL
	}
	entry := PublishedEndpoints(network)
	if url := entry.Services.Enforcer.URL(); url != "" {
		return url
	}
	embedded, ok := embeddedEntryFor(entry.ID, network)
	if !ok {
		return ""
	}
	return embedded.Services.Enforcer.URL()
}

// embeddedEntryFor finds the compiled-in entry that stands for a network: by
// the published id, else by the network for a caller that has no id yet.
func embeddedEntryFor(id string, network Network) (netcatalog.Network, bool) {
	if id != "" {
		return netcatalog.Embedded().ByID(id)
	}
	return netcatalog.Embedded().ForNetwork(string(network))
}

// NetworkDisplayName is the name the user reads for a network. The catalog
// names the live eCash network, and the rest carry the name of the network.
func NetworkDisplayName(n Network) string {
	if name := PublishedDisplayName(n); name != "" {
		return name
	}
	return string(n)
}
