package localauth

import (
	"context"
	"errors"
	"net/http"
	"strings"

	"connectrpc.com/connect"
	connectv2 "connectrpc.com/connect/v2"
)

// WalletPasswordHeader carries the wallet password of a sensitive web-session
// call, as base64 of its UTF-8 bytes.
const WalletPasswordHeader = "X-Wallet-Password"

// Guard checks the bearer token of a call: the cookie token, or the token of
// a live web session.
type Guard struct {
	Dir      string
	Sessions *Sessions
	// Gate checks each call of a web session. A nil Gate refuses them all.
	Gate func(ctx context.Context, procedure string, header func(string) string) *connect.Error
}

// check returns the ctx of the call. For a web session the ctx also ends with
// the session. release frees it after the call and reports whether the
// session ended.
func (g Guard) check(ctx context.Context, procedure string, header func(string) string) (context.Context, func() bool, *connect.Error) {
	ctx, err := verifyToken(ctx, http.Header{authHeader: {header(authHeader)}}, g.Dir)
	if err == nil {
		return ctx, noRelease, nil
	}
	if err.Code() != connect.CodeUnauthenticated {
		return ctx, noRelease, connect.NewError(err.Code(), errors.New("local auth is not ready"))
	}
	if g.Sessions == nil {
		return ctx, noRelease, err
	}
	id, sessionCtx, ok := g.Sessions.UseContext(strings.TrimPrefix(header(authHeader), scheme))
	if !ok {
		return ctx, noRelease, err
	}
	ctx, cancel := context.WithCancel(WithSession(ctx, id))
	stop := context.AfterFunc(sessionCtx, cancel)
	release := func() bool {
		stop()
		cancel()
		return sessionCtx.Err() != nil
	}
	if g.Gate == nil {
		release()
		return ctx, noRelease, connect.NewError(connect.CodePermissionDenied, errors.New("web sessions cannot make this call"))
	}
	if err := g.Gate(ctx, procedure, header); err != nil {
		release()
		return ctx, noRelease, err
	}
	return ctx, release, nil
}

func noRelease() bool { return false }

var errSessionEnded = errors.New(TokenRejectedMessage)

// ServerInterceptor checks each v2 call.
func (g Guard) ServerInterceptor() connectv2.ServerInterceptor {
	return func(next connectv2.ServerFunc) connectv2.ServerFunc {
		return func(ctx context.Context, spec connectv2.Spec, stream connectv2.ServerStream) error {
			info, _ := connectv2.CallInfoForServerContext(ctx)
			ctx, release, err := g.check(ctx, spec.Procedure, info.RequestHeader().Get)
			if err != nil {
				return connectv2.NewError(connectv2.Code(err.Code()), err.Message()).WithCause(err)
			}
			callErr := next(ctx, spec, stream)
			if release() && callErr != nil {
				return connectv2.NewError(connectv2.CodeUnauthenticated, errSessionEnded.Error()).WithCause(callErr)
			}
			return callErr
		}
	}
}

// Interceptor checks each v1 call on a handler, and attaches the cookie on a client.
func (g Guard) Interceptor() connect.Interceptor { return guardInterceptor{g} }

var connectErrors = connect.NewErrorWriter()

// Middleware checks each request of a raw http.Handler. The procedure is the URL
// path. A Connect request gets its refusal as a Connect error.
func (g Guard) Middleware(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		ctx, release, err := g.check(r.Context(), r.URL.Path, r.Header.Get)
		if err != nil && connectErrors.IsSupported(r) {
			_ = connectErrors.Write(w, r, err)
			return
		}
		if err != nil {
			switch err.Code() {
			case connect.CodePermissionDenied, connect.CodeFailedPrecondition:
				http.Error(w, err.Message(), http.StatusForbidden)
			default:
				http.Error(w, err.Message(), http.StatusUnauthorized)
			}
			return
		}
		defer release()
		next.ServeHTTP(w, r.WithContext(ctx))
	})
}

type guardInterceptor struct{ g Guard }

func (i guardInterceptor) WrapUnary(next connect.UnaryFunc) connect.UnaryFunc {
	return func(ctx context.Context, req connect.AnyRequest) (connect.AnyResponse, error) {
		if req.Spec().IsClient {
			attach(ctx, req.Header(), i.g.Dir)
			return next(ctx, req)
		}
		ctx, release, err := i.g.check(ctx, req.Spec().Procedure, req.Header().Get)
		if err != nil {
			return nil, err
		}
		res, callErr := next(ctx, req)
		if release() && callErr != nil {
			return nil, connect.NewError(connect.CodeUnauthenticated, errSessionEnded)
		}
		return res, callErr
	}
}

func (i guardInterceptor) WrapStreamingClient(next connect.StreamingClientFunc) connect.StreamingClientFunc {
	return func(ctx context.Context, spec connect.Spec) connect.StreamingClientConn {
		conn := next(ctx, spec)
		attach(ctx, conn.RequestHeader(), i.g.Dir)
		return conn
	}
}

func (i guardInterceptor) WrapStreamingHandler(next connect.StreamingHandlerFunc) connect.StreamingHandlerFunc {
	return func(ctx context.Context, conn connect.StreamingHandlerConn) error {
		ctx, release, err := i.g.check(ctx, conn.Spec().Procedure, conn.RequestHeader().Get)
		if err != nil {
			return err
		}
		callErr := next(ctx, conn)
		if release() && callErr != nil {
			return connect.NewError(connect.CodeUnauthenticated, errSessionEnded)
		}
		return callErr
	}
}
