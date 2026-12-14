package webgateway

import (
	"context"
	"io"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"sync"
	"testing"
	"time"

	"connectrpc.com/connect/v2"
	"connectrpc.com/connect/v2/connecthttp"
	"github.com/stretchr/testify/require"
	"google.golang.org/protobuf/types/known/emptypb"
	"google.golang.org/protobuf/types/known/wrapperspb"

	enforcerpb "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/cusf/mainchain/v1"
	enforcerrpc "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/cusf/mainchain/v1/mainchainv1connect"
	rpc "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/orchestrator/v1/orchestratorv1connect"
	walletpb "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/walletmanager/v1"
	walletrpc "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/walletmanager/v1/walletmanagerv1connect"
)

const testToken = "0000000000000000000000000000000000000000000000000000000000000001"

type fakeClock struct {
	mu sync.Mutex
	t  time.Time
}

func (c *fakeClock) now() time.Time {
	c.mu.Lock()
	defer c.mu.Unlock()
	return c.t
}

func (c *fakeClock) advance(d time.Duration) {
	c.mu.Lock()
	defer c.mu.Unlock()
	c.t = c.t.Add(d)
}

type fakeWallet struct {
	walletrpc.UnimplementedWalletManagerServiceHandler
}

func seedWallet() *walletpb.WalletMetadata {
	return &walletpb.WalletMetadata{
		Id:             "w1",
		MasterMnemonic: "abandon abandon",
		L1Mnemonic:     "zoo zoo",
		Sidechains:     []*walletpb.SidechainStarter{{Slot: 9, Name: "thunder", Mnemonic: "side seed"}},
	}
}

func (fakeWallet) ListWallets(context.Context, *walletpb.ListWalletsRequest) (*walletpb.ListWalletsResponse, error) {
	return &walletpb.ListWalletsResponse{Wallets: []*walletpb.WalletMetadata{seedWallet()}}, nil
}

func (fakeWallet) WatchWalletData(_ context.Context, _ *emptypb.Empty, stream walletrpc.WalletManagerServiceWatchWalletDataServerStream) error {
	return stream.Send(&walletpb.WatchWalletDataResponse{Wallets: []*walletpb.WalletMetadata{seedWallet()}})
}

type fakeEnforcer struct {
	enforcerrpc.UnimplementedValidatorServiceHandler
}

func (fakeEnforcer) GetSidechains(context.Context, *enforcerpb.GetSidechainsRequest) (*enforcerpb.GetSidechainsResponse, error) {
	return &enforcerpb.GetSidechainsResponse{
		Sidechains: []*enforcerpb.GetSidechainsResponse_SidechainInfo{{SidechainNumber: wrapperspb.UInt32(9)}},
	}, nil
}

type testGateway struct {
	*httptest.Server
	clock *fakeClock
}

func newTestGateway(t *testing.T, opts Options) *testGateway {
	t.Helper()
	clock := &fakeClock{t: time.Date(2026, 1, 1, 0, 0, 0, 0, time.UTC)}
	opts.Token = testToken
	opts.Now = clock.now
	if opts.API.Orchestrator == nil {
		opts.API.Orchestrator = rpc.UnimplementedOrchestratorServiceHandler{}
	}
	if opts.API.Wallet == nil {
		opts.API.Wallet = fakeWallet{}
	}
	h, err := New(opts)
	require.NoError(t, err)
	srv := httptest.NewServer(h)
	t.Cleanup(srv.Close)
	return &testGateway{Server: srv, clock: clock}
}

func (g *testGateway) do(t *testing.T, method, path, body string, header http.Header) *http.Response {
	t.Helper()
	req, err := http.NewRequest(method, g.URL+path, strings.NewReader(body))
	require.NoError(t, err)
	for k, v := range header {
		req.Header[k] = v
	}
	resp, err := g.Client().Do(req)
	require.NoError(t, err)
	t.Cleanup(func() { _ = resp.Body.Close() })
	return resp
}

func (g *testGateway) login(t *testing.T) *http.Cookie {
	t.Helper()
	resp := g.do(t, http.MethodPost, "/auth/login", `{"token":"`+testToken+`"}`, nil)
	require.Equal(t, http.StatusNoContent, resp.StatusCode)
	for _, c := range resp.Cookies() {
		if c.Name == SessionCookie {
			return c
		}
	}
	t.Fatal("login set no session cookie")
	return nil
}

func cookieHeader(c *http.Cookie) http.Header {
	return http.Header{"Cookie": {c.Name + "=" + c.Value}, "Content-Type": {"application/json"}}
}

const listWalletsPath = "/api/walletmanager.v1.WalletManagerService/ListWallets"

func TestTokenCreateAndReuse(t *testing.T) {
	dir := filepath.Join(t.TempDir(), "data")

	token, err := LoadOrCreateToken(dir)
	require.NoError(t, err)
	require.Len(t, token, 64)

	info, err := os.Stat(TokenPath(dir))
	require.NoError(t, err)
	if runtime.GOOS != "windows" {
		require.Equal(t, os.FileMode(0o600), info.Mode().Perm())
	}

	again, err := LoadOrCreateToken(dir)
	require.NoError(t, err)
	require.Equal(t, token, again)

	require.NoError(t, os.Remove(TokenPath(dir)))
	rotated, err := LoadOrCreateToken(dir)
	require.NoError(t, err)
	require.NotEqual(t, token, rotated)
}

func TestTokenRejectsBadFile(t *testing.T) {
	dir := t.TempDir()
	require.NoError(t, os.WriteFile(TokenPath(dir), []byte("short"), 0o600))
	_, err := LoadOrCreateToken(dir)
	require.Error(t, err)
}

func TestLogin(t *testing.T) {
	g := newTestGateway(t, Options{})

	resp := g.do(t, http.MethodPost, "/auth/login", `{"token":"wrong"}`, nil)
	require.Equal(t, http.StatusUnauthorized, resp.StatusCode)
	require.Empty(t, resp.Cookies())

	c := g.login(t)
	require.True(t, c.HttpOnly)
	require.Equal(t, http.SameSiteStrictMode, c.SameSite)
	require.Equal(t, "/", c.Path)
	require.False(t, c.Secure)
	require.Equal(t, int(SessionTTL.Seconds()), c.MaxAge)

	resp = g.do(t, http.MethodPost, "/auth/login", `{"token":"`+testToken+`"}`, http.Header{"X-Forwarded-Proto": {"https"}})
	require.Equal(t, http.StatusNoContent, resp.StatusCode)
	require.True(t, resp.Cookies()[0].Secure)

	resp = g.do(t, http.MethodGet, "/auth/login", "", nil)
	require.Equal(t, http.StatusMethodNotAllowed, resp.StatusCode)
}

func TestLoginRateLimit(t *testing.T) {
	g := newTestGateway(t, Options{})

	for range loginLimit {
		resp := g.do(t, http.MethodPost, "/auth/login", `{"token":"wrong"}`, nil)
		require.Equal(t, http.StatusUnauthorized, resp.StatusCode)
	}
	resp := g.do(t, http.MethodPost, "/auth/login", `{"token":"`+testToken+`"}`, nil)
	require.Equal(t, http.StatusTooManyRequests, resp.StatusCode)
	require.NotEmpty(t, resp.Header.Get("Retry-After"))

	g.clock.advance(loginLimitWindow)
	g.login(t)
}

func TestSessionRequired(t *testing.T) {
	g := newTestGateway(t, Options{})

	resp := g.do(t, http.MethodPost, listWalletsPath, "{}", http.Header{"Content-Type": {"application/json"}})
	require.Equal(t, http.StatusUnauthorized, resp.StatusCode)

	bogus := &http.Cookie{Name: SessionCookie, Value: "nope"}
	resp = g.do(t, http.MethodPost, listWalletsPath, "{}", cookieHeader(bogus))
	require.Equal(t, http.StatusUnauthorized, resp.StatusCode)

	c := g.login(t)
	resp = g.do(t, http.MethodPost, listWalletsPath, "{}", cookieHeader(c))
	require.Equal(t, http.StatusOK, resp.StatusCode)
}

func TestSessionExpiry(t *testing.T) {
	g := newTestGateway(t, Options{})
	c := g.login(t)

	g.clock.advance(SessionTTL - time.Second)
	resp := g.do(t, http.MethodPost, listWalletsPath, "{}", cookieHeader(c))
	require.Equal(t, http.StatusOK, resp.StatusCode)

	g.clock.advance(time.Second)
	resp = g.do(t, http.MethodPost, listWalletsPath, "{}", cookieHeader(c))
	require.Equal(t, http.StatusUnauthorized, resp.StatusCode)
}

func TestLogout(t *testing.T) {
	g := newTestGateway(t, Options{})
	c := g.login(t)

	resp := g.do(t, http.MethodPost, "/auth/logout", "", cookieHeader(c))
	require.Equal(t, http.StatusNoContent, resp.StatusCode)

	resp = g.do(t, http.MethodPost, listWalletsPath, "{}", cookieHeader(c))
	require.Equal(t, http.StatusUnauthorized, resp.StatusCode)
}

func TestOriginCheck(t *testing.T) {
	g := newTestGateway(t, Options{})
	c := g.login(t)

	h := cookieHeader(c)
	h.Set("Origin", "http://evil.example")
	resp := g.do(t, http.MethodPost, listWalletsPath, "{}", h)
	require.Equal(t, http.StatusForbidden, resp.StatusCode)

	resp = g.do(t, http.MethodPost, "/auth/login", `{"token":"`+testToken+`"}`, http.Header{"Origin": {"http://evil.example"}})
	require.Equal(t, http.StatusForbidden, resp.StatusCode)

	h.Set("Origin", g.URL)
	resp = g.do(t, http.MethodPost, listWalletsPath, "{}", h)
	require.Equal(t, http.StatusOK, resp.StatusCode)
}

func TestHiddenRoutes(t *testing.T) {
	g := newTestGateway(t, Options{API: APIOptions{EnforcerURL: func() (string, error) { return "http://127.0.0.1:1", nil }}})
	c := g.login(t)

	for _, path := range []string{
		"/api" + walletrpc.WalletManagerServiceGetWalletSeedProcedure,
		"/api" + rpc.OrchestratorServiceDownloadBinaryProcedure,
		"/api" + rpc.BitcoinConfServiceWriteBitcoinConfigProcedure,
		"/api" + rpc.EnforcerConfServiceWriteEnforcerConfigProcedure,
		"/api" + rpc.SidechainConfServiceWriteSidechainConfigProcedure,
		"/api" + rpc.ThunderConfServiceWriteThunderConfigProcedure,
		"/api" + rpc.OrchestratorServiceCoreRawCallProcedure,
		"/api" + rpc.RegtestServiceResetRegtestProcedure,
		"/api" + walletrpc.WalletManagerServiceExploreSeedProcedure,
		"/api" + walletrpc.WalletManagerServiceGenerateMnemonicProcedure,
		"/api" + walletrpc.WalletManagerServicePreviewWalletFromEntropyProcedure,
		"/api" + enforcerrpc.ValidatorServiceGetChainTipProcedure,
		"/api" + enforcerrpc.BlockProducerServiceProposeWithdrawalBundleProcedure,
		"/api/thunder",
		"/api/bitcoin.bitcoind.v1alpha.BitcoinService/GetBlockchainInfo",
	} {
		resp := g.do(t, http.MethodPost, path, "{}", cookieHeader(c))
		require.Equal(t, http.StatusNotFound, resp.StatusCode, path)
	}

	resp := g.do(t, http.MethodPost, "/api"+rpc.OrchestratorServiceListBinariesProcedure, "{}", cookieHeader(c))
	require.Equal(t, http.StatusNotImplemented, resp.StatusCode)
}

func TestSeedsScrubbed(t *testing.T) {
	g := newTestGateway(t, Options{})
	c := g.login(t)

	httpClient := &http.Client{Transport: cookieTransport{cookie: c, next: g.Client().Transport}}
	client := walletrpc.NewWalletManagerServiceClient(connect.NewClient(connecthttp.NewTransport(httpClient, g.URL+"/api")))

	list, err := client.ListWallets(t.Context(), &walletpb.ListWalletsRequest{})
	require.NoError(t, err)
	requireNoSeeds(t, list.Wallets)

	stream, err := client.WatchWalletData(t.Context(), &emptypb.Empty{})
	require.NoError(t, err)
	msg, err := stream.Receive()
	require.NoError(t, err)
	requireNoSeeds(t, msg.Wallets)
	require.NoError(t, stream.Close())
}

func requireNoSeeds(t *testing.T, wallets []*walletpb.WalletMetadata) {
	t.Helper()
	require.Len(t, wallets, 1)
	w := wallets[0]
	require.Equal(t, "w1", w.Id)
	require.Empty(t, w.MasterMnemonic)
	require.Empty(t, w.L1Mnemonic)
	require.Len(t, w.Sidechains, 1)
	require.Equal(t, "thunder", w.Sidechains[0].Name)
	require.Empty(t, w.Sidechains[0].Mnemonic)
}

type cookieTransport struct {
	cookie *http.Cookie
	next   http.RoundTripper
}

func (t cookieTransport) RoundTrip(r *http.Request) (*http.Response, error) {
	r = r.Clone(r.Context())
	r.AddCookie(t.cookie)
	return t.next.RoundTrip(r)
}

func TestThunderProxy(t *testing.T) {
	var gotPath, gotCookie, gotOrigin, gotBody string
	thunder := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		gotPath = r.URL.Path
		gotCookie = r.Header.Get("Cookie")
		gotOrigin = r.Header.Get("Origin")
		body, _ := io.ReadAll(r.Body)
		gotBody = string(body)
		w.Header().Set("Content-Type", "application/json")
		_, _ = io.WriteString(w, `{"jsonrpc":"2.0","id":1,"result":"txid"}`)
	}))
	t.Cleanup(thunder.Close)

	g := newTestGateway(t, Options{API: APIOptions{
		ThunderAddr: func() (string, error) { return strings.TrimPrefix(thunder.URL, "http://"), nil },
	}})
	c := g.login(t)

	h := cookieHeader(c)
	h.Set("Origin", g.URL)
	req := `{"jsonrpc":"2.0","id":1,"method":"withdraw","params":["bc1q",1000,10,100]}`
	resp := g.do(t, http.MethodPost, "/api/thunder", req, h)
	require.Equal(t, http.StatusOK, resp.StatusCode)
	body, err := io.ReadAll(resp.Body)
	require.NoError(t, err)
	require.JSONEq(t, `{"jsonrpc":"2.0","id":1,"result":"txid"}`, string(body))
	require.Equal(t, "/", gotPath)
	require.Equal(t, req, gotBody)
	require.Empty(t, gotCookie)
	require.Empty(t, gotOrigin)

	resp = g.do(t, http.MethodGet, "/api/thunder", "", cookieHeader(c))
	require.Equal(t, http.StatusMethodNotAllowed, resp.StatusCode)
}

func TestThunderProxyNotConfigured(t *testing.T) {
	g := newTestGateway(t, Options{API: APIOptions{
		ThunderAddr: func() (string, error) { return "", os.ErrNotExist },
	}})
	c := g.login(t)
	resp := g.do(t, http.MethodPost, "/api/thunder", "{}", cookieHeader(c))
	require.Equal(t, http.StatusServiceUnavailable, resp.StatusCode)
}

func TestEnforcerTranscode(t *testing.T) {
	server := connect.NewServer()
	enforcerrpc.RegisterValidatorServiceHandler(server, fakeEnforcer{})
	mux := http.NewServeMux()
	connecthttp.Mount(mux, server)
	enforcer := httptest.NewUnstartedServer(mux)
	enforcer.Config.Protocols = new(http.Protocols)
	enforcer.Config.Protocols.SetUnencryptedHTTP2(true)
	enforcer.Start()
	t.Cleanup(enforcer.Close)

	g := newTestGateway(t, Options{API: APIOptions{
		EnforcerURL: func() (string, error) { return enforcer.URL, nil },
	}})
	c := g.login(t)

	httpClient := &http.Client{Transport: cookieTransport{cookie: c, next: g.Client().Transport}}
	for name, opts := range map[string][]connecthttp.Option{
		"connect json": {connecthttp.WithProtoJSON()},
		"connect":      nil,
		"grpc-web":     {connecthttp.WithGRPCWeb()},
	} {
		t.Run(name, func(t *testing.T) {
			client := enforcerrpc.NewValidatorServiceClient(connect.NewClient(connecthttp.NewTransport(httpClient, g.URL+"/api", opts...)))
			resp, err := client.GetSidechains(t.Context(), &enforcerpb.GetSidechainsRequest{})
			require.NoError(t, err)
			require.Len(t, resp.Sidechains, 1)
			require.Equal(t, uint32(9), resp.Sidechains[0].GetSidechainNumber().GetValue())
		})
	}
}

func TestStaticFiles(t *testing.T) {
	dir := t.TempDir()
	write := func(name, body string) {
		path := filepath.Join(dir, name)
		require.NoError(t, os.MkdirAll(filepath.Dir(path), 0o755))
		require.NoError(t, os.WriteFile(path, []byte(body), 0o644))
	}
	write("index.html", "home")
	write("login.html", "login")
	write("wallet/index.html", "wallet")
	write("404.html", "missing")
	write("_next/static/app.js", "js")
	require.NoError(t, os.WriteFile(filepath.Join(filepath.Dir(dir), "secret.txt"), []byte("secret"), 0o644))

	g := newTestGateway(t, Options{WebDir: dir})

	for _, tc := range []struct {
		path, body string
		status     int
		html       bool
	}{
		{"/", "home", http.StatusOK, true},
		{"/login?token=abc", "login", http.StatusOK, true},
		{"/login.html", "login", http.StatusOK, true},
		{"/wallet", "wallet", http.StatusOK, true},
		{"/_next/static/app.js", "js", http.StatusOK, false},
		{"/nope", "missing", http.StatusNotFound, true},
		{"/../secret.txt", "missing", http.StatusNotFound, true},
		{"/%2e%2e/secret.txt", "missing", http.StatusNotFound, true},
	} {
		resp := g.do(t, http.MethodGet, tc.path, "", nil)
		body, err := io.ReadAll(resp.Body)
		require.NoError(t, err)
		require.Equal(t, tc.status, resp.StatusCode, tc.path)
		require.Equal(t, tc.body, string(body), tc.path)
		require.Equal(t, "nosniff", resp.Header.Get("X-Content-Type-Options"))
		require.Equal(t, "no-referrer", resp.Header.Get("Referrer-Policy"))
		require.Equal(t, "DENY", resp.Header.Get("X-Frame-Options"))
		if tc.html {
			require.Equal(t, "no-store", resp.Header.Get("Cache-Control"), tc.path)
			require.Contains(t, resp.Header.Get("Content-Type"), "text/html", tc.path)
		} else {
			require.Empty(t, resp.Header.Get("Cache-Control"), tc.path)
		}
	}

	resp := g.do(t, http.MethodPost, "/", "", nil)
	require.Equal(t, http.StatusMethodNotAllowed, resp.StatusCode)
}

func TestStaticWithoutWebDir(t *testing.T) {
	g := newTestGateway(t, Options{})
	resp := g.do(t, http.MethodGet, "/", "", nil)
	require.Equal(t, http.StatusNotFound, resp.StatusCode)
}
