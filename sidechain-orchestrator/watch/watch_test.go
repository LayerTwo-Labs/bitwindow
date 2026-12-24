package watch

import (
	"context"
	"sync"
	"sync/atomic"
	"testing"
	"time"

	"github.com/stretchr/testify/require"
)

func TestChangesSendsOnlyChanges(t *testing.T) {
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()

	changed := make(chan struct{}, 1)
	var mu sync.Mutex
	value := 1
	sent := make(chan int, 10)
	beats := make(chan struct{}, 10)

	go func() {
		_ = Changes(ctx, changed, time.Hour, 150*time.Millisecond,
			func() (int, error) { mu.Lock(); defer mu.Unlock(); return value, nil },
			func(a, b int) bool { return a == b },
			func(v int) error { sent <- v; return nil },
			func() error { beats <- struct{}{}; return nil },
		)
	}()

	require.Equal(t, 1, <-sent)

	changed <- struct{}{}
	select {
	case v := <-sent:
		t.Fatalf("sent %d with no change", v)
	case <-time.After(50 * time.Millisecond):
	}

	mu.Lock()
	value = 2
	mu.Unlock()
	changed <- struct{}{}
	select {
	case v := <-sent:
		require.Equal(t, 2, v)
	case <-time.After(100 * time.Millisecond):
		t.Fatal("a change did not send at once")
	}

	select {
	case <-beats:
	case <-time.After(time.Second):
		t.Fatal("no heartbeat on an idle stream")
	}
}

func TestChangesBeatsDuringASlowRead(t *testing.T) {
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()

	release := make(chan struct{})
	beats := make(chan struct{}, 10)
	go func() {
		_ = Changes(ctx, nil, time.Hour, 50*time.Millisecond,
			func() (int, error) { <-release; return 1, nil },
			func(a, b int) bool { return a == b },
			func(int) error { return nil },
			func() error { beats <- struct{}{}; return nil },
		)
	}()
	defer close(release)

	select {
	case <-beats:
	case <-time.After(time.Second):
		t.Fatal("a slow read stopped the heartbeat")
	}
}

// A send after the handler returns panics in net/http.
func TestChangesReturnsAfterTheLastHeartbeat(t *testing.T) {
	ctx, cancel := context.WithCancel(context.Background())
	var returned, late atomic.Bool
	beating := make(chan struct{}, 1)
	done := make(chan struct{})

	go func() {
		_ = Changes(ctx, nil, time.Hour, time.Millisecond,
			func() (int, error) { return 1, nil },
			func(a, b int) bool { return a == b },
			func(int) error { return nil },
			func() error {
				select {
				case beating <- struct{}{}:
				default:
				}
				time.Sleep(20 * time.Millisecond)
				late.Store(late.Load() || returned.Load())
				return nil
			},
		)
		returned.Store(true)
		close(done)
	}()

	<-beating
	cancel()
	<-done
	time.Sleep(50 * time.Millisecond)
	require.False(t, late.Load(), "a heartbeat ran after Changes returned")
}
