package daemon

import (
	"context"
	"encoding/base64"
	"fmt"
	"iter"
	"net/http"
	"regexp"
	"strings"
	"sync"
	"sync/atomic"
	"testing"
	"time"

	"connectrpc.com/connect"
	connectv2 "connectrpc.com/connect/v2"
	"google.golang.org/protobuf/reflect/protoreflect"
	"google.golang.org/protobuf/reflect/protoregistry"

	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/localauth"
	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/wallet"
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
		if !webOpenProcedures[p] && !webSensitiveProcedures[p] {
			t.Errorf("%s is in neither webOpenProcedures nor webSensitiveProcedures", p)
		}
	}
	for _, set := range []map[string]bool{webOpenProcedures, webSensitiveProcedures} {
		for p := range set {
			if !procs[p] {
				t.Errorf("%s has a class but no procedure", p)
			}
		}
	}
	for p := range webOpenProcedures {
		if webSensitiveProcedures[p] {
			t.Errorf("%s is in both classes", p)
		}
	}
}

type fakeWallet struct {
	encrypted bool
	password  string
}

func (f fakeWallet) IsEncrypted() bool { return f.encrypted }

func (f fakeWallet) CheckPassword(p string) error {
	switch {
	case !f.encrypted:
		return wallet.ErrNotEncrypted
	case p != f.password:
		return wallet.ErrIncorrectPassword
	}
	return nil
}

func TestWebGate(t *testing.T) {
	const send = "/walletmanager.v1.WalletManagerService/SendTransaction"
	const read = "/walletmanager.v1.WalletManagerService/GetWalletStatus"
	headers := func(password string) func(string) string {
		h := http.Header{}
		if password != "" {
			h.Set(localauth.WalletPasswordHeader, base64.StdEncoding.EncodeToString([]byte(password)))
		}
		return h.Get
	}
	sessions := localauth.NewSessions(nil)
	token, err := sessions.Login()
	if err != nil {
		t.Fatal(err)
	}
	id, _ := sessions.Use(token)
	ctx := localauth.WithSession(context.Background(), id)
	encrypted := webGate(fakeWallet{encrypted: true, password: "pass"}, sessions)

	for _, tc := range []struct {
		name      string
		gate      func(context.Context, string, func(string) string) *connect.Error
		procedure string
		password  string
		want      connect.Code
	}{
		{"read needs no password", encrypted, read, "", 0},
		{"unclassified call", encrypted, "/x.v1.S/New", "pass", connect.CodePermissionDenied},
		{"send without password", encrypted, send, "", connect.CodePermissionDenied},
		{"send with password", encrypted, send, "pass", 0},
		{"send with wrong password", encrypted, send, "nope", connect.CodePermissionDenied},
		{"send with a non-ASCII password", webGate(fakeWallet{encrypted: true, password: "密碼123🔑"}, sessions), send, "密碼123🔑", 0},
		{"wallet with no password", webGate(fakeWallet{}, sessions), send, "pass", connect.CodeFailedPrecondition},
		{"read on wallet with no password", webGate(fakeWallet{}, sessions), read, "", 0},
		{"raw Core call", encrypted, "/bitcoin.bitcoind.v1alpha.BitcoinService/DumpPrivKey", "", connect.CodePermissionDenied},
		{"enforcer JSON-RPC", encrypted, "/enforcer/jsonrpc", "pass", connect.CodePermissionDenied},
	} {
		t.Run(tc.name, func(t *testing.T) {
			err := tc.gate(ctx, tc.procedure, headers(tc.password))
			var got connect.Code
			if err != nil {
				got = err.Code()
			}
			if got != tc.want {
				t.Fatalf("got %v (%v), want %v", got, err, tc.want)
			}
		})
	}
	if _, ok := sessions.Use(token); !ok {
		t.Fatal("one wrong password ended the session")
	}
}

func TestWebGateEndsTheSessionAfterFiveWrongPasswords(t *testing.T) {
	sessions := localauth.NewSessions(nil)
	token, _ := sessions.Login()
	id, _ := sessions.Use(token)
	gate := webGate(fakeWallet{encrypted: true, password: "pass"}, sessions)
	wrong := http.Header{localauth.WalletPasswordHeader: {base64.StdEncoding.EncodeToString([]byte("nope"))}}.Get
	for i := range webPasswordStrikes {
		if _, ok := sessions.Use(token); !ok {
			t.Fatalf("session ended after %d wrong passwords", i)
		}
		err := gate(localauth.WithSession(context.Background(), id), "/thunder.v1.ThunderService/Withdraw", wrong)
		if err.Code() != connect.CodePermissionDenied {
			t.Fatalf("wrong password: %v", err)
		}
	}
	if _, ok := sessions.Use(token); ok {
		t.Fatal("session is live after 5 wrong passwords")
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

var secretField = regexp.MustCompile(`(?i)(mnemonic|seed|xprv|xpriv|private|secret|wif|password|master_key|chain_code|entropy|config_content|cookie|^args$|^argv$|^env$|cmdline|command_line)`)

// openWithSecretFields lists open calls whose handler leaves the secret fields empty.
var openWithSecretFields = map[string]bool{
	"/walletmanager.v1.WalletManagerService/ListWallets": true,
}

func secretPath(md protoreflect.MessageDescriptor, seen map[protoreflect.FullName]bool) string {
	if seen[md.FullName()] {
		return ""
	}
	seen[md.FullName()] = true
	for i := range md.Fields().Len() {
		f := md.Fields().Get(i)
		if secretField.MatchString(string(f.Name())) && carriesText(f) {
			return string(f.FullName())
		}
		if f.IsMap() {
			f = f.MapValue()
		}
		if f.Message() != nil {
			if p := secretPath(f.Message(), seen); p != "" {
				return p
			}
		}
	}
	return ""
}

func carriesText(f protoreflect.FieldDescriptor) bool {
	if f.IsMap() {
		return carriesText(f.MapKey()) || carriesText(f.MapValue())
	}
	switch f.Kind() {
	case protoreflect.StringKind, protoreflect.BytesKind:
		return true
	case protoreflect.MessageKind, protoreflect.GroupKind:
		return hasTextField(f.Message())
	}
	return false
}

func hasTextField(md protoreflect.MessageDescriptor) bool {
	for i := range md.Fields().Len() {
		if k := md.Fields().Get(i).Kind(); k == protoreflect.StringKind || k == protoreflect.BytesKind {
			return true
		}
	}
	return false
}

func TestSecretPathFindsNestedRepeatedAndMapFields(t *testing.T) {
	for _, name := range []protoreflect.FullName{"orchestrator.v1.WatchAppRunsResponse", "walletmanager.v1.WatchWalletDataResponse"} {
		desc, err := protoregistry.GlobalFiles.FindDescriptorByName(name)
		if err != nil {
			t.Fatal(err)
		}
		if secretPath(desc.(protoreflect.MessageDescriptor), map[protoreflect.FullName]bool{}) == "" {
			t.Errorf("%s: found no secret field", name)
		}
	}
}

func TestNoOpenProcedureReturnsASecret(t *testing.T) {
	protoregistry.GlobalFiles.RangeFiles(func(fd protoreflect.FileDescriptor) bool {
		for i := range fd.Services().Len() {
			svc := fd.Services().Get(i)
			for j := range svc.Methods().Len() {
				m := svc.Methods().Get(j)
				p := fmt.Sprintf("/%s/%s", svc.FullName(), m.Name())
				if !webOpenProcedures[p] || openWithSecretFields[p] {
					continue
				}
				if field := secretPath(m.Output(), map[protoreflect.FullName]bool{}); field != "" {
					t.Errorf("%s is open but returns %s", p, field)
				}
			}
		}
		return true
	})
}

var writeVerb = regexp.MustCompile(`^(Set|Start|Stop|Shutdown|Restart|Reset|Create|Delete|Remove|Switch|Write|Download|Import|Restore|Update|Encrypt|Generate|Broadcast|Rebroadcast|Send|Sign|Mine|Connect|Forget|Transfer|Withdraw|Accept|Reject|Apply|Adopt|Report|Prepare|Take|Sync|Lock|Unlock|Change|Cancel|Clear|Register|Reserve|Submit|Propose|Prompt|Close|Rescan|Ensure|Explore|Derive|Combine|Finalize|Publish)`)

func TestOpenProceduresChangeNoState(t *testing.T) {
	for p := range webOpenProcedures {
		method := p[strings.LastIndex(p, "/")+1:]
		if strings.HasPrefix(p, "/localauth.v1.AuthService/") {
			continue
		}
		if writeVerb.MatchString(method) {
			t.Errorf("%s is open but its name says it changes state", p)
		}
	}
	for _, p := range []string{
		"/walletmanager.v1.WalletManagerService/SwitchWallet",
		"/walletmanager.v1.WalletManagerService/GetHardwareXpub",
		"/orchestrator.v1.OrchestratorService/WatchAppRuns",
		"/orchestrator.v1.OrchestratorService/StreamLogs",
		"/bitnames.v1.BitnamesService/GetNewAddress",
		"/bitnames.v1.BitnamesService/GetNewEncryptionKey",
		"/zside.v1.ZSideService/GetNewShieldedAddress",
	} {
		if !webSensitiveProcedures[p] {
			t.Errorf("%s changes state or shows launch data but is not sensitive", p)
		}
	}
}

type slowWallet struct {
	checks  atomic.Int32
	release chan struct{}
}

func (w *slowWallet) IsEncrypted() bool { return true }

func (w *slowWallet) CheckPassword(p string) error {
	w.checks.Add(1)
	<-w.release
	if p == "pass" {
		return nil
	}
	return wallet.ErrIncorrectPassword
}

func TestWebGateChecksAtMostFivePasswordsInParallel(t *testing.T) {
	sessions := localauth.NewSessions(nil)
	token, _ := sessions.Login()
	id, _ := sessions.Use(token)
	w := &slowWallet{release: make(chan struct{})}
	gate := webGate(w, sessions)
	ctx := localauth.WithSession(context.Background(), id)
	wrong := http.Header{localauth.WalletPasswordHeader: {base64.StdEncoding.EncodeToString([]byte("nope"))}}.Get

	var wg sync.WaitGroup
	for range 100 {
		wg.Go(func() { _ = gate(ctx, "/thunder.v1.ThunderService/Withdraw", wrong) })
	}
	time.Sleep(100 * time.Millisecond)
	close(w.release)
	wg.Wait()
	if n := w.checks.Load(); n > webPasswordStrikes {
		t.Fatalf("checked %d passwords", n)
	}
	if sessions.Alive(id) {
		t.Fatal("session is live after the wrong passwords")
	}
}

func TestWebGateRefusesACorrectPasswordAfterTheSessionEnds(t *testing.T) {
	sessions := localauth.NewSessions(nil)
	token, _ := sessions.Login()
	id, _ := sessions.Use(token)
	w := &slowWallet{release: make(chan struct{})}
	gate := webGate(w, sessions)
	done := make(chan *connect.Error)
	go func() {
		done <- gate(localauth.WithSession(context.Background(), id), "/thunder.v1.ThunderService/Withdraw", http.Header{localauth.WalletPasswordHeader: {base64.StdEncoding.EncodeToString([]byte("pass"))}}.Get)
	}()
	for w.checks.Load() == 0 {
		time.Sleep(time.Millisecond)
	}
	sessions.End(id)
	close(w.release)
	if err := <-done; err == nil || err.Code() != connect.CodeUnauthenticated {
		t.Fatalf("got %v, want Unauthenticated", err)
	}
}

func TestWebGateRefusesAPasswordHeaderThatIsNotBase64(t *testing.T) {
	sessions := localauth.NewSessions(nil)
	token, _ := sessions.Login()
	id, _ := sessions.Use(token)
	gate := webGate(fakeWallet{encrypted: true, password: "pass"}, sessions)
	err := gate(localauth.WithSession(context.Background(), id), "/thunder.v1.ThunderService/Withdraw", http.Header{localauth.WalletPasswordHeader: {"not base64!"}}.Get)
	if err == nil || err.Code() != connect.CodeInvalidArgument {
		t.Fatalf("got %v, want InvalidArgument", err)
	}
}
