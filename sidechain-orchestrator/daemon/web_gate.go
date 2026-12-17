package daemon

import (
	"context"
	"encoding/base64"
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
	State() wallet.State
	IsEncrypted() bool
	CheckPassword(password string) error
}

const encryptWalletProcedure = "/walletmanager.v1.WalletManagerService/EncryptWallet"

func webGate(w walletPassword, sessions *localauth.Sessions) func(context.Context, string, func(string) string) *connect.Error {
	return func(ctx context.Context, procedure string, header func(string) string) *connect.Error {
		if webOpenProcedures[procedure] {
			return nil
		}
		if !webSensitiveProcedures[procedure] {
			return connect.NewError(connect.CodePermissionDenied, errors.New("web sessions cannot make this call"))
		}
		id, _ := localauth.SessionFromContext(ctx)
		// With no wallet there is nothing to spend or replace. The session that
		// creates the first wallet may then set its password one time.
		if webSetupProcedures[procedure] && w.State() == wallet.StateNoWallet {
			return nil
		}
		if procedure == encryptWalletProcedure && !w.IsEncrypted() && sessions.TakeSetup(id) {
			return nil
		}
		noPassword := connect.NewError(connect.CodeFailedPrecondition, errors.New("set a wallet password in BitWindow to do this from the web UI"))
		if !w.IsEncrypted() {
			return noPassword
		}
		encoded := header(localauth.WalletPasswordHeader)
		if encoded == "" {
			return connect.NewError(connect.CodePermissionDenied, errors.New("enter the wallet password"))
		}
		raw, err := base64.StdEncoding.DecodeString(encoded)
		if err != nil {
			return connect.NewError(connect.CodeInvalidArgument, errors.New("the wallet password header is not base64"))
		}
		password := string(raw)
		if !sessions.ReservePasswordCheck(id, webPasswordStrikes) {
			return connect.NewError(connect.CodePermissionDenied, errors.New("too many wrong wallet passwords"))
		}
		err = w.CheckPassword(password)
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

// webSetupMark marks a web session after it creates the first wallet.
func webSetupMark(w walletPassword, sessions *localauth.Sessions) connectv2.ServerInterceptor {
	return func(next connectv2.ServerFunc) connectv2.ServerFunc {
		return func(ctx context.Context, spec connectv2.Spec, stream connectv2.ServerStream) error {
			id, web := localauth.SessionFromContext(ctx)
			first := web && webSetupProcedures[spec.Procedure] && w.State() == wallet.StateNoWallet
			err := next(ctx, spec, stream)
			if err == nil && first {
				sessions.MarkSetup(id)
			}
			return err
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
