//go:build integration

package orchestrator_test

import (
	"context"
	"encoding/json"
	"fmt"
	"os"
	"testing"
	"time"

	orchpb "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/orchestrator/v1"
	tpb "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/truthcoin/v1"
	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/truthcoin/v1/truthcoinv1connect"
	"github.com/stretchr/testify/require"
)

// TestTruthcoinAppUI runs the Truthcoin app's Flutter integration test against
// a real regtest stack in four app runs. The first creates markets, the
// second starts a new app, the third runs after a node restart and buys
// shares, and the last checks the position after one more node restart.
//
// Run: TRUTHCOIN_APP_UI=1 TRUTHCOIN_BIN=... TRUTHCOIN_CLI_BIN=... TRUTHCOIN_MAINCHAIN_BITCOIND=... \
//
//	BIP300301_ENFORCER=... TRUTHCOIN_UI_SHOTS=/path/to/shots \
//	go test -tags integration -run TestTruthcoinAppUI -v -timeout 60m .
func TestTruthcoinAppUI(t *testing.T) {
	if os.Getenv("TRUTHCOIN_APP_UI") == "" {
		t.Skip("set TRUTHCOIN_APP_UI=1 to run the Truthcoin app on this machine")
	}
	shots := os.Getenv("TRUTHCOIN_UI_SHOTS")
	if shots == "" {
		shots = t.TempDir()
	}
	require.NoError(t, os.MkdirAll(shots, 0o755))

	ctx, cancel := context.WithTimeout(context.Background(), 58*time.Minute)
	defer cancel()
	client := drivechaindClient()
	truthcoin := truthcoinv1connect.NewTruthcoinServiceClient(client)
	stack := startAppStack(ctx, t, client, appChain{
		name:    "truthcoin",
		slot:    13,
		rpcPort: 6013 + testPortOffset,
		binary:  orchpb.BinaryType_BINARY_TYPE_TRUTHCOIN,
		height: func(ctx context.Context) (int64, error) {
			resp, err := truthcoin.GetBlockCount(ctx, &tpb.GetBlockCountRequest{})
			if err != nil {
				return 0, fmt.Errorf("truthcoin block count: %w", err)
			}
			return resp.Count, nil
		},
		address: func(ctx context.Context) (string, error) {
			resp, err := truthcoin.GetNewAddress(ctx, &tpb.GetNewAddressRequest{})
			if err != nil {
				return "", err
			}
			return resp.Address, nil
		},
	}, "TRUTHCOIN")
	stack.fund(ctx, t, 50_000_000)

	marketTitles := func() []string {
		t.Helper()
		resp, err := truthcoin.MarketList(ctx, &tpb.MarketListRequest{})
		require.NoError(t, err)
		var markets []struct {
			Title string `json:"title"`
		}
		require.NoError(t, json.Unmarshal([]byte(resp.MarketsJson), &markets))
		titles := make([]string, 0, len(markets))
		for _, m := range markets {
			titles = append(titles, m.Title)
		}
		return titles
	}
	runPhase := func(phase string) {
		t.Helper()
		err := stack.runApp(ctx, t, "integration_test/truthcoin_market_test.dart", map[string]string{
			"TRUTHCOIN_UI_PHASE": phase,
			"TRUTHCOIN_UI_SHOTS": shots,
		})
		if err != nil {
			// Shows if the fault is in the app or in the chain.
			for _, method := range []string{"getblockcount", "market_list", "list_mempool"} {
				resp, rawErr := truthcoin.CallRaw(ctx, &tpb.CallRawRequest{Method: method})
				t.Logf("%s: %s %v", method, resp.GetResultJson(), rawErr)
			}
		}
		require.NoError(t, err, "flutter test %s", phase)
	}

	runPhase("create")
	created := marketTitles()
	t.Logf("markets after the create run: %v", created)

	runPhase("app-restart")

	stack.restartNode(ctx, t)
	require.Equal(t, created, marketTitles(), "the node restart must keep every market")
	runPhase("node-restart-buy")

	stack.restartNode(ctx, t)
	runPhase("position")
	t.Logf("screenshots in %s", shots)
}
