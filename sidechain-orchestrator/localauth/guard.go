package localauth

import (
	"context"
	"errors"
	"net/http"
	"strings"

	"connectrpc.com/connect"
	connectv2 "connectrpc.com/connect/v2"
)

// Guard checks the bearer token of a call: the cookie token, or the token of
// a live web session.
type Guard struct {
	Dir      string
	Sessions *Sessions
	// Gate checks each call of a web session. A nil Gate refuses them all.
	Gate func(ctx context.Context, procedure string, header func(string) string) *connect.Error
}

func (g Guard) check(ctx context.Context, procedure string, header func(string) string) (context.Context, *connect.Error) {
	ctx, err := verifyToken(ctx, http.Header{authHeader: {header(authHeader)}}, g.Dir)
	if err == nil || g.Sessions == nil || err.Code() != connect.CodeUnauthenticated {
		return ctx, err
	}
	id, ok := g.Sessions.Use(strings.TrimPrefix(header(authHeader), scheme))
	if !ok {
		return ctx, err
	}
	ctx = WithSession(ctx, id)
	if g.Gate == nil {
		return ctx, connect.NewError(connect.CodePermissionDenied, errors.New("web sessions cannot make this call"))
	}
	return ctx, g.Gate(ctx, procedure, header)
}

// ServerInterceptor checks each v2 call.
func (g Guard) ServerInterceptor() connectv2.ServerInterceptor {
	return func(next connectv2.ServerFunc) connectv2.ServerFunc {
		return func(ctx context.Context, spec connectv2.Spec, stream connectv2.ServerStream) error {
			info, _ := connectv2.CallInfoForServerContext(ctx)
			ctx, err := g.check(ctx, spec.Procedure, info.RequestHeader().Get)
			if err != nil {
				return connectv2.NewError(connectv2.Code(err.Code()), err.Message()).WithCause(err)
			}
			return next(ctx, spec, stream)
		}
	}
}

// Interceptor checks each v1 call on a handler, and attaches the cookie on a client.
func (g Guard) Interceptor() connect.Interceptor { return guardInterceptor{g} }

// Middleware checks each request of a raw http.Handler. The procedure is the URL path.
func (g Guard) Middleware(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		ctx, err := g.check(r.Context(), r.URL.Path, r.Header.Get)
		if err != nil {
			status := http.StatusUnauthorized
			if err.Code() == connect.CodePermissionDenied || err.Code() == connect.CodeFailedPrecondition {
				status = http.StatusForbidden
			}
			http.Error(w, err.Message(), status)
			return
		}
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
		ctx, err := i.g.check(ctx, req.Spec().Procedure, req.Header().Get)
		if err != nil {
			return nil, err
		}
		return next(ctx, req)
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
		ctx, err := i.g.check(ctx, conn.Spec().Procedure, conn.RequestHeader().Get)
		if err != nil {
			return err
		}
		return next(ctx, conn)
	}
}
