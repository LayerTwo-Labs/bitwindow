package api

import (
	"bytes"
	"context"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"io"
	"math"
	"net/http"
	"testing"
	"time"

	"connectrpc.com/connect/v2"
	"connectrpc.com/connect/v2/connecthttp"
	"github.com/btcsuite/btcd/chaincfg"
	"github.com/btcsuite/btcd/wire"
	"github.com/rs/zerolog"
	"github.com/samber/lo"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	orchestrator "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator"
	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/config"
	enforcerrpc "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/cusf/mainchain/v1/mainchainv1connect"
	wpb "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/walletmanager/v1"
	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/wallet"
)

// depositHarness wires a wallet handler to a funded test chain and an enforcer
// that reports the given active slots.
func depositHarness(t *testing.T, slots ...uint32) (*WalletHandler, *bip47TestChain, string) {
	t.Helper()
	mux := http.NewServeMux()
	rpcServer := connect.NewServer()
	enforcerrpc.RegisterValidatorServiceHandler(rpcServer, ctipValidator{height: 110, slots: slots})
	connecthttp.Mount(mux, rpcServer, connecthttp.WithReadMaxBytes(0))
	server := h2cServer(mux)
	t.Cleanup(server.Close)
	host, port := hostPort(t, server)
	cfg := orchestrator.BinaryConfig{Name: "enforcer", Host: host, Port: port}
	orch := orchestrator.New(t.TempDir(), string(config.NetworkECash), t.TempDir(), []orchestrator.BinaryConfig{cfg}, zerolog.New(io.Discard))
	require.NoError(t, orchestrator.WriteNodeMode(orch.BitwindowDir, config.Network(orch.CurrentNetwork()), orchestrator.NodeModeFull))

	log := zerolog.New(io.Discard)
	svc := wallet.NewService(t.TempDir(), log)
	svc.SetNetwork("signet")
	require.NoError(t, svc.Init())
	t.Cleanup(func() { svc.Close() })
	w, err := svc.CreateElectrumWallet("E", nil, nil, "", "", "", "", 0, "")
	require.NoError(t, err)
	net := &chaincfg.SigNetParams
	addrs, err := wallet.DeriveBIP84Addresses(w.Master.SeedHex, net, 0, 1)
	require.NoError(t, err)
	chain := newBip47TestChain(t, addrs[0], 500_000, 5)
	eb := wallet.NewElectrumBackend(svc, chain, wallet.StaticParams(net), log)
	h := NewWalletHandler(svc)
	h.SetEngine(wallet.NewWalletEngine(svc, wallet.NewBackendRouter(svc, nil, eb), wallet.StaticParams(net), log))
	h.SetOrchestrator(orch)
	h.SetCoreCaller(coreAgent("/Satoshi:30.0.0/"))
	return h, chain, w.ID
}

// coreAgent answers getnetworkinfo with the given user agent.
func coreAgent(subversion string) CoreRawCaller {
	return func(_ context.Context, method, _, _ string) (json.RawMessage, error) {
		if method != "getnetworkinfo" {
			return nil, fmt.Errorf("unexpected core call %s", method)
		}
		return json.Marshal(map[string]string{"subversion": subversion})
	}
}

// An eCash node takes OP_NOP8 for OP_DRIVECHAIN on every network, regtest and signet included.
func TestCreateDepositUsesTheECashOpcodeOnAnECashNode(t *testing.T) {
	h, chain, walletID := depositHarness(t, 9)
	h.SetCoreCaller(coreAgent("/eCash Satoshi:1.3.0(Bitcoin Core 32.1.0; BitWindow-0.2)/"))

	_, err := h.CreateDeposit(context.Background(), &wpb.CreateDepositRequest{
		WalletId:    walletID,
		Slot:        9,
		Destination: "sidechainaddress",
		AmountSats:  100_000,
		FeeSats:     1_000,
	})
	require.NoError(t, err)
	require.Len(t, chain.broadcast, 1)

	raw, err := hex.DecodeString(chain.broadcast[0])
	require.NoError(t, err)
	var tx wire.MsgTx
	require.NoError(t, tx.Deserialize(bytes.NewReader(raw)))
	assert.Equal(t, []byte{0xb7, 0x01, 9, 0x51}, tx.TxOut[0].PkScript)
}

func TestCreateDepositBroadcastsARequest(t *testing.T) {
	h, chain, walletID := depositHarness(t, 9)

	resp, err := h.CreateDeposit(context.Background(), &wpb.CreateDepositRequest{
		WalletId:    walletID,
		Slot:        9,
		Destination: "sidechainaddress",
		AmountSats:  100_000,
		FeeSats:     1_000,
	})
	require.NoError(t, err)
	require.Len(t, chain.broadcast, 1)

	raw, err := hex.DecodeString(chain.broadcast[0])
	require.NoError(t, err)
	var tx wire.MsgTx
	require.NoError(t, tx.Deserialize(bytes.NewReader(raw)))
	assert.Equal(t, tx.TxID(), resp.Txid)

	require.GreaterOrEqual(t, len(tx.TxOut), 2)
	assert.Equal(t, []byte{0xb4, 0x01, 9, 0x51}, tx.TxOut[0].PkScript,
		"the request output comes first, under the OP_NOP5 that the signet enforcer reads")
	assert.EqualValues(t, 100_000, tx.TxOut[0].Value, "the request holds only the amount")
	assert.Equal(t, append([]byte{0x6a, byte(len("sidechainaddress"))}, "sidechainaddress"...), tx.TxOut[1].PkScript,
		"the address follows the request output")
	require.Len(t, tx.TxIn, 1, "a request spends only the wallet's coin, never a CTIP")
	assert.Equal(t, chain.txid, tx.TxIn[0].PreviousOutPoint.Hash.String())

	deposits, err := h.svc.SidechainDeposits(context.Background(), 9, walletID)
	require.NoError(t, err)
	require.Len(t, deposits, 1)
	assert.Equal(t, "sidechainaddress", deposits[0].Destination)
}

func TestCreateDepositRefusesAnInactiveSlot(t *testing.T) {
	h, chain, walletID := depositHarness(t)

	_, err := h.CreateDeposit(context.Background(), &wpb.CreateDepositRequest{
		WalletId:    walletID,
		Slot:        9,
		Destination: "sidechainaddress",
		AmountSats:  100_000,
		FeeSats:     1_000,
	})
	require.Equal(t, connect.CodeFailedPrecondition, connect.CodeOf(err))
	require.Empty(t, chain.broadcast)
}

// A dropped deposit sits in no block, so zero is its real count.
func TestDepositConfirmationsSkipsADroppedDeposit(t *testing.T) {
	h := &WalletHandler{}
	dropped := wallet.SidechainDeposit{Txid: "gone", DroppedAt: time.Now()}
	require.Zero(t, h.depositConfirmations(context.Background(), dropped))
}

// The broadcast cannot be undone, so a busy store is worth a retry.
func TestRecordDepositRetriesABusyStore(t *testing.T) {
	ctx := context.Background()
	svc := wallet.NewService(t.TempDir(), zerolog.Nop())
	svc.SetNetwork("signet")
	require.NoError(t, svc.Init())
	defer svc.Close()

	h := &WalletHandler{svc: svc}
	err := h.recordDeposit(ctx, wallet.SidechainDeposit{Txid: "dep", WalletID: "w", Slot: 2, AmountSats: 5})

	require.NoError(t, err)
	deposits, err := svc.SidechainDeposits(ctx, 2, "")
	require.NoError(t, err)
	require.Len(t, deposits, 1)
}

func TestListTransactionsTagsADepositRequest(t *testing.T) {
	depositRaw, depositTx := txTestTransaction(t, txTestOutputs(t)[1:])
	plainRaw, plainTx := txTestTransaction(t, txTestOutputs(t)[:1])
	backend := &txTestBackend{
		hexByID: map[string]string{depositTx.TxID: depositRaw, plainTx.TxID: plainRaw},
		transactions: []wallet.WalletTransaction{
			{TxID: depositTx.TxID, Category: "send"},
			{TxID: plainTx.TxID, Category: "send"},
		},
	}
	require.NotEqual(t, depositTx.TxID, plainTx.TxID)
	h, walletID := newTxTestHandler(t, backend)
	require.NoError(t, h.svc.RecordSidechainDeposit(context.Background(), wallet.SidechainDeposit{
		Txid: depositTx.TxID, WalletID: walletID, Slot: 9, Destination: "sidechainaddress", AmountSats: 100_000,
	}))

	resp, err := h.ListTransactions(context.Background(), &wpb.ListTransactionsRequest{WalletId: walletID})
	require.NoError(t, err)
	require.Len(t, resp.Transactions, 2)
	for _, entry := range resp.Transactions {
		if entry.Txid != depositTx.TxID {
			assert.Nil(t, entry.SidechainDeposit)
			continue
		}
		require.NotNil(t, entry.SidechainDeposit)
		assert.EqualValues(t, 9, entry.SidechainDeposit.Slot)
		assert.Equal(t, "sidechainaddress", entry.SidechainDeposit.Destination)
	}
}

func TestDepositRequestOutputsPutTheAddressAfterTheTreasury(t *testing.T) {
	outs := depositRequestOutputs(0xb4, 9, "sidechainaddress", 100_000)
	require.Len(t, outs, 2)
	assert.Equal(t, wallet.TxOutSpec{RawScriptHex: "b4010951", AmountSats: 100_000}, outs[0])
	assert.Equal(t, wallet.TxOutSpec{OpReturnHex: hex.EncodeToString([]byte("sidechainaddress"))}, outs[1])
}

func decodeBroadcast(t *testing.T, rawHex string) *wire.MsgTx {
	t.Helper()
	raw, err := hex.DecodeString(rawHex)
	require.NoError(t, err)
	var tx wire.MsgTx
	require.NoError(t, tx.Deserialize(bytes.NewReader(raw)))
	return &tx
}

func paymentAddress(t *testing.T) string {
	t.Helper()
	addrs, err := wallet.DeriveBIP84Addresses(
		"000102030405060708090a0b0c0d0e0f000102030405060708090a0b0c0d0e0f", &chaincfg.SigNetParams, 0, 1)
	require.NoError(t, err)
	return addrs[0]
}

func TestSendTransactionPaysAPaymentAndADepositInOneTransaction(t *testing.T) {
	h, chain, walletID := depositHarness(t, 9)
	payTo := paymentAddress(t)
	deposit := &wpb.SendDeposit{Slot: 9, Destination: formatDeposit(9, "sidechainaddress"), AmountSats: 100_000}

	preview, err := h.PreviewSend(context.Background(), &wpb.PreviewSendRequest{
		WalletId:           walletID,
		Destinations:       map[string]int64{payTo: 50_000},
		Deposits:           []*wpb.SendDeposit{deposit},
		FeeRateSatPerVbyte: 2,
	})
	require.NoError(t, err)

	resp, err := h.SendTransaction(context.Background(), &wpb.SendTransactionRequest{
		WalletId:           walletID,
		Destinations:       map[string]int64{payTo: 50_000},
		Deposits:           []*wpb.SendDeposit{deposit},
		FeeRateSatPerVbyte: 2,
	})
	require.NoError(t, err)
	require.Len(t, chain.broadcast, 1)
	tx := decodeBroadcast(t, chain.broadcast[0])
	assert.Equal(t, tx.TxID(), resp.Txid)

	require.Len(t, tx.TxOut, 4)
	assert.Equal(t, []byte{0xb4, 0x01, 9, 0x51}, tx.TxOut[0].PkScript)
	assert.EqualValues(t, 100_000, tx.TxOut[0].Value, "the treasury output holds only the deposit")
	assert.Equal(t, append([]byte{0x6a, byte(len("sidechainaddress"))}, "sidechainaddress"...), tx.TxOut[1].PkScript,
		"the bare address comes right after the treasury output")
	assert.Zero(t, tx.TxOut[1].Value)
	assert.EqualValues(t, 50_000, tx.TxOut[2].Value, "the payment follows the deposit")
	require.Len(t, tx.TxIn, 1, "a deposit request spends only wallet coins, never a CTIP")
	assert.Equal(t, chain.txid, tx.TxIn[0].PreviousOutPoint.Hash.String())

	feeSats := int64(500_000) - lo.SumBy(tx.TxOut, func(out *wire.TxOut) int64 { return out.Value })
	assert.Equal(t, preview.FeeSats, feeSats, "the preview prices the deposit outputs")
	assert.Equal(t, int64(math.Ceil(float64(preview.VsizeVbytes)*2)), feeSats)

	deposits, err := h.svc.SidechainDeposits(context.Background(), 9, walletID)
	require.NoError(t, err)
	require.Len(t, deposits, 1)
	assert.Equal(t, resp.Txid, deposits[0].Txid)
	assert.Equal(t, "sidechainaddress", deposits[0].Destination)
	assert.EqualValues(t, 100_000, deposits[0].AmountSats)
}

func TestPreviewSendPricesTheDepositOutputs(t *testing.T) {
	h, _, walletID := depositHarness(t, 9)
	payTo := paymentAddress(t)
	request := func(deposits ...*wpb.SendDeposit) *wpb.PreviewSendResponse {
		resp, err := h.PreviewSend(context.Background(), &wpb.PreviewSendRequest{
			WalletId:           walletID,
			Destinations:       map[string]int64{payTo: 50_000},
			Deposits:           deposits,
			FeeRateSatPerVbyte: 1,
		})
		require.NoError(t, err)
		return resp
	}
	plain := request()
	withDeposit := request(&wpb.SendDeposit{Slot: 9, Destination: "sidechainaddress", AmountSats: 100_000})

	treasuryVbytes := int64(8 + 1 + 4)
	addressVbytes := int64(8 + 1 + 2 + len("sidechainaddress"))
	assert.Equal(t, plain.VsizeVbytes+treasuryVbytes+addressVbytes, withDeposit.VsizeVbytes)
	require.Len(t, withDeposit.Outputs, 4)
	assert.EqualValues(t, 100_000, withDeposit.Outputs[0].AmountSats)
	assert.Equal(t, payTo, withDeposit.Outputs[2].Address)
	assert.True(t, withDeposit.Outputs[3].IsChange)
}

func TestSendTransactionRefusesABadDeposit(t *testing.T) {
	for name, tc := range map[string]struct {
		deposits []*wpb.SendDeposit
		code     connect.Code
	}{
		"checksum": {
			deposits: []*wpb.SendDeposit{{Slot: 9, Destination: "s9_sidechainaddress_000000", AmountSats: 100_000}},
			code:     connect.CodeInvalidArgument,
		},
		"other slot": {
			deposits: []*wpb.SendDeposit{{Slot: 9, Destination: formatDeposit(8, "sidechainaddress"), AmountSats: 100_000}},
			code:     connect.CodeInvalidArgument,
		},
		"inactive slot": {
			deposits: []*wpb.SendDeposit{{Slot: 8, Destination: "sidechainaddress", AmountSats: 100_000}},
			code:     connect.CodeFailedPrecondition,
		},
		"zero amount": {
			deposits: []*wpb.SendDeposit{{Slot: 9, Destination: "sidechainaddress"}},
			code:     connect.CodeInvalidArgument,
		},
		"two deposits": {
			deposits: []*wpb.SendDeposit{
				{Slot: 9, Destination: "sidechainaddress", AmountSats: 100_000},
				{Slot: 10, Destination: "sidechainaddress", AmountSats: 100_000},
			},
			code: connect.CodeInvalidArgument,
		},
	} {
		t.Run(name, func(t *testing.T) {
			h, chain, walletID := depositHarness(t, 9, 10)
			_, err := h.SendTransaction(context.Background(), &wpb.SendTransactionRequest{
				WalletId:           walletID,
				Deposits:           tc.deposits,
				FeeRateSatPerVbyte: 1,
			})
			require.Equal(t, tc.code, connect.CodeOf(err), "%v", err)
			require.Empty(t, chain.broadcast)
		})
	}
}

func formatDeposit(slot int, address string) string {
	prefix := fmt.Sprintf("s%d_%s_", slot, address)
	sum := sha256.Sum256([]byte(prefix))
	return prefix + hex.EncodeToString(sum[:3])
}
