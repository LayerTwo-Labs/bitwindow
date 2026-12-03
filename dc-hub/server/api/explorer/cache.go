package explorer

import (
	"context"
	"sync"
	"time"

	"connectrpc.com/connect/v2"
	"github.com/rs/zerolog"
)

// fetchTimeout bounds a shared fetch, which no single caller's deadline does.
const fetchTimeout = 30 * time.Second

// cache shares one answer between callers: concurrent calls wait on a single
// upstream fetch, and a successful answer is reused for ttl. Errors are never
// kept, so a failure is retried by the next call.
type cache[T any] struct {
	ttl time.Duration

	mu       sync.Mutex
	value    T
	expires  time.Time
	inflight *fetch[T]
}

type fetch[T any] struct {
	done  chan struct{}
	value T
	info  *connect.CallInfo
	err   error
}

func (c *cache[T]) get(ctx context.Context, load func(context.Context) (T, error)) (T, error) {
	c.mu.Lock()
	if time.Now().Before(c.expires) {
		value := c.value
		c.mu.Unlock()
		return value, nil
	}
	f := c.inflight
	if f == nil {
		f = &fetch[T]{done: make(chan struct{})}
		c.inflight = f
		go c.run(ctx, f, load)
	}
	c.mu.Unlock()

	select {
	case <-f.done:
		// Upstream response metadata goes onto every waiter's own response.
		return f.value, forwardError(ctx, f.info, f.err)
	case <-ctx.Done():
		var zero T
		return zero, ctx.Err()
	}
}

func (c *cache[T]) run(caller context.Context, f *fetch[T], load func(context.Context) (T, error)) {
	// Only the logger carries over: the fetch serves every waiter, so the
	// first caller hanging up must not cancel it, and it must not write to
	// that caller's response.
	ctx, cancel := context.WithTimeout(zerolog.Ctx(caller).WithContext(context.Background()), fetchTimeout)
	defer cancel()
	ctx, f.info = connect.NewClientContext(ctx)
	f.value, f.err = load(ctx)

	c.mu.Lock()
	if f.err == nil && c.ttl > 0 {
		c.value, c.expires = f.value, time.Now().Add(c.ttl)
	}
	c.inflight = nil
	c.mu.Unlock()
	close(f.done)
}
