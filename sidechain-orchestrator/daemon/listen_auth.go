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
