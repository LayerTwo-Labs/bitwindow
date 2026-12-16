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
		password := header(localauth.WalletPasswordHeader)
		if password == "" {
			return connect.NewError(connect.CodePermissionDenied, errors.New("enter the wallet password"))
		}
		id, _ := localauth.SessionFromContext(ctx)
		if !sessions.ReservePasswordCheck(id, webPasswordStrikes) {
			return connect.NewError(connect.CodePermissionDenied, errors.New("too many wrong wallet passwords"))
		}
		err := w.CheckPassword(password)
		sessions.PasswordCheckDone(id, err == nil, webPasswordStrikes)
		switch {
		case err == nil:
			if !sessions.Alive(id) {
				return connect.NewError(connect.CodeUnauthenticated, errors.New(localauth.TokenRejectedMessage))
			}
			return nil
		case errors.Is(err, wallet.ErrNotEncrypted):
			return noPassword
		case errors.Is(err, wallet.ErrIncorrectPassword):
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
