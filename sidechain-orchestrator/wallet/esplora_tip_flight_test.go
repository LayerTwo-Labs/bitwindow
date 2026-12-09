package wallet

import (
	"context"
	"net/http"
	"net/http/httptest"
	"sync"
	"sync/atomic"
	"testing"
	"time"

	"github.com/rs/zerolog"
	"github.com/stretchr/testify/require"
)

func tipServer(t *testing.T, status int, body string) (*EsploraClient, *int32, chan struct{}) {
	t.Helper()
	var calls int32
	release := make(chan struct{})
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		atomic.AddInt32(&calls, 1)
		<-release
		w.WriteHeader(status)
		_, _ = w.Write([]byte(body))
	}))
	t.Cleanup(srv.Close)
	c := NewEsploraClient([]string{srv.URL}, zerolog.Nop())
	c.minInterval = 0
	return c, &calls, release
}

func readTips(c *EsploraClient, readers int) ([]int, []error) {
	heights := make([]int, readers)
	errs := make([]error, readers)
	var wg sync.WaitGroup
	for i := range readers {
		wg.Add(1)
		go func() {
			defer wg.Done()
			heights[i], errs[i] = c.TipHeight(context.Background())
		}()
	}
	wg.Wait()
	return heights, errs
}

func TestEsploraTipHeightSharesOneRequest(t *testing.T) {
	c, calls, release := tipServer(t, http.StatusOK, "812\n")
	go func() {
		time.Sleep(200 * time.Millisecond)
		close(release)
	}()

	heights, errs := readTips(c, 12)

	for i := range heights {
		require.NoError(t, errs[i])
		require.Equal(t, 812, heights[i])
	}
	require.Equal(t, int32(1), atomic.LoadInt32(calls))
}

func TestEsploraTipHeightFailureReachesEveryReader(t *testing.T) {
	c, calls, release := tipServer(t, http.StatusBadRequest, "chain source down")
	go func() {
		time.Sleep(200 * time.Millisecond)
		close(release)
	}()

	_, errs := readTips(c, 12)

	for _, err := range errs {
		require.ErrorContains(t, err, "400 Bad Request: chain source down")
	}
	require.Equal(t, int32(1), atomic.LoadInt32(calls))
}

func TestEsploraTipHeightReaderStopsOnItsOwnContext(t *testing.T) {
	c, calls, release := tipServer(t, http.StatusOK, "812")

	ctx, cancel := context.WithTimeout(context.Background(), 100*time.Millisecond)
	defer cancel()
	_, err := c.TipHeight(ctx)
	require.ErrorIs(t, err, context.DeadlineExceeded)

	go func() {
		time.Sleep(100 * time.Millisecond)
		close(release)
	}()
	h, err := c.TipHeight(context.Background())
	require.NoError(t, err)
	require.Equal(t, 812, h)
	require.Equal(t, int32(1), atomic.LoadInt32(calls))
}

func downServer(t *testing.T, status int) (*EsploraClient, *int32, *atomic.Int32) {
	t.Helper()
	var calls int32
	var code atomic.Int32
	code.Store(int32(status))
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		atomic.AddInt32(&calls, 1)
		w.WriteHeader(int(code.Load()))
		if code.Load() == http.StatusOK {
			_, _ = w.Write([]byte(`{"address":"abc"}`))
			return
		}
		_, _ = w.Write([]byte("chain source down"))
	}))
	t.Cleanup(srv.Close)
	c := NewEsploraClient([]string{srv.URL}, zerolog.Nop())
	c.minInterval = 0
	c.maxAttempts = 1
	c.downTTL = 200 * time.Millisecond
	return c, &calls, &code
}

func TestEsploraFailedRetryChainAnswersOtherRequestsForAShortTime(t *testing.T) {
	c, calls, code := downServer(t, http.StatusServiceUnavailable)

	_, err := c.TipHeight(context.Background())
	require.ErrorContains(t, err, "503 Service Unavailable: chain source down")
	_, err = c.AddressStats(context.Background(), "abc")
	require.EqualError(t, err, "esplora GET /address/abc: 503 Service Unavailable: chain source down")
	require.Equal(t, int32(1), atomic.LoadInt32(calls))

	code.Store(http.StatusOK)
	time.Sleep(250 * time.Millisecond)
	stats, err := c.AddressStats(context.Background(), "abc")
	require.NoError(t, err)
	require.Equal(t, "abc", stats.Address)
	require.Equal(t, int32(2), atomic.LoadInt32(calls))
}

func TestEsploraDownServerGetsOneTryAfterTheShortTime(t *testing.T) {
	c, calls, code := downServer(t, http.StatusServiceUnavailable)
	c.maxAttempts = 3

	_, err := c.AddressStats(context.Background(), "abc")
	require.ErrorContains(t, err, "503 Service Unavailable: chain source down")
	require.Equal(t, int32(3), atomic.LoadInt32(calls))

	time.Sleep(250 * time.Millisecond)
	start := time.Now()
	_, err = c.AddressStats(context.Background(), "abc")
	require.ErrorContains(t, err, "503 Service Unavailable: chain source down")
	require.Equal(t, int32(4), atomic.LoadInt32(calls))
	require.Less(t, time.Since(start), esploraBackoffBase)

	_, err = c.AddressStats(context.Background(), "abc")
	require.Error(t, err)
	require.Equal(t, int32(4), atomic.LoadInt32(calls))

	code.Store(http.StatusOK)
	time.Sleep(250 * time.Millisecond)
	stats, err := c.AddressStats(context.Background(), "abc")
	require.NoError(t, err)
	require.Equal(t, "abc", stats.Address)
	require.Equal(t, int32(5), atomic.LoadInt32(calls))
}

func TestEsploraClientErrorDoesNotStopOtherRequests(t *testing.T) {
	c, calls, _ := downServer(t, http.StatusBadRequest)

	_, err := c.AddressStats(context.Background(), "abc")
	require.Error(t, err)
	_, err = c.AddressStats(context.Background(), "abc")
	require.Error(t, err)
	require.Equal(t, int32(2), atomic.LoadInt32(calls))
}

func TestEsploraAsksANewServerAtOnce(t *testing.T) {
	down, _, _ := downServer(t, http.StatusServiceUnavailable)
	_, err := down.AddressStats(context.Background(), "abc")
	require.Error(t, err)

	up, calls, _ := downServer(t, http.StatusOK)
	down.SetBaseURLs(up.BaseURLs())

	stats, err := down.AddressStats(context.Background(), "abc")
	require.NoError(t, err)
	require.Equal(t, "abc", stats.Address)
	require.Equal(t, int32(1), atomic.LoadInt32(calls))
}

func TestEsploraCancelledReaderDoesNotMarkTheServerDown(t *testing.T) {
	var calls int32
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if atomic.AddInt32(&calls, 1) == 1 {
			time.Sleep(300 * time.Millisecond)
		}
		_, _ = w.Write([]byte(`{"address":"abc"}`))
	}))
	t.Cleanup(srv.Close)
	c := NewEsploraClient([]string{srv.URL}, zerolog.Nop())
	c.minInterval = 0
	c.maxAttempts = 1

	ctx, cancel := context.WithTimeout(context.Background(), 50*time.Millisecond)
	defer cancel()
	_, err := c.AddressStats(ctx, "abc")
	require.ErrorIs(t, err, context.DeadlineExceeded)

	stats, err := c.AddressStats(context.Background(), "abc")
	require.NoError(t, err)
	require.Equal(t, "abc", stats.Address)
}

func TestEsploraTipHeightOfTheOldServerStaysOut(t *testing.T) {
	old, _, oldRelease := tipServer(t, http.StatusOK, "100")
	up, upCalls, upRelease := tipServer(t, http.StatusOK, "812")
	close(upRelease)

	oldTip := make(chan int, 1)
	go func() {
		h, _ := old.TipHeight(context.Background())
		oldTip <- h
	}()
	time.Sleep(50 * time.Millisecond)
	old.SetBaseURLs(up.BaseURLs())

	h, err := old.TipHeight(context.Background())
	require.NoError(t, err)
	require.Equal(t, 812, h)
	require.Equal(t, int32(1), atomic.LoadInt32(upCalls))

	close(oldRelease)
	require.Equal(t, 100, <-oldTip)
	h, err = old.TipHeight(context.Background())
	require.NoError(t, err)
	require.Equal(t, 812, h)
}
