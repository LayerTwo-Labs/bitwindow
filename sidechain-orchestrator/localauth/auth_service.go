package localauth

import (
	"context"

	"connectrpc.com/connect/v2"

	pb "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/localauth/v1"
)

// AuthService starts and ends web sessions.
type AuthService struct {
	Sessions *Sessions
}

// Login starts a session. Only a cookie-token call can log in.
func (a AuthService) Login(ctx context.Context, _ *pb.LoginRequest) (*pb.LoginResponse, error) {
	if _, ok := SessionFromContext(ctx); ok {
		return nil, connect.NewError(connect.CodePermissionDenied, "log in with the cookie token")
	}
	token, err := a.Sessions.Login()
	if err != nil {
		return nil, connect.NewError(connect.CodeInternal, err.Error()).WithCause(err)
	}
	return &pb.LoginResponse{SessionToken: token}, nil
}

// Logout ends the session of the call.
func (a AuthService) Logout(ctx context.Context, _ *pb.LogoutRequest) (*pb.LogoutResponse, error) {
	id, ok := SessionFromContext(ctx)
	if !ok {
		return nil, connect.NewError(connect.CodeFailedPrecondition, "the call has no web session")
	}
	if err := a.Sessions.End(id); err != nil {
		return nil, connect.NewError(connect.CodeInternal, err.Error()).WithCause(err)
	}
	return &pb.LogoutResponse{}, nil
}
