package daemon

import (
	"context"
	"fmt"
	"iter"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	connectv2 "connectrpc.com/connect/v2"
	"google.golang.org/protobuf/reflect/protoreflect"
	"google.golang.org/protobuf/reflect/protoregistry"

	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/localauth"
)

func linkedProcedures() map[string]bool {
	procs := map[string]bool{}
	protoregistry.GlobalFiles.RangeFiles(func(fd protoreflect.FileDescriptor) bool {
		pkg := string(fd.Package())
		if strings.HasPrefix(pkg, "connectext.") || strings.HasPrefix(pkg, "grpc.") || strings.HasPrefix(pkg, "google.") {
			return true
		}
		for i := range fd.Services().Len() {
			svc := fd.Services().Get(i)
			for j := range svc.Methods().Len() {
				procs[fmt.Sprintf("/%s/%s", svc.FullName(), svc.Methods().Get(j).Name())] = true
			}
		}
		return true
	})
	return procs
}

func TestEveryProcedureHasAClass(t *testing.T) {
	procs := linkedProcedures()
	if len(procs) < 500 {
		t.Fatalf("found only %d procedures", len(procs))
	}
	for p := range procs {
		if !webProcedures[p] {
			t.Errorf("%s is not in webProcedures", p)
		}
	}
	for p := range webProcedures {
		if !procs[p] {
			t.Errorf("%s is in webProcedures but has no procedure", p)
		}
	}
}

func TestCheckWebClassesRefusesAnUnclassifiedProcedure(t *testing.T) {
	specs := func(procedure string) iter.Seq[connectv2.Spec] {
		return func(yield func(connectv2.Spec) bool) { yield(connectv2.Spec{Procedure: procedure}) }
	}
	if err := checkWebClasses(specs("/walletmanager.v1.WalletManagerService/SendTransaction")); err != nil {
		t.Fatal(err)
	}
	if err := checkWebClasses(specs("/x.v1.S/New")); err == nil {
		t.Fatal("an unclassified procedure passed")
	}
}

func TestWebSessionNeedsOnlyItsToken(t *testing.T) {
	dir := t.TempDir()
	if _, err := localauth.WriteCookie(dir); err != nil {
		t.Fatal(err)
	}
	sessions := localauth.NewSessions(nil)
	token, err := sessions.Login()
	if err != nil {
		t.Fatal(err)
	}
	guard := localauth.Guard{Dir: dir, Sessions: sessions, Gate: webGate}
	handler := guard.Middleware(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) { w.WriteHeader(http.StatusOK) }))
	call := func(procedure, bearer string) int {
		req := httptest.NewRequest(http.MethodPost, procedure, nil)
		if bearer != "" {
			req.Header.Set("Authorization", "Bearer "+bearer)
		}
		rec := httptest.NewRecorder()
		handler.ServeHTTP(rec, req)
		return rec.Code
	}

	for _, tc := range []struct {
		name      string
		procedure string
		bearer    string
		want      int
	}{
		{"binary download", "/orchestrator.v1.OrchestratorService/DownloadBinary", token, http.StatusOK},
		{"send", "/walletmanager.v1.WalletManagerService/SendTransaction", token, http.StatusOK},
		{"network switch", "/orchestrator.v1.BitcoinConfService/SetBitcoinConfigNetwork", token, http.StatusOK},
		{"conf write", "/orchestrator.v1.BitcoinConfService/WriteBitcoinConfig", token, http.StatusOK},
		{"read", "/walletmanager.v1.WalletManagerService/GetWalletStatus", token, http.StatusOK},
		{"binary download with no token", "/orchestrator.v1.OrchestratorService/DownloadBinary", "", http.StatusUnauthorized},
		{"binary download with a wrong token", "/orchestrator.v1.OrchestratorService/DownloadBinary", strings.Repeat("0", 64), http.StatusUnauthorized},
		{"unlisted call", "/x.v1.S/New", token, http.StatusForbidden},
		{"raw Core call", "/bitcoin.bitcoind.v1alpha.BitcoinService/DumpPrivKey", token, http.StatusForbidden},
		{"enforcer JSON-RPC", "/enforcer/jsonrpc", token, http.StatusForbidden},
	} {
		t.Run(tc.name, func(t *testing.T) {
			if got := call(tc.procedure, tc.bearer); got != tc.want {
				t.Fatalf("got %d, want %d", got, tc.want)
			}
		})
	}
}

func TestTruthcoinCallsNeedOnlyTheSession(t *testing.T) {
	for _, p := range []string{
		"/truthcoin.v1.TruthcoinService/MarketBuy",
		"/truthcoin.v1.TruthcoinService/MarketCreate",
		"/truthcoin.v1.TruthcoinService/VoteSubmit",
		"/truthcoin.v1.TruthcoinService/VoteReveal",
		"/truthcoin.v1.TruthcoinService/ImportPrivateKey",
		"/truthcoin.v1.TruthcoinService/ChannelOpen",
		"/truthcoin.v1.TruthcoinService/ChannelImport",
		"/truthcoin.v1.TruthcoinService/ChannelClose",
		"/orchestrator.v1.OrchestratorService/SetBallotAutoReveal",
	} {
		if err := webGate(context.Background(), p, http.Header{}.Get); err != nil {
			t.Errorf("%s: %v", p, err)
		}
	}
}
