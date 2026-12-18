package thunder

import (
	"context"
	"strconv"
	"testing"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	pb "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/thunder/v1"
	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/sidechain"
	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/sidechain/sidechaintest"
)

func TestBalanceLeavesOutImmatureDeposits(t *testing.T) {
	coins := `[
		{"outpoint":{"Deposit":"dd:0"},"output":{"address":"mine","content":{"Value":100000}}},
		{"outpoint":{"Regular":{"txid":"aa","vout":0}},"output":{"address":"mine","content":{"Value":30000}}},
		{"outpoint":{"Regular":{"txid":"aa","vout":1}},"output":{"address":"mine","content":{"Withdrawal":{"value":7000,"main_fee":1000,"main_address":"main"}}}}]`
	for _, test := range []struct {
		name          string
		tip           uint32
		nodeAvailable int64
		want          int64
	}{
		{name: "immature, node counts it", tip: 149, nodeAvailable: 130000, want: 30000},
		{name: "immature, node leaves it out", tip: 149, nodeAvailable: 30000, want: 30000},
		{name: "mature", tip: 150, nodeAvailable: 130000, want: 130000},
	} {
		t.Run(test.name, func(t *testing.T) {
			proxy, _ := sendMethodNode(t, map[string]string{
				"balance":          `{"total_sats":138000,"available_sats":` + strconv.FormatInt(test.nodeAvailable, 10) + `}`,
				"get_wallet_utxos": coins,
			})
			mainchain := &sidechaintest.Mainchain{Slot: 9, Tip: test.tip, Deposits: map[string]uint32{"dd:0": 100}}
			handler := NewHandler(proxy, mainchain.DepositMaturity(sidechain.DepositMaturityBlocks))

			resp, err := handler.GetBalance(context.Background(), &pb.GetBalanceRequest{})
			require.NoError(t, err)
			assert.Equal(t, int64(138_000), resp.TotalSats)
			assert.Equal(t, test.want, resp.AvailableSats)
		})
	}
}
