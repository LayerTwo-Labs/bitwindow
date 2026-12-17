package engines

import (
	"bytes"
	"context"
	"database/sql"
	"errors"
	"strings"
	"sync"
	"testing"
	"time"

	"connectrpc.com/connect/v2"
	corerpc "github.com/barebitcoin/btc-buf/gen/bitcoin/bitcoind/v1alpha/bitcoindv1alphaconnect"
	"github.com/btcsuite/btcd/btcutil"
	"github.com/btcsuite/btcd/chaincfg"
	"github.com/rs/zerolog"
	"github.com/samber/lo"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
	"go.uber.org/mock/gomock"

	"github.com/LayerTwo-Labs/sidesail/bitwindow/server/database"
	"github.com/LayerTwo-Labs/sidesail/bitwindow/server/models/cheques"
	"github.com/LayerTwo-Labs/sidesail/bitwindow/server/tests/mocks"
	orchpb "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/walletmanager/v1"
	orchrpc "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/walletmanager/v1/walletmanagerv1connect"
)

const (
	chequeWalletID = "80CEBA2163224572BDEADD2D2181C51B"
	chequeSeedHex  = "000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f202122232425262728292a2b2c2d2e2f303132333435363738393a3b3c3d3e3f"
)

func testChequeEngine(t *testing.T, chain ChequeChain) *ChequeEngine {
	t.Helper()

	orch := mocks.NewMockWalletManagerServiceClient(gomock.NewController(t))
	orch.EXPECT().
		GetWalletSeed(gomock.Any(), gomock.Any()).
		Return(&orchpb.GetWalletSeedResponse{SeedHex: chequeSeedHex}, nil).
		AnyTimes()
	return testChequeEngineWith(t, chain, orch)
}

func testChequeEngineWith(t *testing.T, chain ChequeChain, orch orchrpc.WalletManagerServiceClient) *ChequeEngine {
	t.Helper()

	walletEngine := NewWalletEngine(
		func(ctx context.Context) (corerpc.BitcoinServiceClient, error) { return nil, nil },
		openWalletClient{WalletManagerServiceClient: orch, wallet: &orchpb.WalletMetadata{
			Id: chequeWalletID, Name: "test", WalletType: orchpb.WalletType_WALLET_TYPE_BITCOIN_CORE,
		}},
		&chaincfg.SigNetParams,
		nil,
	)
	return NewChequeEngine(database.Test(t), walletEngine, &chaincfg.SigNetParams, chain, "signet/")
}

func TestScanForFunds(t *testing.T) {
	t.Run("reports a funded index", func(t *testing.T) {
		chain := &fakeChain{funded: map[string][]ChequeUTXO{}}
		engine := testChequeEngine(t, chain)

		address, err := engine.DeriveChequeAddress(t.Context(), chequeWalletID, 3)
		require.NoError(t, err)
		chain.funded[address] = testUTXOs()

		scan, err := engine.ScanForFunds(t.Context(), chequeWalletID, 20)
		require.NoError(t, err)
		recoveries := scan.Funded
		require.Len(t, recoveries, 1)
		assert.Equal(t, uint32(3), recoveries[0].Index)
		assert.Equal(t, address, recoveries[0].Address)
		assert.Equal(t, uint64(100_000), recoveries[0].Amount)
		assert.Equal(t, []cheques.FundingOutput{{Txid: testUTXOs()[0].TxID, ValueSats: 100_000}}, recoveries[0].Outputs)
		assert.Len(t, chain.queried, 44)
	})

	t.Run("finds a funded index past the first gap", func(t *testing.T) {
		chain := &fakeChain{funded: map[string][]ChequeUTXO{}}
		engine := testChequeEngine(t, chain)

		for _, index := range []uint32{5, 25} {
			address, err := engine.DeriveChequeAddress(t.Context(), chequeWalletID, index)
			require.NoError(t, err)
			chain.funded[address] = testUTXOs()
		}

		scan, err := engine.ScanForFunds(t.Context(), chequeWalletID, 20)
		require.NoError(t, err)
		recoveries := scan.Funded
		assert.Equal(t, []uint32{5, 25}, lo.Map(recoveries, func(r ChequeRecovery, _ int) uint32 { return r.Index }))
		assert.Len(t, chain.queried, 66)
	})

	t.Run("counts the gap from the stored counter", func(t *testing.T) {
		chain := &fakeChain{funded: map[string][]ChequeUTXO{}}
		engine := testChequeEngine(t, chain)

		address, err := engine.DeriveChequeAddress(t.Context(), chequeWalletID, 39)
		require.NoError(t, err)
		_, err = cheques.Create(t.Context(), engine.db, chequeWalletID, 30, 1_000, "tb1qissued")
		require.NoError(t, err)
		chain.funded[address] = testUTXOs()

		scan, err := engine.ScanForFunds(t.Context(), chequeWalletID, 20)
		require.NoError(t, err)
		recoveries := scan.Funded
		require.Len(t, recoveries, 1)
		assert.Equal(t, uint32(39), recoveries[0].Index)
		assert.Len(t, chain.queried, 80)
	})
}

func testChequeAddress(t *testing.T, engine *ChequeEngine, index uint32) string {
	t.Helper()
	root, _, err := engine.chequeRoot(t.Context(), chequeWalletID, chequeSeedHex, engine.network)
	require.NoError(t, err)
	address, err := engine.chequeIndexAddress(root, index)
	require.NoError(t, err)
	return address
}

func cashedSpend(address string) []ChequeSpend {
	return []ChequeSpend{{TxID: "c4" + strings.Repeat("0", 62), ValueSats: 50_000, SpentBy: "cash-" + address}}
}

func TestScanForFundsCountsCashedChecks(t *testing.T) {
	t.Run("finds a funded index after more cashed indices than the gap", func(t *testing.T) {
		chain := &fakeChain{funded: map[string][]ChequeUTXO{}, spends: map[string][]ChequeSpend{}}
		engine := testChequeEngine(t, chain)
		for index := range uint32(25) {
			address := testChequeAddress(t, engine, index)
			chain.spends[address] = cashedSpend(address)
		}
		funded := testChequeAddress(t, engine, 25)
		chain.funded[funded] = testUTXOs()

		scan, err := engine.ScanForFunds(t.Context(), chequeWalletID, 20)
		require.NoError(t, err)
		require.Len(t, scan.Funded, 1)
		assert.Equal(t, uint32(25), scan.Funded[0].Index)
		assert.Len(t, scan.Cashed, 25)
	})

	t.Run("returns the error of a spends read", func(t *testing.T) {
		chain := &fakeChain{funded: map[string][]ChequeUTXO{}}
		engine := testChequeEngine(t, chain)
		engine.chain = spendsFailChain{fakeChain: chain}

		_, err := engine.ScanForFunds(t.Context(), chequeWalletID, 20)
		require.ErrorContains(t, err, "read spends of cheque address")
	})
}

type spendsFailChain struct {
	*fakeChain
}

func (spendsFailChain) AddressSpends(context.Context, string) ([]ChequeSpend, error) {
	return nil, errors.New("connection refused")
}

// A new install restores the wallet from its seed, with no stored counter.
func TestRecoverWalletKeepsCashedKeysFromNewCheques(t *testing.T) {
	chain := &fakeChain{funded: map[string][]ChequeUTXO{}, spends: map[string][]ChequeSpend{}}
	engine := testChequeEngine(t, chain)
	ctx := t.Context()

	funded := testChequeAddress(t, engine, 0)
	chain.funded[funded] = testUTXOs()
	cashed := []string{testChequeAddress(t, engine, 1), testChequeAddress(t, engine, 2)}
	for _, address := range cashed {
		chain.spends[address] = cashedSpend(address)
	}

	count, err := engine.RecoverWallet(ctx, chequeWalletID)
	require.NoError(t, err)
	require.Equal(t, 1, count)

	cheque, err := engine.CreateCheque(ctx, chequeWalletID, 10_000)
	require.NoError(t, err)
	assert.Equal(t, uint32(3), cheque.DerivationIndex)
	assert.NotContains(t, append(cashed, funded), cheque.Address)
}

func TestRecoverChequesOnUnlockPersistsFundedCheques(t *testing.T) {
	chain := &fakeChain{funded: map[string][]ChequeUTXO{}}
	engine := testChequeEngine(t, chain)
	ctx := t.Context()

	address, err := engine.DeriveChequeAddress(t.Context(), chequeWalletID, 0)
	require.NoError(t, err)
	chain.funded[address] = testUTXOs()

	unlocked, err := engine.walletEngine.IsUnlocked(ctx)
	require.NoError(t, err)
	require.True(t, unlocked)

	engine.recoverChequesOnUnlock(ctx)
	engine.recoverChequesOnUnlock(ctx)

	list, err := cheques.List(ctx, engine.db, chequeWalletID)
	require.NoError(t, err)
	require.Len(t, list, 1)
	require.Equal(t, uint32(0), list[0].DerivationIndex)
	require.Equal(t, address, list[0].Address)
	require.Equal(t, []string{testUTXOs()[0].TxID}, list[0].FundedTxids)
	require.True(t, list[0].IsFunded())

	next, err := cheques.GetNextIndex(ctx, engine.db, chequeWalletID)
	require.NoError(t, err)
	require.Equal(t, uint32(1), next)
}

// A recovered output keeps the block that confirmed it, so a reorg below that
// block can drop it.
func TestRecoverChequesOnUnlockKeepsTheBlockHeight(t *testing.T) {
	chain := &fakeChain{funded: map[string][]ChequeUTXO{}}
	engine := testChequeEngine(t, chain)
	ctx := t.Context()

	address, err := engine.DeriveChequeAddress(t.Context(), chequeWalletID, 0)
	require.NoError(t, err)
	utxos := testUTXOs()
	utxos[0].Height = 123
	utxos[0].Vout = 2
	chain.funded[address] = utxos

	engine.recoverChequesOnUnlock(ctx)

	var height sql.NullInt64
	var vout int32
	var valueSats int64
	require.NoError(t, engine.db.QueryRowContext(ctx, `
		SELECT vout, value_sats, block_height FROM cheque_funding_outputs
	`).Scan(&vout, &valueSats, &height))
	assert.Equal(t, utxos[0].Vout, vout)
	assert.Equal(t, utxos[0].ValueSats, valueSats)
	require.Equal(t, sql.NullInt64{Int64: 123, Valid: true}, height)
}

func TestRecoverChequesOnUnlockWaitsForTheChain(t *testing.T) {
	chain := &fakeChain{funded: map[string][]ChequeUTXO{}, failures: 3}
	engine := testChequeEngine(t, chain)
	engine.scanRetry = time.Millisecond
	ctx := t.Context()

	address, err := engine.DeriveChequeAddress(t.Context(), chequeWalletID, 0)
	require.NoError(t, err)
	chain.funded[address] = testUTXOs()

	engine.recoverChequesOnUnlock(ctx)

	list, err := cheques.List(ctx, engine.db, chequeWalletID)
	require.NoError(t, err)
	require.Len(t, list, 1)
	require.Equal(t, address, list[0].Address)
}

// A chain source that never comes up gets one warning, not one per retry.
func TestRecoverChequesOnUnlockWarnsOneTime(t *testing.T) {
	chain := &fakeChain{err: errors.New("electrum backend not configured")}
	engine := testChequeEngine(t, chain)
	engine.scanRetry = time.Millisecond

	var logs bytes.Buffer
	ctx, cancel := context.WithCancel(zerolog.New(&logs).WithContext(t.Context()))
	done := make(chan struct{})
	go func() {
		engine.recoverChequesOnUnlock(ctx)
		close(done)
	}()
	time.Sleep(100 * time.Millisecond)
	cancel()
	<-done

	require.Equal(t, 1, strings.Count(logs.String(), `"level":"warn"`), logs.String())
}

// A wallet with no seed holds no cheques, so the scan skips it and never retries.
func TestRecoverChequesOnUnlockSkipsASeedlessWallet(t *testing.T) {
	chain := &fakeChain{funded: map[string][]ChequeUTXO{}}
	orch := mocks.NewMockWalletManagerServiceClient(gomock.NewController(t))
	orch.EXPECT().
		GetWalletSeed(gomock.Any(), gomock.Any()).
		Return(nil, connect.NewError(connect.CodeFailedPrecondition, "wallet holds no master seed")).
		AnyTimes()
	engine := testChequeEngineWith(t, chain, orch)
	engine.scanRetry = time.Millisecond

	var logs bytes.Buffer
	ctx, cancel := context.WithTimeout(zerolog.New(&logs).WithContext(t.Context()), 5*time.Second)
	defer cancel()
	engine.recoverChequesOnUnlock(ctx)

	require.NoError(t, ctx.Err())
	require.NotContains(t, logs.String(), `"level":"warn"`)
	require.Empty(t, chain.queried)
}

// A chain read that fails means the electrum backend is down, so the scan must
// not report an empty wallet.
func TestScanForFundsReturnsChainError(t *testing.T) {
	chain := &fakeChain{err: errors.New("electrum backend not configured")}
	engine := testChequeEngine(t, chain)

	_, err := engine.ScanForFunds(t.Context(), chequeWalletID, 20)
	require.ErrorContains(t, err, "electrum backend not configured")
}

func TestChequeEngineCheckFunding(t *testing.T) {
	t.Parallel()

	newCheque := func(t *testing.T, engine *ChequeEngine, expected uint64) *cheques.Cheque {
		t.Helper()
		address, err := engine.DeriveChequeAddress(t.Context(), chequeWalletID, 0)
		require.NoError(t, err)
		id, err := cheques.Create(t.Context(), engine.db, chequeWalletID, 0, expected, address)
		require.NoError(t, err)
		cheque, err := cheques.Get(t.Context(), engine.db, chequeWalletID, id)
		require.NoError(t, err)
		return cheque
	}

	t.Run("a funded address stores the funding", func(t *testing.T) {
		t.Parallel()

		chain := &fakeChain{funded: map[string][]ChequeUTXO{}}
		engine := testChequeEngine(t, chain)
		cheque := newCheque(t, engine, 100_000)
		utxos := testUTXOs()
		utxos[0].Confirmations = 2
		chain.funded[cheque.Address] = utxos

		funding, err := engine.CheckFunding(t.Context(), cheque)
		require.NoError(t, err)
		assert.True(t, funding.Funded)
		assert.Equal(t, uint64(100_000), funding.AmountSats)
		assert.Equal(t, []string{utxos[0].TxID}, funding.Txids)
		assert.Equal(t, uint64(100_000), funding.OnCheckSats)
		assert.Zero(t, funding.CashedSats)
		assert.NotNil(t, funding.FundedAt)

		stored, err := cheques.Get(t.Context(), engine.db, chequeWalletID, cheque.ID)
		require.NoError(t, err)
		assert.Equal(t, []string{utxos[0].TxID}, stored.FundedTxids)
	})

	for _, tt := range []struct {
		name     string
		expected uint64
	}{
		{name: "an empty address of a funded cheque marks it swept", expected: 100_000},
		{name: "an empty address of a partly funded cheque marks it swept", expected: 200_000},
	} {
		t.Run(tt.name, func(t *testing.T) {
			t.Parallel()

			chain := &fakeChain{funded: map[string][]ChequeUTXO{}}
			engine := testChequeEngine(t, chain)
			cheque := newCheque(t, engine, tt.expected)
			chain.funded[cheque.Address] = testUTXOs()
			_, err := engine.CheckFunding(t.Context(), cheque)
			require.NoError(t, err)
			cheque, err = cheques.Get(t.Context(), engine.db, chequeWalletID, cheque.ID)
			require.NoError(t, err)
			delete(chain.funded, cheque.Address)
			coin := testUTXOs()[0]
			chain.spends = map[string][]ChequeSpend{cheque.Address: {{TxID: coin.TxID, Vout: coin.Vout, ValueSats: coin.ValueSats, SpentBy: "cashed"}}}

			funding, err := engine.CheckFunding(t.Context(), cheque)
			require.NoError(t, err)
			assert.Equal(t, uint64(100_000), funding.AmountSats)
			assert.Equal(t, uint64(100_000), funding.CashedSats)
			assert.Zero(t, funding.OnCheckSats)

			stored, err := cheques.Get(t.Context(), engine.db, chequeWalletID, cheque.ID)
			require.NoError(t, err)
			require.NotNil(t, stored.SweptTxid)
			assert.Equal(t, "swept_externally", *stored.SweptTxid)
		})
	}

	for _, tt := range []struct {
		name     string
		expected uint64
	}{
		{name: "a funded cheque with no coins and no spend is unfunded", expected: 100_000},
		{name: "a partly funded cheque with no coins and no spend is unfunded", expected: 200_000},
	} {
		t.Run(tt.name, func(t *testing.T) {
			t.Parallel()

			chain := &fakeChain{funded: map[string][]ChequeUTXO{}}
			engine := testChequeEngine(t, chain)
			cheque := newCheque(t, engine, tt.expected)
			get := func() *cheques.Cheque {
				stored, err := cheques.Get(t.Context(), engine.db, chequeWalletID, cheque.ID)
				require.NoError(t, err)
				return stored
			}
			chain.funded[cheque.Address] = testUTXOs()
			_, err := engine.CheckFunding(t.Context(), cheque)
			require.NoError(t, err)
			delete(chain.funded, cheque.Address)

			_, err = engine.CheckFunding(t.Context(), get())
			require.NoError(t, err)

			stored := get()
			assert.Nil(t, stored.SweptTxid)
			assert.Nil(t, stored.ActualAmountSats)
			assert.Nil(t, stored.FundedAt)
			assert.Empty(t, stored.FundedTxids)

			chain.funded[cheque.Address] = testUTXOs()
			_, err = engine.CheckFunding(t.Context(), stored)
			require.NoError(t, err)
			assert.Equal(t, uint64(100_000), *get().ActualAmountSats)
		})
	}

	t.Run("a part spend from outside keeps the check funded and shows the cashed sats", func(t *testing.T) {
		t.Parallel()

		chain := &fakeChain{funded: map[string][]ChequeUTXO{}}
		engine := testChequeEngine(t, chain)
		cheque := newCheque(t, engine, 100_000)
		big := ChequeUTXO{TxID: "aa" + strings.Repeat("0", 62), Vout: 0, ValueSats: 60_000, Height: 101}
		small := ChequeUTXO{TxID: "bb" + strings.Repeat("0", 62), Vout: 1, ValueSats: 40_000, Height: 101}
		chain.funded[cheque.Address] = []ChequeUTXO{big, small}
		_, err := engine.CheckFunding(t.Context(), cheque)
		require.NoError(t, err)

		chain.funded[cheque.Address] = []ChequeUTXO{big}
		chain.spends = map[string][]ChequeSpend{cheque.Address: {{TxID: small.TxID, Vout: 1, ValueSats: 40_000, SpentBy: "outside"}}}
		stored, err := cheques.Get(t.Context(), engine.db, chequeWalletID, cheque.ID)
		require.NoError(t, err)
		funding, err := engine.CheckFunding(t.Context(), stored)
		require.NoError(t, err)

		assert.True(t, funding.Funded)
		assert.Equal(t, uint64(100_000), funding.AmountSats)
		assert.Equal(t, uint64(60_000), funding.OnCheckSats)
		assert.Equal(t, uint64(40_000), funding.CashedSats)
		stored, err = cheques.Get(t.Context(), engine.db, chequeWalletID, cheque.ID)
		require.NoError(t, err)
		assert.Nil(t, stored.SweptTxid)
		assert.Equal(t, []cheques.FundingOutput{
			{Txid: big.TxID, Vout: 0, ValueSats: 60_000, BlockHeight: 101},
			{Txid: small.TxID, Vout: 1, ValueSats: 40_000, BlockHeight: 101, SpentTxid: "outside"},
		}, stored.Outputs)
	})

	t.Run("a new coin after a sweep keeps the cashed sats", func(t *testing.T) {
		t.Parallel()

		chain := &fakeChain{funded: map[string][]ChequeUTXO{}}
		engine := testChequeEngine(t, chain)
		cheque := newCheque(t, engine, 50_000)
		first := ChequeUTXO{TxID: "cc" + strings.Repeat("0", 62), ValueSats: 50_000}
		chain.funded[cheque.Address] = []ChequeUTXO{first}
		_, err := engine.CheckFunding(t.Context(), cheque)
		require.NoError(t, err)
		chain.funded[cheque.Address] = nil
		chain.spends = map[string][]ChequeSpend{cheque.Address: {{TxID: first.TxID, ValueSats: 50_000, SpentBy: "outside"}}}
		stored, err := cheques.Get(t.Context(), engine.db, chequeWalletID, cheque.ID)
		require.NoError(t, err)
		_, err = engine.CheckFunding(t.Context(), stored)
		require.NoError(t, err)

		again := ChequeUTXO{TxID: "dd" + strings.Repeat("0", 62), ValueSats: 30_000}
		chain.funded[cheque.Address] = []ChequeUTXO{again}
		stored, err = cheques.Get(t.Context(), engine.db, chequeWalletID, cheque.ID)
		require.NoError(t, err)
		funding, err := engine.CheckFunding(t.Context(), stored)
		require.NoError(t, err)

		assert.True(t, funding.Funded)
		assert.Equal(t, uint64(80_000), funding.AmountSats)
		assert.Equal(t, uint64(30_000), funding.OnCheckSats)
		assert.Equal(t, uint64(50_000), funding.CashedSats)
		stored, err = cheques.Get(t.Context(), engine.db, chequeWalletID, cheque.ID)
		require.NoError(t, err)
		assert.Nil(t, stored.SweptTxid)
	})

	t.Run("a replaced funding transaction leaves the check", func(t *testing.T) {
		t.Parallel()

		chain := &fakeChain{funded: map[string][]ChequeUTXO{}}
		engine := testChequeEngine(t, chain)
		cheque := newCheque(t, engine, 110_000)
		replaced := ChequeUTXO{TxID: "ee" + strings.Repeat("0", 62), ValueSats: 110_000}
		chain.funded[cheque.Address] = []ChequeUTXO{replaced}
		_, err := engine.CheckFunding(t.Context(), cheque)
		require.NoError(t, err)

		bump := ChequeUTXO{TxID: "ff" + strings.Repeat("0", 62), ValueSats: 110_000, Height: 102}
		chain.funded[cheque.Address] = []ChequeUTXO{bump}
		stored, err := cheques.Get(t.Context(), engine.db, chequeWalletID, cheque.ID)
		require.NoError(t, err)
		funding, err := engine.CheckFunding(t.Context(), stored)
		require.NoError(t, err)

		assert.Equal(t, []string{bump.TxID}, funding.Txids)
		assert.Equal(t, uint64(110_000), funding.AmountSats)
		assert.Zero(t, funding.CashedSats)
	})

	t.Run("a replaced outside spend puts the output back on the check", func(t *testing.T) {
		t.Parallel()

		chain := &fakeChain{funded: map[string][]ChequeUTXO{}}
		engine := testChequeEngine(t, chain)
		cheque := newCheque(t, engine, 100_000)
		big := ChequeUTXO{TxID: "a1" + strings.Repeat("0", 62), ValueSats: 60_000}
		small := ChequeUTXO{TxID: "b1" + strings.Repeat("0", 62), Vout: 1, ValueSats: 40_000}
		read := func() *cheques.Cheque {
			stored, err := cheques.Get(t.Context(), engine.db, chequeWalletID, cheque.ID)
			require.NoError(t, err)
			return stored
		}
		chain.funded[cheque.Address] = []ChequeUTXO{big, small}
		_, err := engine.CheckFunding(t.Context(), cheque)
		require.NoError(t, err)
		chain.funded[cheque.Address] = []ChequeUTXO{big}
		chain.spends = map[string][]ChequeSpend{cheque.Address: {{TxID: small.TxID, Vout: 1, ValueSats: 40_000, SpentBy: "outside"}}}
		_, err = engine.CheckFunding(t.Context(), read())
		require.NoError(t, err)

		chain.funded[cheque.Address] = []ChequeUTXO{big, small}
		chain.spends = nil
		stored := read()
		require.Equal(t, uint64(40_000), stored.CashedSats())
		funding, err := engine.CheckFunding(t.Context(), stored)
		require.NoError(t, err)

		assert.Equal(t, uint64(100_000), funding.OnCheckSats)
		assert.Zero(t, funding.CashedSats)
	})

	for _, tt := range []struct {
		name   string
		spends []ChequeSpend
		cashed uint64
	}{
		{name: "a legacy swept cheque gets its outputs from the chain", spends: []ChequeSpend{{TxID: "legacy", ValueSats: 100_000, SpentBy: "sweep"}}, cashed: 100_000},
		{name: "a legacy swept cheque with no chain history keeps its receipt", cashed: 100_000},
	} {
		t.Run(tt.name, func(t *testing.T) {
			t.Parallel()

			chain := &fakeChain{funded: map[string][]ChequeUTXO{}}
			engine := testChequeEngine(t, chain)
			cheque := newCheque(t, engine, 100_000)
			_, err := engine.db.ExecContext(t.Context(), `
				UPDATE cheques SET actual_amount_sats = 100000, funded_txid = 'legacy', funded_at = CURRENT_TIMESTAMP,
				    swept_txid = 'sweep', swept_at = CURRENT_TIMESTAMP
				WHERE id = ?`, cheque.ID)
			require.NoError(t, err)
			chain.spends = map[string][]ChequeSpend{cheque.Address: tt.spends}
			stored, err := cheques.Get(t.Context(), engine.db, chequeWalletID, cheque.ID)
			require.NoError(t, err)

			funding, err := engine.CheckFunding(t.Context(), stored)
			require.NoError(t, err)

			assert.Equal(t, uint64(100_000), funding.AmountSats)
			assert.Equal(t, tt.cashed, funding.CashedSats)
			assert.Equal(t, []string{"legacy"}, funding.Txids)
			stored, err = cheques.Get(t.Context(), engine.db, chequeWalletID, cheque.ID)
			require.NoError(t, err)
			require.NotNil(t, stored.SweptTxid)
			assert.Equal(t, "sweep", *stored.SweptTxid)
		})
	}

	t.Run("an outside spend of a replaced funding leaves the check", func(t *testing.T) {
		t.Parallel()

		chain := &fakeChain{funded: map[string][]ChequeUTXO{}}
		engine := testChequeEngine(t, chain)
		cheque := newCheque(t, engine, 100_000)
		replaced := ChequeUTXO{TxID: "f6" + strings.Repeat("0", 62), ValueSats: 100_000}
		chain.funded[cheque.Address] = []ChequeUTXO{replaced}
		_, err := engine.CheckFunding(t.Context(), cheque)
		require.NoError(t, err)
		chain.funded[cheque.Address] = nil
		chain.spends = map[string][]ChequeSpend{cheque.Address: {{TxID: replaced.TxID, ValueSats: 100_000, SpentBy: "child"}}}
		stored, err := cheques.Get(t.Context(), engine.db, chequeWalletID, cheque.ID)
		require.NoError(t, err)
		_, err = engine.CheckFunding(t.Context(), stored)
		require.NoError(t, err)

		bump := ChequeUTXO{TxID: "a7" + strings.Repeat("0", 62), ValueSats: 100_000}
		chain.funded[cheque.Address] = []ChequeUTXO{bump}
		chain.spends = nil
		stored, err = cheques.Get(t.Context(), engine.db, chequeWalletID, cheque.ID)
		require.NoError(t, err)
		funding, err := engine.CheckFunding(t.Context(), stored)
		require.NoError(t, err)

		assert.Equal(t, uint64(100_000), funding.AmountSats)
		assert.Zero(t, funding.CashedSats)
		assert.Equal(t, []string{bump.TxID}, funding.Txids)
	})

	t.Run("a first read after a part spend counts the spent output", func(t *testing.T) {
		t.Parallel()

		chain := &fakeChain{funded: map[string][]ChequeUTXO{}}
		engine := testChequeEngine(t, chain)
		cheque := newCheque(t, engine, 100_000)
		chain.funded[cheque.Address] = []ChequeUTXO{{TxID: "d4" + strings.Repeat("0", 62), ValueSats: 60_000}}
		chain.spends = map[string][]ChequeSpend{cheque.Address: {{TxID: "e5" + strings.Repeat("0", 62), ValueSats: 40_000, SpentBy: "outside"}}}

		funding, err := engine.CheckFunding(t.Context(), cheque)
		require.NoError(t, err)

		assert.True(t, funding.Funded)
		assert.Equal(t, uint64(100_000), funding.AmountSats)
		assert.Equal(t, uint64(40_000), funding.CashedSats)
		assert.Equal(t, uint64(60_000), funding.OnCheckSats)
	})

	t.Run("a new payment to a legacy swept cheque keeps the old cash", func(t *testing.T) {
		t.Parallel()

		chain := &fakeChain{funded: map[string][]ChequeUTXO{}}
		engine := testChequeEngine(t, chain)
		cheque := newCheque(t, engine, 100_000)
		_, err := engine.db.ExecContext(t.Context(), `
			UPDATE cheques SET actual_amount_sats = 100000, funded_txid = 'legacy', funded_at = CURRENT_TIMESTAMP,
			    swept_txid = 'sweep', swept_at = CURRENT_TIMESTAMP
			WHERE id = ?`, cheque.ID)
		require.NoError(t, err)
		chain.funded[cheque.Address] = []ChequeUTXO{{TxID: "c3" + strings.Repeat("0", 62), ValueSats: 30_000}}
		chain.spends = map[string][]ChequeSpend{cheque.Address: {{TxID: "legacy", ValueSats: 100_000, SpentBy: "sweep"}}}
		stored, err := cheques.Get(t.Context(), engine.db, chequeWalletID, cheque.ID)
		require.NoError(t, err)

		funding, err := engine.CheckFunding(t.Context(), stored)
		require.NoError(t, err)

		assert.Equal(t, uint64(130_000), funding.AmountSats)
		assert.Equal(t, uint64(100_000), funding.CashedSats)
		assert.Equal(t, uint64(30_000), funding.OnCheckSats)
	})

	sweptCheque := func(t *testing.T) (*fakeChain, *ChequeEngine, *cheques.Cheque, ChequeUTXO) {
		t.Helper()
		chain := &fakeChain{funded: map[string][]ChequeUTXO{}}
		engine := testChequeEngine(t, chain)
		cheque := newCheque(t, engine, 100_000)
		coin := ChequeUTXO{TxID: "a9" + strings.Repeat("0", 62), ValueSats: 100_000, Height: 101}
		chain.funded[cheque.Address] = []ChequeUTXO{coin}
		_, err := engine.CheckFunding(t.Context(), cheque)
		require.NoError(t, err)
		require.NoError(t, cheques.RecordSweep(t.Context(), engine.db, chequeWalletID, cheque.ID, "own", []cheques.FundingOutput{
			{Txid: coin.TxID, ValueSats: coin.ValueSats, BlockHeight: coin.Height},
		}))
		stored, err := cheques.Get(t.Context(), engine.db, chequeWalletID, cheque.ID)
		require.NoError(t, err)
		return chain, engine, stored, coin
	}

	t.Run("an own sweep that the chain lists late stays swept", func(t *testing.T) {
		t.Parallel()

		chain, engine, cheque, _ := sweptCheque(t)

		funding, err := engine.CheckFunding(t.Context(), cheque)
		require.NoError(t, err)

		assert.Zero(t, funding.OnCheckSats)
		assert.Equal(t, uint64(100_000), funding.CashedSats)
		stored, err := cheques.Get(t.Context(), engine.db, chequeWalletID, cheque.ID)
		require.NoError(t, err)
		assert.Equal(t, "own", lo.FromPtr(stored.SweptTxid))
		assert.Equal(t, []string{"own"}, chain.txLookups)
	})

	t.Run("an own sweep that left the chain puts the coin back on the check", func(t *testing.T) {
		t.Parallel()

		chain, engine, cheque, coin := sweptCheque(t)
		chain.gone = map[string]bool{"own": true}

		funding, err := engine.CheckFunding(t.Context(), cheque)
		require.NoError(t, err)

		assert.True(t, funding.Funded)
		assert.Equal(t, uint64(100_000), funding.OnCheckSats)
		assert.Zero(t, funding.CashedSats)
		stored, err := cheques.Get(t.Context(), engine.db, chequeWalletID, cheque.ID)
		require.NoError(t, err)
		assert.Nil(t, stored.SweptTxid)
		assert.Equal(t, []cheques.FundingOutput{{Txid: coin.TxID, ValueSats: 100_000, BlockHeight: 101}}, stored.Outputs)
	})

	t.Run("an own sweep that an outside spend replaced is cashed outside", func(t *testing.T) {
		t.Parallel()

		chain, engine, cheque, coin := sweptCheque(t)
		chain.funded[cheque.Address] = nil
		chain.spends = map[string][]ChequeSpend{cheque.Address: {{TxID: coin.TxID, ValueSats: 100_000, SpentBy: "outside"}}}

		funding, err := engine.CheckFunding(t.Context(), cheque)
		require.NoError(t, err)

		assert.Equal(t, uint64(100_000), funding.CashedSats)
		stored, err := cheques.Get(t.Context(), engine.db, chequeWalletID, cheque.ID)
		require.NoError(t, err)
		assert.Equal(t, sweptExternally, lo.FromPtr(stored.SweptTxid))
		assert.Empty(t, chain.txLookups)
	})

	t.Run("a sweep is confirmed only when a block holds it", func(t *testing.T) {
		t.Parallel()

		chain, engine, cheque, coin := sweptCheque(t)
		assert.False(t, cheque.SweepConfirmed())

		read := func(spentHeight uint32) *cheques.Cheque {
			t.Helper()
			chain.spends = map[string][]ChequeSpend{cheque.Address: {{TxID: coin.TxID, ValueSats: 100_000, SpentBy: "own", SpentHeight: spentHeight}}}
			_, err := engine.CheckFunding(t.Context(), cheque)
			require.NoError(t, err)
			stored, err := cheques.Get(t.Context(), engine.db, chequeWalletID, cheque.ID)
			require.NoError(t, err)
			return stored
		}

		chain.funded[cheque.Address] = nil
		assert.False(t, read(0).SweepConfirmed())

		// A chain source can list the coin for a short time after the block.
		chain.funded[cheque.Address] = []ChequeUTXO{coin}
		stored := read(102)
		assert.True(t, stored.SweepConfirmed())
		assert.Equal(t, "own", lo.FromPtr(stored.SweptTxid))
		assert.Equal(t, []cheques.FundingOutput{{Txid: coin.TxID, ValueSats: 100_000, BlockHeight: 101, SpentTxid: "own", SpentHeight: 102}}, stored.Outputs)
	})

	t.Run("an own sweep that a fork moved stays the own sweep", func(t *testing.T) {
		t.Parallel()

		chain, engine, cheque, coin := sweptCheque(t)
		_, err := engine.db.ExecContext(t.Context(), `INSERT INTO processed_blocks (height, block_hash, txids, block_time)
			VALUES (101, 'h101', json_array(?, 'own'), CURRENT_TIMESTAMP)`, coin.TxID)
		require.NoError(t, err)
		require.NoError(t, ResetChainData(t.Context(), engine.db, 101))
		purged, err := cheques.Get(t.Context(), engine.db, chequeWalletID, cheque.ID)
		require.NoError(t, err)
		assert.Equal(t, "own", lo.FromPtr(purged.SweptTxid))
		assert.False(t, purged.SweepConfirmed(), "the funding check must read the cheque again")

		chain.funded[cheque.Address] = nil
		chain.spends = map[string][]ChequeSpend{cheque.Address: {{TxID: coin.TxID, ValueSats: 100_000, SpentBy: "own", SpentHeight: 102}}}
		funding, err := engine.CheckFunding(t.Context(), purged)
		require.NoError(t, err)

		assert.Equal(t, uint64(100_000), funding.CashedSats)
		stored, err := cheques.Get(t.Context(), engine.db, chequeWalletID, cheque.ID)
		require.NoError(t, err)
		assert.Equal(t, "own", lo.FromPtr(stored.SweptTxid))
		assert.True(t, stored.SweepConfirmed())
	})

	t.Run("an own sweep whose funding a fork removed leaves an unfunded check", func(t *testing.T) {
		t.Parallel()

		chain, engine, cheque, coin := sweptCheque(t)
		_, err := engine.db.ExecContext(t.Context(), `INSERT INTO processed_blocks (height, block_hash, txids, block_time)
			VALUES (101, 'h101', json_array(?, 'own'), CURRENT_TIMESTAMP)`, coin.TxID)
		require.NoError(t, err)
		require.NoError(t, ResetChainData(t.Context(), engine.db, 101))
		purged, err := cheques.Get(t.Context(), engine.db, chequeWalletID, cheque.ID)
		require.NoError(t, err)

		chain.funded[cheque.Address] = nil
		_, err = engine.CheckFunding(t.Context(), purged)
		require.NoError(t, err)

		stored, err := cheques.Get(t.Context(), engine.db, chequeWalletID, cheque.ID)
		require.NoError(t, err)
		assert.Nil(t, stored.SweptTxid)
		assert.Nil(t, stored.ActualAmountSats)
		assert.Empty(t, stored.Outputs)
	})

	t.Run("a failed sweep lookup keeps the stored state", func(t *testing.T) {
		t.Parallel()

		chain, engine, cheque, _ := sweptCheque(t)
		chain.txErr = errors.New("esplora down")

		_, err := engine.CheckFunding(t.Context(), cheque)
		require.ErrorContains(t, err, "esplora down")
		assert.Equal(t, connect.CodeUnavailable, connect.CodeOf(err))
		stored, err := cheques.Get(t.Context(), engine.db, chequeWalletID, cheque.ID)
		require.NoError(t, err)
		assert.Equal(t, "own", lo.FromPtr(stored.SweptTxid))
	})

	t.Run("an empty address of an unfunded cheque stays open", func(t *testing.T) {
		t.Parallel()

		engine := testChequeEngine(t, &fakeChain{funded: map[string][]ChequeUTXO{}})
		cheque := newCheque(t, engine, 100_000)

		_, err := engine.CheckFunding(t.Context(), cheque)
		require.NoError(t, err)

		stored, err := cheques.Get(t.Context(), engine.db, chequeWalletID, cheque.ID)
		require.NoError(t, err)
		assert.Nil(t, stored.SweptTxid)
	})

	t.Run("a failed chain read is unavailable", func(t *testing.T) {
		t.Parallel()

		engine := testChequeEngine(t, &fakeChain{err: errors.New("esplora down")})
		cheque := newCheque(t, engine, 100_000)

		_, err := engine.CheckFunding(t.Context(), cheque)
		require.ErrorContains(t, err, "esplora down")
		assert.Equal(t, connect.CodeUnavailable, connect.CodeOf(err))
	})
}

func TestChequeEngineSweep(t *testing.T) {
	t.Parallel()

	destination := func(t *testing.T) string {
		t.Helper()
		candidates, err := SweepCandidates(newWIF(t, true), &chaincfg.SigNetParams)
		require.NoError(t, err)
		return candidates[0].Address
	}

	t.Run("a cheque key sweeps and marks the cheque", func(t *testing.T) {
		t.Parallel()

		chain := &fakeChain{funded: map[string][]ChequeUTXO{}}
		engine := testChequeEngine(t, chain)
		address, err := engine.DeriveChequeAddress(t.Context(), chequeWalletID, 0)
		require.NoError(t, err)
		id, err := cheques.Create(t.Context(), engine.db, chequeWalletID, 0, 100_000, address)
		require.NoError(t, err)
		chain.funded[address] = testUTXOs()
		wifStr, err := engine.DeriveChequePrivateKey(t.Context(), chequeWalletID, 0)
		require.NoError(t, err)
		wif, err := btcutil.DecodeWIF(wifStr)
		require.NoError(t, err)

		sweep, err := engine.Sweep(t.Context(), wif, destination(t), 0)
		require.NoError(t, err)
		assert.Equal(t, "txid", sweep.Txid)
		assert.Equal(t, uint64(100_000), sweep.AmountSats)
		assert.Equal(t, uint64(1), sweep.FeeSatPerVbyte)

		stored, err := cheques.Get(t.Context(), engine.db, chequeWalletID, id)
		require.NoError(t, err)
		require.NotNil(t, stored.SweptTxid)
		assert.Equal(t, "txid", *stored.SweptTxid)
	})

	t.Run("a funding read during a sweep keeps the own sweep", func(t *testing.T) {
		t.Parallel()

		chain := &sweepRaceChain{paused: make(chan struct{}), release: make(chan struct{}), swept: make(chan struct{})}
		engine := testChequeEngine(t, chain)
		address, err := engine.DeriveChequeAddress(t.Context(), chequeWalletID, 0)
		require.NoError(t, err)
		id, err := cheques.Create(t.Context(), engine.db, chequeWalletID, 0, 100_000, address)
		require.NoError(t, err)
		chain.address, chain.utxos = address, testUTXOs()
		read, err := cheques.Get(t.Context(), engine.db, chequeWalletID, id)
		require.NoError(t, err)
		wifStr, err := engine.DeriveChequePrivateKey(t.Context(), chequeWalletID, 0)
		require.NoError(t, err)
		wif, err := btcutil.DecodeWIF(wifStr)
		require.NoError(t, err)

		readDone := make(chan error, 1)
		go func() {
			_, err := engine.CheckFunding(t.Context(), read)
			readDone <- err
		}()
		<-chain.paused
		sweepDone := make(chan error, 1)
		go func() {
			_, err := engine.Sweep(t.Context(), wif, destination(t), 0)
			sweepDone <- err
		}()
		select {
		case <-chain.swept:
		case <-time.After(time.Second):
		}
		close(chain.release)
		require.NoError(t, <-readDone)
		require.NoError(t, <-sweepDone)

		next, err := cheques.Get(t.Context(), engine.db, chequeWalletID, id)
		require.NoError(t, err)
		_, err = engine.CheckFunding(t.Context(), next)
		require.NoError(t, err)
		stored, err := cheques.Get(t.Context(), engine.db, chequeWalletID, id)
		require.NoError(t, err)
		require.NotNil(t, stored.SweptTxid)
		assert.Equal(t, "txid", *stored.SweptTxid)
		assert.Equal(t, uint64(100_000), stored.CashedSats())
	})

	for _, tt := range []struct {
		name       string
		stored     []cheques.FundingOutput
		spends     []ChequeSpend
		wantOuts   []cheques.FundingOutput
		wantAmount uint64
	}{
		{
			name:       "a sweep after a replaced funding counts only the replacement",
			stored:     []cheques.FundingOutput{{Txid: "aa" + strings.Repeat("1", 62), ValueSats: 100_000}},
			wantOuts:   []cheques.FundingOutput{{Txid: testUTXOs()[0].TxID, ValueSats: 100_000, SpentTxid: "txid"}},
			wantAmount: 100_000,
		},
		{
			name:   "a sweep after an outside spend keeps the outside spend",
			stored: []cheques.FundingOutput{{Txid: "aa" + strings.Repeat("1", 62), ValueSats: 40_000}, {Txid: testUTXOs()[0].TxID, ValueSats: 100_000}},
			spends: []ChequeSpend{{TxID: "aa" + strings.Repeat("1", 62), ValueSats: 40_000, SpentBy: "outside"}},
			wantOuts: []cheques.FundingOutput{
				{Txid: testUTXOs()[0].TxID, ValueSats: 100_000, SpentTxid: "txid"},
				{Txid: "aa" + strings.Repeat("1", 62), ValueSats: 40_000, SpentTxid: "outside"},
			},
			wantAmount: 140_000,
		},
	} {
		t.Run(tt.name, func(t *testing.T) {
			t.Parallel()

			chain := &fakeChain{funded: map[string][]ChequeUTXO{}}
			engine := testChequeEngine(t, chain)
			address, err := engine.DeriveChequeAddress(t.Context(), chequeWalletID, 0)
			require.NoError(t, err)
			id, err := cheques.Create(t.Context(), engine.db, chequeWalletID, 0, 100_000, address)
			require.NoError(t, err)
			require.NoError(t, cheques.UpdateFunding(t.Context(), engine.db, chequeWalletID, id, tt.stored, 100_000))
			chain.funded[address] = testUTXOs()
			chain.spends = map[string][]ChequeSpend{address: tt.spends}
			wifStr, err := engine.DeriveChequePrivateKey(t.Context(), chequeWalletID, 0)
			require.NoError(t, err)
			wif, err := btcutil.DecodeWIF(wifStr)
			require.NoError(t, err)

			_, err = engine.Sweep(t.Context(), wif, destination(t), 0)
			require.NoError(t, err)

			stored, err := cheques.Get(t.Context(), engine.db, chequeWalletID, id)
			require.NoError(t, err)
			assert.Equal(t, tt.wantOuts, stored.Outputs)
			assert.Equal(t, tt.wantAmount, *stored.ActualAmountSats)
			assert.Equal(t, tt.wantAmount, stored.CashedSats())
		})
	}

	for _, tt := range []struct {
		name        string
		destination string
		feeRate     uint64
		utxos       int
		valueSats   int64
		wantErr     string
	}{
		{name: "a bad destination", destination: "not-an-address", feeRate: 1, utxos: 1, valueSats: 100_000_000, wantErr: "decode destination address"},
		{name: "a destination on another network", destination: "bc1qar0srrr7xfkvy5l643lydnw9re59gtzzwf5mdq", feeRate: 1, utxos: 1, valueSats: 100_000_000, wantErr: "destination address is for another network"},
		{name: "a fee rate above the cap", feeRate: 10_001, utxos: 1, valueSats: 100_000_000, wantErr: "fee rate 10001 sat/vB is above the cap"},
		{name: "a fee above the cap", feeRate: 5_000, utxos: 30, valueSats: 100_000_000, wantErr: "is above the cap of 10000000 sats"},
		{name: "funds below the fee", feeRate: 10_000, utxos: 1, valueSats: 1_000, wantErr: "insufficient funds"},
	} {
		t.Run(tt.name+" is an invalid argument", func(t *testing.T) {
			t.Parallel()

			wif := newWIF(t, true)
			candidates, err := SweepCandidates(wif, &chaincfg.SigNetParams)
			require.NoError(t, err)
			utxos := make([]ChequeUTXO, tt.utxos)
			for i := range utxos {
				utxos[i] = ChequeUTXO{TxID: testUTXOs()[0].TxID, Vout: int32(i), ValueSats: tt.valueSats}
			}
			chain := &fakeChain{funded: map[string][]ChequeUTXO{candidates[0].Address: utxos}}
			engine := testChequeEngine(t, chain)
			dest := tt.destination
			if dest == "" {
				dest = destination(t)
			}

			_, err = engine.Sweep(t.Context(), wif, dest, tt.feeRate)
			require.ErrorIs(t, err, ErrInvalidSweep)
			require.ErrorContains(t, err, tt.wantErr)
			assert.Equal(t, connect.CodeInvalidArgument, connect.CodeOf(err))
		})
	}

	t.Run("a broadcast refusal keeps its code", func(t *testing.T) {
		t.Parallel()

		wif := newWIF(t, true)
		candidates, err := SweepCandidates(wif, &chaincfg.SigNetParams)
		require.NoError(t, err)
		chain := &fakeChain{
			funded:       map[string][]ChequeUTXO{candidates[0].Address: testUTXOs()},
			broadcastErr: connect.NewError(connect.CodeFailedPrecondition, "txn-mempool-conflict"),
		}
		engine := testChequeEngine(t, chain)

		_, err = engine.Sweep(t.Context(), wif, destination(t), 1)
		require.ErrorContains(t, err, "txn-mempool-conflict")
		assert.Equal(t, connect.CodeFailedPrecondition, connect.CodeOf(err))
	})

	t.Run("a key with no funds is not found", func(t *testing.T) {
		t.Parallel()

		engine := testChequeEngine(t, &fakeChain{funded: map[string][]ChequeUTXO{}})

		_, err := engine.Sweep(t.Context(), newWIF(t, true), destination(t), 0)
		require.ErrorContains(t, err, "no funds found")
		assert.Equal(t, connect.CodeNotFound, connect.CodeOf(err))
	})
}

// A wallet added after the start scan gets its scan on the first read.
func TestRecoverWalletScansEachWalletOneTime(t *testing.T) {
	chain := &fakeChain{funded: map[string][]ChequeUTXO{}}
	engine := testChequeEngine(t, chain)
	ctx := t.Context()

	address, err := engine.DeriveChequeAddress(ctx, chequeWalletID, 0)
	require.NoError(t, err)
	chain.funded[address] = testUTXOs()

	count, err := engine.RecoverWallet(ctx, chequeWalletID)
	require.NoError(t, err)
	require.Equal(t, 1, count)
	queried := len(chain.queried)

	count, err = engine.RecoverWallet(ctx, chequeWalletID)
	require.NoError(t, err)
	require.Zero(t, count)
	require.Len(t, chain.queried, queried)

	list, err := cheques.List(ctx, engine.db, chequeWalletID)
	require.NoError(t, err)
	require.Len(t, list, 1)
	require.Equal(t, address, list[0].Address)
}

// A failed scan runs again on the next read.
func TestRecoverWalletFindsCoinsOfADeletedCheque(t *testing.T) {
	t.Parallel()

	chain := &fakeChain{funded: map[string][]ChequeUTXO{}}
	engine := testChequeEngine(t, chain)
	ctx := t.Context()
	list := func() []cheques.Cheque {
		stored, err := cheques.List(ctx, engine.db, chequeWalletID)
		require.NoError(t, err)
		return stored
	}

	legacyAddress, err := engine.DeriveChequeAddress(ctx, chequeWalletID, 0)
	require.NoError(t, err)
	legacyID, err := cheques.Create(ctx, engine.db, chequeWalletID, 0, 100_000, legacyAddress)
	require.NoError(t, err)
	deleted, err := engine.CreateCheque(ctx, chequeWalletID, 100_000)
	require.NoError(t, err)
	kept, err := engine.CreateCheque(ctx, chequeWalletID, 100_000)
	require.NoError(t, err)
	_, err = engine.RecoverWallet(ctx, chequeWalletID)
	require.NoError(t, err)
	require.NoError(t, cheques.Delete(ctx, engine.db, chequeWalletID, legacyID))
	require.NoError(t, cheques.Delete(ctx, engine.db, chequeWalletID, deleted.ID))

	chain.queried = nil
	count, err := engine.RecoverWallet(ctx, chequeWalletID)
	require.NoError(t, err)
	assert.Zero(t, count)
	assert.Equal(t, []string{legacyAddress, deleted.Address}, chain.queried)
	assert.Len(t, list(), 1)

	chain.funded[legacyAddress] = testUTXOs()
	chain.funded[deleted.Address] = testUTXOs()
	count, err = engine.RecoverWallet(ctx, chequeWalletID)
	require.NoError(t, err)
	assert.Equal(t, 2, count)
	assert.ElementsMatch(t, []string{legacyAddress, deleted.Address, kept.Address},
		lo.Map(list(), func(c cheques.Cheque, _ int) string { return c.Address }))

	for _, c := range list() {
		if c.ID == kept.ID {
			continue
		}
		assert.True(t, c.IsFunded())
		key, err := engine.ChequePrivateKey(ctx, &c)
		require.NoError(t, err)
		wif, err := btcutil.DecodeWIF(key)
		require.NoError(t, err)
		candidates, err := SweepCandidates(wif, &chaincfg.SigNetParams)
		require.NoError(t, err)
		assert.Equal(t, c.Address, candidates[0].Address)
	}
}

func TestRecoverWalletScansAgainAfterAFailure(t *testing.T) {
	chain := &fakeChain{funded: map[string][]ChequeUTXO{}, failures: 1}
	engine := testChequeEngine(t, chain)
	ctx := t.Context()

	address, err := engine.DeriveChequeAddress(ctx, chequeWalletID, 0)
	require.NoError(t, err)
	chain.funded[address] = testUTXOs()

	_, err = engine.RecoverWallet(ctx, chequeWalletID)
	require.ErrorContains(t, err, "connection refused")

	count, err := engine.RecoverWallet(ctx, chequeWalletID)
	require.NoError(t, err)
	require.Equal(t, 1, count)
}

// A wallet restored from the seed of a removed wallet owns the checks of that seed.
func TestRecoverWalletAdoptsTheChecksOfARemovedWallet(t *testing.T) {
	chain := &fakeChain{funded: map[string][]ChequeUTXO{}}
	engine := testChequeEngine(t, chain)
	ctx := t.Context()

	funded, err := engine.CreateCheque(ctx, chequeWalletID, 1000)
	require.NoError(t, err)
	unfunded, err := engine.CreateCheque(ctx, chequeWalletID, 2000)
	require.NoError(t, err)
	legacy, err := engine.DeriveChequeAddress(ctx, chequeWalletID, 4)
	require.NoError(t, err)
	_, err = cheques.Create(ctx, engine.db, "removed-wallet", 4, 3000, legacy)
	require.NoError(t, err)
	_, err = engine.db.ExecContext(ctx, `UPDATE cheques SET wallet_id = 'removed-wallet'`)
	require.NoError(t, err)
	chain.funded[funded.Address] = testUTXOs()
	chain.funded[legacy] = testUTXOs()

	count, err := engine.RecoverWallet(ctx, chequeWalletID)
	require.NoError(t, err)
	require.Equal(t, 2, count)

	list, err := cheques.List(ctx, engine.db, chequeWalletID)
	require.NoError(t, err)
	require.ElementsMatch(t, []string{funded.Address, unfunded.Address, legacy},
		lo.Map(list, func(c cheques.Cheque, _ int) string { return c.Address }))
	for _, c := range list {
		if c.Address != unfunded.Address {
			require.Equal(t, []string{testUTXOs()[0].TxID}, c.FundedTxids)
		}
	}
	next, err := cheques.GetNextIndex(ctx, engine.db, chequeWalletID)
	require.NoError(t, err)
	require.Equal(t, uint32(5), next)
}

// sweepRaceChain holds the cheque address. Its first UTXO read waits for
// release and then answers with the coins from before the wait. A broadcast
// spends the coins.
type sweepRaceChain struct {
	mu      sync.Mutex
	address string
	utxos   []ChequeUTXO
	spends  []ChequeSpend
	reads   int
	paused  chan struct{}
	release chan struct{}
	swept   chan struct{}
}

func (c *sweepRaceChain) AddressUnspent(_ context.Context, address string) ([]ChequeUTXO, error) {
	c.mu.Lock()
	if address != c.address {
		c.mu.Unlock()
		return nil, nil
	}
	c.reads++
	first, utxos := c.reads == 1, c.utxos
	c.mu.Unlock()
	if first {
		close(c.paused)
		<-c.release
	}
	return utxos, nil
}

func (c *sweepRaceChain) AddressSpends(_ context.Context, address string) ([]ChequeSpend, error) {
	c.mu.Lock()
	defer c.mu.Unlock()
	if address != c.address {
		return nil, nil
	}
	return c.spends, nil
}

func (c *sweepRaceChain) HasTransaction(context.Context, string) (bool, error) { return true, nil }

func (c *sweepRaceChain) FeeRateSatPerVByte(context.Context, int32) (float64, error) { return 1, nil }

func (c *sweepRaceChain) Broadcast(context.Context, string) (string, error) {
	c.mu.Lock()
	defer c.mu.Unlock()
	c.spends = lo.Map(c.utxos, func(u ChequeUTXO, _ int) ChequeSpend {
		return ChequeSpend{TxID: u.TxID, Vout: u.Vout, ValueSats: u.ValueSats, SpentBy: "txid"}
	})
	c.utxos = nil
	close(c.swept)
	return "txid", nil
}
