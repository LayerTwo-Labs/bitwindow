package dial

import (
	"context"
	"crypto/tls"
	"errors"
	"fmt"
	"net"
	"net/http"
	"sync"
	"time"

	"connectrpc.com/connect/v2"
	"connectrpc.com/connect/v2/connecthttp"
	validatordpb "github.com/LayerTwo-Labs/sidesail/dc-hub/server/gen/cusf/mainchain/v1"
	validatordrpc "github.com/LayerTwo-Labs/sidesail/dc-hub/server/gen/cusf/mainchain/v1/mainchainv1connect"
	"github.com/rs/zerolog"
	"golang.org/x/net/http2"
)

// EnforcerValidator creates a CUSF enforcer (validator & wallet) client.
func EnforcerValidator(ctx context.Context, url string) (
	validatordrpc.ValidatorServiceClient, error,
) {
	if url == "" {
		return nil, errors.New("empty validator url")
	}

	client := validatordrpc.NewValidatorServiceClient(connect.NewClient(connecthttp.NewTransport(
		getSharedClient(ctx), url, connecthttp.WithReadMaxBytes(0), connecthttp.WithGRPC(),
	)))
	_, err := client.GetSidechains(ctx, &validatordpb.GetSidechainsRequest{})
	if err != nil {
		return nil, fmt.Errorf("validator: get sidechains: %w", err)
	}

	return client, nil
}

// keepalive decides how a connection is found dead.
type keepalive struct {
	// A ping goes out after this long without a frame from the server...
	readIdle time.Duration
	// ...and the connection is closed if its ack takes longer than this.
	ping      time.Duration
	writeByte time.Duration
}

// There is deliberately no idle timeout. dc-hub talks to a fixed set of
// backends for its whole life, so an idle connection is one it is about to
// use again, and the pings are what catch one that has died. Closing idle
// connections also miscounts: net/http's HTTP/2 client leaves the read loop's
// ping timer armed after the close, so each idle close was reported as two
// transport errors (read_frame_other, then conn_close_lost_ping when the timer
// pings the closed connection), however long the timeout and whatever the
// callers' cadence.
var defaultKeepalive = keepalive{
	readIdle:  30 * time.Second,
	ping:      15 * time.Second,
	writeByte: 10 * time.Second,
}

var (
	// Shared HTTP client for all connections
	sharedClient *http.Client
	clientOnce   sync.Once
)

// getSharedClient returns a singleton HTTP client for all connections
func getSharedClient(ctx context.Context) *http.Client {
	clientOnce.Do(func() {
		log := zerolog.Ctx(ctx)
		sharedClient = newClient(defaultKeepalive, func(errType string) {
			// The transport redials on its own, so this is a dropped
			// connection (a backend restart, a lost ping), not a failed call.
			log.Warn().Msgf("HTTP/2 transport error: %s", errType)
		})
	})
	return sharedClient
}

func newClient(k keepalive, countError func(errType string)) *http.Client {
	return &http.Client{
		Transport: &http2.Transport{
			AllowHTTP: true,
			DialTLS: func(network, addr string, _ *tls.Config) (net.Conn, error) {
				return net.Dial(network, addr)
			},
			ReadIdleTimeout:  k.readIdle,
			PingTimeout:      k.ping,
			WriteByteTimeout: k.writeByte,
			CountError:       countError,
		},
		Timeout: 30 * time.Second, // Overall request timeout
	}
}
