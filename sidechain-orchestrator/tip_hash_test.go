package orchestrator

import (
	"context"
	"testing"

	"github.com/stretchr/testify/require"
)

type fixedBlockchainInfo struct{ info *MainchainBlockchainInfo }

func (f fixedBlockchainInfo) Fetch(context.Context) (*MainchainBlockchainInfo, error) {
	return f.info, nil
}

func TestGetSyncStatus_MainchainCarriesTheTipHash(t *testing.T) {
	o := newTestOrchestrator(t)
	o.bitcoindInfo = &CachedConnection[*MainchainBlockchainInfo]{
		inner: fixedBlockchainInfo{&MainchainBlockchainInfo{Blocks: 102, Headers: 102, Time: 1000, BestBlockHash: "b102"}},
	}

	out, err := o.GetSyncStatus(context.Background())
	require.NoError(t, err)

	require.Equal(t, int64(102), out.Mainchain.Blocks)
	require.Equal(t, "b102", out.Mainchain.Hash)
}
