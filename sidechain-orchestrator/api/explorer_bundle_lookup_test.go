package api

import (
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"testing"

	"connectrpc.com/connect/v2"
	"github.com/stretchr/testify/require"

	pb "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/explorer/v1"
	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/sidechain"
	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/sidechain/sidechainesplora"
)

// The M6ID from a bug report: BitWindow showed the first form, and thunder-cli
// answered null for it.
const (
	consensusM6id = "906a8f629f80d5b137f59dea7d916b0be201449349cb12841f72766e9a7f64c6"
	txidM6id      = "c6647f9a6e76721f8412cb49934401e20b6b917dea9df537b1d5809f628f6a90"
)

// bundleTestNode answers get_withdrawal_bundle the way a CUSF node does. A
// nil record makes it a node that serves no such method.
type bundleTestNode struct {
	record *string
}

func (n bundleTestNode) serve(t *testing.T) sidechain.Node {
	t.Helper()
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		var request struct {
			ID     json.RawMessage `json:"id"`
			Method string          `json:"method"`
			Params []string        `json:"params"`
		}
		if err := json.NewDecoder(r.Body).Decode(&request); err != nil {
			t.Error(err)
			return
		}
		response := map[string]any{"jsonrpc": "2.0", "id": request.ID}
		switch {
		case request.Method == "latest_failed_withdrawal_bundle_height":
			response["result"] = 7
		case request.Method == "get_withdrawal_bundle" && n.record != nil:
			if len(request.Params) == 1 && request.Params[0] == txidM6id {
				response["result"] = json.RawMessage(*n.record)
			} else {
				response["result"] = nil
			}
		default:
			response["error"] = map[string]any{"code": -32601, "message": "Method not found"}
		}
		w.Header().Set("Content-Type", "application/json")
		if err := json.NewEncoder(w).Encode(response); err != nil {
			t.Error(err)
		}
	}))
	t.Cleanup(srv.Close)
	host, port := hostPort(t, srv)
	return sidechain.NewJSONRPCProxy(host, port)
}

func lookupHandler(t *testing.T, chain string, node bundleTestNode) *ExplorerHandler {
	served := node.serve(t)
	return &ExplorerHandler{sources: func(string) (source, error) {
		return source{name: chain, node: served, cache: newBlockCache()}, nil
	}}
}

func record(s string) *string { return &s }

// Each chain writes a withdrawal its own way inside spend_utxos. Thunder and
// truthcoin write a plain Withdrawal; bitnames fills the output and writes a
// BitcoinWithdrawal with the human readable field names.
var submittedRecords = map[string]string{
	"thunder": `{"info": {"Known": {"spend_utxos": [
		[{"Regular": {"txid": "aa", "vout": 0}},
		 {"address": "s1", "content": {"Withdrawal": {"value": 500000, "main_fee": 900, "main_address": "bc1qlow"}}}],
		[{"Regular": {"txid": "cc", "vout": 0}},
		 {"address": "s3", "content": {"Withdrawal": {"value": 100000, "main_fee": 1200, "main_address": "bc1qhigh"}}}]
	], "tx": {}}}, "status": "Submitted"}`,
	"truthcoin": `{"info": {"Known": {"spend_utxos": [
		[{"Regular": {"txid": "aa", "vout": 0}},
		 {"address": "s1", "content": {"Withdrawal": {"value_sats": 500000, "main_fee_sats": 900, "main_address": "bc1qlow"}}}],
		[{"Regular": {"txid": "cc", "vout": 0}},
		 {"address": "s3", "content": {"Withdrawal": {"value_sats": 100000, "main_fee_sats": 1200, "main_address": "bc1qhigh"}}}]
	], "tx": {}}}, "status": "Submitted"}`,
	"bitnames": `{"info": {"Known": {"spend_utxos": [
		[{"Regular": {"txid": "aa", "vout": 0}},
		 {"address": "s1", "content": {"BitcoinWithdrawal": {"value_sats": 500000, "main_fee_sats": 900, "main_address": "bc1qlow"}}}],
		[{"Regular": {"txid": "cc", "vout": 0}},
		 {"address": "s3", "content": {"BitcoinWithdrawal": {"value_sats": 100000, "main_fee_sats": 1200, "main_address": "bc1qhigh"}}}]
	], "tx": {}}}, "status": "Submitted"}`,
}

// A submitted bundle leaves the node's pending slot, so the explorer reads it
// by the hash the enforcer sends.
func TestGetWithdrawalsReadsASubmittedBundleByHash(t *testing.T) {
	for chain, rec := range submittedRecords {
		t.Run(chain, func(t *testing.T) {
			h := lookupHandler(t, chain, bundleTestNode{record: record(rec)})

			resp, err := h.GetWithdrawals(context.Background(), &pb.GetWithdrawalsRequest{Chain: chain, M6Id: consensusM6id})
			require.NoError(t, err)
			bundle := resp.GetBundle()
			require.True(t, bundle.GetPresent())
			require.Equal(t, txidM6id, bundle.GetM6Id())
			require.Len(t, bundle.GetWithdrawals(), 2)
			require.Equal(t, "bc1qhigh", bundle.GetWithdrawals()[0].GetMainAddress())
			require.EqualValues(t, 600000, bundle.GetTotalValueSats())
			require.EqualValues(t, 2100, bundle.GetTotalMainFeesSats())
			require.EqualValues(t, 7, resp.GetLastFailedHeight())
		})
	}
}

// Bitassets, coinshift and photon serve no get_withdrawal_bundle.
func TestGetWithdrawalsByHashNamesANodeWithoutTheMethod(t *testing.T) {
	h := lookupHandler(t, "bitassets", bundleTestNode{})

	_, err := h.GetWithdrawals(context.Background(), &pb.GetWithdrawalsRequest{Chain: "bitassets", M6Id: consensusM6id})
	require.Equal(t, connect.CodeUnimplemented, connect.CodeOf(err))
	require.Contains(t, err.Error(), "bitassets node serves no get_withdrawal_bundle")
}

func TestGetWithdrawalsRefusesAnUnknownHash(t *testing.T) {
	h := lookupHandler(t, "thunder", bundleTestNode{record: record(submittedRecords["thunder"])})

	_, err := h.GetWithdrawals(context.Background(), &pb.GetWithdrawalsRequest{Chain: "thunder", M6Id: txidM6id})
	require.Equal(t, connect.CodeNotFound, connect.CodeOf(err))
}

// A bundle another node built names no withdrawals on this node.
func TestGetWithdrawalsRefusesABundleTheNodeDidNotBuild(t *testing.T) {
	for _, info := range []string{`"Unknown"`, `{"UnknownConfirmed": {"spend_utxos": []}}`} {
		h := lookupHandler(t, "thunder", bundleTestNode{record: record(`{"info": ` + info + `, "status": "Submitted"}`)})

		_, err := h.GetWithdrawals(context.Background(), &pb.GetWithdrawalsRequest{Chain: "thunder", M6Id: consensusM6id})
		require.Equal(t, connect.CodeFailedPrecondition, connect.CodeOf(err), info)
	}
}

func TestGetWithdrawalsRefusesAMalformedHash(t *testing.T) {
	h := lookupHandler(t, "thunder", bundleTestNode{record: record(submittedRecords["thunder"])})

	for _, m6id := range []string{"zz", "abcd"} {
		_, err := h.GetWithdrawals(context.Background(), &pb.GetWithdrawalsRequest{Chain: "thunder", M6Id: m6id})
		require.Equal(t, connect.CodeInvalidArgument, connect.CodeOf(err), m6id)
	}
}

func TestGetWithdrawalsByHashIsUnimplementedOnAnIndex(t *testing.T) {
	h := &ExplorerHandler{sources: func(string) (source, error) {
		return source{name: "thunder", index: sidechainesplora.New("http://127.0.0.1:1"), cache: newBlockCache()}, nil
	}}

	_, err := h.GetWithdrawals(context.Background(), &pb.GetWithdrawalsRequest{Chain: "thunder", M6Id: consensusM6id})
	require.Equal(t, connect.CodeUnimplemented, connect.CodeOf(err))
}
