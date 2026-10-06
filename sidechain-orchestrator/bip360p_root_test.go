package orchestrator

import (
	"context"
	"encoding/hex"
	"net"
	"net/http"
	"sync"
	"testing"

	"connectrpc.com/connect"
	"github.com/btcsuite/btcd/chaincfg"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	enforcerpb "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/cusf/mainchain/v1"
	enforcerrpc "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/cusf/mainchain/v1/mainchainv1connect"
	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/wallet"
)

// fakeBip360 records every root the orchestrator pushes.
type fakeBip360 struct {
	enforcerrpc.UnimplementedBip360ServiceHandler
	port  int
	mu    sync.Mutex
	roots []string
}

func (f *fakeBip360) SetP2QhRoot(_ context.Context, req *connect.Request[enforcerpb.SetP2QhRootRequest]) (*connect.Response[enforcerpb.SetP2QhRootResponse], error) {
	f.mu.Lock()
	f.roots = append(f.roots, req.Msg.RootSecret.Hex.GetValue())
	f.mu.Unlock()
	return connect.NewResponse(&enforcerpb.SetP2QhRootResponse{}), nil
}

func (f *fakeBip360) Roots() []string {
	f.mu.Lock()
	defer f.mu.Unlock()
	return append([]string(nil), f.roots...)
}

// serveFakeBip360 serves the fake over h2c and returns its port.
func serveFakeBip360(t *testing.T, f *fakeBip360) int {
	t.Helper()
	path, handler := enforcerrpc.NewBip360ServiceHandler(f)
	f.port = serveH2c(t, path, handler)
	return f.port
}

// serveH2c serves one connect handler over h2c and returns its port.
func serveH2c(t *testing.T, path string, handler http.Handler) int {
	t.Helper()
	mux := http.NewServeMux()
	mux.Handle(path, handler)
	protocols := new(http.Protocols)
	protocols.SetUnencryptedHTTP2(true)
	srv := &http.Server{Handler: mux, Protocols: protocols}
	ln, err := net.Listen("tcp", "127.0.0.1:0")
	require.NoError(t, err)
	go func() { _ = srv.Serve(ln) }()
	t.Cleanup(func() { _ = srv.Close() })
	return ln.Addr().(*net.TCPAddr).Port
}

func newRootTestOrchestrator(t *testing.T, port int) (*Orchestrator, *wallet.Service) {
	t.Helper()
	o := newTestOrchestrator(t)
	o.NetParams = wallet.StaticParams(&chaincfg.SigNetParams)
	o.configs[bip360pName] = BinaryConfig{Name: bip360pName, Port: port}
	o.monitors[bip360pName] = &ConnectionMonitor{Name: bip360pName, connected: true}
	svc := wallet.NewService(t.TempDir(), testLogger(t))
	t.Cleanup(func() { svc.Close() })
	o.WalletSvc = svc
	return o, svc
}

func TestEnsureP2qhRootPushesOncePerWallet(t *testing.T) {
	fake := &fakeBip360{}
	o, svc := newRootTestOrchestrator(t, serveFakeBip360(t, fake))
	ctx := context.Background()

	// No seeded wallet: nothing to push.
	o.EnsureP2qhRoot(ctx)
	assert.Empty(t, fake.Roots())

	a, err := svc.CreateElectrumWallet("A", nil, nil, "", "", "", "", 0, "")
	require.NoError(t, err)
	want, err := wallet.P2qhRootSecret(a.Master.SeedHex, &chaincfg.SigNetParams, 0)
	require.NoError(t, err)

	o.EnsureP2qhRoot(ctx)
	o.EnsureP2qhRoot(ctx)
	require.Len(t, fake.Roots(), 1, "same wallet pushes once")
	assert.Equal(t, hex.EncodeToString(want[:]), fake.Roots()[0])

	// The cache is keyed by wallet: a reset after a switch pushes the new root.
	b, err := svc.CreateElectrumWallet("B", nil, nil, "", "", "", "", 0, "")
	require.NoError(t, err)
	require.NoError(t, svc.SwitchWallet(b.ID))
	o.ResetP2qhRootCache()
	o.EnsureP2qhRoot(ctx)
	require.Len(t, fake.Roots(), 2)
	assert.NotEqual(t, fake.Roots()[0], fake.Roots()[1])

	// Switching back repushes the first root.
	require.NoError(t, svc.SwitchWallet(a.ID))
	o.ResetP2qhRootCache()
	o.EnsureP2qhRoot(ctx)
	require.Len(t, fake.Roots(), 3)
	assert.Equal(t, hex.EncodeToString(want[:]), fake.Roots()[2])
}

func TestEnsureP2qhRootSkipsUnreachableEnforcer(t *testing.T) {
	fake := &fakeBip360{}
	o, svc := newRootTestOrchestrator(t, serveFakeBip360(t, fake))
	_, err := svc.CreateElectrumWallet("A", nil, nil, "", "", "", "", 0, "")
	require.NoError(t, err)

	o.monitors[bip360pName].connected = false
	o.EnsureP2qhRoot(context.Background())
	assert.Empty(t, fake.Roots())

	// A failed push is retried on the next call.
	o.monitors[bip360pName].connected = true
	o.configs[bip360pName] = BinaryConfig{Name: bip360pName, Port: freePort(t)}
	o.EnsureP2qhRoot(context.Background())
	assert.Empty(t, fake.Roots())
	o.configs[bip360pName] = BinaryConfig{Name: bip360pName, Port: fake.port}
	o.EnsureP2qhRoot(context.Background())
	assert.Len(t, fake.Roots(), 1)
}

// freePort returns a port nothing listens on.
func freePort(t *testing.T) int {
	t.Helper()
	ln, err := net.Listen("tcp", "127.0.0.1:0")
	require.NoError(t, err)
	port := ln.Addr().(*net.TCPAddr).Port
	require.NoError(t, ln.Close())
	return port
}
