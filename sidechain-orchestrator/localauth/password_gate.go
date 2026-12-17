package localauth

import (
	"context"
	"encoding/base64"
	"errors"
	"fmt"
	"iter"

	"connectrpc.com/connect"
	connectv2 "connectrpc.com/connect/v2"
)

// PasswordStrikes is the count of wrong wallet passwords that ends a web session.
const PasswordStrikes = 5

var (
	// ErrNoWalletPassword is the error of a password check on a wallet with no password.
	ErrNoWalletPassword = errors.New("the wallet has no password")
	// ErrWrongWalletPassword is the error of a password check with a wrong password.
	ErrWrongWalletPassword = errors.New("wrong wallet password")
)

// WalletLock is the wallet password of a gate for sensitive web-session calls.
type WalletLock interface {
	Encrypted(ctx context.Context) (bool, error)
	// CheckPassword returns ErrNoWalletPassword or ErrWrongWalletPassword when
	// the password does not unlock the wallet.
	CheckPassword(ctx context.Context, password string) error
}

// CheckWalletPassword checks the WalletPasswordHeader of a sensitive call of
// the web session in ctx. Each wrong password is a strike, and the session
// ends at PasswordStrikes.
func (s *Sessions) CheckWalletPassword(ctx context.Context, lock WalletLock, header func(string) string) *connect.Error {
	id, _ := SessionFromContext(ctx)
	noPassword := connect.NewError(connect.CodeFailedPrecondition, errors.New("set a wallet password in BitWindow to do this from the web UI"))
	encrypted, err := lock.Encrypted(ctx)
	if err != nil {
		return connect.NewError(connect.CodeUnavailable, fmt.Errorf("read the wallet password state: %w", err))
	}
	if !encrypted {
		return noPassword
	}
	encoded := header(WalletPasswordHeader)
	if encoded == "" {
		return connect.NewError(connect.CodePermissionDenied, errors.New("enter the wallet password"))
	}
	raw, err := base64.StdEncoding.DecodeString(encoded)
	if err != nil {
		return connect.NewError(connect.CodeInvalidArgument, errors.New("the wallet password header is not base64"))
	}
	if !s.ReservePasswordCheck(id, PasswordStrikes) {
		return connect.NewError(connect.CodePermissionDenied, errors.New("too many wrong wallet passwords"))
	}
	err = lock.CheckPassword(ctx, string(raw))
	s.PasswordCheckDone(id, !errors.Is(err, ErrWrongWalletPassword), PasswordStrikes)
	switch {
	case err == nil:
		if !s.Alive(id) {
			return connect.NewError(connect.CodeUnauthenticated, errors.New(TokenRejectedMessage))
		}
		return nil
	case errors.Is(err, ErrNoWalletPassword):
		return noPassword
	case errors.Is(err, ErrWrongWalletPassword):
		return connect.NewError(connect.CodePermissionDenied, errors.New("wrong wallet password"))
	default:
		return connect.NewError(connect.CodeInternal, fmt.Errorf("check the wallet password: %w", err))
	}
}

// CheckClasses returns an error for the first procedure in specs that has no
// web session class.
func CheckClasses(classified func(procedure string) bool, specs ...iter.Seq[connectv2.Spec]) error {
	for _, seq := range specs {
		for spec := range seq {
			if !classified(spec.Procedure) {
				return fmt.Errorf("%s has no web session class", spec.Procedure)
			}
		}
	}
	return nil
}
