package bitwindowd_test

import (
	"context"
	"testing"
	"time"

	"connectrpc.com/connect"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
	"google.golang.org/protobuf/types/known/emptypb"

	api_bitwindowd "github.com/LayerTwo-Labs/sidesail/bitwindow/server/api/bitwindowd"
	"github.com/LayerTwo-Labs/sidesail/bitwindow/server/config"
	"github.com/LayerTwo-Labs/sidesail/bitwindow/server/price"
)

func TestGetPrice(t *testing.T) {
	t.Parallel()

	t.Run("no feed is unavailable", func(t *testing.T) {
		t.Parallel()
		server := api_bitwindowd.New(nil, nil, nil, nil, nil, nil, config.Config{}, nil)
		_, err := server.GetPrice(t.Context(), &emptypb.Empty{})
		assert.Equal(t, connect.CodeUnavailable, connect.CodeOf(err))
	})

	t.Run("before the first read", func(t *testing.T) {
		t.Parallel()
		server := api_bitwindowd.New(nil, nil, nil, nil, nil, nil, config.Config{}, nil)
		server.SetPrice(price.New(t.Context(), config.NetworkECash, offlineRegistry))
		require.Eventually(t, func() bool {
			res, err := server.GetPrice(t.Context(), &emptypb.Empty{})
			return err == nil && res.Error != ""
		}, 5*time.Second, 10*time.Millisecond)

		res, err := server.GetPrice(t.Context(), &emptypb.Empty{})
		require.NoError(t, err)
		assert.Zero(t, res.Usd)
		assert.Equal(t, "ECX", res.Symbol)
		assert.Nil(t, res.UpdatedAt)
	})

	t.Run("a good read", func(t *testing.T) {
		t.Parallel()
		server := api_bitwindowd.New(nil, nil, nil, nil, nil, nil, config.Config{}, nil)
		server.SetPrice(price.New(t.Context(), config.NetworkMainnet, func(context.Context, string) ([]byte, error) {
			return []byte(`{"USD": {"last": 97001.25}}`), nil
		}))
		require.Eventually(t, func() bool {
			res, err := server.GetPrice(t.Context(), &emptypb.Empty{})
			return err == nil && res.UpdatedAt != nil
		}, 5*time.Second, 10*time.Millisecond)

		res, err := server.GetPrice(t.Context(), &emptypb.Empty{})
		require.NoError(t, err)
		assert.InDelta(t, 97001.25, res.Usd, 1e-9)
		assert.Equal(t, "BTC", res.Symbol)
		assert.Empty(t, res.Error)
	})
}
