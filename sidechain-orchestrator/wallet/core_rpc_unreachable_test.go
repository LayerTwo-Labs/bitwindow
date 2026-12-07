package wallet

import (
	"context"
	"errors"
	"fmt"
	"net"
	"syscall"
	"testing"

	"connectrpc.com/connect/v2"
	"github.com/stretchr/testify/require"

	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/config"
)

func closedPort(t *testing.T) int {
	t.Helper()
	listener, err := net.Listen("tcp", "127.0.0.1:0")
	require.NoError(t, err)
	port := listener.Addr().(*net.TCPAddr).Port
	require.NoError(t, listener.Close())
	return port
}

func TestCoreRPCUnreachable(t *testing.T) {
	rpc := NewCoreRPCClient(StaticCoreEndpoint("127.0.0.1", closedPort(t), "user", "password"))

	err := rpc.LoadWallet(context.Background(), "wallet_test")
	wrapped := fmt.Errorf("list unspent: %w", err)

	require.Equal(t, connect.CodeUnavailable, connect.CodeOf(wrapped))
	var connectErr *connect.Error
	require.True(t, errors.As(wrapped, &connectErr))
	require.Equal(t, "Bitcoin Core does not answer. Make sure it runs, then try again.", connectErr.Message())
	require.True(t, errors.Is(wrapped, syscall.ECONNREFUSED), "the network error stays in the chain: %v", wrapped)

	var unreachable *CoreUnreachableError
	require.True(t, errors.As(wrapped, &unreachable))
	require.Equal(t, "loadwallet", unreachable.Method)
}

func TestCoreCredentialsErrorMissingCookie(t *testing.T) {
	missing := fmt.Errorf("%w at /tmp/regtest/.cookie", config.ErrNoRPCCookie)

	err := CoreCredentialsError("getrawmempool", missing)

	var unreachable *CoreUnreachableError
	require.True(t, errors.As(err, &unreachable))
	require.Equal(t, "getrawmempool", unreachable.Method)
	require.Equal(t, "Bitcoin Core does not answer. Make sure it runs, then try again.", err.Error())
	require.ErrorIs(t, err, config.ErrNoRPCCookie)
}

func TestCoreCredentialsErrorOtherFailure(t *testing.T) {
	malformed := errors.New("no core credentials: no rpcuser/rpcpassword and no cookie at /tmp/.cookie")

	err := CoreCredentialsError("getrawmempool", malformed)

	var unreachable *CoreUnreachableError
	require.False(t, errors.As(err, &unreachable))
	require.Equal(t, "core rpc credentials: "+malformed.Error(), err.Error())
}
