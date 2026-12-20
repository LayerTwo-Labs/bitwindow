package daemon

import (
	"context"
	"encoding/base64"
	"errors"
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
	noWallet  bool
}

func (f fakeWallet) State() wallet.State {
	if f.noWallet {
		return wallet.StateNoWallet
	}
	return wallet.StateUnlocked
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
		{"stratum status needs no password", encrypted, "/stratum.v1.StratumService/GetStratumStatus", "", 0},
		{"stratum start without password", encrypted, "/stratum.v1.StratumService/StartStratum", "", connect.CodePermissionDenied},
		{"stratum start with password", encrypted, "/stratum.v1.StratumService/StartStratum", "pass", 0},
		{"regtest block without password", encrypted, "/cusf.mainchain.v1.MiningService/GenerateToAddress", "", connect.CodePermissionDenied},
		{"frozen coins read needs no password", encrypted, "/walletmanager.v1.WalletManagerService/ListFrozenCoins", "", 0},
		{"freeze without password", encrypted, "/walletmanager.v1.WalletManagerService/SetFrozenCoins", "", connect.CodePermissionDenied},
		{"freeze with password", encrypted, "/walletmanager.v1.WalletManagerService/SetFrozenCoins", "pass", 0},
		{"reset preview needs no password", encrypted, "/orchestrator.v1.OrchestratorService/GatherFilesToDelete", "", 0},
		{"reset without password", encrypted, "/orchestrator.v1.OrchestratorService/DeleteFiles", "", connect.CodePermissionDenied},
		{"reset with password", encrypted, "/orchestrator.v1.OrchestratorService/DeleteFiles", "pass", 0},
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
	for i := range localauth.PasswordStrikes {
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

func TestWebGateSetup(t *testing.T) {
	const (
		generate  = "/walletmanager.v1.WalletManagerService/GenerateWallet"
		electrum  = "/walletmanager.v1.WalletManagerService/CreateElectrumWallet"
		encrypt   = "/walletmanager.v1.WalletManagerService/EncryptWallet"
		send      = "/walletmanager.v1.WalletManagerService/SendTransaction"
		validate  = "/walletmanager.v1.WalletManagerService/ValidateDescriptor"
		watchOnly = "/walletmanager.v1.WalletManagerService/CreateWatchOnlyWallet"
		multisig  = "/walletmanager.v1.WalletManagerService/CreateMultisigWallet"
	)
	none := http.Header{}.Get
	code := func(err *connect.Error) connect.Code {
		if err == nil {
			return 0
		}
		return err.Code()
	}
	sessions := localauth.NewSessions(nil)
	session := func() context.Context {
		token, err := sessions.Login()
		if err != nil {
			t.Fatal(err)
		}
		id, _ := sessions.Use(token)
		return localauth.WithSession(context.Background(), id)
	}
	empty := webGate(fakeWallet{noWallet: true}, sessions)
	plain := webGate(fakeWallet{}, sessions)
	encrypted := webGate(fakeWallet{encrypted: true, password: "pass"}, sessions)
	// create runs a create call through the gate and the setup mark, as drivechaind does.
	create := func(ctx context.Context, w fakeWallet, procedure string, header func(string) string, result error) error {
		if err := webGate(w, sessions)(ctx, procedure, header); err != nil {
			return err
		}
		handler := func(context.Context, connectv2.Spec, connectv2.ServerStream) error { return result }
		return webSetupMark(w, sessions)(handler)(ctx, connectv2.Spec{Procedure: procedure}, nil)
	}

	t.Run("no wallet lets a session create one and set its password one time", func(t *testing.T) {
		ctx := session()
		for _, p := range []string{generate, electrum} {
			if err := create(ctx, fakeWallet{noWallet: true}, p, none, nil); err != nil {
				t.Fatalf("%s with no wallet: %v", p, err)
			}
		}
		if err := empty(ctx, send, none); code(err) != connect.CodeFailedPrecondition {
			t.Fatalf("send with no wallet: %v", err)
		}
		if err := plain(ctx, encrypt, none); err != nil {
			t.Fatalf("first encrypt: %v", err)
		}
		if err := plain(ctx, encrypt, none); code(err) != connect.CodeFailedPrecondition {
			t.Fatalf("second encrypt: %v", err)
		}
	})

	t.Run("no wallet lets a session import a descriptor, and the read gives no mark", func(t *testing.T) {
		ctx := session()
		if err := create(ctx, fakeWallet{noWallet: true}, validate, none, nil); err != nil {
			t.Fatalf("validate with no wallet: %v", err)
		}
		if err := plain(ctx, encrypt, none); code(err) != connect.CodeFailedPrecondition {
			t.Fatalf("encrypt after a validate: %v", err)
		}
		for _, p := range []string{watchOnly, multisig} {
			if err := create(session(), fakeWallet{noWallet: true}, p, none, nil); err != nil {
				t.Fatalf("%s with no wallet: %v", p, err)
			}
		}
	})

	t.Run("an encrypted wallet needs the password to read a descriptor", func(t *testing.T) {
		ctx := session()
		if err := encrypted(ctx, validate, none); code(err) != connect.CodePermissionDenied {
			t.Fatalf("validate without password: %v", err)
		}
		pass := http.Header{localauth.WalletPasswordHeader: {base64.StdEncoding.EncodeToString([]byte("pass"))}}.Get
		if err := encrypted(ctx, validate, pass); err != nil {
			t.Fatalf("validate with password: %v", err)
		}
	})

	t.Run("a failed create gives no encrypt", func(t *testing.T) {
		ctx := session()
		if err := create(ctx, fakeWallet{noWallet: true}, generate, none, errors.New("bad path")); err == nil {
			t.Fatal("create passed")
		}
		if err := plain(ctx, encrypt, none); code(err) != connect.CodeFailedPrecondition {
			t.Fatalf("encrypt: %v", err)
		}
	})

	t.Run("a session that created no wallet cannot encrypt", func(t *testing.T) {
		if err := plain(session(), encrypt, none); code(err) != connect.CodeFailedPrecondition {
			t.Fatalf("encrypt: %v", err)
		}
	})

	t.Run("a wallet with no password stops a second create", func(t *testing.T) {
		if err := plain(session(), generate, none); code(err) != connect.CodeFailedPrecondition {
			t.Fatalf("create: %v", err)
		}
	})

	t.Run("an encrypted wallet needs the password to create or encrypt", func(t *testing.T) {
		ctx := session()
		pass := http.Header{localauth.WalletPasswordHeader: {base64.StdEncoding.EncodeToString([]byte("pass"))}}.Get
		if err := encrypted(ctx, generate, none); code(err) != connect.CodePermissionDenied {
			t.Fatalf("create without password: %v", err)
		}
		if err := create(ctx, fakeWallet{encrypted: true, password: "pass"}, generate, pass, nil); err != nil {
			t.Fatalf("create with password: %v", err)
		}
		if err := encrypted(ctx, encrypt, none); code(err) != connect.CodePermissionDenied {
			t.Fatalf("encrypt without password: %v", err)
		}
		// The owner removes the password: a create with a wallet gave no mark.
		if err := plain(ctx, encrypt, none); code(err) != connect.CodeFailedPrecondition {
			t.Fatalf("encrypt after the password is gone: %v", err)
		}
	})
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

// openWithSecretFields lists open calls whose handler leaves the stored secret
// fields empty. A preview returns only a seed it makes from the request.
var openWithSecretFields = map[string]bool{
	"/walletmanager.v1.WalletManagerService/ListWallets":              true,
	"/walletmanager.v1.WalletManagerService/PreviewWalletFromEntropy": true,
	// Gives back only the keys of the text in the request.
	"/walletmanager.v1.WalletManagerService/ParseMultisigConfig": true,
	// Leaves the custom pool password empty for a web session.
	"/stratum.v1.StratumService/GetStratumStatus": true,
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

// openDespiteName lists open calls whose name starts with a write verb but
// that change no state.
var openDespiteName = map[string]bool{
	// Derives a public key of the wallet seed, as FindWalletKeys does.
	"/multisiglounge.v1.MultisigLoungeService/DeriveWalletKey": true,
	// Reads a group from an OP_RETURN and saves nothing.
	"/multisiglounge.v1.MultisigLoungeService/ImportGroupFromTxid": true,
}

func TestOpenProceduresChangeNoState(t *testing.T) {
	for p := range webOpenProcedures {
		method := p[strings.LastIndex(p, "/")+1:]
		if strings.HasPrefix(p, "/localauth.v1.AuthService/") || openDespiteName[p] {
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

func TestWalletStxosIsOpenOnEverySidechain(t *testing.T) {
	for _, service := range []string{
		"bitassets.v1.BitAssetsService",
		"bitnames.v1.BitnamesService",
		"coinshift.v1.CoinShiftService",
		"photon.v1.PhotonService",
		"sidepot.v1.SidepotService",
		"thunder.v1.ThunderService",
		"truthcoin.v1.TruthcoinService",
		"zside.v1.ZSideService",
	} {
		p := "/" + service + "/GetWalletStxos"
		if !webOpenProcedures[p] || webSensitiveProcedures[p] {
			t.Errorf("%s is not open", p)
		}
	}
}

func TestExplorerReadsAreOpen(t *testing.T) {
	gate := webGate(fakeWallet{encrypted: true, password: "pass"}, localauth.NewSessions(nil))
	for _, p := range []string{
		"/bitcoin.bitcoind.v1alpha.BitcoinService/GetBlock",
		"/bitcoin.bitcoind.v1alpha.BitcoinService/EstimateSmartFee",
		"/mempool.v1.MempoolService/GetStats",
		"/mempool.v1.MempoolService/WatchStats",
		"/walletmanager.v1.WalletManagerService/DecodeTransaction",
	} {
		if err := gate(context.Background(), p, http.Header{}.Get); err != nil {
			t.Errorf("%s needs a password: %v", p, err)
		}
	}
}

func TestPeerAndNetworkReadsAreOpen(t *testing.T) {
	gate := webGate(fakeWallet{encrypted: true, password: "pass"}, localauth.NewSessions(nil))
	for _, p := range []string{
		"/bitcoin.bitcoind.v1alpha.BitcoinService/GetPeerInfo",
		"/bitcoin.bitcoind.v1alpha.BitcoinService/GetNetworkInfo",
		"/orchestrator.v1.BitcoinConfService/GetBitcoinNetworkInfo",
	} {
		if err := gate(context.Background(), p, http.Header{}.Get); err != nil {
			t.Errorf("%s needs a password: %v", p, err)
		}
	}
}

func TestBitcoinConfigWithSecretsNeedsThePassword(t *testing.T) {
	sessions := localauth.NewSessions(nil)
	token, _ := sessions.Login()
	id, _ := sessions.Use(token)
	gate := webGate(fakeWallet{encrypted: true, password: "pass"}, sessions)
	for _, p := range []string{
		"/orchestrator.v1.BitcoinConfService/GetBitcoinConfig",
		"/orchestrator.v1.BitcoinConfService/WatchBitcoinConfig",
	} {
		if err := gate(localauth.WithSession(context.Background(), id), p, http.Header{}.Get); err == nil || err.Code() != connect.CodePermissionDenied {
			t.Errorf("%s: got %v, want PermissionDenied", p, err)
		}
	}
}

type slowWallet struct {
	checks  atomic.Int32
	release chan struct{}
}

func (w *slowWallet) State() wallet.State { return wallet.StateUnlocked }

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
	if n := w.checks.Load(); n > localauth.PasswordStrikes {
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

func TestConsoleAndLogCallsNeedThePassword(t *testing.T) {
	sessions := localauth.NewSessions(nil)
	token, err := sessions.Login()
	if err != nil {
		t.Fatal(err)
	}
	id, _ := sessions.Use(token)
	ctx := localauth.WithSession(context.Background(), id)
	gate := webGate(fakeWallet{encrypted: true, password: "pass"}, sessions)
	password := func(p string) func(string) string {
		return http.Header{localauth.WalletPasswordHeader: {base64.StdEncoding.EncodeToString([]byte(p))}}.Get
	}
	procedures := []string{
		"/orchestrator.v1.OrchestratorService/CoreRawCall",
		"/orchestrator.v1.OrchestratorService/StreamLogs",
		"/orchestrator.v1.OrchestratorService/StreamLogFile",
	}
	for _, service := range []string{
		"bitassets.v1.BitAssetsService",
		"bitnames.v1.BitnamesService",
		"coinshift.v1.CoinShiftService",
		"photon.v1.PhotonService",
		"thunder.v1.ThunderService",
		"truthcoin.v1.TruthcoinService",
		"zside.v1.ZSideService",
	} {
		procedures = append(procedures, "/"+service+"/CallRaw")
	}
	for _, p := range procedures {
		if err := gate(ctx, p, http.Header{}.Get); err == nil || err.Code() != connect.CodePermissionDenied {
			t.Errorf("%s without a password: got %v, want permission denied", p, err)
		}
		if err := gate(ctx, p, password("pass")); err != nil {
			t.Errorf("%s with the password: %v", p, err)
		}
	}
	if err := gate(ctx, "/orchestrator.v1.OrchestratorService/StreamLogFile", password("nope")); err == nil || err.Code() != connect.CodePermissionDenied {
		t.Errorf("log file with a wrong password: got %v, want permission denied", err)
	}
}

func TestMultisigLoungeClasses(t *testing.T) {
	for _, m := range []string{
		"BuildDescriptors", "DeriveWalletKey", "FindWalletKeys", "GetGroupBalance",
		"GetGroupHistory", "ImportGroupFromTxid", "ValidatePsbt",
	} {
		if p := "/multisiglounge.v1.MultisigLoungeService/" + m; !webOpenProcedures[p] {
			t.Errorf("%s is not open", p)
		}
	}
	for _, m := range []string{
		"CombineAndBroadcast", "CreateSpendPsbt", "PublishGroup", "RestoreHistory", "SignTransaction", "SyncGroup",
	} {
		if p := "/multisiglounge.v1.MultisigLoungeService/" + m; !webSensitiveProcedures[p] {
			t.Errorf("%s is not sensitive", p)
		}
	}
	for _, m := range []string{"ParseMultisigConfig", "ListDerivationPaths", "ValidateDerivationPath"} {
		if p := "/walletmanager.v1.WalletManagerService/" + m; !webOpenProcedures[p] {
			t.Errorf("%s is not open", p)
		}
	}
	// A descriptor can hold private keys.
	for _, m := range []string{"DeriveKeystore", "CreateMultisigWallet", "CreateWatchOnlyWallet", "CreateBitcoinCoreWallet", "CreateElectrumWallet", "ValidateDescriptor"} {
		if p := "/walletmanager.v1.WalletManagerService/" + m; !webSensitiveProcedures[p] {
			t.Errorf("%s is not sensitive", p)
		}
	}
}

func TestTruthcoinMarketClasses(t *testing.T) {
	sessions := localauth.NewSessions(nil)
	token, _ := sessions.Login()
	id, _ := sessions.Use(token)
	ctx := localauth.WithSession(context.Background(), id)
	gate := webGate(fakeWallet{encrypted: true, password: "pass"}, sessions)
	password := func(p string) func(string) string {
		return http.Header{localauth.WalletPasswordHeader: {base64.StdEncoding.EncodeToString([]byte(p))}}.Get
	}
	for _, m := range []string{
		"MarketList", "MarketGet", "MarketBuyPreview", "MarketSellPreview", "MarketPriceHistory", "MarketPositions",
		"GetWalletAddresses", "GetVoterAddress", "VoteVoter", "VotecoinBalance", "VoterAddresses",
	} {
		p := "/truthcoin.v1.TruthcoinService/" + m
		if err := gate(ctx, p, http.Header{}.Get); err != nil {
			t.Errorf("%s needs a password: %v", p, err)
		}
	}
	for _, m := range []string{"MarketBuy", "MarketSell", "MarketAmplifyBeta", "TransferVotecoin", "Transfer", "GetNewAddress"} {
		p := "/truthcoin.v1.TruthcoinService/" + m
		if err := gate(ctx, p, http.Header{}.Get); err == nil || err.Code() != connect.CodePermissionDenied {
			t.Errorf("%s without a password: got %v, want permission denied", p, err)
		}
		if err := gate(ctx, p, password("pass")); err != nil {
			t.Errorf("%s with the password: %v", p, err)
		}
	}
}

func TestSetupCallsAreSensitive(t *testing.T) {
	for _, set := range []map[string]bool{webSetupProcedures, webSetupReads} {
		for p := range set {
			if !webSensitiveProcedures[p] || webOpenProcedures[p] {
				t.Errorf("%s is a setup call but not sensitive", p)
			}
		}
	}
}

func TestTruthcoinVotingAndChannelClasses(t *testing.T) {
	sessions := localauth.NewSessions(nil)
	token, _ := sessions.Login()
	id, _ := sessions.Use(token)
	ctx := localauth.WithSession(context.Background(), id)
	gate := webGate(fakeWallet{encrypted: true, password: "pass"}, sessions)
	password := func(p string) func(string) string {
		return http.Header{localauth.WalletPasswordHeader: {base64.StdEncoding.EncodeToString([]byte(p))}}.Get
	}
	open := []string{
		"/truthcoin.v1.TruthcoinService/VoterAddresses",
		"/truthcoin.v1.TruthcoinService/ListOpenPeriods",
		"/truthcoin.v1.TruthcoinService/ChannelListMine",
		"/truthcoin.v1.TruthcoinService/CalculateInitialLiquidity",
		"/truthcoin.v1.TruthcoinService/SlotList",
		"/truthcoin.v1.TruthcoinService/VoteList",
		"/truthcoin.v1.TruthcoinService/VotePeriod",
		"/orchestrator.v1.OrchestratorService/GetBallotAutoReveal",
	}
	for _, p := range open {
		if err := gate(ctx, p, http.Header{}.Get); err != nil {
			t.Errorf("%s needs a password: %v", p, err)
		}
	}
	sensitive := []string{
		"/truthcoin.v1.TruthcoinService/MarketCreate",
		"/truthcoin.v1.TruthcoinService/VoteSubmit",
		"/truthcoin.v1.TruthcoinService/VoteReveal",
		"/truthcoin.v1.TruthcoinService/ImportPrivateKey",
		"/truthcoin.v1.TruthcoinService/RefreshWallet",
		"/truthcoin.v1.TruthcoinService/TransferVotecoin",
		"/truthcoin.v1.TruthcoinService/ChannelOpen",
		"/truthcoin.v1.TruthcoinService/ChannelSignActor",
		"/truthcoin.v1.TruthcoinService/ChannelSendOpen",
		"/truthcoin.v1.TruthcoinService/ChannelForget",
		"/truthcoin.v1.TruthcoinService/ChannelExport",
		"/truthcoin.v1.TruthcoinService/ChannelImport",
		"/truthcoin.v1.TruthcoinService/ChannelPropose",
		"/truthcoin.v1.TruthcoinService/ChannelSign",
		"/truthcoin.v1.TruthcoinService/ChannelStore",
		"/truthcoin.v1.TruthcoinService/ChannelClose",
		"/orchestrator.v1.OrchestratorService/SetBallotAutoReveal",
	}
	for _, p := range sensitive {
		if err := gate(ctx, p, http.Header{}.Get); err == nil || err.Code() != connect.CodePermissionDenied {
			t.Errorf("%s without a password: got %v, want permission denied", p, err)
		}
		if err := gate(ctx, p, password("pass")); err != nil {
			t.Errorf("%s with the password: %v", p, err)
		}
	}
}
