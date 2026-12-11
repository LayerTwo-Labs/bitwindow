package api

import (
	"testing"
	"time"

	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/chainactivity"
	pb "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/orchestrator/v1"
	"github.com/stretchr/testify/require"
	"google.golang.org/protobuf/proto"
)

func TestHostedChainActivityResponse(t *testing.T) {
	tests := []struct {
		name     string
		activity chainactivity.Activity
		want     *pb.ListHostedChainActivityResponse
	}{
		{
			name: "blocks and transactions keep their order and fields",
			activity: chainactivity.Activity{
				Blocks: []chainactivity.Block{
					{Height: 2, Hash: "b2", PrevHash: "b1", MerkleRoot: "m", Time: time.Unix(20, 0), TxCount: 4, SizeBytes: 900, Weight: 3600, Version: 1, Nonce: 9, Bits: 3, Difficulty: 2.5},
					{Height: 1, Hash: "b1", Time: time.Unix(10, 0)},
				},
				Transactions: []chainactivity.Transaction{{Txid: "t1", FeeSats: 226, VSize: 141}},
			},
			want: &pb.ListHostedChainActivityResponse{
				Blocks: []*pb.HostedBlock{
					{Height: 2, Hash: "b2", PrevHash: "b1", MerkleRoot: "m", BlockTime: 20, TxCount: 4, SizeBytes: 900, Weight: 3600, Version: 1, Nonce: 9, Bits: 3, Difficulty: 2.5},
					{Height: 1, Hash: "b1", BlockTime: 10},
				},
				Transactions: []*pb.HostedTransaction{{Txid: "t1", FeeSats: 226, Vsize: 141}},
			},
		},
		{
			name:     "no activity gives an empty answer",
			activity: chainactivity.Activity{},
			want:     &pb.ListHostedChainActivityResponse{Blocks: []*pb.HostedBlock{}, Transactions: []*pb.HostedTransaction{}},
		},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			got := hostedChainActivityResponse(tt.activity)
			require.True(t, proto.Equal(tt.want, got), "got %v", got)
		})
	}
}
