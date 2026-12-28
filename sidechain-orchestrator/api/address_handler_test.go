package api

import (
	"bytes"
	"context"
	"encoding/hex"
	"errors"
	"fmt"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"connectrpc.com/connect/v2"
	"github.com/btcsuite/btcd/chaincfg"
	"github.com/btcsuite/btcd/txscript"
	"github.com/btcsuite/btcd/wire"
	"github.com/rs/zerolog"
	"github.com/stretchr/testify/require"

	pb "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/orchestrator/v1"
	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/wallet"
)

const (
	testAddrA = "tb1qw508d6qejxtdg4y5r3zarvary0c5xw7kxpjzsx"
	testAddrB = "tb1qrp33g0q5c5txsp9arysrx4k6zdkfs4nce4xj0gdcccefvpysxf3q0sl5k7"
)

type fakeAddressChain struct {
	wallet.ChainDataSource
	params    *chaincfg.Params
	utxos     map[string][]wallet.EsploraUTXO
	txs       map[string][]wallet.EsploraTx
	rates     map[int]float64
	txHex     map[string]string
	txHexErr  error
	broadcast func(rawHex string) (string, error)
	reads     int
}

func (f *fakeAddressChain) Params() *chaincfg.Params { return f.params }

func (f *fakeAddressChain) AddressUTXOs(_ context.Context, address string) ([]wallet.EsploraUTXO, error) {
	f.reads++
	return f.utxos[address], nil
}

func (f *fakeAddressChain) AddressTxs(_ context.Context, address string) ([]wallet.EsploraTx, error) {
	f.reads++
	return f.txs[address], nil
}

func (f *fakeAddressChain) FeeRateForTarget(_ context.Context, target int) (float64, error) {
	f.reads++
	rate, ok := f.rates[target]
	if !ok {
		return 0, fmt.Errorf("no estimate for %d blocks", target)
	}
	return rate, nil
}

func (f *fakeAddressChain) TxHex(_ context.Context, txid string) (string, error) {
	if f.txHexErr != nil {
		return "", f.txHexErr
	}
	return f.txHex[txid], nil
}

func (f *fakeAddressChain) Broadcast(_ context.Context, rawHex string) (string, error) {
	return f.broadcast(rawHex)
}

func scriptHex(t *testing.T, address string) string {
	t.Helper()
	addr, err := wallet.DecodeAddress(address, &chaincfg.SigNetParams)
	require.NoError(t, err)
	script, err := txscript.PayToAddrScript(addr)
	require.NoError(t, err)
	return hex.EncodeToString(script)
}

func requireCode(t *testing.T, err error, code connect.Code) {
	t.Helper()
	require.Error(t, err)
	require.Equal(t, code, connect.CodeOf(err), err.Error())
}

func TestAddressHandlerInputLimits(t *testing.T) {
	chain := &fakeAddressChain{params: &chaincfg.SigNetParams}
	h := NewAddressHandler(chain)
	ctx := t.Context()

	_, err := h.ListUtxos(ctx, &pb.ListUtxosRequest{})
	requireCode(t, err, connect.CodeInvalidArgument)

	tooMany := make([]string, maxAddressesPerCall+1)
	for i := range tooMany {
		tooMany[i] = testAddrA
	}
	_, err = h.ListUtxos(ctx, &pb.ListUtxosRequest{Addresses: tooMany})
	requireCode(t, err, connect.CodeInvalidArgument)
	_, err = h.ListTransactions(ctx, &pb.ListTransactionsRequest{Addresses: tooMany})
	requireCode(t, err, connect.CodeInvalidArgument)

	_, err = h.ListUtxos(ctx, &pb.ListUtxosRequest{Addresses: tooMany[:maxAddressesPerCall]})
	require.NoError(t, err)
	require.Equal(t, 1, chain.reads, "a repeated address is read one time")

	_, err = h.ListUtxos(ctx, &pb.ListUtxosRequest{Addresses: []string{testAddrA, strings.ToUpper(testAddrA)}})
	require.NoError(t, err)
	require.Equal(t, 2, chain.reads, "two spellings of one script are read one time")

	_, err = h.ListUtxos(ctx, &pb.ListUtxosRequest{Addresses: []string{"bc1qw508d6qejxtdg4y5r3zarvary0c5xw7kv8f3t4"}})
	requireCode(t, err, connect.CodeInvalidArgument)
	_, err = h.ListUtxos(ctx, &pb.ListUtxosRequest{Addresses: []string{"not an address"}})
	requireCode(t, err, connect.CodeInvalidArgument)

	_, err = h.GetFeeEstimates(ctx, &pb.GetFeeEstimatesRequest{})
	requireCode(t, err, connect.CodeInvalidArgument)
	_, err = h.GetFeeEstimates(ctx, &pb.GetFeeEstimatesRequest{TargetBlocks: []uint32{0}})
	requireCode(t, err, connect.CodeInvalidArgument)
	_, err = h.GetFeeEstimates(ctx, &pb.GetFeeEstimatesRequest{TargetBlocks: []uint32{maxFeeTargetBlocks + 1}})
	requireCode(t, err, connect.CodeInvalidArgument)
	_, err = h.GetFeeEstimates(ctx, &pb.GetFeeEstimatesRequest{TargetBlocks: make([]uint32, maxFeeTargets+1)})
	requireCode(t, err, connect.CodeInvalidArgument)

	_, err = h.BroadcastTransaction(ctx, &pb.BroadcastTransactionRequest{TxHex: "zz"})
	requireCode(t, err, connect.CodeInvalidArgument)
	_, err = h.BroadcastTransaction(ctx, &pb.BroadcastTransactionRequest{TxHex: "00"})
	requireCode(t, err, connect.CodeInvalidArgument)
	_, err = h.BroadcastTransaction(ctx, &pb.BroadcastTransactionRequest{TxHex: strings.Repeat("00", maxTxBytes+1)})
	requireCode(t, err, connect.CodeInvalidArgument)

	_, err = h.GetTransactionHex(ctx, &pb.GetTransactionHexRequest{Txid: "abcd"})
	requireCode(t, err, connect.CodeInvalidArgument)
}

func TestAddressHandlerNoChainSource(t *testing.T) {
	h := NewAddressHandler(&fakeAddressChain{})
	_, err := h.ListUtxos(t.Context(), &pb.ListUtxosRequest{Addresses: []string{testAddrA}})
	requireCode(t, err, connect.CodeUnavailable)
}

func TestAddressHandlerListUtxosMempoolAndConfirmed(t *testing.T) {
	chain := &fakeAddressChain{
		params: &chaincfg.SigNetParams,
		utxos: map[string][]wallet.EsploraUTXO{
			testAddrA: {
				{TxID: "aa", Vout: 1, Value: 5000, Status: wallet.EsploraStatus{Confirmed: true, BlockHeight: 120}},
				{TxID: "bb", Vout: 0, Value: 700, Status: wallet.EsploraStatus{Confirmed: false}},
			},
		},
	}
	resp, err := NewAddressHandler(chain).ListUtxos(t.Context(), &pb.ListUtxosRequest{Addresses: []string{testAddrA, testAddrB}})
	require.NoError(t, err)
	require.Len(t, resp.Utxos, 2)

	confirmed, mempool := resp.Utxos[0], resp.Utxos[1]
	require.Equal(t, "aa", confirmed.Txid)
	require.Equal(t, uint32(1), confirmed.Vout)
	require.Equal(t, uint64(5000), confirmed.ValueSats)
	require.Equal(t, uint32(120), confirmed.BlockHeight)
	require.Equal(t, testAddrA, confirmed.Address)
	require.Equal(t, scriptHex(t, testAddrA), confirmed.ScriptPubkeyHex)

	require.Equal(t, "bb", mempool.Txid)
	require.Equal(t, uint32(0), mempool.BlockHeight)
}

func TestAddressHandlerListTransactions(t *testing.T) {
	scriptA, scriptB := scriptHex(t, testAddrA), scriptHex(t, testAddrB)
	other := "0014" + strings.Repeat("11", 20)
	fund := wallet.EsploraTx{
		TxID:   "01",
		Fee:    200,
		Vout:   []wallet.EsploraVout{{ScriptPubKey: scriptA, Value: 10_000}, {ScriptPubKey: other, Value: 50}},
		Status: wallet.EsploraStatus{Confirmed: true, BlockHeight: 100, BlockTime: 1700000000},
	}
	spend := wallet.EsploraTx{
		TxID: "02",
		Fee:  150,
		Vin:  []wallet.EsploraVin{{TxID: "01", Vout: 0, Prevout: &wallet.EsploraVout{ScriptPubKey: scriptA, Value: 10_000}}},
		Vout: []wallet.EsploraVout{{ScriptPubKey: scriptB, Value: 4_000}, {ScriptPubKey: other, Value: 5_850}},
	}
	chain := &fakeAddressChain{
		params: &chaincfg.SigNetParams,
		txs: map[string][]wallet.EsploraTx{
			testAddrA: {spend, fund},
			testAddrB: {spend},
		},
	}
	resp, err := NewAddressHandler(chain).ListTransactions(t.Context(), &pb.ListTransactionsRequest{Addresses: []string{testAddrA, testAddrB}})
	require.NoError(t, err)
	require.Len(t, resp.Transactions, 2)

	mempool, confirmed := resp.Transactions[0], resp.Transactions[1]
	require.Equal(t, "02", mempool.Txid)
	require.Equal(t, uint32(0), mempool.BlockHeight)
	require.Equal(t, int64(0), mempool.BlockTime)
	require.Equal(t, uint64(150), mempool.FeeSats)
	require.Len(t, mempool.Amounts, 2)
	require.Equal(t, &pb.AddressAmount{Address: testAddrA, SentSats: 10_000}, mempool.Amounts[0])
	require.Equal(t, &pb.AddressAmount{Address: testAddrB, ReceivedSats: 4_000}, mempool.Amounts[1])

	require.Equal(t, "01", confirmed.Txid)
	require.Equal(t, uint32(100), confirmed.BlockHeight)
	require.Equal(t, int64(1700000000), confirmed.BlockTime)
	require.Equal(t, uint64(200), confirmed.FeeSats)
	require.Len(t, confirmed.Amounts, 1)
	require.Equal(t, &pb.AddressAmount{Address: testAddrA, ReceivedSats: 10_000}, confirmed.Amounts[0])
}

func TestAddressHandlerFeeEstimates(t *testing.T) {
	chain := &fakeAddressChain{params: &chaincfg.SigNetParams, rates: map[int]float64{1: 12.5, 6: 3}}
	h := NewAddressHandler(chain)
	resp, err := h.GetFeeEstimates(t.Context(), &pb.GetFeeEstimatesRequest{TargetBlocks: []uint32{6, 1, 6}})
	require.NoError(t, err)
	require.Equal(t, []*pb.FeeEstimate{{TargetBlocks: 6, SatPerVbyte: 3}, {TargetBlocks: 1, SatPerVbyte: 12.5}}, resp.Estimates)

	_, err = h.GetFeeEstimates(t.Context(), &pb.GetFeeEstimatesRequest{TargetBlocks: []uint32{144}})
	requireCode(t, err, connect.CodeUnavailable)
	require.Contains(t, err.Error(), "no estimate for 144 blocks")
}

func testTxHex(t *testing.T) (string, string) {
	t.Helper()
	tx := wire.NewMsgTx(2)
	tx.AddTxIn(&wire.TxIn{PreviousOutPoint: wire.OutPoint{Index: 1}, Sequence: wire.MaxTxInSequenceNum})
	tx.AddTxOut(&wire.TxOut{Value: 1000, PkScript: []byte{txscript.OP_TRUE}})
	var buf bytes.Buffer
	require.NoError(t, tx.Serialize(&buf))
	return hex.EncodeToString(buf.Bytes()), tx.TxHash().String()
}

func TestAddressHandlerBroadcastErrorPassthrough(t *testing.T) {
	rawHex, txid := testTxHex(t)
	rejection := "sendrawtransaction RPC error: {\"code\":-25,\"message\":\"bad-txns-inputs-missingorspent\"}"
	chain := &fakeAddressChain{params: &chaincfg.SigNetParams}
	chain.broadcast = func(got string) (string, error) {
		require.Equal(t, rawHex, got)
		return "", errors.New(rejection)
	}
	h := NewAddressHandler(chain)
	_, err := h.BroadcastTransaction(t.Context(), &pb.BroadcastTransactionRequest{TxHex: rawHex})
	requireCode(t, err, connect.CodeUnknown)
	var connectErr *connect.Error
	require.ErrorAs(t, err, &connectErr)
	require.Contains(t, connectErr.Message(), rejection)

	chain.broadcast = func(string) (string, error) { return txid, nil }
	resp, err := h.BroadcastTransaction(t.Context(), &pb.BroadcastTransactionRequest{TxHex: rawHex})
	require.NoError(t, err)
	require.Equal(t, txid, resp.Txid)
}

func TestAddressHandlerTransactionHex(t *testing.T) {
	rawHex, txid := testTxHex(t)
	chain := &fakeAddressChain{params: &chaincfg.SigNetParams, txHex: map[string]string{txid: rawHex}}
	h := NewAddressHandler(chain)
	resp, err := h.GetTransactionHex(t.Context(), &pb.GetTransactionHexRequest{Txid: strings.ToUpper(txid)})
	require.NoError(t, err)
	require.Equal(t, rawHex, resp.TxHex)

	chain.txHexErr = errors.New("connection refused")
	_, err = h.GetTransactionHex(t.Context(), &pb.GetTransactionHexRequest{Txid: txid})
	requireCode(t, err, connect.CodeUnavailable)
}

// esploraAddressChain is an EsploraClient with fixed params, as NetworkChainSource gives.
type esploraAddressChain struct {
	*wallet.EsploraClient
}

func (esploraAddressChain) Params() *chaincfg.Params { return &chaincfg.SigNetParams }

func TestAddressHandlerOnEsplora(t *testing.T) {
	rawHex, txid := testTxHex(t)
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		switch {
		case r.Method == http.MethodGet && r.URL.Path == "/address/"+testAddrA+"/utxo":
			_, _ = fmt.Fprintf(w, `[{"txid":"%s","vout":0,"value":1000,"status":{"confirmed":true,"block_height":7}},
				{"txid":"cc","vout":2,"value":300,"status":{"confirmed":false}}]`, txid)
		case r.Method == http.MethodGet && r.URL.Path == "/fee-estimates":
			_, _ = fmt.Fprint(w, `{"1":9.5,"6":2.25}`)
		case r.Method == http.MethodGet && r.URL.Path == "/tx/"+txid+"/hex":
			_, _ = fmt.Fprint(w, rawHex)
		case r.Method == http.MethodPost && r.URL.Path == "/tx":
			http.Error(w, "sendrawtransaction RPC error: bad-txns-inputs-missingorspent", http.StatusBadRequest)
		default:
			http.NotFound(w, r)
		}
	}))
	t.Cleanup(server.Close)
	client := wallet.NewEsploraClient([]string{server.URL}, zerolog.Nop())
	client.SetMinInterval(0)
	h := NewAddressHandler(esploraAddressChain{client})
	ctx := t.Context()

	utxos, err := h.ListUtxos(ctx, &pb.ListUtxosRequest{Addresses: []string{testAddrA}})
	require.NoError(t, err)
	require.Len(t, utxos.Utxos, 2)
	require.Equal(t, uint32(7), utxos.Utxos[0].BlockHeight)
	require.Equal(t, uint32(0), utxos.Utxos[1].BlockHeight)

	fees, err := h.GetFeeEstimates(ctx, &pb.GetFeeEstimatesRequest{TargetBlocks: []uint32{1, 6}})
	require.NoError(t, err)
	require.Equal(t, 9.5, fees.Estimates[0].SatPerVbyte)
	require.Equal(t, 2.25, fees.Estimates[1].SatPerVbyte)

	got, err := h.GetTransactionHex(ctx, &pb.GetTransactionHexRequest{Txid: txid})
	require.NoError(t, err)
	require.Equal(t, rawHex, got.TxHex)

	_, err = h.GetTransactionHex(ctx, &pb.GetTransactionHexRequest{Txid: strings.Repeat("ab", 32)})
	requireCode(t, err, connect.CodeNotFound)

	_, err = h.BroadcastTransaction(ctx, &pb.BroadcastTransactionRequest{TxHex: rawHex})
	requireCode(t, err, connect.CodeUnknown)
	require.Contains(t, err.Error(), "bad-txns-inputs-missingorspent")
}
