package daemon

import (
	"fmt"
	"net"
	"strings"
)

// checkListenAuth refuses a listen address off the loopback interface when
// local auth is off.
func checkListenAuth(listenAddr string, localAuth bool) error {
	if localAuth || isLoopbackAddr(listenAddr) {
		return nil
	}
	return fmt.Errorf("--rpclisten %s is not a loopback address: start with --local-auth, or listen on localhost", listenAddr)
}

// checkWebListen refuses a web UI without local auth, and a web UI in plain
// HTTP off loopback unless the owner allows it.
func checkWebListen(listenAddr string, webDir string, localAuth, plaintext bool) error {
	if webDir == "" {
		return nil
	}
	if !localAuth {
		return fmt.Errorf("--web-dir needs --local-auth")
	}
	if plaintext || isLoopbackAddr(listenAddr) {
		return nil
	}
	return fmt.Errorf("--rpclisten %s is not loopback: listen on 127.0.0.1 behind tailscale serve or a TLS proxy and pass --allowed-host with its name, or pass --web-plaintext", listenAddr)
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
