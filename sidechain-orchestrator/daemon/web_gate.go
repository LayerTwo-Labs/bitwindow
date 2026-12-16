package daemon

import (
	"context"
	"errors"
	"fmt"
	"iter"

	"connectrpc.com/connect"
	connectv2 "connectrpc.com/connect/v2"

	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/localauth"
	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/wallet"
)

// WalletPasswordHeader carries the wallet password of a sensitive web-session call.
const WalletPasswordHeader = "X-Wallet-Password"

// webPasswordStrikes is the count of wrong passwords that ends a web session.
const webPasswordStrikes = 5

type walletPassword interface {
	IsEncrypted() bool
	CheckPassword(password string) error
}

func webGate(w walletPassword, sessions *localauth.Sessions) func(context.Context, string, func(string) string) *connect.Error {
	return func(ctx context.Context, procedure string, header func(string) string) *connect.Error {
		if webOpenProcedures[procedure] {
			return nil
		}
		if !webSensitiveProcedures[procedure] {
			return connect.NewError(connect.CodePermissionDenied, errors.New("web sessions cannot make this call"))
		}
		noPassword := connect.NewError(connect.CodeFailedPrecondition, errors.New("set a wallet password in BitWindow to do this from the web UI"))
		if !w.IsEncrypted() {
			return noPassword
		}
		password := header(WalletPasswordHeader)
		if password == "" {
			return connect.NewError(connect.CodePermissionDenied, errors.New("enter the wallet password"))
		}
		switch err := w.CheckPassword(password); {
		case err == nil:
			return nil
		case errors.Is(err, wallet.ErrNotEncrypted):
			return noPassword
		case errors.Is(err, wallet.ErrIncorrectPassword):
			id, _ := localauth.SessionFromContext(ctx)
			sessions.Strike(id, webPasswordStrikes)
			return connect.NewError(connect.CodePermissionDenied, errors.New("wrong wallet password"))
		default:
			return connect.NewError(connect.CodeInternal, fmt.Errorf("check the wallet password: %w", err))
		}
	}
}

func checkWebClasses(specs ...iter.Seq[connectv2.Spec]) error {
	for _, seq := range specs {
		for spec := range seq {
			if !webOpenProcedures[spec.Procedure] && !webSensitiveProcedures[spec.Procedure] {
				return fmt.Errorf("%s has no web session class", spec.Procedure)
			}
		}
	}
	return nil
}
