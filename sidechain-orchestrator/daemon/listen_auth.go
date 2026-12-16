package daemon

import (
	"fmt"
	"net"
	"net/netip"
	"strings"
)

var tailscaleNets = []netip.Prefix{
	netip.MustParsePrefix("100.64.0.0/10"),
	netip.MustParsePrefix("fd7a:115c:a1e0::/48"),
}

// checkListenAuth refuses a listen address off the loopback interface when
// local auth is off.
func checkListenAuth(listenAddr string, localAuth bool) error {
	if localAuth || isLoopbackAddr(listenAddr) {
		return nil
	}
	return fmt.Errorf("--rpclisten %s is not a loopback address: start with --local-auth, or listen on localhost", listenAddr)
}

// checkWebListen refuses to serve the web UI in plain HTTP on a network that
// is not loopback or Tailscale, unless the owner allows it.
func checkWebListen(listenAddr string, webDir string, plaintext bool) error {
	if webDir == "" || plaintext || isLoopbackAddr(listenAddr) || isTailscaleAddr(listenAddr) {
		return nil
	}
	return fmt.Errorf("--rpclisten %s serves the web UI in plain HTTP: listen on a Tailscale address, or on localhost behind a TLS proxy, or pass --web-plaintext", listenAddr)
}

func isLoopbackAddr(listenAddr string) bool {
	host, _, err := net.SplitHostPort(listenAddr)
	if err != nil {
		return false
	}
	if strings.EqualFold(host, "localhost") {
		return true
	}
	ip := net.ParseIP(host)
	return ip != nil && ip.IsLoopback()
}

func isTailscaleAddr(listenAddr string) bool {
	host, _, err := net.SplitHostPort(listenAddr)
	if err != nil {
		return false
	}
	ip, err := netip.ParseAddr(host)
	if err != nil {
		return false
	}
	ip = ip.Unmap()
	for _, prefix := range tailscaleNets {
		if prefix.Contains(ip) {
			return true
		}
	}
	return false
}
