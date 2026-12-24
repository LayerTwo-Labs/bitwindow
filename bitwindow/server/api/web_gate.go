package api

import (
	"context"
	"errors"
	"strings"

	connectv1 "connectrpc.com/connect"
)

func webGate(_ context.Context, procedure string, _ func(string) string) *connectv1.Error {
	if webProcedures[procedure] {
		return nil
	}
	return connectv1.NewError(connectv1.CodePermissionDenied, errors.New("web sessions cannot make this call"))
}

func webClassified(procedure string) bool {
	service, _, _ := strings.Cut(strings.TrimPrefix(procedure, "/"), "/")
	return webProcedures[procedure] || webCookieServices[service]
}
