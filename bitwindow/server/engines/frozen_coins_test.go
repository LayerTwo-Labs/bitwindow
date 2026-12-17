package engines_test

import (
	"context"
	"errors"
	"fmt"
	"slices"
	"testing"
	"time"

	"github.com/btcsuite/btcd/chaincfg"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
	"go.uber.org/mock/gomock"
	"google.golang.org/protobuf/types/known/emptypb"

	"github.com/LayerTwo-Labs/sidesail/bitwindow/server/engines"
	"github.com/LayerTwo-Labs/sidesail/bitwindow/server/tests/mocks"
	orchpb "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/walletmanager/v1"
)

func engineWithClient(t *testing.T, client *mocks.MockWalletManagerServiceClient, frozenCoins engines.FrozenCoinsFunc) *engines.WalletEngine {
	t.Helper()
	return engines.NewWalletEngine(nil, client, &chaincfg.RegressionNetParams, frozenCoins)
}

// A send this server makes must never take a coin the user froze, so it hands
// the orchestrator the whole frozen set first.
func TestSendHandsOverTheFrozenCoins(t *testing.T) {
	client := mocks.NewMockWalletManagerServiceClient(gomock.NewController(t))
	engine := engineWithClient(t, client, func(context.Context) ([]string, error) {
		return []string{"aa:0", "bb:12"}, nil
	})

	var sent *orchpb.SetFrozenCoinsRequest
	client.EXPECT().
		SetFrozenCoins(gomock.Any(), gomock.Any()).
		Times(1).
		DoAndReturn(func(_ context.Context, req *orchpb.SetFrozenCoinsRequest) (*emptypb.Empty, error) {
			sent = req
			return nil, nil
		})
	client.EXPECT().
		SendTransaction(gomock.Any(), gomock.Any()).
		Times(1).
		Return(&orchpb.SendTransactionResponse{Txid: "txid"}, nil)

	txid, err := engine.SendTransaction(t.Context(), &orchpb.SendTransactionRequest{
		WalletId:    "wallet-1",
		OpReturnHex: "beef",
	})
	require.NoError(t, err)
	assert.Equal(t, "txid", txid)

	require.NotNil(t, sent)
	require.Len(t, sent.Outpoints, 2)
	assert.Equal(t, "aa", sent.Outpoints[0].Txid)
	assert.Equal(t, int32(0), sent.Outpoints[0].Vout)
	assert.Equal(t, "bb", sent.Outpoints[1].Txid)
	assert.Equal(t, int32(12), sent.Outpoints[1].Vout)
}

// A frozen set this server cannot read leaves it blind to the coins the user
// protects, so the send stops instead.
func TestSendStopsWhenTheFrozenSetFails(t *testing.T) {
	client := mocks.NewMockWalletManagerServiceClient(gomock.NewController(t))
	engine := engineWithClient(t, client, func(context.Context) ([]string, error) {
		return nil, errors.New("the database is closed")
	})

	_, err := engine.SendTransaction(t.Context(), &orchpb.SendTransactionRequest{WalletId: "wallet-1"})
	require.ErrorContains(t, err, "read the frozen coins")
}

func TestSendStopsOnAnOutpointItCannotRead(t *testing.T) {
	client := mocks.NewMockWalletManagerServiceClient(gomock.NewController(t))
	engine := engineWithClient(t, client, func(context.Context) ([]string, error) {
		return []string{"no-vout-here"}, nil
	})

	_, err := engine.SendTransaction(t.Context(), &orchpb.SendTransactionRequest{WalletId: "wallet-1"})
	require.ErrorContains(t, err, "is not a txid:vout")
}

// A drivechaind restart drops the set it holds, and nothing here sees that
// restart. The engine hands the set over again while it runs.
func TestKeepFrozenCoinsHandsTheSetOverAgain(t *testing.T) {
	client := mocks.NewMockWalletManagerServiceClient(gomock.NewController(t))
	engine := engineWithClient(t, client, func(context.Context) ([]string, error) {
		return []string{"aa:0"}, nil
	})

	pushes := make(chan struct{}, 4)
	client.EXPECT().
		SetFrozenCoins(gomock.Any(), gomock.Any()).
		AnyTimes().
		DoAndReturn(func(context.Context, *orchpb.SetFrozenCoinsRequest) (*emptypb.Empty, error) {
			pushes <- struct{}{}
			return nil, nil
		})

	ctx, cancel := context.WithCancel(t.Context())
	defer cancel()
	go engine.KeepFrozenCoins(ctx)

	select {
	case <-pushes:
	case <-time.After(5 * time.Second):
		t.Fatal("the engine handed over no frozen set")
	}
}

// A deposit funds the treasury from the wallet, so it hands the frozen set
// over the same way a send does.
func TestDepositHandsOverTheFrozenCoins(t *testing.T) {
	client := mocks.NewMockWalletManagerServiceClient(gomock.NewController(t))
	engine := engineWithClient(t, client, func(context.Context) ([]string, error) {
		return []string{"aa:0"}, nil
	})

	client.EXPECT().
		SetFrozenCoins(gomock.Any(), gomock.Any()).
		Times(1).
		Return(&emptypb.Empty{}, nil)
	client.EXPECT().
		CreateDeposit(gomock.Any(), gomock.Any()).
		Times(1).
		Return(&orchpb.CreateDepositResponse{Txid: "deposit-txid"}, nil)

	txid, err := engine.CreateDeposit(t.Context(), &orchpb.CreateDepositRequest{WalletId: "wallet-1"})
	require.NoError(t, err)
	assert.Equal(t, "deposit-txid", txid)
}

// A bump reaches for another coin when the change cannot pay the raise, so it
// hands the frozen set over first.
func TestBumpFeeHandsOverTheFrozenCoins(t *testing.T) {
	client := mocks.NewMockWalletManagerServiceClient(gomock.NewController(t))
	engine := engineWithClient(t, client, func(context.Context) ([]string, error) {
		return []string{"aa:0"}, nil
	})

	client.EXPECT().
		SetFrozenCoins(gomock.Any(), gomock.Any()).
		Times(1).
		Return(&emptypb.Empty{}, nil)
	client.EXPECT().
		BumpFee(gomock.Any(), gomock.Any()).
		Times(1).
		Return(&orchpb.BumpFeeResponse{NewTxid: "bumped"}, nil)

	resp, err := engine.BumpFee(t.Context(), &orchpb.BumpFeeRequest{Txid: "old"})
	require.NoError(t, err)
	assert.Equal(t, "bumped", resp.NewTxid)
}

// The orchestrator spends a required input through its freeze, so the engine
// refuses a frozen one before any orchestrator call.
func TestSendRefusesAFrozenRequiredInput(t *testing.T) {
	client := mocks.NewMockWalletManagerServiceClient(gomock.NewController(t))
	engine := engineWithClient(t, client, func(context.Context) ([]string, error) {
		return []string{"TIP:00"}, nil
	})
	client.EXPECT().SetFrozenCoins(gomock.Any(), gomock.Any()).Times(0)
	client.EXPECT().SendTransaction(gomock.Any(), gomock.Any()).Times(0)

	_, err := engine.SendTransaction(t.Context(), &orchpb.SendTransactionRequest{
		WalletId:       "wallet-1",
		RequiredInputs: []*orchpb.UnspentOutput{{Txid: "tip", Vout: 0}},
	})
	require.ErrorIs(t, err, engines.ErrFrozenInput)
}

// A send must never take a coin of a saved transaction, so every hand-over
// carries those coins too.
func TestPushHandsOverTheCoinsOfSavedTransactions(t *testing.T) {
	client := mocks.NewMockWalletManagerServiceClient(gomock.NewController(t))
	engine := engineWithClient(t, client, func(context.Context) ([]string, error) { return nil, nil })
	engine.SetDraftCoins(func(context.Context) ([]string, error) { return []string{"cc:3"}, nil })

	client.EXPECT().SetFrozenCoins(gomock.Any(), gomock.Any()).Times(1).Return(&emptypb.Empty{}, nil)
	var sent *orchpb.SetDraftCoinsRequest
	client.EXPECT().
		SetDraftCoins(gomock.Any(), gomock.Any()).
		Times(1).
		DoAndReturn(func(_ context.Context, req *orchpb.SetDraftCoinsRequest) (*emptypb.Empty, error) {
			sent = req
			return &emptypb.Empty{}, nil
		})

	require.NoError(t, engine.PushFrozenCoins(t.Context()))
	require.NotNil(t, sent)
	require.Len(t, sent.Outpoints, 1)
	assert.Equal(t, "cc", sent.Outpoints[0].Txid)
	assert.Equal(t, int32(3), sent.Outpoints[0].Vout)
}

func TestPushFailsWhenTheSavedTransactionsCannotBeRead(t *testing.T) {
	client := mocks.NewMockWalletManagerServiceClient(gomock.NewController(t))
	engine := engineWithClient(t, client, func(context.Context) ([]string, error) { return nil, nil })
	engine.SetDraftCoins(func(context.Context) ([]string, error) { return nil, errors.New("the database is closed") })
	client.EXPECT().SetFrozenCoins(gomock.Any(), gomock.Any()).Times(1).Return(&emptypb.Empty{}, nil)

	require.ErrorContains(t, engine.PushFrozenCoins(t.Context()), "read the coins of saved transactions")
}

// fakeFrozenSides holds the frozen set of the database and of drivechaind.
type fakeFrozenSides struct {
	local  map[string]bool
	remote map[string]bool
}

func (f *fakeFrozenSides) wire(t *testing.T, client *mocks.MockWalletManagerServiceClient) *engines.WalletEngine {
	t.Helper()
	engine := engineWithClient(t, client, func(context.Context) ([]string, error) {
		return sortedKeys(f.local), nil
	})
	engine.SetSaveFrozenCoins(func(_ context.Context, freeze, thaw []string) error {
		for _, o := range freeze {
			f.local[o] = true
		}
		for _, o := range thaw {
			delete(f.local, o)
		}
		return nil
	})
	client.EXPECT().ListFrozenCoins(gomock.Any(), gomock.Any()).AnyTimes().
		DoAndReturn(func(context.Context, *orchpb.ListFrozenCoinsRequest) (*orchpb.ListFrozenCoinsResponse, error) {
			resp := &orchpb.ListFrozenCoinsResponse{}
			for _, o := range sortedKeys(f.remote) {
				txid, vout, _ := engines.SplitOutpoint(o)
				resp.Frozen = append(resp.Frozen, &orchpb.FrozenOutpoint{Txid: txid, Vout: int32(vout)})
			}
			return resp, nil
		})
	client.EXPECT().SetFrozenCoins(gomock.Any(), gomock.Any()).AnyTimes().
		DoAndReturn(func(_ context.Context, req *orchpb.SetFrozenCoinsRequest) (*emptypb.Empty, error) {
			f.remote = map[string]bool{}
			for _, o := range req.Outpoints {
				f.remote[fmt.Sprintf("%s:%d", o.Txid, o.Vout)] = true
			}
			return &emptypb.Empty{}, nil
		})
	return engine
}

func sortedKeys(set map[string]bool) []string {
	keys := make([]string, 0, len(set))
	for k := range set {
		keys = append(keys, k)
	}
	slices.Sort(keys)
	return keys
}

// The browser freezes coins in drivechaind and BitWindow freezes them in its
// database. Each sync applies the changes of both sides to both sides.
func TestPushMergesTheFrozenCoinsOfBothSides(t *testing.T) {
	client := mocks.NewMockWalletManagerServiceClient(gomock.NewController(t))
	sides := &fakeFrozenSides{local: map[string]bool{"aa:0": true, "bb:1": true}, remote: map[string]bool{}}
	engine := sides.wire(t, client)

	require.NoError(t, engine.PushFrozenCoins(t.Context()))
	assert.Equal(t, []string{"aa:0", "bb:1"}, sortedKeys(sides.remote), "a drivechaind with no saved set gets every local freeze")

	delete(sides.remote, "bb:1")
	sides.remote["cc:2"] = true
	require.NoError(t, engine.PushFrozenCoins(t.Context()))
	assert.Equal(t, []string{"aa:0", "cc:2"}, sortedKeys(sides.local))
	assert.Equal(t, []string{"aa:0", "cc:2"}, sortedKeys(sides.remote))

	delete(sides.local, "aa:0")
	require.NoError(t, engine.PushFrozenCoins(t.Context()))
	assert.Equal(t, []string{"cc:2"}, sortedKeys(sides.local))
	assert.Equal(t, []string{"cc:2"}, sortedKeys(sides.remote))
}

// Each sync writes the result to the database, so after a restart a
// difference is a change that drivechaind got while this server was down.
func TestPushAfterARestartTakesTheChangesOfDrivechaind(t *testing.T) {
	client := mocks.NewMockWalletManagerServiceClient(gomock.NewController(t))
	sides := &fakeFrozenSides{local: map[string]bool{"aa:0": true, "bb:1": true}, remote: map[string]bool{"bb:1": true, "cc:2": true}}
	engine := sides.wire(t, client)

	require.NoError(t, engine.PushFrozenCoins(t.Context()))
	assert.Equal(t, []string{"bb:1", "cc:2"}, sortedKeys(sides.local))
	assert.Equal(t, []string{"bb:1", "cc:2"}, sortedKeys(sides.remote))
}

func TestPushStopsWhenTheMergedSetCannotBeSaved(t *testing.T) {
	client := mocks.NewMockWalletManagerServiceClient(gomock.NewController(t))
	engine := engineWithClient(t, client, func(context.Context) ([]string, error) { return nil, nil })
	engine.SetSaveFrozenCoins(func(context.Context, []string, []string) error { return errors.New("the database is closed") })
	client.EXPECT().ListFrozenCoins(gomock.Any(), gomock.Any()).Times(1).
		Return(&orchpb.ListFrozenCoinsResponse{Frozen: []*orchpb.FrozenOutpoint{{Txid: "aa", Vout: 0}}}, nil)
	client.EXPECT().SetFrozenCoins(gomock.Any(), gomock.Any()).Times(0)

	require.ErrorContains(t, engine.PushFrozenCoins(t.Context()), "save the frozen coins")
}
