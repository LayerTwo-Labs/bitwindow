package orchestrator

import (
	"context"
	"encoding/hex"
	"net"
	"net/http"
	"sync"
	"testing"
	"time"

	"connectrpc.com/connect"
	"github.com/btcsuite/btcd/chaincfg"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	enforcerpb "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/cusf/mainchain/v1"
	enforcerrpc "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/cusf/mainchain/v1/mainchainv1connect"
	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/wallet"
)

// vaultCall is one ConfigureVault request the fake saw.
type vaultCall struct {
	key   string
	delay uint32
	probe bool
}

// fakeBip360 records every root the orchestrator pushes and every vault it
// configures. A probe discovers outputs only at discoverDelay.
type fakeBip360 struct {
	enforcerrpc.UnimplementedBip360ServiceHandler
	port          int
	discoverDelay uint32
	mu            sync.Mutex
	roots         []string
	vaults        []vaultCall
	configured    bool
}

func (f *fakeBip360) GetVaultInfo(context.Context, *connect.Request[enforcerpb.GetVaultInfoRequest]) (*connect.Response[enforcerpb.GetVaultInfoResponse], error) {
	f.mu.Lock()
	defer f.mu.Unlock()
	res := &enforcerpb.GetVaultInfoResponse{}
	if f.configured {
		res.Config = &enforcerpb.VaultConfig{}
	}
	return connect.NewResponse(res), nil
}

func (f *fakeBip360) ConfigureVault(_ context.Context, req *connect.Request[enforcerpb.ConfigureVaultRequest]) (*connect.Response[enforcerpb.ConfigureVaultResponse], error) {
	f.mu.Lock()
	defer f.mu.Unlock()
	f.vaults = append(f.vaults, vaultCall{req.Msg.RecoveryKey, req.Msg.SpendDelayBlocks, req.Msg.Probe})
	res := &enforcerpb.ConfigureVaultResponse{}
	if req.Msg.SpendDelayBlocks == f.discoverDelay {
		res.DiscoveredOutputs = 1
	}
	if !req.Msg.Probe {
		f.configured = true
	}
	return connect.NewResponse(res), nil
}

func (f *fakeBip360) Vaults() []vaultCall {
	f.mu.Lock()
	defer f.mu.Unlock()
	return append([]vaultCall(nil), f.vaults...)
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

func TestEnsureP2qhRootRestoresTheVault(t *testing.T) {
	t.Run("probes the default key with each delay", func(t *testing.T) {
		fake := &fakeBip360{discoverDelay: 1008}
		o, svc := newRootTestOrchestrator(t, serveFakeBip360(t, fake))
		w, err := svc.CreateElectrumWallet("A", nil, nil, "", "", "", "", 0, "")
		require.NoError(t, err)
		addr, err := wallet.DefaultVaultRecoveryAddress(w, &chaincfg.SigNetParams)
		require.NoError(t, err)

		o.EnsureP2qhRoot(context.Background())
		require.Eventually(t, func() bool { return len(fake.Vaults()) == 3 }, 5*time.Second, 10*time.Millisecond)
		assert.Equal(t, []vaultCall{
			{addr, 144, true},
			{addr, 1008, true},
			{addr, 1008, false},
		}, fake.Vaults())
		require.Eventually(t, func() bool { return svc.VaultConfig(w.ID) != nil }, 5*time.Second, 10*time.Millisecond)
		assert.Equal(t, &wallet.VaultConfig{RecoveryKey: addr, SpendDelayBlocks: 1008}, svc.VaultConfig(w.ID))
	})

	t.Run("uses the recorded vault without probing", func(t *testing.T) {
		fake := &fakeBip360{}
		o, svc := newRootTestOrchestrator(t, serveFakeBip360(t, fake))
		w, err := svc.CreateElectrumWallet("A", nil, nil, "", "", "", "", 0, "")
		require.NoError(t, err)
		require.NoError(t, svc.SetVaultConfig(w.ID, wallet.VaultConfig{RecoveryKey: "tb1pcustom", SpendDelayBlocks: 300}))

		o.EnsureP2qhRoot(context.Background())
		require.Eventually(t, func() bool { return len(fake.Vaults()) == 1 }, 5*time.Second, 10*time.Millisecond)
		assert.Equal(t, []vaultCall{{"tb1pcustom", 300, false}}, fake.Vaults())
	})

	t.Run("leaves a configured vault alone", func(t *testing.T) {
		fake := &fakeBip360{configured: true}
		o, svc := newRootTestOrchestrator(t, serveFakeBip360(t, fake))
		_, err := svc.CreateElectrumWallet("A", nil, nil, "", "", "", "", 0, "")
		require.NoError(t, err)

		o.EnsureP2qhRoot(context.Background())
		time.Sleep(200 * time.Millisecond)
		assert.Empty(t, fake.Vaults())
	})
}
