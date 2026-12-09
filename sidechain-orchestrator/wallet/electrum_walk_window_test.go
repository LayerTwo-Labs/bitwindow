package wallet

import (
	"context"
	"sync"
	"testing"
	"time"

	"github.com/btcsuite/btcd/chaincfg"
	"github.com/rs/zerolog"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

func TestWalkWindow(t *testing.T) {
	tests := []struct {
		name                         string
		i, keepThrough               uint32
		gap, unused, walked, maxWalk int
		want                         int
	}{
		{name: "fresh chain reads one full gap", gap: 20, maxWalk: 1000, want: 20},
		{name: "a run of unused shortens the window", i: 30, keepThrough: 0, gap: 20, unused: 15, walked: 30, maxWalk: 1000, want: 5},
		{name: "an issued index stretches the window", i: 0, keepThrough: 60, gap: 20, maxWalk: 1000, want: 61},
		{name: "the walk ceiling caps the window", gap: 20, walked: 990, maxWalk: 1000, want: 10},
		{name: "the chain ceiling caps the window", i: 95, keepThrough: 0, gap: 20, unused: 0, walked: 95, maxWalk: 1000, want: 5},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			got := walkWindow(tt.i, tt.keepThrough, tt.gap, tt.unused, tt.walked, tt.maxWalk, 100)
			assert.Equal(t, tt.want, got)
		})
	}
}

// slowChainData answers like a remote index: each stats read takes a round trip.
type slowChainData struct {
	ChainDataSource
	delay time.Duration

	mu       sync.Mutex
	inFlight int
	peak     int
	asked    map[string]int
}

func (s *slowChainData) AddressStats(ctx context.Context, address string) (EsploraAddressStats, error) {
	s.mu.Lock()
	s.inFlight++
	s.peak = max(s.peak, s.inFlight)
	s.asked[address]++
	s.mu.Unlock()
	time.Sleep(s.delay)
	s.mu.Lock()
	s.inFlight--
	s.mu.Unlock()
	return s.ChainDataSource.AddressStats(ctx, address)
}

func newSlowWalkFixture(t *testing.T) (*ElectrumBackend, *fakeEsplora, *slowChainData, []string, string) {
	t.Helper()
	svc := newTestService(t)
	w, err := svc.CreateElectrumWallet("Electrum", nil, nil, "", "", "", "", 0, "")
	require.NoError(t, err)
	addrs, err := DeriveBIP84Addresses(w.Master.SeedHex, &chaincfg.SigNetParams, 0, 80)
	require.NoError(t, err)
	fake := newFakeEsplora()
	slow := &slowChainData{ChainDataSource: fake, delay: 5 * time.Millisecond, asked: map[string]int{}}
	p := NewElectrumBackend(svc, slow, StaticParams(&chaincfg.SigNetParams), zerolog.New(zerolog.NewTestWriter(t)))
	return p, fake, slow, addrs, w.ID
}

func TestElectrumWalkReadsAddressesInParallel(t *testing.T) {
	p, _, slow, addrs, walletID := newSlowWalkFixture(t)

	_, _, _, err := p.Balance(context.Background(), walletID)
	require.NoError(t, err)

	assert.Greater(t, slow.peak, 1, "the walk reads addresses at the same time")
	assert.LessOrEqual(t, slow.peak, electrumWalkParallel)
	for i := range electrumGapLimit {
		assert.Equal(t, 1, slow.asked[addrs[i]], "external index %d is read once", i)
	}
	assert.Zero(t, slow.asked[addrs[electrumGapLimit]], "the walk reads no address past the gap")
}

func TestElectrumWalkKeepsTheGapAcrossWindows(t *testing.T) {
	p, fake, slow, addrs, walletID := newSlowWalkFixture(t)
	for _, i := range []int{19, 35} {
		fake.stats[addrs[i]] = EsploraAddressStats{
			Address:    addrs[i],
			ChainStats: EsploraTxoStats{FundedTxoCount: 1, FundedTxoSum: 10_000, TxCount: 1},
		}
	}

	confirmed, _, _, err := p.Balance(context.Background(), walletID)
	require.NoError(t, err)

	assert.InDelta(t, 0.0002, confirmed, 1e-9)
	for i := 0; i <= 35+electrumGapLimit; i++ {
		assert.Equal(t, 1, slow.asked[addrs[i]], "external index %d is read once", i)
	}
	assert.Zero(t, slow.asked[addrs[36+electrumGapLimit]], "the walk stops one gap past the last used address")
}
