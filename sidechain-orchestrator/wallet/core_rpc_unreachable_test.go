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
