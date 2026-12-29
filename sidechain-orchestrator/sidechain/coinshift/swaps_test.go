package coinshift

import (
	"context"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"net/http"
	"net/http/httptest"
	"strconv"
	"strings"
	"testing"

	"connectrpc.com/connect/v2"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/config"
	pb "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/coinshift/v1"
	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/sidechain"
)

type nodeCall struct {
	method string
	params string
}

// swapNode answers each method with a fixed JSON result. A method with no
// result gets the error that the real node gives.
func swapNode(t *testing.T, results map[string]string) (*sidechain.JSONRPCProxy, *[]nodeCall) {
	t.Helper()
	calls := []nodeCall{}
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		var req struct {
			Method string          `json:"method"`
			Params json.RawMessage `json:"params"`
		}
		require.NoError(t, json.NewDecoder(r.Body).Decode(&req))
		calls = append(calls, nodeCall{method: req.Method, params: string(req.Params)})
		result, ok := results[req.Method]
		if !ok {
			_, _ = fmt.Fprintf(w, `{"jsonrpc":"2.0","id":1,"error":{"code":-32601,"message":"Method not found"}}`)
			return
		}
		_, _ = fmt.Fprintf(w, `{"jsonrpc":"2.0","id":1,"result":%s}`, result)
	}))
	t.Cleanup(server.Close)

	host, portText, found := strings.Cut(strings.TrimPrefix(server.URL, "http://"), ":")
	require.True(t, found)
	port, err := strconv.Atoi(portText)
	require.NoError(t, err)
	return sidechain.NewJSONRPCProxy(host, port), &calls
}

type fakeMainchain struct {
	results map[string]string
	calls   []nodeCall
}

func (m *fakeMainchain) CallCore(_ context.Context, method string, params ...any) (json.RawMessage, error) {
	raw, err := json.Marshal(params)
	if err != nil {
		return nil, err
	}
	m.calls = append(m.calls, nodeCall{method: method, params: string(raw)})
	result, ok := m.results[method]
	if !ok {
		return nil, fmt.Errorf("no result for %s", method)
	}
	return json.RawMessage(result), nil
}

func signet() config.Network { return config.NetworkSignet }

func idJSON(b byte) string {
	parts := make([]string, 32)
	for i := range parts {
		parts[i] = strconv.Itoa(int(b))
	}
	return "[" + strings.Join(parts, ",") + "]"
}

func idHex(b byte) string {
	return strings.Repeat(hex.EncodeToString([]byte{b}), 32)
}

func nodeSwapJSON(id byte, state, recipient, txid, claimer string, expires uint32) string {
	return fmt.Sprintf(`{
		"id": %s, "direction": "L2ToL1", "parent_chain": "Signet",
		"l1_txid": {"Hash32": %s}, "required_confirmations": 3, "state": %s,
		"l2_recipient": %s, "l2_amount": 5000, "l1_recipient_address": "tb1qrecipient",
		"l1_amount": 7000, "l1_claimer_address": null, "l2_claimer_address": %s,
		"created_at_height": 100, "expires_at_height": %d,
		"l1_txid_validated_at_block_hash": null, "l1_txid_validated_at_height": null,
		"l2_creator_address": "creator"
	}`, idJSON(id), txid, state, recipient, claimer, expires)
}

func TestListSwapsMapsNodeSwaps(t *testing.T) {
	paid := idJSON(0xab)
	none := idJSON(0)
	swaps := "[" + strings.Join([]string{
		nodeSwapJSON(1, `"Pending"`, "null", none, "null", 600),
		nodeSwapJSON(2, `{"WaitingConfirmations":[1,3]}`, "null", paid, `"claimer"`, 600),
		nodeSwapJSON(3, `"Pending"`, "null", none, "null", 200),
		nodeSwapJSON(4, `"Completed"`, `"fixed"`, none, "null", 600),
		nodeSwapJSON(5, `"Cancelled"`, "null", none, "null", 600),
	}, ",") + "]"
	proxy, calls := swapNode(t, map[string]string{
		"list_swaps":           swaps,
		"getblockcount":        "300",
		"get_swap_reservation": `{"claimer":"reserver","accepted_at_height":250}`,
	})
	mainchain := &fakeMainchain{results: map[string]string{
		"getblockcount":     "9000",
		"getrawtransaction": `{"confirmations":2}`,
	}}

	resp, err := NewHandler(proxy, mainchain, signet).ListSwaps(context.Background(), &pb.ListSwapsRequest{})
	require.NoError(t, err)
	assert.Equal(t, uint32(300), resp.SidechainHeight)
	assert.Equal(t, uint32(9000), resp.MainchainHeight)
	require.Len(t, resp.Swaps, 5)

	first := resp.Swaps[0]
	assert.Equal(t, idHex(1), first.Id)
	assert.Equal(t, pb.SwapState_SWAP_STATE_PENDING, first.State)
	assert.Equal(t, "tb1qrecipient", first.L1RecipientAddress)
	assert.Equal(t, int64(7000), first.L1AmountSats)
	assert.Equal(t, int64(5000), first.L2AmountSats)
	assert.Equal(t, uint32(3), first.RequiredConfirmations)
	assert.Equal(t, "creator", first.CreatorAddress)
	assert.Empty(t, first.RecipientAddress)
	assert.Equal(t, uint32(600), first.ExpiresAtHeight)
	assert.Nil(t, first.Payment)
	require.NotNil(t, first.Reservation)
	assert.Equal(t, "reserver", first.Reservation.ClaimerAddress)
	assert.Equal(t, uint32(250), first.Reservation.AcceptedAtHeight)
	assert.Equal(t, uint32(250+72), first.Reservation.ExpiresAtHeight)

	second := resp.Swaps[1]
	assert.Equal(t, pb.SwapState_SWAP_STATE_PENDING, second.State)
	require.NotNil(t, second.Payment)
	assert.Equal(t, idHex(0xab), second.Payment.Txid)
	assert.Equal(t, "claimer", second.Payment.ClaimerAddress)
	assert.Equal(t, uint32(2), second.Payment.Confirmations)

	assert.Equal(t, pb.SwapState_SWAP_STATE_CANCELLED, resp.Swaps[2].State)
	assert.Nil(t, resp.Swaps[2].Reservation)
	assert.Equal(t, pb.SwapState_SWAP_STATE_COMPLETED, resp.Swaps[3].State)
	assert.Equal(t, "fixed", resp.Swaps[3].RecipientAddress)
	assert.Equal(t, pb.SwapState_SWAP_STATE_CANCELLED, resp.Swaps[4].State)

	reservationReads := 0
	for _, call := range *calls {
		if call.method == "get_swap_reservation" {
			reservationReads++
		}
	}
	assert.Equal(t, 2, reservationReads)
	assert.Contains(t, mainchain.calls, nodeCall{method: "getrawtransaction", params: fmt.Sprintf(`[%q,true]`, idHex(0xab))})
}

func TestListSwapsKeepsALapsedReservation(t *testing.T) {
	proxy, _ := swapNode(t, map[string]string{
		"list_swaps":           "[" + nodeSwapJSON(1, `"Pending"`, "null", idJSON(0), "null", 600) + "]",
		"getblockcount":        "400",
		"get_swap_reservation": `{"claimer":"reserver","accepted_at_height":250}`,
	})
	mainchain := &fakeMainchain{results: map[string]string{"getblockcount": "9000"}}

	resp, err := NewHandler(proxy, mainchain, signet).ListSwaps(context.Background(), &pb.ListSwapsRequest{})
	require.NoError(t, err)
	require.NotNil(t, resp.Swaps[0].Reservation)
	assert.Equal(t, uint32(322), resp.Swaps[0].Reservation.ExpiresAtHeight)
}

func TestListSwapsGivesAMissingPaymentNoConfirmations(t *testing.T) {
	proxy, _ := swapNode(t, map[string]string{
		"list_swaps":           "[" + nodeSwapJSON(2, `{"WaitingConfirmations":[1,3]}`, "null", idJSON(0xab), `"claimer"`, 600) + "]",
		"getblockcount":        "300",
		"get_swap_reservation": "null",
	})
	mainchain := &missingTxMainchain{}

	resp, err := NewHandler(proxy, mainchain, signet).ListSwaps(context.Background(), &pb.ListSwapsRequest{})
	require.NoError(t, err)
	require.NotNil(t, resp.Swaps[0].Payment)
	assert.Equal(t, uint32(0), resp.Swaps[0].Payment.Confirmations)
}

type missingTxMainchain struct{}

func (missingTxMainchain) CallCore(_ context.Context, method string, _ ...any) (json.RawMessage, error) {
	if method == "getrawtransaction" {
		return nil, errors.New("RPC error -5: No such mempool or blockchain transaction")
	}
	return json.RawMessage("9000"), nil
}

func TestListSwapsReturnsAReservationError(t *testing.T) {
	proxy, _ := swapNode(t, map[string]string{
		"list_swaps":    "[" + nodeSwapJSON(1, `"Pending"`, "null", idJSON(0), "null", 600) + "]",
		"getblockcount": "300",
	})
	mainchain := &fakeMainchain{results: map[string]string{"getblockcount": "9000"}}

	_, err := NewHandler(proxy, mainchain, signet).ListSwaps(context.Background(), &pb.ListSwapsRequest{})
	require.Error(t, err)
	assert.Contains(t, err.Error(), "Method not found")
}

func TestCreateSwapSendsAnOpenSwap(t *testing.T) {
	proxy, calls := swapNode(t, map[string]string{
		"create_swap": "[" + idJSON(7) + `,"sidetxid"]`,
	})

	resp, err := NewHandler(proxy, nil, signet).CreateSwap(context.Background(), &pb.CreateSwapRequest{
		L1RecipientAddress: "tb1qrecipient",
		L1AmountSats:       7000,
		L2AmountSats:       5000,
		FeeSats:            10,
	})
	require.NoError(t, err)
	assert.Equal(t, idHex(7), resp.SwapId)
	assert.Equal(t, "sidetxid", resp.Txid)
	require.Len(t, *calls, 1)
	assert.JSONEq(t, `["Signet","tb1qrecipient",7000,null,5000,null,10]`, (*calls)[0].params)
}

func TestCreateSwapRefusesANetworkWithNoParentChain(t *testing.T) {
	proxy, calls := swapNode(t, map[string]string{})
	mainnet := func() config.Network { return config.NetworkMainnet }

	_, err := NewHandler(proxy, nil, mainnet).CreateSwap(context.Background(), &pb.CreateSwapRequest{})
	require.Error(t, err)
	assert.Empty(t, *calls)
}

func TestAcceptSwapReadsTheClaimerFromTheTransaction(t *testing.T) {
	proxy, calls := swapNode(t, map[string]string{
		"accept_swap":     `"accepttxid"`,
		"get_transaction": `{"tx":{"inputs":[],"proof":{},"outputs":[],"data":{"SwapAccept":{"swap_id":` + idJSON(3) + `,"l2_claimer_address":"walletaddr"}}},"block_hash":null}`,
	})

	resp, err := NewHandler(proxy, nil, signet).AcceptSwap(context.Background(), &pb.AcceptSwapRequest{SwapId: idHex(3), FeeSats: 5})
	require.NoError(t, err)
	assert.Equal(t, "accepttxid", resp.Txid)
	assert.Equal(t, "walletaddr", resp.ClaimerAddress)
	require.Len(t, *calls, 2)
	assert.JSONEq(t, "["+idJSON(3)+",null,5]", (*calls)[0].params)
	assert.JSONEq(t, `["accepttxid"]`, (*calls)[1].params)
}

func TestAcceptSwapRefusesATransactionWithNoSwapAccept(t *testing.T) {
	proxy, _ := swapNode(t, map[string]string{
		"accept_swap":     `"accepttxid"`,
		"get_transaction": "null",
	})

	_, err := NewHandler(proxy, nil, signet).AcceptSwap(context.Background(), &pb.AcceptSwapRequest{SwapId: idHex(3)})
	require.Error(t, err)
}

func TestSwapCallsRefuseABadSwapID(t *testing.T) {
	proxy, calls := swapNode(t, map[string]string{})

	_, err := NewHandler(proxy, nil, signet).CancelSwap(context.Background(), &pb.CancelSwapRequest{SwapId: "abcd"})
	require.Error(t, err)
	assert.Equal(t, connect.CodeInvalidArgument, connect.CodeOf(err))
	assert.Empty(t, *calls)
}

func TestGetSwapPaymentCommitment(t *testing.T) {
	proxy, calls := swapNode(t, map[string]string{"l1_payment_commitment": `"43534654"`})

	resp, err := NewHandler(proxy, nil, signet).GetSwapPaymentCommitment(context.Background(),
		&pb.GetSwapPaymentCommitmentRequest{SwapId: idHex(1), ClaimerAddress: "claimer"})
	require.NoError(t, err)
	assert.Equal(t, "43534654", resp.OpReturnHex)
	assert.JSONEq(t, "["+idJSON(1)+`,"claimer"]`, (*calls)[0].params)
}

func TestSetSwapPaymentSendsZeroConfirmations(t *testing.T) {
	proxy, calls := swapNode(t, map[string]string{"update_swap_l1_txid": "null"})

	_, err := NewHandler(proxy, nil, signet).SetSwapPayment(context.Background(),
		&pb.SetSwapPaymentRequest{SwapId: idHex(1), L1Txid: "l1txid", ClaimerAddress: "claimer"})
	require.NoError(t, err)
	assert.JSONEq(t, "["+idJSON(1)+`,"l1txid",0,"claimer"]`, (*calls)[0].params)
}

func TestClaimSwapSendsABorshProof(t *testing.T) {
	proxy, calls := swapNode(t, map[string]string{"claim_swap": `"claimtxid"`})
	mainchain := &fakeMainchain{results: map[string]string{
		"gettxoutproof":     `"aabb"`,
		"getrawtransaction": `"ccddee"`,
	}}

	resp, err := NewHandler(proxy, mainchain, signet).ClaimSwap(context.Background(),
		&pb.ClaimSwapRequest{SwapId: idHex(1), L1Txid: "l1txid", ClaimerAddress: "claimer"})
	require.NoError(t, err)
	assert.Equal(t, "claimtxid", resp.Txid)
	assert.Equal(t, []nodeCall{
		{method: "gettxoutproof", params: `[["l1txid"]]`},
		{method: "getrawtransaction", params: `["l1txid",false]`},
	}, mainchain.calls)
	assert.JSONEq(t, "["+idJSON(1)+`,"claimer","0002000000aabb03000000ccddee"]`, (*calls)[0].params)
}

func TestCancelSwapTakesATxidOrNull(t *testing.T) {
	for result, want := range map[string]string{`"canceltxid"`: "canceltxid", "null": ""} {
		proxy, _ := swapNode(t, map[string]string{"cancel_swap": result})

		resp, err := NewHandler(proxy, nil, signet).CancelSwap(context.Background(), &pb.CancelSwapRequest{SwapId: idHex(1)})
		require.NoError(t, err)
		assert.Equal(t, want, resp.Txid)
	}
}
