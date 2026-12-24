package price

import (
	"context"
	"errors"
	"net/http"
	"net/http/httptest"
	"sync/atomic"
	"testing"
	"time"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/LayerTwo-Labs/sidesail/bitwindow/server/config"
)

const (
	blockchainInfoBody = `{"USD": {"15m": 97000.5, "last": 97001.25, "symbol": "$"}, "EUR": {"last": 90000}}`
	dexScreenerBody    = `{"schemaVersion": "1.0.0", "pairs": [{"priceNative": "0.1", "priceUsd": "18.21"}]}`
)

// settle waits for the refresh that is in flight.
func settle(t *testing.T, f *Feed) {
	t.Helper()
	require.Eventually(t, func() bool {
		f.mu.Lock()
		defer f.mu.Unlock()
		return !f.refreshing
	}, 5*time.Second, 5*time.Millisecond)
}

func TestSourceFor(t *testing.T) {
	t.Parallel()

	for _, test := range []struct {
		network config.Network
		symbol  string
		url     string
	}{
		{network: config.NetworkMainnet, symbol: "BTC", url: blockchainInfoURL},
		{network: config.NetworkECash, symbol: "ECX", url: wECXURL},
		{network: config.NetworkSignet, symbol: "ECX", url: wECXURL},
		{network: config.NetworkRegtest, symbol: "ECX", url: wECXURL},
	} {
		src := sourceFor(test.network)
		assert.Equal(t, test.symbol, src.symbol, test.network)
		assert.Equal(t, test.url, src.url, test.network)
	}
}

func TestParse(t *testing.T) {
	t.Parallel()

	usd, err := parseBlockchainInfo([]byte(blockchainInfoBody))
	require.NoError(t, err)
	assert.InDelta(t, 97001.25, usd, 1e-9)

	usd, err = parseDexScreener([]byte(dexScreenerBody))
	require.NoError(t, err)
	assert.InDelta(t, 18.21, usd, 1e-9)

	for _, bad := range []string{`{}`, `{"USD": {}}`, `not json`} {
		_, err := parseBlockchainInfo([]byte(bad))
		assert.ErrorContains(t, err, "blockchain.info", bad)
	}
	for _, bad := range []string{`{}`, `{"pairs": []}`, `{"pairs": [{"priceUsd": "x"}]}`, `not json`} {
		_, err := parseDexScreener([]byte(bad))
		assert.ErrorContains(t, err, "dexscreener", bad)
	}
}

func TestFeedReadsInTheBackground(t *testing.T) {
	t.Parallel()

	var calls atomic.Int32
	fetch := func(_ context.Context, url string) ([]byte, error) {
		calls.Add(1)
		assert.Equal(t, blockchainInfoURL, url)
		return []byte(blockchainInfoBody), nil
	}
	f := New(t.Context(), config.NetworkMainnet, fetch)
	settle(t, f)

	q := f.Quote()
	assert.InDelta(t, 97001.25, q.USD, 1e-9)
	assert.Equal(t, "BTC", q.Symbol)
	assert.Empty(t, q.Err)
	assert.False(t, q.UpdatedAt.IsZero())
	assert.Equal(t, int32(1), calls.Load(), "a call inside the interval reads no new price")
}

func TestFeedRefreshesAfterTheInterval(t *testing.T) {
	t.Parallel()

	var calls atomic.Int32
	fetch := func(context.Context, string) ([]byte, error) {
		calls.Add(1)
		return []byte(dexScreenerBody), nil
	}
	f := New(t.Context(), config.NetworkECash, fetch)
	settle(t, f)
	f.mu.Lock()
	f.readAt = time.Now().Add(-2 * f.src.interval)
	f.mu.Unlock()

	f.Quote()
	settle(t, f)
	assert.Equal(t, int32(2), calls.Load())
}

func TestFeedKeepsTheLastPriceOnAFailure(t *testing.T) {
	t.Parallel()

	fail := atomic.Bool{}
	fetch := func(context.Context, string) ([]byte, error) {
		if fail.Load() {
			return nil, errors.New("offline")
		}
		return []byte(dexScreenerBody), nil
	}
	f := New(t.Context(), config.NetworkECash, fetch)
	settle(t, f)
	first := f.Quote()

	fail.Store(true)
	f.mu.Lock()
	f.readAt = time.Time{}
	f.mu.Unlock()
	f.Quote()
	settle(t, f)

	q := f.Quote()
	assert.InDelta(t, 18.21, q.USD, 1e-9)
	assert.Equal(t, first.UpdatedAt, q.UpdatedAt)
	assert.Equal(t, "offline", q.Err)
}

func TestFeedBeforeTheFirstRead(t *testing.T) {
	t.Parallel()

	f := New(t.Context(), config.NetworkECash, func(context.Context, string) ([]byte, error) {
		return nil, errors.New("offline")
	})
	settle(t, f)

	q := f.Quote()
	assert.Zero(t, q.USD)
	assert.True(t, q.UpdatedAt.IsZero())
	assert.Equal(t, "ECX", q.Symbol)
	assert.Equal(t, "offline", q.Err)
}

func TestDefaultFetch(t *testing.T) {
	t.Parallel()

	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Path == "/missing" {
			http.NotFound(w, r)
			return
		}
		_, _ = w.Write([]byte(dexScreenerBody))
	}))
	t.Cleanup(srv.Close)

	body, err := DefaultFetch(t.Context(), srv.URL)
	require.NoError(t, err)
	assert.JSONEq(t, dexScreenerBody, string(body))

	_, err = DefaultFetch(t.Context(), srv.URL+"/missing")
	assert.ErrorContains(t, err, "unexpected status")
}
