package daemon

import (
	"context"
	"errors"
	"iter"

	"connectrpc.com/connect"
	connectv2 "connectrpc.com/connect/v2"

	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/localauth"
	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/wallet"
)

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
		if (webSetupProcedures[procedure] || webSetupReads[procedure]) && w.State() == wallet.StateNoWallet {
			return nil
		}
		if procedure == encryptWalletProcedure && !w.IsEncrypted() && sessions.TakeSetup(id) {
			return nil
		}
		return sessions.CheckWalletPassword(ctx, walletLock{w}, header)
	}
}

type walletLock struct{ w walletPassword }

func (l walletLock) Encrypted(context.Context) (bool, error) { return l.w.IsEncrypted(), nil }

func (l walletLock) CheckPassword(_ context.Context, password string) error {
	err := l.w.CheckPassword(password)
	switch {
	case errors.Is(err, wallet.ErrNotEncrypted):
		return localauth.ErrNoWalletPassword
	case errors.Is(err, wallet.ErrIncorrectPassword):
		return localauth.ErrWrongWalletPassword
	default:
		return err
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
	return localauth.CheckClasses(func(p string) bool { return webOpenProcedures[p] || webSensitiveProcedures[p] }, specs...)
}
