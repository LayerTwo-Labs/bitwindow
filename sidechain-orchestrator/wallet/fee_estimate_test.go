package wallet

import (
	"context"
	"errors"
	"testing"

	"github.com/btcsuite/btcd/chaincfg"
	"github.com/rs/zerolog"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

type feeFakeBackend struct {
	fakeBackend
	rate float64
	err  error
}

func (f *feeFakeBackend) EstimateFeeRate(_ context.Context, target int) (float64, error) {
	f.calls = append(f.calls, "EstimateFeeRate")
	return f.rate, f.err
}

func TestWalletEngineEstimatesFeeFromTheWalletBackend(t *testing.T) {
	svc := newTestService(t)
	core, err := svc.GenerateWallet("Core", "", "", testSlots)
	require.NoError(t, err)
	elec, err := svc.CreateElectrumWallet("Electrum", nil, nil, "", "", "", "", 0, "")
	require.NoError(t, err)

	chain := &feeFakeBackend{fakeBackend: fakeBackend{name: "chain"}, rate: 2.5}
	electrum := &feeFakeBackend{fakeBackend: fakeBackend{name: "electrum"}, err: errors.New("chain source down")}
	engine := NewWalletEngine(svc, NewBackendRouter(svc, chain, electrum), StaticParams(&chaincfg.RegressionNetParams), zerolog.Nop())
	ctx := context.Background()

	rate, err := engine.EstimateFeeRate(ctx, core.ID, 1)
	require.NoError(t, err)
	assert.InDelta(t, 2.5, rate, 1e-9)
	assert.Empty(t, electrum.calls, "a Core wallet asks its own node")

	_, err = engine.EstimateFeeRate(ctx, elec.ID, 1)
	require.ErrorContains(t, err, "chain source down")
	assert.Len(t, chain.calls, 1, "an electrum wallet does not fall back to the node")
}

func TestCoreBackendEstimateFeeRate(t *testing.T) {
	ctx := context.Background()

	t.Run("rate of the node", func(t *testing.T) {
		backend, fake, _ := newCoreBackendFixture(t)
		fake.handle("estimatesmartfee", func(bitcoindCall) (any, string) {
			return map[string]any{"feerate": 0.00002503, "blocks": 2}, ""
		})
		rate, err := backend.EstimateFeeRate(ctx, 1)
		require.NoError(t, err)
		assert.InDelta(t, 2.503, rate, 1e-9)
	})

	t.Run("no fee history", func(t *testing.T) {
		backend, _, _ := newCoreBackendFixture(t)
		rate, err := backend.EstimateFeeRate(ctx, 1)
		require.NoError(t, err)
		assert.Zero(t, rate)
	})

	t.Run("node fails", func(t *testing.T) {
		backend, fake, _ := newCoreBackendFixture(t)
		fake.handle("estimatesmartfee", func(bitcoindCall) (any, string) { return nil, "node is warming up" })
		_, err := backend.EstimateFeeRate(ctx, 1)
		require.ErrorContains(t, err, "warming up")
	})
}
