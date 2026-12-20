package daemon

import (
	"context"
	"errors"
	"iter"

	"connectrpc.com/connect"
	connectv2 "connectrpc.com/connect/v2"

	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/localauth"
)

func webGate(_ context.Context, procedure string, _ func(string) string) *connect.Error {
	if webProcedures[procedure] {
		return nil
	}
	return connect.NewError(connect.CodePermissionDenied, errors.New("web sessions cannot make this call"))
}

func checkWebClasses(specs ...iter.Seq[connectv2.Spec]) error {
	return localauth.CheckClasses(func(p string) bool { return webProcedures[p] }, specs...)
}
