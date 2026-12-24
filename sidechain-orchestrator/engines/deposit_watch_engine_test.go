package engines

import (
	"context"
	"errors"
	"sync/atomic"
	"testing"
	"time"

	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/wallet"
	"github.com/rs/zerolog"
	"github.com/stretchr/testify/require"
)

type watchStore struct {
	deposits []wallet.SidechainDeposit
	dropped  []string
	cleared  []string
}

func (s *watchStore) SidechainDeposits(context.Context, uint32, string) ([]wallet.SidechainDeposit, error) {
	return s.deposits, nil
}

func (s *watchStore) MarkSidechainDepositDropped(_ context.Context, txid string) error {
	s.dropped = append(s.dropped, txid)
	return nil
}

func (s *watchStore) ClearSidechainDepositDrop(_ context.Context, txid string) error {
	s.cleared = append(s.cleared, txid)
	return nil
}

type watchChain struct {
	txErr  error
	tipErr error
}

func (c watchChain) GetRawTransaction(context.Context, string) (*wallet.RawTransaction, error) {
	if c.txErr != nil {
		return nil, c.txErr
	}
	return &wallet.RawTransaction{}, nil
}
func (c watchChain) Broadcast(context.Context, string) (string, error) { return "", nil }
func (c watchChain) TipHeight(context.Context) (int, error)            { return 0, c.tipErr }
func (c watchChain) SpenderOf(context.Context, string, int) (string, bool, error) {
	return "", false, wallet.ErrSpenderUnknown
}

type watchChains struct {
	chain   wallet.ChainSource
	backend wallet.Backend
}

func (c watchChains) ChainForWallet(string) wallet.ChainSource { return c.chain }
func (c watchChains) Backend() wallet.Backend                  { return c.backend }

// walletBackend answers only GetWalletTransaction; the watch uses nothing else.
type walletBackend struct {
	wallet.Backend
	tx  *wallet.WalletTx
	err error
}

func (b walletBackend) GetWalletTransaction(context.Context, string, string) (*wallet.WalletTx, error) {
	return b.tx, b.err
}

func watchEngine(store *watchStore, chain wallet.ChainSource) *DepositWatchEngine {
	// The wallet cannot answer, so every case here falls through to the chain.
	backend := walletBackend{err: errors.New("no wallet backend")}
	return NewDepositWatchEngine(zerolog.Nop(), store, watchChains{chain: chain, backend: backend},
		func() []uint32 { return []uint32{2} })
}

// walletWatchEngine wires a wallet that answers about its own transaction, and
// a chain that holds the deposit.
func walletWatchEngine(store *watchStore, tx *wallet.WalletTx) *DepositWatchEngine {
	return NewDepositWatchEngine(zerolog.Nop(), store,
		watchChains{chain: watchChain{}, backend: walletBackend{tx: tx}},
		func() []uint32 { return []uint32{2} })
}

// walletAndChainEngine wires both answers, so the zero-confirmation case can
// fall through to a chain that lost the transaction.
func walletAndChainEngine(store *watchStore, tx *wallet.WalletTx, chain wallet.ChainSource) *DepositWatchEngine {
	return NewDepositWatchEngine(zerolog.Nop(), store,
		watchChains{chain: chain, backend: walletBackend{tx: tx}},
		func() []uint32 { return []uint32{2} })
}

func openDeposit() wallet.SidechainDeposit {
	return wallet.SidechainDeposit{Txid: "dep1", WalletID: "w1", Slot: 2, AmountSats: 1000}
}

// The chain source is up and holds no copy, so the deposit can never confirm.
func TestDepositWatchStampsADepositTheNetworkLost(t *testing.T) {
	store := &watchStore{deposits: []wallet.SidechainDeposit{openDeposit()}}
	engine := watchEngine(store, watchChain{txErr: wallet.ErrTxNotFound})

	engine.tick(context.Background())
	require.Empty(t, store.dropped, "one answer is not proof")

	engine.tick(context.Background())
	require.Equal(t, []string{"dep1"}, store.dropped)
}

// Only "no such transaction" proves a deposit is gone. A rate limit or a
// timeout must not stamp a live deposit and ask for the money again.
func TestDepositWatchLeavesADepositAloneWhenTheSourceIsDown(t *testing.T) {
	store := &watchStore{deposits: []wallet.SidechainDeposit{openDeposit()}}
	chain := watchChain{txErr: errors.New("connection refused")}
	watchEngine(store, chain).tick(context.Background())

	require.Empty(t, store.dropped)
}

// An Esplora rate limit is the exact shape that used to stamp a live deposit.
func TestDepositWatchLeavesADepositAloneOnARateLimit(t *testing.T) {
	store := &watchStore{deposits: []wallet.SidechainDeposit{openDeposit()}}
	watchEngine(store, watchChain{txErr: errors.New("esplora GET /tx: 429 Too Many Requests")}).tick(context.Background())

	require.Empty(t, store.dropped)
}

// A credited deposit whose chain was wiped or reorged away never confirms
// again, so it must not read as pending for ever.
func TestDepositWatchStampsACreditedDepositTheChainLost(t *testing.T) {
	credited := openDeposit()
	credited.CreditedAt = time.Now()
	store := &watchStore{deposits: []wallet.SidechainDeposit{credited}}
	engine := watchEngine(store, watchChain{txErr: wallet.ErrTxNotFound})

	engine.tick(context.Background())
	require.Empty(t, store.dropped, "one answer is not proof")

	engine.tick(context.Background())
	require.Equal(t, []string{"dep1"}, store.dropped)
}

// A credited deposit the wallet still holds confirmed is finished, not dropped.
func TestDepositWatchLeavesALiveCreditedDepositAlone(t *testing.T) {
	credited := openDeposit()
	credited.CreditedAt = time.Now()
	store := &watchStore{deposits: []wallet.SidechainDeposit{credited}}
	engine := walletWatchEngine(store, &wallet.WalletTx{Confirmations: 3})
	engine.tick(context.Background())
	engine.tick(context.Background())

	require.Empty(t, store.dropped)
	require.Empty(t, store.cleared)
}

// A rate limit proves nothing about a credited deposit either.
func TestDepositWatchLeavesACreditedDepositAloneOnARateLimit(t *testing.T) {
	credited := openDeposit()
	credited.CreditedAt = time.Now()
	store := &watchStore{deposits: []wallet.SidechainDeposit{credited}}
	engine := watchEngine(store, watchChain{txErr: errors.New("esplora GET /tx: 429 Too Many Requests")})
	for i := 0; i < depositCreditedSweepPasses+1; i++ {
		engine.tick(context.Background())
	}

	require.Empty(t, store.dropped)
}

// A credited deposit is read on the first pass and then once a sweep, not
// every minute: each read costs the chain source a request.
func TestDepositWatchReadsCreditedDepositsOnlyOnASweep(t *testing.T) {
	credited := openDeposit()
	credited.CreditedAt = time.Now()
	store := &watchStore{deposits: []wallet.SidechainDeposit{credited}}
	chain := &readCountingChain{}
	engine := watchEngine(store, chain)

	for i := 0; i < depositCreditedSweepPasses; i++ {
		engine.tick(context.Background())
	}
	require.Equal(t, int32(1), chain.reads.Load())

	engine.tick(context.Background())
	require.Equal(t, int32(2), chain.reads.Load())
}

// A sweep that cannot read a credited deposit, say while Core starts and has
// no cookie yet, reads it again on the next pass rather than ten passes later.
func TestDepositWatchRereadsACreditedDepositTheSweepCouldNotRead(t *testing.T) {
	credited := openDeposit()
	credited.CreditedAt = time.Now()
	store := &watchStore{deposits: []wallet.SidechainDeposit{credited}}
	chain := &readCountingChain{err: errors.New("no core credentials")}
	engine := watchEngine(store, chain)

	engine.tick(context.Background())
	chain.err = wallet.ErrTxNotFound
	engine.tick(context.Background())
	engine.tick(context.Background())

	require.Equal(t, []string{"dep1"}, store.dropped)
	require.Equal(t, int32(3), chain.reads.Load())
}

// A network reset sweeps the credited deposits at once: it is the moment a
// wiped chain strands them.
func TestDepositWatchSweepsCreditedDepositsAfterANetworkReset(t *testing.T) {
	credited := openDeposit()
	credited.CreditedAt = time.Now()
	store := &watchStore{deposits: []wallet.SidechainDeposit{credited}}
	chain := &readCountingChain{}
	engine := watchEngine(store, chain)

	ctx, cancel := context.WithCancel(context.Background())
	done := make(chan struct{})
	go func() {
		defer close(done)
		_ = engine.Run(ctx)
	}()
	require.Eventually(t, func() bool { return chain.reads.Load() == 1 }, time.Second, time.Millisecond)

	engine.ResetForNetwork("regtest")
	require.Eventually(t, func() bool { return chain.reads.Load() == 2 }, time.Second, time.Millisecond)
	cancel()
	<-done
}

// A stamped credited deposit goes back to the sweep rather than costing the
// chain source a read every minute.
func TestDepositWatchReadsAStampedCreditedDepositOnlyOnASweep(t *testing.T) {
	credited := openDeposit()
	credited.CreditedAt = time.Now()
	store := &watchStore{deposits: []wallet.SidechainDeposit{credited}}
	chain := &readCountingChain{err: wallet.ErrTxNotFound}
	engine := watchEngine(store, chain)

	for i := 0; i < depositCreditedSweepPasses; i++ {
		engine.tick(context.Background())
	}
	require.Equal(t, []string{"dep1"}, store.dropped)
	require.Equal(t, int32(2), chain.reads.Load(), "the sweep, then the pass that confirms it")

	engine.tick(context.Background())
	require.Equal(t, int32(3), chain.reads.Load())
}

// A credited deposit stamped by mistake loses the stamp on the next sweep once
// the chain holds it again.
func TestDepositWatchLiftsTheStampOfACreditedDepositThatReturns(t *testing.T) {
	back := openDeposit()
	back.CreditedAt = time.Now()
	back.DroppedAt = time.Now()
	store := &watchStore{deposits: []wallet.SidechainDeposit{back}}
	watchEngine(store, watchChain{}).tick(context.Background())

	require.Equal(t, []string{"dep1"}, store.cleared)
	require.Empty(t, store.dropped)
}

// readCountingChain answers every read with err, holding the transaction when
// err is nil, and counts the reads.
type readCountingChain struct {
	reads atomic.Int32
	err   error
}

func (c *readCountingChain) GetRawTransaction(context.Context, string) (*wallet.RawTransaction, error) {
	c.reads.Add(1)
	if c.err != nil {
		return nil, c.err
	}
	return &wallet.RawTransaction{}, nil
}
func (c *readCountingChain) Broadcast(context.Context, string) (string, error) { return "", nil }
func (c *readCountingChain) TipHeight(context.Context) (int, error)            { return 0, nil }
func (c *readCountingChain) SpenderOf(context.Context, string, int) (string, bool, error) {
	return "", false, wallet.ErrSpenderUnknown
}

// A deposit that turns up again must lose the stamp, or a brief wrong answer
// buries it for good.
func TestDepositWatchLiftsTheStampWhenTheDepositReturns(t *testing.T) {
	back := openDeposit()
	back.DroppedAt = time.Now()
	store := &watchStore{deposits: []wallet.SidechainDeposit{back}}
	watchEngine(store, watchChain{}).tick(context.Background())

	require.Equal(t, []string{"dep1"}, store.cleared)
	require.Empty(t, store.dropped)
}

// One stamp per deposit: the engine runs every minute and must not report the
// same loss again.
func TestDepositWatchStampsADroppedDepositOnlyOnce(t *testing.T) {
	already := openDeposit()
	already.DroppedAt = time.Now()
	store := &watchStore{deposits: []wallet.SidechainDeposit{already}}
	engine := watchEngine(store, watchChain{txErr: wallet.ErrTxNotFound})
	engine.tick(context.Background())
	engine.tick(context.Background())

	require.Empty(t, store.dropped)
	require.Empty(t, store.cleared)
}

// A live deposit stays untouched.
func TestDepositWatchLeavesALiveDepositAlone(t *testing.T) {
	store := &watchStore{deposits: []wallet.SidechainDeposit{openDeposit()}}
	watchEngine(store, watchChain{}).tick(context.Background())

	require.Empty(t, store.dropped)
	require.Empty(t, store.cleared)
}

// One Esplora host in a list can answer 404 while another still holds the
// transaction. A deposit that turns up on the next pass must clear the count,
// so a later single wrong answer cannot stamp it either.
func TestDepositWatchNeedsAgreeingPasses(t *testing.T) {
	store := &watchStore{deposits: []wallet.SidechainDeposit{openDeposit()}}
	chain := &flakyChain{}
	engine := watchEngine(store, chain)

	chain.missing = true
	engine.tick(context.Background())
	chain.missing = false
	engine.tick(context.Background())
	chain.missing = true
	engine.tick(context.Background())

	require.Empty(t, store.dropped, "the count must restart when the deposit turns up")
}

// flakyChain reports the deposit gone or present on demand.
type flakyChain struct{ missing bool }

func (c *flakyChain) GetRawTransaction(context.Context, string) (*wallet.RawTransaction, error) {
	if c.missing {
		return nil, wallet.ErrTxNotFound
	}
	return &wallet.RawTransaction{}, nil
}
func (c *flakyChain) Broadcast(context.Context, string) (string, error) { return "", nil }
func (c *flakyChain) TipHeight(context.Context) (int, error)            { return 0, nil }
func (c *flakyChain) SpenderOf(context.Context, string, int) (string, bool, error) {
	return "", false, wallet.ErrSpenderUnknown
}

// Core without a synced txindex cannot read an arbitrary transaction, but the
// wallet that made the deposit always knows its own and reports a conflicted
// one directly.
func TestDepositWatchStampsAConflictedWalletTransaction(t *testing.T) {
	store := &watchStore{deposits: []wallet.SidechainDeposit{openDeposit()}}
	engine := walletWatchEngine(store, &wallet.WalletTx{Confirmations: -1})

	// One pass is proof here: the wallet that made the deposit says the chain
	// took a transaction that conflicts with it.
	engine.tick(context.Background())

	require.Equal(t, []string{"dep1"}, store.dropped)
}

func TestDepositWatchStampsADepositAMempoolCancelReplaced(t *testing.T) {
	store := &watchStore{deposits: []wallet.SidechainDeposit{openDeposit()}}
	engine := walletWatchEngine(store, &wallet.WalletTx{Confirmations: 0, MempoolConflicts: []string{"cancel1"}})

	engine.tick(context.Background())

	require.Equal(t, []string{"dep1"}, store.dropped)
}

func TestDepositWatchRevivesADepositWhoseReplacementLeftTheMempool(t *testing.T) {
	dropped := openDeposit()
	dropped.DroppedAt = time.Unix(1, 0)
	store := &watchStore{deposits: []wallet.SidechainDeposit{dropped}}
	engine := walletWatchEngine(store, &wallet.WalletTx{Confirmations: 0, WalletConflicts: []string{"cancel1"}})

	engine.tick(context.Background())

	require.Empty(t, store.dropped)
	require.Equal(t, []string{"dep1"}, store.cleared)
}

// A confirmed deposit is on its way, whatever else says otherwise.
func TestDepositWatchLeavesAConfirmedWalletDepositAlone(t *testing.T) {
	store := &watchStore{deposits: []wallet.SidechainDeposit{openDeposit()}}
	engine := walletWatchEngine(store, &wallet.WalletTx{Confirmations: 3})

	engine.tick(context.Background())
	engine.tick(context.Background())

	require.Empty(t, store.dropped)
}

// The chain lost the transaction, but the wallet still holds it unconfirmed and
// rebroadcasts it. A stamp here tells the user to deposit again, and a second
// first deposit builds a rival treasury root that can never take the slot.
func TestDepositWatchKeepsADepositTheWalletStillRebroadcasts(t *testing.T) {
	store := &watchStore{deposits: []wallet.SidechainDeposit{openDeposit()}}
	engine := walletAndChainEngine(store,
		&wallet.WalletTx{Confirmations: 0},
		watchChain{txErr: wallet.ErrTxNotFound})

	engine.tick(context.Background())
	engine.tick(context.Background())

	require.Empty(t, store.dropped)
}

// A wallet that lost the transaction cannot vouch for it, so the chain decides
// and two agreeing passes stamp it.
func TestDepositWatchStampsWhenTheWalletLostTheTransactionToo(t *testing.T) {
	store := &watchStore{deposits: []wallet.SidechainDeposit{openDeposit()}}
	engine := NewDepositWatchEngine(zerolog.Nop(), store,
		watchChains{
			chain:   watchChain{txErr: wallet.ErrTxNotFound},
			backend: walletBackend{err: errors.New("Invalid or non-wallet transaction id")},
		},
		func() []uint32 { return []uint32{2} })

	engine.tick(context.Background())
	engine.tick(context.Background())

	require.Equal(t, []string{"dep1"}, store.dropped)
}

// The same zero row, but the chain still holds it, so it stays pending.
func TestDepositWatchKeepsAZeroConfirmationDepositTheChainHolds(t *testing.T) {
	store := &watchStore{deposits: []wallet.SidechainDeposit{openDeposit()}}
	engine := walletAndChainEngine(store, &wallet.WalletTx{Confirmations: 0}, watchChain{})

	engine.tick(context.Background())
	engine.tick(context.Background())

	require.Empty(t, store.dropped)
}
