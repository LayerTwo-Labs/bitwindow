package explorer

import (
	"context"
	"errors"
	"sync"
	"sync/atomic"
	"testing"
	"time"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

func TestCacheSharesConcurrentCalls(t *testing.T) {
	t.Parallel()

	var c cache[int]
	var calls atomic.Int32
	release := make(chan struct{})
	load := func(context.Context) (int, error) {
		calls.Add(1)
		<-release
		return 42, nil
	}

	var wg sync.WaitGroup
	results := make([]int, 10)
	for i := range results {
		wg.Add(1)
		go func() {
			defer wg.Done()
			v, err := c.get(t.Context(), load)
			assert.NoError(t, err)
			results[i] = v
		}()
	}
	// Let every caller reach the in-flight fetch before it finishes.
	require.Eventually(t, func() bool { return calls.Load() == 1 }, time.Second, time.Millisecond)
	time.Sleep(20 * time.Millisecond)
	close(release)
	wg.Wait()

	assert.EqualValues(t, 1, calls.Load())
	for _, v := range results {
		assert.Equal(t, 42, v)
	}
}

func TestCacheKeepsAnswerForTTL(t *testing.T) {
	t.Parallel()

	c := cache[int]{ttl: 50 * time.Millisecond}
	var calls atomic.Int32
	load := func(context.Context) (int, error) { return int(calls.Add(1)), nil }

	first, err := c.get(t.Context(), load)
	require.NoError(t, err)
	second, err := c.get(t.Context(), load)
	require.NoError(t, err)
	assert.Equal(t, first, second, "within the TTL the answer is reused")

	time.Sleep(60 * time.Millisecond)
	third, err := c.get(t.Context(), load)
	require.NoError(t, err)
	assert.NotEqual(t, first, third, "after the TTL it is fetched again")
}

func TestCacheZeroTTLKeepsNothing(t *testing.T) {
	t.Parallel()

	var c cache[int]
	var calls atomic.Int32
	load := func(context.Context) (int, error) { return int(calls.Add(1)), nil }

	_, err := c.get(t.Context(), load)
	require.NoError(t, err)
	_, err = c.get(t.Context(), load)
	require.NoError(t, err)
	assert.EqualValues(t, 2, calls.Load())
}

func TestCacheDoesNotKeepErrors(t *testing.T) {
	t.Parallel()

	c := cache[int]{ttl: time.Minute}
	fail := true
	load := func(context.Context) (int, error) {
		if fail {
			return 0, errors.New("node down")
		}
		return 7, nil
	}

	_, err := c.get(t.Context(), load)
	require.EqualError(t, err, "node down")

	fail = false
	v, err := c.get(t.Context(), load)
	require.NoError(t, err)
	assert.Equal(t, 7, v)
}

func TestCacheCallerLeavingDoesNotCancelFetch(t *testing.T) {
	t.Parallel()

	c := cache[int]{ttl: time.Minute}
	started := make(chan struct{})
	release := make(chan struct{})
	fetchErr := make(chan error, 1)
	load := func(ctx context.Context) (int, error) {
		close(started)
		<-release
		fetchErr <- ctx.Err()
		return 9, nil
	}

	ctx, cancel := context.WithCancel(t.Context())
	done := make(chan error, 1)
	go func() {
		_, err := c.get(ctx, load)
		done <- err
	}()
	<-started
	cancel()
	require.ErrorIs(t, <-done, context.Canceled)

	close(release)
	require.NoError(t, <-fetchErr, "the shared fetch outlives the caller that started it")
	require.Eventually(t, func() bool {
		v, err := c.get(t.Context(), func(context.Context) (int, error) { return 0, errors.New("refetched") })
		return err == nil && v == 9
	}, time.Second, time.Millisecond)
}
