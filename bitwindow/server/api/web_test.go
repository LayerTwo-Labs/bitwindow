package api

import (
	"context"
	"encoding/base64"
	"encoding/json"
	"errors"
	"io"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync/atomic"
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

const webPassword = "pass"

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
		require.True(t, webOpenProcedures[p] || webSensitiveProcedures[p], "%s has no class", p)
		require.False(t, webOpenProcedures[p] && webSensitiveProcedures[p], "%s is in both classes", p)
	}
	for _, set := range []map[string]bool{webOpenProcedures, webSensitiveProcedures} {
		for p := range set {
			require.True(t, procs[p], "%s has a class but no procedure", p)
		}
	}
}

func TestChequeKeysNeedTheWalletPassword(t *testing.T) {
	require.True(t, webOpenProcedures["/wallet.v1.WalletService/ListChequeStates"])
	require.True(t, webOpenProcedures["/wallet.v1.WalletService/PreviewSweep"])
	for _, p := range []string{
		"/wallet.v1.WalletService/CheckChequeFunding",
		"/wallet.v1.WalletService/GetCheque",
		"/wallet.v1.WalletService/GetChequePrivateKey",
		"/wallet.v1.WalletService/ListCheques",
		"/wallet.v1.WalletService/SweepCheque",
	} {
		require.True(t, webSensitiveProcedures[p], p)
	}
}

var bitwindowdPackages = map[string]struct{}{
	"bitdrive": {}, "bitwindowd": {}, "consolidation": {}, "drivechain": {}, "fast_withdrawal": {},
	"health": {}, "m4": {}, "misc": {}, "multisig": {}, "notification": {}, "sidechain": {},
	"utils": {}, "wallet": {}, "walletpsbt": {}, "localauth": {},
}

func TestBootRefusesAProcedureWithNoClass(t *testing.T) {
	const procedure = "/misc.v1.MiscService/ListTopics"
	delete(webOpenProcedures, procedure)
	t.Cleanup(func() { webOpenProcedures[procedure] = true })
	conf := config.Config{Datadir: t.TempDir()}
	require.NoError(t, conf.Finalize(config.NetworkRegtest))
	_, err := New(t.Context(), webServices(t, "http://localhost:1", t.TempDir()), conf, nil)
	require.ErrorContains(t, err, procedure+" has no web session class")
}

type fakeWalletManager struct {
	orchrpc.UnimplementedWalletManagerServiceHandler
	encrypted atomic.Bool
	checks    atomic.Int32
}

func (f *fakeWalletManager) GetWalletStatus(context.Context, *orchpb.GetWalletStatusRequest) (*orchpb.GetWalletStatusResponse, error) {
	return &orchpb.GetWalletStatusResponse{Encrypted: f.encrypted.Load()}, nil
}

func (f *fakeWalletManager) CheckWalletPassword(_ context.Context, req *orchpb.CheckWalletPasswordRequest) (*orchpb.CheckWalletPasswordResponse, error) {
	f.checks.Add(1)
	if !f.encrypted.Load() {
		return nil, connect.NewError(connect.CodeFailedPrecondition, "wallet is not encrypted")
	}
	return &orchpb.CheckWalletPasswordResponse{Correct: req.Password == webPassword}, nil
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
	wallet     *fakeWalletManager
}

func newWebKit(t *testing.T) webKit {
	t.Helper()
	wallet := &fakeWalletManager{}
	wallet.encrypted.Store(true)
	server := connect.NewServer()
	orchrpc.RegisterWalletManagerServiceHandler(server, wallet)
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
	return webKit{url: web.URL, cookie: cookie, orchOrigin: orch.URL, wallet: wallet}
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

func password(p string) map[string]string {
	return map[string]string{localauth.WalletPasswordHeader: base64.StdEncoding.EncodeToString([]byte(p))}
}

const (
	openCall      = "/misc.v1.MiscService/ListTopics"
	sensitiveCall = "/misc.v1.MiscService/CommentNews"
)

func TestWebSessionGate(t *testing.T) {
	k := newWebKit(t)
	session := k.login(t)

	require.Equal(t, http.StatusOK, k.call(t, openCall, session, nil).status)

	r := k.call(t, sensitiveCall, session, nil)
	require.Equal(t, "permission_denied", r.code)
	require.Equal(t, "enter the wallet password", r.msg)

	r = k.call(t, sensitiveCall, session, password("wrong"))
	require.Equal(t, "permission_denied", r.code)
	require.Equal(t, "wrong wallet password", r.msg)

	r = k.call(t, sensitiveCall, session, password(webPassword))
	require.NotEqual(t, "permission_denied", r.code, r.msg)
	require.NotEqual(t, "unauthenticated", r.code, r.msg)

	r = k.call(t, "/cusf.mainchain.v1.ValidatorService/GetChainInfo", session, nil)
	require.Equal(t, "permission_denied", r.code)
	require.Equal(t, "web sessions cannot make this call", r.msg)

	r = k.call(t, "/enforcer/jsonrpc", session, nil)
	require.Equal(t, http.StatusUnauthorized, r.status)

	r = k.call(t, "/localauth.v1.AuthService/Login", session, nil)
	require.Equal(t, "permission_denied", r.code)

	k.wallet.encrypted.Store(false)
	r = k.call(t, sensitiveCall, session, password(webPassword))
	require.Equal(t, "failed_precondition", r.code)
	require.Equal(t, "set a wallet password in BitWindow to do this from the web UI", r.msg)
}

func TestBitDriveClasses(t *testing.T) {
	for _, p := range []string{"ListFiles", "ScanForFiles", "GetBitdriveDir"} {
		require.True(t, webOpenProcedures["/bitdrive.v1.BitDriveService/"+p], "%s is not open", p)
	}
	for _, p := range []string{"StoreFile", "DownloadPendingFiles", "GetFile", "RetrieveContent", "DeleteFile", "WipeData", "OpenBitdriveDir"} {
		require.True(t, webSensitiveProcedures["/bitdrive.v1.BitDriveService/"+p], "%s is not sensitive", p)
	}
}

func TestCookieCallsSkipTheGate(t *testing.T) {
	k := newWebKit(t)
	r := k.call(t, sensitiveCall, k.cookie, nil)
	require.NotEqual(t, "permission_denied", r.code, r.msg)
	require.NotEqual(t, "unauthenticated", r.code, r.msg)
	require.Zero(t, k.wallet.checks.Load())

	r = k.call(t, openCall, "", nil)
	require.Equal(t, "unauthenticated", r.code)
	r = k.call(t, openCall, strings.Repeat("0", 64), nil)
	require.Equal(t, "unauthenticated", r.code)
}

func TestLogoutEndsTheSession(t *testing.T) {
	k := newWebKit(t)
	session := k.login(t)
	other := k.login(t)
	require.Equal(t, http.StatusOK, k.call(t, "/localauth.v1.AuthService/Logout", session, nil).status)
	require.Equal(t, "unauthenticated", k.call(t, openCall, session, nil).code)
	require.Equal(t, http.StatusOK, k.call(t, openCall, other, nil).status)
}

func TestWrongPasswordsEndTheWebSession(t *testing.T) {
	k := newWebKit(t)
	session := k.login(t)
	for range localauth.PasswordStrikes {
		require.Equal(t, "permission_denied", k.call(t, sensitiveCall, session, password("wrong")).code)
	}
	require.Equal(t, "unauthenticated", k.call(t, openCall, session, nil).code)
	require.Equal(t, int32(localauth.PasswordStrikes), k.wallet.checks.Load())
}

func TestCORS(t *testing.T) {
	k := newWebKit(t)
	preflight := func(origin string) *http.Response {
		req, err := http.NewRequestWithContext(t.Context(), http.MethodOptions, k.url+openCall, nil)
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
	r := k.call(t, openCall, session, map[string]string{"Origin": k.orchOrigin})
	require.Equal(t, http.StatusOK, r.status)
	require.Equal(t, k.orchOrigin, r.header.Get("Access-Control-Allow-Origin"))

	foreign := []string{"https://evil.example", "http://localhost:3000", "null", k.url, "http://box.example.ts.net.evil.example"}
	for _, origin := range foreign {
		resp := preflight(origin)
		require.Equal(t, http.StatusForbidden, resp.StatusCode, origin)
		require.Empty(t, resp.Header.Get("Access-Control-Allow-Origin"), origin)
		r := k.call(t, openCall, session, map[string]string{"Origin": origin})
		require.Equal(t, http.StatusForbidden, r.status, origin)
		require.Empty(t, r.header.Get("Access-Control-Allow-Origin"), origin)
	}

	r = k.call(t, openCall, session, nil)
	require.Equal(t, http.StatusOK, r.status)
	require.Empty(t, r.header.Get("Access-Control-Allow-Origin"))
}

func TestHostCheck(t *testing.T) {
	k := newWebKit(t)
	session := k.login(t)
	require.Equal(t, http.StatusForbidden, k.call(t, openCall, session, map[string]string{"Host": "evil.example"}).status)
	require.Equal(t, http.StatusOK, k.call(t, openCall, session, map[string]string{"Host": "box.example.ts.net:8443"}).status)
	require.Equal(t, http.StatusOK, k.call(t, openCall, session, map[string]string{"Host": "localhost"}).status)
}
