//go:build integration

package orchestrator_test

import (
	"context"
	"fmt"
	"os"
	"testing"
	"time"

	bnpb "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/bitnames/v1"
	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/bitnames/v1/bitnamesv1connect"
	orchpb "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/orchestrator/v1"
	"github.com/stretchr/testify/require"
)

// TestBitNamesAppUI runs the BitNames app's Flutter integration test, which
// reserves and registers a name with no domain, against a real regtest stack.
//
// Run: BITNAMES_APP_UI=1 BITNAMES_BIN=... BITNAMES_CLI_BIN=... BITNAMES_MAINCHAIN_BITCOIND=... \
//
//	BIP300301_ENFORCER=... BITNAMES_UI_SHOTS=/path/to/shots \
//	go test -tags integration -run TestBitNamesAppUI -v -timeout 30m .
func TestBitNamesAppUI(t *testing.T) {
	if os.Getenv("BITNAMES_APP_UI") == "" {
		t.Skip("set BITNAMES_APP_UI=1 to run the BitNames app on this machine")
	}
	shots := os.Getenv("BITNAMES_UI_SHOTS")
	if shots == "" {
		shots = t.TempDir()
	}
	require.NoError(t, os.MkdirAll(shots, 0o755))

	ctx, cancel := context.WithTimeout(context.Background(), 28*time.Minute)
	defer cancel()
	client := drivechaindClient()
	bitnames := bitnamesv1connect.NewBitnamesServiceClient(client)
	stack := startAppStack(ctx, t, client, appChain{
		name:    "bitnames",
		slot:    2,
		rpcPort: 6002 + testPortOffset,
		binary:  orchpb.BinaryType_BINARY_TYPE_BITNAMES,
		height: func(ctx context.Context) (int64, error) {
			resp, err := bitnames.GetBlockCount(ctx, &bnpb.GetBlockCountRequest{})
			if err != nil {
				return 0, fmt.Errorf("bitnames block count: %w", err)
			}
			return resp.Count, nil
		},
		address: func(ctx context.Context) (string, error) {
			resp, err := bitnames.GetNewAddress(ctx, &bnpb.GetNewAddressRequest{})
			if err != nil {
				return "", err
			}
			return resp.Address, nil
		},
	}, "BITNAMES")
	stack.fund(ctx, t, 50_000_000)

	err := stack.runApp(ctx, t, "integration_test/bitnames_register_test.dart", map[string]string{
		"BITNAMES_UI_SHOTS": shots,
	})
	if err != nil {
		// Shows if the fault is in the app or in the chain.
		for _, method := range []string{"getblockcount", "bitnames", "my_utxos", "get_new_encryption_key"} {
			resp, rawErr := bitnames.CallRaw(ctx, &bnpb.CallRawRequest{Method: method})
			t.Logf("%s: %s %v", method, resp.GetResultJson(), rawErr)
		}
	}
	require.NoError(t, err, "flutter test")
	t.Logf("screenshots in %s", shots)
}
