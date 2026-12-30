package dial

import (
	"context"
	"io"
	"net"
	"net/http"
	"net/http/httptest"
	"slices"
	"sync"
	"sync/atomic"
	"testing"
	"time"

	"connectrpc.com/connect/v2"
	"connectrpc.com/connect/v2/connecthttp"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	validatorpb "github.com/LayerTwo-Labs/sidesail/dc-hub/server/gen/cusf/mainchain/v1"
	"github.com/LayerTwo-Labs/sidesail/dc-hub/server/gen/cusf/mainchain/v1/mainchainv1connect"
)

// The production keepalive, 100x faster, so the ratios between the timers and
// the callers' cadence are the ones dc-hub runs with.
var testKeepalive = keepalive{
	readIdle:  defaultKeepalive.readIdle / 100,
	ping:      defaultKeepalive.ping / 100,
	writeByte: defaultKeepalive.writeByte / 100,
}

// A healthy backend must never show up as a transport error, whatever the
// callers' cadence: the Docker healthcheck calls every 30s, other deployments
// call more often or go quiet for minutes. In production a 15s idle timeout
// logged two errors per call at the 30s cadence.
func TestHealthyBackendReportsNoTransportErrors(t *testing.T) {
	t.Parallel()

	for _, tt := range []struct {
		name string
		gap  time.Duration
	}{
		{name: "busier than the ping timer", gap: testKeepalive.readIdle / 3},
		{name: "the healthcheck's 30s cadence", gap: testKeepalive.readIdle},
		{name: "quiet for minutes", gap: 6 * testKeepalive.readIdle},
	} {
		t.Run(tt.name, func(t *testing.T) {
			t.Parallel()

			var conns atomic.Int32
			backend := newEnforcer(t)
			backend.Config.ConnState = func(_ net.Conn, s http.ConnState) {
				if s == http.StateNew {
					conns.Add(1)
				}
			}
			backend.Start()

			errs := &transportErrors{}
			client := enforcerClient(backend.Listener.Addr().String(), errs)

			for range 4 {
				_, err := client.GetSidechains(t.Context(), &validatorpb.GetSidechainsRequest{})
				require.NoError(t, err)
				time.Sleep(tt.gap)
			}

			assert.Empty(t, errs.get(), "transport errors from a healthy backend")
			assert.EqualValues(t, 1, conns.Load(), "connections dialled")
		})
	}
}

// Without an idle timeout the pings are the only thing that notices a
// backend that has gone away without closing the connection (a host that
// vanished, a dropped NAT mapping): the dead connection must be closed and
// the next call must dial a fresh one instead of hanging on it.
func TestDeadBackendIsDetectedAndRedialled(t *testing.T) {
	t.Parallel()

	backend := newEnforcer(t)
	backend.Start()
	proxy := newBlackholeProxy(t, backend.Listener.Addr().String())

	errs := &transportErrors{}
	client := enforcerClient(proxy.addr(), errs)

	_, err := client.GetSidechains(t.Context(), &validatorpb.GetSidechainsRequest{})
	require.NoError(t, err)

	proxy.blackholeOpenConns()
	require.Eventually(t, func() bool {
		return slices.Contains(errs.get(), "conn_close_lost_ping")
	}, 3*(testKeepalive.readIdle+testKeepalive.ping), 10*time.Millisecond,
		"the dead connection is closed for a lost ping: %v", errs.get())

	_, err = client.GetSidechains(t.Context(), &validatorpb.GetSidechainsRequest{})
	require.NoError(t, err)
	assert.EqualValues(t, 2, proxy.accepted.Load(), "connections dialled")
}

func enforcerClient(addr string, errs *transportErrors) mainchainv1connect.ValidatorServiceClient {
	return mainchainv1connect.NewValidatorServiceClient(connect.NewClient(connecthttp.NewTransport(
		newClient(testKeepalive, errs.add), "http://"+addr, connecthttp.WithGRPC(),
	)))
}

// newEnforcer returns an unstarted h2c gRPC server answering GetSidechains.
func newEnforcer(t *testing.T) *httptest.Server {
	t.Helper()
	server := connect.NewServer()
	mainchainv1connect.RegisterValidatorServiceHandler(server, fakeEnforcer{})
	mux := http.NewServeMux()
	connecthttp.Mount(mux, server)

	backend := httptest.NewUnstartedServer(mux)
	backend.Config.Protocols = new(http.Protocols)
	backend.Config.Protocols.SetUnencryptedHTTP2(true)
	t.Cleanup(backend.Close)
	return backend
}

type fakeEnforcer struct {
	mainchainv1connect.UnimplementedValidatorServiceHandler
}

func (fakeEnforcer) GetSidechains(context.Context, *validatorpb.GetSidechainsRequest) (*validatorpb.GetSidechainsResponse, error) {
	return &validatorpb.GetSidechainsResponse{}, nil
}

type transportErrors struct {
	mu   sync.Mutex
	errs []string
}

func (e *transportErrors) add(errType string) {
	e.mu.Lock()
	defer e.mu.Unlock()
	e.errs = append(e.errs, errType)
}

func (e *transportErrors) get() []string {
	e.mu.Lock()
	defer e.mu.Unlock()
	return append([]string(nil), e.errs...)
}

// blackholeProxy forwards TCP to a backend until told to blackhole the
// connections it has open: from then on it swallows their bytes in both
// directions and keeps the sockets open, the way a vanished peer looks.
// Connections accepted afterwards forward normally.
type blackholeProxy struct {
	ln       net.Listener
	accepted atomic.Int32

	mu    sync.Mutex
	holes []*atomic.Bool
}

func newBlackholeProxy(t *testing.T, backend string) *blackholeProxy {
	t.Helper()
	ln, err := net.Listen("tcp", "127.0.0.1:0")
	require.NoError(t, err)
	t.Cleanup(func() { _ = ln.Close() })

	p := &blackholeProxy{ln: ln}
	go func() {
		for {
			client, err := ln.Accept()
			if err != nil {
				return
			}
			p.accepted.Add(1)
			server, err := net.Dial("tcp", backend)
			if err != nil {
				_ = client.Close()
				continue
			}
			t.Cleanup(func() { _ = client.Close(); _ = server.Close() })

			hole := new(atomic.Bool)
			p.mu.Lock()
			p.holes = append(p.holes, hole)
			p.mu.Unlock()
			go pipe(server, client, hole)
			go pipe(client, server, hole)
		}
	}()
	return p
}

func (p *blackholeProxy) addr() string { return p.ln.Addr().String() }

func (p *blackholeProxy) blackholeOpenConns() {
	p.mu.Lock()
	defer p.mu.Unlock()
	for _, hole := range p.holes {
		hole.Store(true)
	}
}

func pipe(dst io.Writer, src io.Reader, hole *atomic.Bool) {
	buf := make([]byte, 32<<10)
	for {
		n, err := src.Read(buf)
		if n > 0 && !hole.Load() {
			if _, werr := dst.Write(buf[:n]); werr != nil {
				return
			}
		}
		if err != nil {
			return
		}
	}
}
