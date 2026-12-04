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
