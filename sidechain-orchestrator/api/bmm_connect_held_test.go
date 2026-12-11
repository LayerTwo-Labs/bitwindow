package api

import (
	"context"
	"encoding/json"
	"io"
	"net/http"
	"net/http/httptest"
	"testing"

	"github.com/rs/zerolog"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	orchestrator "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator"
	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/config"
	bmmpb "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/bmm/v1"
	pb "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/orchestrator/v1"
)

// Thunder refuses a block it already connected, so ConnectBid reports it held.
func TestConnectBidReportsABlockThunderAlreadyHolds(t *testing.T) {
	const (
		critical  = "19836738dcfa857580391ec6c95f2c65022d782a206f22458cf720dd40d97354"
		mainBlock = "074e4d1fa40b9405591e2c743d984c64fa1a0c93ed05c02793b53ebbe6a0e36d"
		block     = `{"header":{"prev_side_hash":null,"prev_main_hash":"38f489cc0c7a61b3e90c8889e9c36030717ab56175b84c342df1f0e2a334f1ff"},"body":{}}`
	)
	results := map[string]string{
		"get_bmm_inclusions":            `["` + mainBlock + `"]`,
		"connect_block":                 `false`,
		"get_best_sidechain_block_hash": `"` + critical + `"`,
	}
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		var req struct {
			Method string `json:"method"`
		}
		require.NoError(t, json.NewDecoder(r.Body).Decode(&req))
		result, ok := results[req.Method]
		if !ok {
			t.Errorf("unexpected method: %s", req.Method)
		}
		_, _ = w.Write([]byte(`{"jsonrpc":"2.0","id":1,"result":` + result + `}`))
	}))
	t.Cleanup(srv.Close)
	host, port := hostPort(t, srv)

	config.SetHomeDir(t.TempDir())
	t.Cleanup(func() { config.SetHomeDir("") })
	orch := orchestrator.New(t.TempDir(), string(config.NetworkRegtest), t.TempDir(), []orchestrator.BinaryConfig{
		{Name: "thunder", ChainLayer: 2, Slot: 9, Host: host, Port: port, External: true},
	}, zerolog.New(io.Discard))
	t.Cleanup(orch.StopAllMonitors)
	h := NewBMMHandler(orch, nil)

	resp, err := h.ConnectBid(context.Background(), &bmmpb.ConnectBidRequest{
		Sidechain:    pb.BinaryType_BINARY_TYPE_THUNDER,
		CriticalHash: critical,
		BlockJson:    block,
	})
	require.NoError(t, err)

	assert.False(t, resp.Connected)
	assert.True(t, resp.Held)
	assert.Equal(t, mainBlock, resp.MainBlockHash)
}
