package wallet

import (
	"context"
	"errors"
	"sync"
	"sync/atomic"
	"testing"
	"time"

	"github.com/stretchr/testify/require"
)

// downChain answers every address lookup with an error once released.
type downChain struct {
	*fakeEsplora
	calls   atomic.Int64
	release chan struct{}
}

// oneWalk is the reads one walk of a new wallet makes before the first answer.
const oneWalk = int64(electrumGapLimit)

func (d *downChain) AddressStats(ctx context.Context, _ string) (EsploraAddressStats, error) {
	d.calls.Add(1)
	select {
	case <-d.release:
	case <-ctx.Done():
		return EsploraAddressStats{}, ctx.Err()
	}
	return EsploraAddressStats{}, errors.New("503 Service Unavailable: chain source down")
}

func TestScanWalletReadersShareOneFailedScan(t *testing.T) {
	p0, fake, w, _ := newElectrumFixture(t)
	down := &downChain{fakeEsplora: fake, release: make(chan struct{})}
	p := NewElectrumBackend(p0.svc, down, p0.netParams, p0.log)

	const readers = 5
	errs := make([]error, readers)
	var wg sync.WaitGroup
	for i := range readers {
		wg.Add(1)
		go func() {
			defer wg.Done()
			_, errs[i] = p.scanWallet(context.Background(), w.ID)
		}()
	}
	require.Eventually(t, func() bool { return down.calls.Load() == oneWalk }, time.Second, 5*time.Millisecond)
	time.Sleep(100 * time.Millisecond)
	close(down.release)
	wg.Wait()

	for _, err := range errs {
		require.ErrorContains(t, err, "chain source down")
	}
	require.Equal(t, oneWalk, down.calls.Load())
}

func TestScanWalletReaderLeavesOnItsOwnContext(t *testing.T) {
	p0, fake, w, _ := newElectrumFixture(t)
	down := &downChain{fakeEsplora: fake, release: make(chan struct{})}
	p := NewElectrumBackend(p0.svc, down, p0.netParams, p0.log)

	ctx, cancel := context.WithTimeout(context.Background(), 100*time.Millisecond)
	defer cancel()
	_, err := p.scanWallet(ctx, w.ID)
	require.ErrorIs(t, err, context.DeadlineExceeded)

	go func() {
		time.Sleep(100 * time.Millisecond)
		close(down.release)
	}()
	_, err = p.scanWallet(context.Background(), w.ID)
	require.ErrorContains(t, err, "chain source down")
	require.Equal(t, oneWalk, down.calls.Load())
}

func TestScanWalletAfterNetworkResetDoesNotJoinTheOldWalk(t *testing.T) {
	p0, fake, w, _ := newElectrumFixture(t)
	down := &downChain{fakeEsplora: fake, release: make(chan struct{})}
	p := NewElectrumBackend(p0.svc, down, p0.netParams, p0.log)

	oldWalk := make(chan error, 1)
	go func() {
		_, err := p.scanWallet(context.Background(), w.ID)
		oldWalk <- err
	}()
	require.Eventually(t, func() bool { return down.calls.Load() == oneWalk }, time.Second, 5*time.Millisecond)
	p.ResetNetworkState()

	newWalk := make(chan error, 1)
	go func() {
		_, err := p.scanWallet(context.Background(), w.ID)
		newWalk <- err
	}()
	require.Eventually(t, func() bool { return down.calls.Load() == 2*oneWalk }, time.Second, 5*time.Millisecond)
	close(down.release)
	require.Error(t, <-oldWalk)
	require.ErrorContains(t, <-newWalk, "chain source down")
}
