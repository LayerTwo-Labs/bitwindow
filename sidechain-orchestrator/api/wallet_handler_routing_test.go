package api

import (
	"context"
	"errors"
	"net/http"
	"net/http/httptest"
	"testing"

	"connectrpc.com/connect/v2"
	"connectrpc.com/connect/v2/connecthttp"
	"github.com/rs/zerolog"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"google.golang.org/protobuf/proto"

	pb "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/walletmanager/v1"
	rpc "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/walletmanager/v1/walletmanagerv1connect"
	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/wallet"
)

// recordingProvider captures Send/Balance calls; the embedded nil interface
// panics on anything the test doesn't expect.
type recordingProvider struct {
	wallet.Backend
	lastSendWallet   string
	lastSend         wallet.SendRequest
	sendErr          error
	lastBumpWallet   string
	lastBump         wallet.BumpFeeRequest
	bumpErr          error
	cancelErr        error
	lastCancelTxid   string
	lastCancelMaxFee int64
	lastCpfp         wallet.CpfpRequest
}

func (f *recordingProvider) Send(ctx context.Context, walletID string, req wallet.SendRequest) (string, error) {
	f.lastSendWallet = walletID
	f.lastSend = req
	if f.sendErr != nil {
		return "", f.sendErr
	}
	return "fake-txid", nil
}

func (f *recordingProvider) Balance(ctx context.Context, walletID string) (float64, float64, float64, error) {
	return 1.5, 0.25, 6.25, nil
}

// newRoutedHandler builds the real Service + BackendRouter + WalletEngine
// stack over recording fakes — the exact production wiring minus daemons. One
// electrum wallet and one Core wallet, so routing has two sides to pick from.
func newRoutedHandler(t *testing.T) (*WalletHandler, *recordingProvider, *recordingProvider, string, string) {
	t.Helper()
	log := zerolog.New(zerolog.NewTestWriter(t))
	svc := wallet.NewService(t.TempDir(), log)
	require.NoError(t, svc.Init())
	t.Cleanup(func() { svc.Close() })

	core, err := svc.GenerateWallet("Core", "", "", nil)
	require.NoError(t, err)
	require.Equal(t, wallet.WalletTypeBitcoinCore, core.WalletType)
	elec, err := svc.CreateElectrumWallet("Electrum", nil, nil, "", "", "", "", 0, "")
	require.NoError(t, err)
	require.Equal(t, wallet.WalletTypeElectrum, elec.WalletType)

	elecFake := &recordingProvider{}
	chainFake := &recordingProvider{}
	router := wallet.NewBackendRouter(svc, chainFake, elecFake)
	engine := wallet.NewWalletEngine(svc, router, nil, log)

	h := NewWalletHandler(svc)
	h.SetEngine(engine)
	return h, elecFake, chainFake, elec.ID, core.ID
}

func TestSendTransactionRoutesPerWalletType(t *testing.T) {
	h, elecFake, chainFake, elecID, coreID := newRoutedHandler(t)
	ctx := context.Background()

	resp, err := h.SendTransaction(ctx, &pb.SendTransactionRequest{
		WalletId:           elecID,
		Destinations:       map[string]int64{"addr": 10_000},
		FeeRateSatPerVbyte: 2,
		OpReturnHex:        "beef",
		RequiredInputs: []*pb.UnspentOutput{
			{Txid: "pin", Vout: 3, AmountSats: 40_000},
		},
	})
	require.NoError(t, err)
	assert.Equal(t, "fake-txid", resp.Txid)

	assert.Equal(t, elecID, elecFake.lastSendWallet)
	assert.Equal(t, int64(10_000), elecFake.lastSend.DestinationsSats["addr"])
	assert.Equal(t, 2.0, elecFake.lastSend.FeeRateSatPerVB)
	assert.Equal(t, "beef", elecFake.lastSend.OpReturnHex)
	require.Len(t, elecFake.lastSend.RequiredInputs, 1)
	assert.Equal(t, wallet.RequiredInput{TxID: "pin", Vout: 3, AmountSats: 40_000}, elecFake.lastSend.RequiredInputs[0])
	assert.Empty(t, chainFake.lastSendWallet)

	_, err = h.SendTransaction(ctx, &pb.SendTransactionRequest{
		WalletId:     coreID,
		Destinations: map[string]int64{"addr": 10_000},
	})
	require.NoError(t, err)
	assert.Equal(t, coreID, chainFake.lastSendWallet)
}

func TestSendTransactionPassesAFixedFeeFromTheAmountToEveryWallet(t *testing.T) {
	h, elecFake, chainFake, elecID, coreID := newRoutedHandler(t)
	ctx := context.Background()
	fromAmount := func(walletID string) *pb.SendTransactionRequest {
		return &pb.SendTransactionRequest{
			WalletId:              walletID,
			Destinations:          map[string]int64{"addr": 10_000},
			FixedFeeSats:          500,
			SubtractFeeFromAmount: true,
		}
	}

	for _, tc := range []struct {
		walletID string
		fake     *recordingProvider
	}{{coreID, chainFake}, {elecID, elecFake}} {
		_, err := h.SendTransaction(ctx, fromAmount(tc.walletID))
		require.NoError(t, err)
		assert.Equal(t, tc.walletID, tc.fake.lastSendWallet)
		assert.Equal(t, int64(500), tc.fake.lastSend.FixedFeeSats)
		assert.True(t, tc.fake.lastSend.SubtractFeeFromAmount)
	}
}

func TestSendTransactionPassesThroughConnectCodes(t *testing.T) {
	h, elecFake, _, elecID, _ := newRoutedHandler(t)

	// Providers reject unsupported features with their own connect code —
	// the handler must not rewrap it as internal.
	elecFake.sendErr = connect.NewError(
		connect.CodeInvalidArgument,
		"this wallet cannot allow a replay",
	)

	_, err := h.SendTransaction(context.Background(), &pb.SendTransactionRequest{
		WalletId:     elecID,
		Destinations: map[string]int64{"addr": 10_000},
		AllowReplay:  true,
	})
	require.Error(t, err)
	assert.Equal(t, connect.CodeInvalidArgument, connect.CodeOf(err))
}

func TestSendTransactionDustCheck(t *testing.T) {
	h, elecFake, _, elecID, _ := newRoutedHandler(t)

	_, err := h.SendTransaction(context.Background(), &pb.SendTransactionRequest{
		WalletId:     elecID,
		Destinations: map[string]int64{"addr": 100},
	})
	require.Error(t, err)
	assert.Equal(t, connect.CodeInvalidArgument, connect.CodeOf(err))
	assert.Empty(t, elecFake.lastSendWallet)
}

func TestGetBalanceUsesProviderAndConvertsToSats(t *testing.T) {
	h, _, _, _, coreID := newRoutedHandler(t)

	resp, err := h.GetBalance(context.Background(), &pb.GetBalanceRequest{WalletId: coreID})
	require.NoError(t, err)
	assert.Equal(t, float64(150_000_000), resp.ConfirmedSats)
	assert.Equal(t, float64(25_000_000), resp.UnconfirmedSats)
	assert.Equal(t, float64(625_000_000), resp.ImmatureSats)
}

func TestGetBalanceEmptyWalletIDResolvesActive(t *testing.T) {
	h, _, _, _, coreID := newRoutedHandler(t)

	// GenerateWallet leaves the most recent wallet active (the core one).
	resp, err := h.GetBalance(context.Background(), &pb.GetBalanceRequest{})
	require.NoError(t, err)
	assert.Equal(t, float64(150_000_000), resp.ConfirmedSats)
	_ = coreID
}

func (f *recordingProvider) BumpFee(ctx context.Context, walletID string, req wallet.BumpFeeRequest) (*wallet.BumpFeeResult, error) {
	f.lastBumpWallet = walletID
	f.lastBump = req
	if f.bumpErr != nil {
		return nil, f.bumpErr
	}
	return &wallet.BumpFeeResult{
		NewTxID: "replacement-txid",
		Plan: wallet.BumpFeePlan{
			OldFeeSats: 150, NewFeeSats: 1500, ExtraFeeSats: 1350, NewFeeRate: 10,
			FeeFromVout: 1, AmountBefore: 99_850, AmountAfter: 98_500,
			OutputRemoved: false, ReducesPayment: true,
		},
	}, nil
}

func (f *recordingProvider) PreviewBumpFee(ctx context.Context, walletID string, req wallet.BumpFeeRequest) (*wallet.BumpFeePreview, error) {
	f.lastBumpWallet = walletID
	f.lastBump = req
	return &wallet.BumpFeePreview{
		InputCount: 2, VsizeVBytes: 151, OldFeeSats: 151, OldFeeRate: 1, SuggestedRate: 10,
		CanReplace: true, HasChild: true, NotInMempool: true, Reason: "another transaction already spends this one",
		Outputs: []wallet.BumpFeeOutput{
			{Vout: 0, AmountSats: 100_000, Address: "tb1qpayment", DustSats: 294, VsizeBytes: 31},
			{Vout: 1, AmountSats: 99_849, Address: "tb1qchange", IsChange: true, IsMine: true, DustSats: 294, VsizeBytes: 31},
		},
	}, nil
}

func (f *recordingProvider) PreviewCancel(ctx context.Context, walletID, txid string) (*wallet.CancelPreview, error) {
	f.lastBumpWallet = walletID
	if f.cancelErr != nil {
		return nil, f.cancelErr
	}
	return &wallet.CancelPreview{Plan: &wallet.CancelPlan{
		FeeSats: 5_332, RecoveredSats: 194_668,
		AlsoCancels: []wallet.CancelledTx{{TxID: "child", InWallet: true, NetSats: -99_849}, {TxID: "foreign"}},
	}}, nil
}

func (f *recordingProvider) CancelTransaction(ctx context.Context, walletID, txid string, maxFeeSats int64) (*wallet.CancelResult, error) {
	f.lastBumpWallet = walletID
	f.lastCancelTxid = txid
	f.lastCancelMaxFee = maxFeeSats
	return &wallet.CancelResult{
		NewTxID: "cancel-txid",
		Plan:    wallet.CancelPlan{FeeSats: 5_332, RecoveredSats: 194_668},
	}, nil
}

func (f *recordingProvider) PreviewCpfp(ctx context.Context, walletID string, req wallet.CpfpRequest) (*wallet.CpfpPreview, error) {
	f.lastBumpWallet = walletID
	f.lastCpfp = req
	return &wallet.CpfpPreview{
		ParentVout: 1, ParentValueSats: 20_000_000, ChildVsize: 110, ChildFeeSats: 10_104,
		AmountBackSats: 19_989_896, PaidFor: wallet.CpfpPaidFor{Count: 2, FeeSats: 416, Vsize: 416},
		PackageRate: 20, TargetRate: 20, SuggestedRate: 2,
	}, nil
}

func TestPreviewCpfpReportsEveryField(t *testing.T) {
	h, _, chainFake, _, coreID := newRoutedHandler(t)

	resp, err := h.PreviewCpfp(context.Background(), &pb.PreviewCpfpRequest{
		WalletId: coreID, ParentTxid: "parent", TargetFeeRate: 20,
	})
	require.NoError(t, err)
	assert.Equal(t, wallet.CpfpRequest{ParentTxID: "parent", AnyVout: true, TargetRate: 20}, chainFake.lastCpfp)
	assert.Equal(t, int32(1), resp.ParentVout)
	assert.Equal(t, int64(20_000_000), resp.ParentValueSats)
	assert.Equal(t, int64(110), resp.ChildVsizeVbytes)
	assert.Equal(t, int64(10_104), resp.ChildFeeSats)
	assert.Equal(t, int64(19_989_896), resp.AmountBackSats)
	assert.Equal(t, int32(2), resp.PaidForCount)
	assert.Equal(t, int64(416), resp.PaidForFeeSats)
	assert.Equal(t, int64(416), resp.PaidForVsizeVbytes)
	assert.InDelta(t, 20.0, resp.PackageFeeRateSatVb, 1e-9)
	assert.Equal(t, int64(20), resp.TargetFeeRate)
	assert.Equal(t, int64(2), resp.SuggestedFeeRate)
	assert.Empty(t, resp.Reason)
}

func TestPreviewCpfpRefusesAFrozenParent(t *testing.T) {
	h, _, _, _, coreID := newRoutedHandler(t)
	require.NoError(t, h.svc.SetHeldCoins([]wallet.Outpoint{{TxID: "parent", Vout: 1}}))

	resp, err := h.PreviewCpfp(context.Background(), &pb.PreviewCpfpRequest{WalletId: coreID, ParentTxid: "parent"})
	require.NoError(t, err)
	assert.Equal(t, "the output parent:1 is frozen; unfreeze it to spend it", resp.Reason)
}

func TestCancelTransactionRoutesPerWalletType(t *testing.T) {
	h, elecFake, chainFake, elecID, coreID := newRoutedHandler(t)

	for _, tc := range []struct {
		walletID string
		fake     *recordingProvider
		other    *recordingProvider
	}{
		{walletID: elecID, fake: elecFake, other: chainFake},
		{walletID: coreID, fake: chainFake, other: elecFake},
	} {
		tc.other.lastBumpWallet, tc.other.lastCancelTxid = "", ""
		resp, err := h.CancelTransaction(context.Background(), &pb.CancelTransactionRequest{
			WalletId: tc.walletID, Txid: "abc", MaxFeeSats: 5_332,
		})
		require.NoError(t, err)
		assert.Equal(t, "cancel-txid", resp.ReplacementTxid)
		assert.Equal(t, int64(194_668), resp.RecoveredSats)
		assert.Equal(t, int64(5_332), resp.FeeSats)
		assert.Equal(t, tc.walletID, tc.fake.lastBumpWallet)
		assert.Equal(t, "abc", tc.fake.lastCancelTxid)
		assert.Equal(t, int64(5_332), tc.fake.lastCancelMaxFee)
		assert.Empty(t, tc.other.lastCancelTxid)
	}
}

// Output 0 is a real choice. It must not arrive at the backend as "take it from
// the change output", which would replace the transaction the user never asked
// for.
func TestBumpFeeCarriesOutputZero(t *testing.T) {
	h, elecFake, _, elecID, _ := newRoutedHandler(t)

	_, err := h.BumpFee(context.Background(), &pb.BumpFeeRequest{
		WalletId: elecID, Txid: "abc", NewFeeRate: 10, FeeFromVout: proto.Int32(0),
	})
	require.NoError(t, err)
	require.NotNil(t, elecFake.lastBump.FeeFromVout)
	assert.Equal(t, 0, *elecFake.lastBump.FeeFromVout)

	_, err = h.BumpFee(context.Background(), &pb.BumpFeeRequest{
		WalletId: elecID, Txid: "abc", NewFeeRate: 10,
	})
	require.NoError(t, err)
	assert.Nil(t, elecFake.lastBump.FeeFromVout, "an unset output means the change output")
}

func TestBumpFeeReportsThePlan(t *testing.T) {
	h, _, _, elecID, _ := newRoutedHandler(t)

	resp, err := h.BumpFee(context.Background(), &pb.BumpFeeRequest{
		WalletId: elecID, Txid: "abc", NewFeeRate: 10,
	})
	require.NoError(t, err)
	assert.Equal(t, "replacement-txid", resp.NewTxid)
	require.NotNil(t, resp.Plan)
	assert.Equal(t, int64(150), resp.Plan.OldFeeSats)
	assert.Equal(t, int64(1500), resp.Plan.NewFeeSats)
	assert.Equal(t, int64(1350), resp.Plan.ExtraFeeSats)
	assert.InDelta(t, 10.0, resp.Plan.NewFeeRateSatVb, 0.001)
	assert.Equal(t, int32(1), resp.Plan.FeeFromVout)
	assert.Equal(t, int64(99_850), resp.Plan.AmountBeforeSats)
	assert.Equal(t, int64(98_500), resp.Plan.AmountAfterSats)
	assert.False(t, resp.Plan.OutputRemoved)
	assert.True(t, resp.Plan.ReducesPayment)
}

func TestPreviewBumpFeeReportsEveryField(t *testing.T) {
	h, _, _, elecID, _ := newRoutedHandler(t)

	resp, err := h.PreviewBumpFee(context.Background(), &pb.PreviewBumpFeeRequest{
		WalletId: elecID, Txid: "abc",
	})
	require.NoError(t, err)
	msg := resp
	assert.Equal(t, int32(2), msg.InputCount)
	assert.Equal(t, int64(151), msg.VsizeVbytes)
	assert.Equal(t, int64(151), msg.OldFeeSats)
	assert.Equal(t, int64(10), msg.SuggestedFeeRate)
	assert.True(t, msg.CanReplace)
	assert.True(t, msg.HasChild)
	assert.True(t, msg.NotInMempool)
	assert.Contains(t, msg.Reason, "already spends this one")
	assert.Nil(t, msg.Plan)
	require.Len(t, msg.Outputs, 2)
	assert.Equal(t, int32(1), msg.Outputs[1].Vout)
	assert.Equal(t, "tb1qchange", msg.Outputs[1].Address)
	assert.True(t, msg.Outputs[1].IsChange)
	assert.True(t, msg.Outputs[1].IsMine)
	assert.Equal(t, int64(294), msg.Outputs[1].DustSats)
	assert.False(t, msg.Outputs[0].IsMine)
	require.NotNil(t, msg.Cancel)
	assert.Equal(t, int64(194_668), msg.Cancel.RecoveredSats)
	assert.Equal(t, int64(5_332), msg.Cancel.FeeSats)
	require.Len(t, msg.Cancel.AlsoCancels, 2)
	assert.Equal(t, "child", msg.Cancel.AlsoCancels[0].Txid)
	assert.True(t, msg.Cancel.AlsoCancels[0].InWallet)
	assert.Equal(t, int64(-99_849), msg.Cancel.AlsoCancels[0].NetSats)
	assert.Equal(t, "foreign", msg.Cancel.AlsoCancels[1].Txid)
	assert.False(t, msg.Cancel.AlsoCancels[1].InWallet)
	assert.Empty(t, msg.CancelReason)
}

// The bump preview carries the cancel, so a cancel the node cannot price must
// not take the bump dialog down.
func TestPreviewBumpFeeSurvivesAFailedCancelPreview(t *testing.T) {
	h, elecFake, _, elecID, _ := newRoutedHandler(t)
	elecFake.cancelErr = errors.New("read the parent abc: no such mempool transaction")

	resp, err := h.PreviewBumpFee(context.Background(), &pb.PreviewBumpFeeRequest{
		WalletId: elecID, Txid: "abc",
	})
	require.NoError(t, err)
	assert.Equal(t, int32(2), resp.InputCount)
	assert.Nil(t, resp.Cancel)
	assert.Contains(t, resp.CancelReason, "cannot price a cancel")
}

func TestBumpFeeKeepsTheBackendErrorCode(t *testing.T) {
	h, elecFake, _, elecID, _ := newRoutedHandler(t)
	elecFake.bumpErr = connect.NewError(connect.CodeFailedPrecondition, "transaction is confirmed")

	_, err := h.BumpFee(context.Background(), &pb.BumpFeeRequest{
		WalletId: elecID, Txid: "abc",
	})
	require.Error(t, err)
	assert.Equal(t, connect.CodeFailedPrecondition, connect.CodeOf(err),
		"the dialog shows a reason, not an internal error")
}

func TestSendTransactionRequestRules(t *testing.T) {
	t.Parallel()

	for _, mode := range []string{"direct", "connect"} {
		t.Run(mode, func(t *testing.T) {
			t.Parallel()

			for _, tc := range []struct {
				name    string
				request *pb.SendTransactionRequest
				wantErr string
			}{
				{
					name:    "no outputs",
					request: &pb.SendTransactionRequest{},
					wantErr: "the request must include at least one output",
				},
				{
					name: "both positive fees",
					request: &pb.SendTransactionRequest{
						Destinations:       map[string]int64{"addr": 10_000},
						FeeRateSatPerVbyte: 2.5,
						FixedFeeSats:       500,
					},
					wantErr: "the request cannot set both fee rate and fixed fee",
				},
				{
					name: "default fee",
					request: &pb.SendTransactionRequest{
						Destinations: map[string]int64{"addr": 10_000},
					},
				},
				{
					name: "fee rate",
					request: &pb.SendTransactionRequest{
						Destinations:       map[string]int64{"addr": 10_000},
						FeeRateSatPerVbyte: 2.501,
					},
				},
				{
					name: "fixed fee",
					request: &pb.SendTransactionRequest{
						Destinations: map[string]int64{"addr": 10_000},
						FixedFeeSats: 500,
					},
				},
				{
					name: "OP_RETURN output",
					request: &pb.SendTransactionRequest{
						OpReturnHex: "beef",
					},
				},
				{
					name: "raw output",
					request: &pb.SendTransactionRequest{
						RawOutputs: []*pb.RawOutput{{ValueSats: 10_000, ScriptHex: "51"}},
					},
				},
			} {
				t.Run(tc.name, func(t *testing.T) {
					h, electrum, core, walletID, _ := newRoutedHandler(t)
					send := h.SendTransaction
					if mode == "connect" {
						mux := http.NewServeMux()
						srv := connect.NewServer()
						rpc.RegisterWalletManagerServiceHandler(srv, h)
						connecthttp.Mount(mux, srv)
						server := httptest.NewServer(mux)
						t.Cleanup(server.Close)
						send = rpc.NewWalletManagerServiceClient(connect.NewClient(connecthttp.NewTransport(server.Client(), server.URL))).SendTransaction
					}

					tc.request.WalletId = walletID
					response, err := send(context.Background(), tc.request)
					assert.Empty(t, core.lastSendWallet)
					if tc.wantErr != "" {
						require.ErrorContains(t, err, tc.wantErr)
						assert.Equal(t, connect.CodeInvalidArgument, connect.CodeOf(err))
						assert.Empty(t, electrum.lastSendWallet)
						return
					}

					require.NoError(t, err)
					assert.Equal(t, "fake-txid", response.Txid)
					assert.Equal(t, walletID, electrum.lastSendWallet)
					assert.Equal(t, tc.request.FeeRateSatPerVbyte, electrum.lastSend.FeeRateSatPerVB)
					assert.Equal(t, tc.request.FixedFeeSats, electrum.lastSend.FixedFeeSats)
					assert.Equal(t, tc.request.OpReturnHex, electrum.lastSend.OpReturnHex)
					if len(tc.request.RawOutputs) > 0 {
						assert.Equal(t, []wallet.TxOutSpec{{AmountSats: 10_000, RawScriptHex: "51"}}, electrum.lastSend.RawOutputs)
					}
				})
			}
		})
	}
}
