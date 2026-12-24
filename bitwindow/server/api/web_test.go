package api

import (
	"context"
	"encoding/json"
	"errors"
	"io"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"connectrpc.com/connect/v2"
	"connectrpc.com/connect/v2/connecthttp"
	corerpc "github.com/barebitcoin/btc-buf/gen/bitcoin/bitcoind/v1alpha/bitcoindv1alphaconnect"
	"github.com/stretchr/testify/require"
	"google.golang.org/protobuf/reflect/protoreflect"
	"google.golang.org/protobuf/reflect/protoregistry"

	"github.com/LayerTwo-Labs/sidesail/bitwindow/server/config"
	_ "github.com/LayerTwo-Labs/sidesail/bitwindow/server/gen/fast_withdrawal/v1"
	cryptorpc "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/cusf/crypto/v1/cryptov1connect"
	validatorrpc "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/cusf/mainchain/v1/mainchainv1connect"
	orchpb "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/walletmanager/v1"
	orchrpc "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/walletmanager/v1/walletmanagerv1connect"
	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/localauth"
	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/sidechain/bitassets"
	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/sidechain/bitnames"
	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/sidechain/coinshift"
	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/sidechain/photon"
	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/sidechain/thunder"
	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/sidechain/truthcoin"
)

func TestEveryProcedureHasAClass(t *testing.T) {
	procs := map[string]bool{}
	cookieOnly := map[string]bool{}
	protoregistry.GlobalFiles.RangeFiles(func(f protoreflect.FileDescriptor) bool {
		_, ours := bitwindowdPackages[strings.TrimSuffix(string(f.Package()), ".v1")]
		services := f.Services()
		for i := range services.Len() {
			svc := services.Get(i)
			if webCookieServices[string(svc.FullName())] {
				cookieOnly[string(svc.FullName())] = true
			}
			if !ours {
				continue
			}
			methods := svc.Methods()
			for j := range methods.Len() {
				procs["/"+string(svc.FullName())+"/"+string(methods.Get(j).Name())] = true
			}
		}
		return true
	})
	require.Greater(t, len(procs), 120)
	require.Len(t, cookieOnly, len(webCookieServices))
	for p := range procs {
		require.True(t, webProcedures[p], "%s is not in webProcedures", p)
	}
	for p := range webProcedures {
		require.True(t, procs[p], "%s is in webProcedures but has no procedure", p)
	}
}

var bitwindowdPackages = map[string]struct{}{
	"bitdrive": {}, "bitwindowd": {}, "consolidation": {}, "drivechain": {}, "fast_withdrawal": {},
	"health": {}, "m4": {}, "misc": {}, "multisig": {}, "notification": {}, "sidechain": {},
	"utils": {}, "wallet": {}, "walletpsbt": {}, "localauth": {},
}

func TestBootRefusesAProcedureWithNoClass(t *testing.T) {
	const procedure = "/misc.v1.MiscService/ListTopics"
	delete(webProcedures, procedure)
	t.Cleanup(func() { webProcedures[procedure] = true })
	conf := config.Config{Datadir: t.TempDir()}
	require.NoError(t, conf.Finalize(config.NetworkRegtest))
	_, err := New(t.Context(), webServices(t, "http://localhost:1", t.TempDir()), conf, nil)
	require.ErrorContains(t, err, procedure+" has no web session class")
}

type fakeWalletManager struct {
	orchrpc.UnimplementedWalletManagerServiceHandler
}

func (f *fakeWalletManager) GetWalletStatus(context.Context, *orchpb.GetWalletStatusRequest) (*orchpb.GetWalletStatusResponse, error) {
	return &orchpb.GetWalletStatusResponse{}, nil
}

func webServices(t *testing.T, orchestratorAddr, cookieDir string) Services {
	return Services{
		MiningPoolFetch:        func(context.Context, string) ([]byte, error) { return nil, errors.New("no pool registry in tests") },
		PriceFetch:             func(context.Context, string) ([]byte, error) { return nil, errors.New("no price in tests") },
		BitcoindConnector:      refuse[corerpc.BitcoinServiceClient],
		EnforcerConnector:      refuse[validatorrpc.ValidatorServiceClient],
		BlockProducerConnector: refuse[validatorrpc.BlockProducerServiceClient],
		MiningConnector:        refuse[validatorrpc.MiningServiceClient],
		CryptoConnector:        refuse[cryptorpc.CryptoServiceClient],
		ThunderConnector:       refuse[*thunder.Client],
		BitNamesConnector:      refuse[*bitnames.Client],
		BitAssetsConnector:     refuse[*bitassets.Client],
		TruthcoinConnector:     refuse[*truthcoin.Client],
		PhotonConnector:        refuse[*photon.Client],
		CoinShiftConnector:     refuse[*coinshift.Client],
		WalletDir:              t.TempDir(),
		OrchestratorAddr:       orchestratorAddr,
		BitwindowDir:           cookieDir,
		AllowedHosts:           []string{"box.example.ts.net"},
	}
}

type webKit struct {
	url        string
	cookie     string
	orchOrigin string
}

func newWebKit(t *testing.T) webKit {
	t.Helper()
	server := connect.NewServer()
	orchrpc.RegisterWalletManagerServiceHandler(server, &fakeWalletManager{})
	mux := http.NewServeMux()
	connecthttp.Mount(mux, server)
	orch := httptest.NewServer(mux)
	t.Cleanup(orch.Close)

	cookieDir := t.TempDir()
	cookie, err := localauth.WriteCookie(cookieDir)
	require.NoError(t, err)
	conf := config.Config{Datadir: t.TempDir()}
	require.NoError(t, conf.Finalize(config.NetworkRegtest))
	srv, err := New(t.Context(), webServices(t, orch.URL, cookieDir), conf, nil)
	require.NoError(t, err)
	t.Cleanup(func() { srv.Shutdown(context.WithoutCancel(t.Context())) })
	web := httptest.NewServer(srv.listenerHandler("127.0.0.1:0"))
	t.Cleanup(web.Close)
	return webKit{url: web.URL, cookie: cookie, orchOrigin: orch.URL}
}

type reply struct {
	status int
	code   string
	msg    string
	header http.Header
}

func (k webKit) call(t *testing.T, procedure, token string, extra map[string]string) reply {
	t.Helper()
	req, err := http.NewRequestWithContext(t.Context(), http.MethodPost, k.url+procedure, strings.NewReader("{}"))
	require.NoError(t, err)
	req.Header.Set("Content-Type", "application/json")
	if token != "" {
		req.Header.Set("Authorization", "Bearer "+token)
	}
	for name, value := range extra {
		if name == "Host" {
			req.Host = value
			continue
		}
		req.Header.Set(name, value)
	}
	resp, err := http.DefaultClient.Do(req)
	require.NoError(t, err)
	body, err := io.ReadAll(resp.Body)
	require.NoError(t, err)
	require.NoError(t, resp.Body.Close())
	var e struct {
		Code    string `json:"code"`
		Message string `json:"message"`
	}
	if resp.StatusCode != http.StatusOK && strings.HasPrefix(resp.Header.Get("Content-Type"), "application/json") {
		require.NoError(t, json.Unmarshal(body, &e))
	}
	if e.Message == "" && resp.StatusCode != http.StatusOK {
		e.Message = strings.TrimSpace(string(body))
	}
	return reply{status: resp.StatusCode, code: e.Code, msg: e.Message, header: resp.Header}
}

func (k webKit) login(t *testing.T) string {
	t.Helper()
	req, err := http.NewRequestWithContext(t.Context(), http.MethodPost, k.url+"/localauth.v1.AuthService/Login", strings.NewReader("{}"))
	require.NoError(t, err)
	req.Header.Set("Content-Type", "application/json")
	req.Header.Set("Authorization", "Bearer "+k.cookie)
	resp, err := http.DefaultClient.Do(req)
	require.NoError(t, err)
	defer resp.Body.Close() //nolint:errcheck
	require.Equal(t, http.StatusOK, resp.StatusCode)
	var body struct {
		SessionToken string `json:"sessionToken"`
	}
	require.NoError(t, json.NewDecoder(resp.Body).Decode(&body))
	require.Len(t, body.SessionToken, 64)
	return body.SessionToken
}

const (
	readCall  = "/misc.v1.MiscService/ListTopics"
	writeCall = "/misc.v1.MiscService/CommentNews"
)

func TestWebSessionGate(t *testing.T) {
	k := newWebKit(t)
	session := k.login(t)

	require.Equal(t, http.StatusOK, k.call(t, readCall, session, nil).status)

	r := k.call(t, writeCall, session, nil)
	require.NotEqual(t, "permission_denied", r.code, r.msg)
	require.NotEqual(t, "unauthenticated", r.code, r.msg)

	r = k.call(t, "/bitwindowd.v1.BitwindowdService/UpdateNetwork", session, nil)
	require.Equal(t, "invalid_argument", r.code, r.msg)
	require.Equal(t, "network required", r.msg)

	r = k.call(t, writeCall, "", nil)
	require.Equal(t, "unauthenticated", r.code)

	r = k.call(t, "/cusf.mainchain.v1.ValidatorService/GetChainInfo", session, nil)
	require.Equal(t, "permission_denied", r.code)
	require.Equal(t, "web sessions cannot make this call", r.msg)

	r = k.call(t, "/enforcer/jsonrpc", session, nil)
	require.Equal(t, http.StatusUnauthorized, r.status)

	r = k.call(t, "/localauth.v1.AuthService/Login", session, nil)
	require.Equal(t, "permission_denied", r.code)
}

func TestCookieCallsSkipTheGate(t *testing.T) {
	k := newWebKit(t)
	r := k.call(t, writeCall, k.cookie, nil)
	require.NotEqual(t, "permission_denied", r.code, r.msg)
	require.NotEqual(t, "unauthenticated", r.code, r.msg)

	r = k.call(t, readCall, "", nil)
	require.Equal(t, "unauthenticated", r.code)
	r = k.call(t, readCall, strings.Repeat("0", 64), nil)
	require.Equal(t, "unauthenticated", r.code)
}

func TestLogoutEndsTheSession(t *testing.T) {
	k := newWebKit(t)
	session := k.login(t)
	other := k.login(t)
	require.Equal(t, http.StatusOK, k.call(t, "/localauth.v1.AuthService/Logout", session, nil).status)
	require.Equal(t, "unauthenticated", k.call(t, readCall, session, nil).code)
	require.Equal(t, http.StatusOK, k.call(t, readCall, other, nil).status)
}

func TestCORS(t *testing.T) {
	k := newWebKit(t)
	preflight := func(origin string) *http.Response {
		req, err := http.NewRequestWithContext(t.Context(), http.MethodOptions, k.url+readCall, nil)
		require.NoError(t, err)
		req.Header.Set("Origin", origin)
		req.Header.Set("Access-Control-Request-Method", http.MethodPost)
		req.Header.Set("Access-Control-Request-Headers", "authorization,content-type,x-wallet-password")
		resp, err := http.DefaultClient.Do(req)
		require.NoError(t, err)
		require.NoError(t, resp.Body.Close())
		return resp
	}
	loopback := strings.Replace(k.orchOrigin, "127.0.0.1", "localhost", 1)
	for _, origin := range []string{k.orchOrigin, loopback, "https://box.example.ts.net", "https://box.example.ts.net:8443"} {
		resp := preflight(origin)
		require.Equal(t, http.StatusNoContent, resp.StatusCode, origin)
		require.Equal(t, origin, resp.Header.Get("Access-Control-Allow-Origin"), origin)
		require.Contains(t, resp.Header.Get("Access-Control-Allow-Headers"), "Authorization")
		require.Contains(t, resp.Header.Get("Access-Control-Allow-Headers"), "X-Wallet-Password")
		require.Contains(t, resp.Header.Get("Access-Control-Allow-Methods"), "POST")
	}
	session := k.login(t)
	r := k.call(t, readCall, session, map[string]string{"Origin": k.orchOrigin})
	require.Equal(t, http.StatusOK, r.status)
	require.Equal(t, k.orchOrigin, r.header.Get("Access-Control-Allow-Origin"))

	foreign := []string{"https://evil.example", "http://localhost:3000", "null", k.url, "http://box.example.ts.net.evil.example"}
	for _, origin := range foreign {
		resp := preflight(origin)
		require.Equal(t, http.StatusForbidden, resp.StatusCode, origin)
		require.Empty(t, resp.Header.Get("Access-Control-Allow-Origin"), origin)
		r := k.call(t, readCall, session, map[string]string{"Origin": origin})
		require.Equal(t, http.StatusForbidden, r.status, origin)
		require.Empty(t, r.header.Get("Access-Control-Allow-Origin"), origin)
	}

	r = k.call(t, readCall, session, nil)
	require.Equal(t, http.StatusOK, r.status)
	require.Empty(t, r.header.Get("Access-Control-Allow-Origin"))
}

func TestHostCheck(t *testing.T) {
	k := newWebKit(t)
	session := k.login(t)
	require.Equal(t, http.StatusForbidden, k.call(t, readCall, session, map[string]string{"Host": "evil.example"}).status)
	require.Equal(t, http.StatusOK, k.call(t, readCall, session, map[string]string{"Host": "box.example.ts.net:8443"}).status)
	require.Equal(t, http.StatusOK, k.call(t, readCall, session, map[string]string{"Host": "localhost"}).status)
}
