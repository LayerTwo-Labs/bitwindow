package daemon

import (
	"context"
	"fmt"
	"iter"
	"net/http"
	"regexp"
	"strings"
	"testing"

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
			h.Set(WalletPasswordHeader, password)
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
	wrong := http.Header{WalletPasswordHeader: {"nope"}}.Get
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

var secretField = regexp.MustCompile(`(?i)(mnemonic|seed|xprv|xpriv|private|secret|wif|password|master_key|chain_code|entropy|config_content|cookie)`)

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
		isText := f.Kind() == protoreflect.StringKind || f.Kind() == protoreflect.BytesKind
		if isText && secretField.MatchString(string(f.Name())) {
			return string(f.FullName())
		}
		if f.Message() != nil {
			if p := secretPath(f.Message(), seen); p != "" {
				return p
			}
		}
	}
	return ""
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
