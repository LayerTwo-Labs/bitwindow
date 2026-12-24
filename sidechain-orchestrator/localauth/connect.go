package localauth

import (
	"context"

	"connectrpc.com/connect/v2"
)

// ClientInterceptor sends the local auth token with each v2 call.
func ClientInterceptor(dir string) connect.ClientInterceptor {
	return func(next connect.ClientFunc) connect.ClientFunc {
		return func(ctx context.Context, spec connect.Spec) (connect.ClientStream, error) {
			token := TokenFromContext(ctx)
			if token == "" {
				var err error
				token, err = ReadCookie(dir)
				if err != nil {
					return nil, err
				}
			}
			if token != "" {
				info, _ := connect.CallInfoForClientContext(ctx)
				info.RequestHeader().Set(authHeader, scheme+token)
			}
			return next(ctx, spec)
		}
	}
}

// ServerInterceptor checks the local auth token for each v2 call.
func ServerInterceptor(dir string) connect.ServerInterceptor {
	return Guard{Dir: dir}.ServerInterceptor()
}
