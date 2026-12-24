package api

import (
	"fmt"
	"net"
	"net/http"
	"net/url"
	"strings"
)

var webAllowedHeaders = strings.Join([]string{
	"Authorization",
	"Connect-Accept-Encoding",
	"Connect-Content-Encoding",
	"Connect-Protocol-Version",
	"Connect-Timeout-Ms",
	"Content-Type",
	"Grpc-Timeout",
	"X-Grpc-Web",
	"X-User-Agent",
	"X-Wallet-Password",
}, ", ")

// webOrigins are the page origins that may call bitwindowd: the drivechaind
// listener that serves the web UI, and each allowed host name.
type webOrigins struct {
	host  string
	port  string
	names []string
}

func newWebOrigins(orchestratorAddr string, allowedHosts []string) (webOrigins, error) {
	u, err := url.Parse(ensureScheme(orchestratorAddr))
	if err != nil {
		return webOrigins{}, fmt.Errorf("orchestrator address %q: %w", orchestratorAddr, err)
	}
	if u.Hostname() == "" {
		return webOrigins{}, fmt.Errorf("orchestrator address %q has no host", orchestratorAddr)
	}
	return webOrigins{host: u.Hostname(), port: originPort(u), names: allowedHosts}, nil
}

func ensureScheme(addr string) string {
	if strings.Contains(addr, "://") {
		return addr
	}
	return "http://" + addr
}

func originPort(u *url.URL) string {
	if port := u.Port(); port != "" {
		return port
	}
	if u.Scheme == "https" {
		return "443"
	}
	return "80"
}

func (o webOrigins) allows(origin string) bool {
	u, err := url.Parse(origin)
	if err != nil || (u.Scheme != "http" && u.Scheme != "https") || u.Path != "" || u.User != nil {
		return false
	}
	host := strings.TrimSuffix(u.Hostname(), ".")
	for _, name := range o.names {
		if strings.EqualFold(host, strings.TrimSuffix(name, ".")) {
			return true
		}
	}
	if originPort(u) != o.port {
		return false
	}
	return strings.EqualFold(host, o.host) || (loopbackName(host) && loopbackName(o.host))
}

func loopbackName(host string) bool {
	if strings.EqualFold(host, "localhost") {
		return true
	}
	ip := net.ParseIP(host)
	return ip != nil && ip.IsLoopback()
}

// webCORS lets the web UI call bitwindowd from the drivechaind origin. A
// request from any other origin gets 403. A request with no Origin header,
// such as one from the desktop app, passes.
func webCORS(origins webOrigins, next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		origin := r.Header.Get("Origin")
		if origin == "" {
			next.ServeHTTP(w, r)
			return
		}
		header := w.Header()
		header.Add("Vary", "Origin")
		if !origins.allows(origin) {
			http.Error(w, "forbidden origin", http.StatusForbidden)
			return
		}
		header.Set("Access-Control-Allow-Origin", origin)
		if r.Method == http.MethodOptions && r.Header.Get("Access-Control-Request-Method") != "" {
			header.Add("Vary", "Access-Control-Request-Method")
			header.Add("Vary", "Access-Control-Request-Headers")
			header.Set("Access-Control-Allow-Methods", "GET, POST")
			header.Set("Access-Control-Allow-Headers", webAllowedHeaders)
			header.Set("Access-Control-Max-Age", "7200")
			w.WriteHeader(http.StatusNoContent)
			return
		}
		next.ServeHTTP(w, r)
	})
}
