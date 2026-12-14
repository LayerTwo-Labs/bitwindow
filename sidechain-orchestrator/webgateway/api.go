package webgateway

import (
	"context"
	"fmt"
	stdlog "log"
	"net/http"
	"net/http/httputil"
	"net/url"

	"connectrpc.com/connect/v2"
	"connectrpc.com/connect/v2/connecthttp"
	"connectrpc.com/vanguard"
	"google.golang.org/protobuf/proto"
	"google.golang.org/protobuf/reflect/protoreflect"

	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/enforcerproxy"
	enforcerrpc "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/cusf/mainchain/v1/mainchainv1connect"
	rpc "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/orchestrator/v1/orchestratorv1connect"
	walletrpc "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/walletmanager/v1/walletmanagerv1connect"
)

// enforcerProcedures are the enforcer reads that show the state of a Thunder deposit or withdrawal.
var enforcerProcedures = []string{
	enforcerrpc.ValidatorServiceGetSidechainsProcedure,
	enforcerrpc.ValidatorServiceGetTwoWayPegDataProcedure,
}

var blockedProcedures = map[string]bool{
	rpc.OrchestratorServiceDownloadBinaryProcedure:                  true,
	rpc.OrchestratorServiceCoreRawCallProcedure:                     true,
	walletrpc.WalletManagerServiceGetWalletSeedProcedure:            true,
	walletrpc.WalletManagerServiceExploreSeedProcedure:              true,
	walletrpc.WalletManagerServiceGenerateMnemonicProcedure:         true,
	walletrpc.WalletManagerServicePreviewWalletFromEntropyProcedure: true,
}

// secretFields are proto field names that never leave the server on the web listener.
var secretFields = map[protoreflect.Name]bool{
	"mnemonic":           true,
	"master_mnemonic":    true,
	"l1_mnemonic":        true,
	"seed_hex":           true,
	"xprv":               true,
	"wif":                true,
	"master_key":         true,
	"chain_code":         true,
	"entropy_hex":        true,
	"bip39_binary":       true,
	"private_descriptor": true,
}

// APIOptions holds the backends behind /api.
type APIOptions struct {
	Orchestrator rpc.OrchestratorServiceHandler
	Wallet       walletrpc.WalletManagerServiceHandler
	// EnforcerURL returns the enforcer gRPC endpoint. Nil disables the enforcer routes.
	EnforcerURL func() (string, error)
	// ThunderAddr returns the host:port of the Thunder JSON-RPC server. Nil disables /thunder.
	ThunderAddr func() (string, error)
	// ErrorLog receives proxy transport errors. Nil uses the standard logger.
	ErrorLog *stdlog.Logger
}

func newAPI(opts APIOptions) (http.Handler, error) {
	mux := http.NewServeMux()

	server := connect.NewServer(scrubSecrets)
	rpc.RegisterOrchestratorServiceHandler(server, opts.Orchestrator)
	walletrpc.RegisterWalletManagerServiceHandler(server, opts.Wallet)
	connecthttp.Mount(mux, server)

	if opts.EnforcerURL != nil {
		enforcer, err := enforcerTranscoder(enforcerproxy.ConnectDynamic(opts.EnforcerURL, opts.ErrorLog))
		if err != nil {
			return nil, err
		}
		for _, p := range enforcerProcedures {
			mux.Handle(p, enforcer)
		}
	}

	if opts.ThunderAddr != nil {
		mux.Handle("/thunder", thunderProxy(opts.ThunderAddr, opts.ErrorLog))
	}

	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if blockedProcedures[r.URL.Path] {
			http.NotFound(w, r)
			return
		}
		mux.ServeHTTP(w, r)
	}), nil
}

// enforcerTranscoder turns Connect and gRPC-web calls from a browser into gRPC calls to grpcBackend.
func enforcerTranscoder(grpcBackend http.Handler) (http.Handler, error) {
	transcoder, err := vanguard.NewTranscoder([]*vanguard.Service{
		vanguard.NewService(enforcerrpc.ValidatorServiceName, grpcBackend, vanguard.WithTargetProtocols(vanguard.ProtocolGRPC)),
	})
	if err != nil {
		return nil, fmt.Errorf("enforcer transcoder: %w", err)
	}
	return transcoder, nil
}

func thunderProxy(addr func() (string, error), errorLog *stdlog.Logger) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodPost {
			http.Error(w, "method not allowed", http.StatusMethodNotAllowed)
			return
		}
		target, err := addr()
		if err != nil {
			http.Error(w, fmt.Sprintf("thunder: %v", err), http.StatusServiceUnavailable)
			return
		}
		proxy := &httputil.ReverseProxy{
			Rewrite: func(pr *httputil.ProxyRequest) {
				pr.SetURL(&url.URL{Scheme: "http", Host: target})
				pr.Out.URL.Path = "/"
				pr.Out.URL.RawPath = ""
				pr.Out.Header.Del("Cookie")
				pr.Out.Header.Del("Origin")
				pr.Out.Header.Del("Referer")
			},
			ErrorLog: errorLog,
		}
		proxy.ServeHTTP(w, r)
	})
}

// scrubSecrets clears seed material from every response message.
func scrubSecrets(next connect.ServerFunc) connect.ServerFunc {
	return func(ctx context.Context, spec connect.Spec, stream connect.ServerStream) error {
		return next(ctx, spec, scrubbingStream{stream})
	}
}

type scrubbingStream struct {
	connect.ServerStream
}

func (s scrubbingStream) Send(msg any) error {
	if m, ok := msg.(proto.Message); ok {
		scrubMessage(m.ProtoReflect())
	}
	return s.ServerStream.Send(msg)
}

func scrubMessage(m protoreflect.Message) {
	var secrets []protoreflect.FieldDescriptor
	defer func() {
		for _, fd := range secrets {
			m.Clear(fd)
		}
	}()
	m.Range(func(fd protoreflect.FieldDescriptor, v protoreflect.Value) bool {
		if secretFields[fd.Name()] {
			secrets = append(secrets, fd)
			return true
		}
		switch {
		case fd.IsMap():
			if fd.MapValue().Message() != nil {
				v.Map().Range(func(_ protoreflect.MapKey, mv protoreflect.Value) bool {
					scrubMessage(mv.Message())
					return true
				})
			}
		case fd.Message() == nil:
		case fd.IsList():
			list := v.List()
			for i := range list.Len() {
				scrubMessage(list.Get(i).Message())
			}
		default:
			scrubMessage(v.Message())
		}
		return true
	})
}
