package api

import (
	"context"
	"errors"
	"fmt"
	"strings"

	connectv1 "connectrpc.com/connect"
	"connectrpc.com/connect/v2"

	orchpb "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/walletmanager/v1"
	orchrpc "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/walletmanager/v1/walletmanagerv1connect"
	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/localauth"
)

func webGate(lock localauth.WalletLock, sessions *localauth.Sessions) func(context.Context, string, func(string) string) *connectv1.Error {
	return func(ctx context.Context, procedure string, header func(string) string) *connectv1.Error {
		if webOpenProcedures[procedure] {
			return nil
		}
		if !webSensitiveProcedures[procedure] {
			return connectv1.NewError(connectv1.CodePermissionDenied, errors.New("web sessions cannot make this call"))
		}
		return sessions.CheckWalletPassword(ctx, lock, header)
	}
}

func webClassified(procedure string) bool {
	service, _, _ := strings.Cut(strings.TrimPrefix(procedure, "/"), "/")
	return webOpenProcedures[procedure] || webSensitiveProcedures[procedure] || webCookieServices[service]
}

// drivechaindWallet checks the wallet password in drivechaind, which holds the wallet.
type drivechaindWallet struct {
	client orchrpc.WalletManagerServiceClient
}

func (d drivechaindWallet) Encrypted(ctx context.Context) (bool, error) {
	status, err := d.client.GetWalletStatus(ctx, &orchpb.GetWalletStatusRequest{})
	if err != nil {
		return false, fmt.Errorf("read the wallet status from drivechaind: %w", err)
	}
	return status.Encrypted, nil
}

func (d drivechaindWallet) CheckPassword(ctx context.Context, password string) error {
	resp, err := d.client.CheckWalletPassword(ctx, &orchpb.CheckWalletPasswordRequest{Password: password})
	switch {
	case connect.CodeOf(err) == connect.CodeFailedPrecondition:
		return localauth.ErrNoWalletPassword
	case err != nil:
		return fmt.Errorf("check the wallet password in drivechaind: %w", err)
	case !resp.Correct:
		return localauth.ErrWrongWalletPassword
	default:
		return nil
	}
}
