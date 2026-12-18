package truthcoin

import (
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strconv"
	"strings"
	"testing"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/sidechain"
	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/sidechain/sidechaintest"
)

func balanceNode(t *testing.T, answers map[string]string) *sidechain.JSONRPCProxy {
	t.Helper()
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		var req struct {
			Method string `json:"method"`
		}
		if err := json.NewDecoder(r.Body).Decode(&req); err != nil {
			t.Errorf("decode request: %v", err)
			return
		}
		result, ok := answers[req.Method]
		if !ok {
			http.Error(w, "Method not found: "+req.Method, http.StatusBadRequest)
			return
		}
		if _, err := w.Write([]byte(`{"jsonrpc":"2.0","id":1,"result":` + result + `}`)); err != nil {
			t.Errorf("write response: %v", err)
		}
	}))
	t.Cleanup(server.Close)

	host, portText, found := strings.Cut(strings.TrimPrefix(server.URL, "http://"), ":")
	require.True(t, found, "cannot split %q", server.URL)
	port, err := strconv.Atoi(portText)
	require.NoError(t, err)
	return sidechain.NewJSONRPCProxy(host, port)
}

func TestWalletBalanceReadsBalance(t *testing.T) {
	proxy := balanceNode(t, map[string]string{
		"balance":          `{"total_sats":100000,"available_sats":80000}`,
		"get_wallet_utxos": `[{"outpoint":{"Regular":{"txid":"aa","vout":0}},"output":{"address":"mine","content":{"Value":80000}}}]`,
	})

	total, available, err := NewHandler(proxy, nil).WalletBalance(context.Background())
	require.NoError(t, err)
	assert.Equal(t, int64(100_000), total)
	assert.Equal(t, int64(80_000), available)
}

func TestWalletBalanceLeavesOutImmatureDeposits(t *testing.T) {
	proxy := balanceNode(t, map[string]string{
		"balance": `{"total_sats":130000,"available_sats":130000}`,
		"get_wallet_utxos": `[
			{"outpoint":{"Deposit":"dd:0"},"output":{"address":"mine","content":{"Value":100000}}},
			{"outpoint":{"Regular":{"txid":"aa","vout":0}},"output":{"address":"mine","content":{"Value":30000}}}]`,
	})
	mainchain := &sidechaintest.Mainchain{Slot: 13, Tip: 149, Deposits: map[string]uint32{"dd:0": 100}}
	handler := NewHandler(proxy, mainchain.DepositMaturity(sidechain.DepositMaturityBlocks))

	total, available, err := handler.WalletBalance(context.Background())
	require.NoError(t, err)
	assert.Equal(t, int64(130_000), total)
	assert.Equal(t, int64(30_000), available)

	mainchain.Tip = 150
	total, available, err = handler.WalletBalance(context.Background())
	require.NoError(t, err)
	assert.Equal(t, int64(130_000), total)
	assert.Equal(t, int64(130_000), available)
}

func TestDepositMaturityBlocksPerNetwork(t *testing.T) {
	assert.Equal(t, uint32(1), DepositMaturityBlocks("signet"))
	assert.Equal(t, uint32(sidechain.DepositMaturityBlocks), DepositMaturityBlocks("regtest"))
	assert.Equal(t, uint32(sidechain.DepositMaturityBlocks), DepositMaturityBlocks("mainnet"))
}
