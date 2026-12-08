package api

import (
	"io"
	"testing"
	"time"

	"github.com/rs/zerolog"
	"github.com/stretchr/testify/require"

	orchestrator "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator"
	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/chaindata"
	pb "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/orchestrator/v1"
)

func TestReportCoreCallMarksWalletReadsStaleForAWrite(t *testing.T) {
	orch := orchestrator.New(t.TempDir(), "regtest", t.TempDir(), []orchestrator.BinaryConfig{}, zerolog.New(io.Discard))
	walletChanges := orch.ChainData().Subscribe(t.Context(), chaindata.KindWallet)
	h := NewHandler(orch)

	_, err := h.ReportCoreCall(t.Context(), &pb.ReportCoreCallRequest{Method: "getbalances"})
	require.NoError(t, err)
	select {
	case <-walletChanges:
		t.Fatal("a read marked the wallet reads stale")
	case <-time.After(50 * time.Millisecond):
	}

	_, err = h.ReportCoreCall(t.Context(), &pb.ReportCoreCallRequest{Method: "abandontransaction"})
	require.NoError(t, err)
	select {
	case <-walletChanges:
	case <-time.After(time.Second):
		t.Fatal("abandontransaction left the wallet reads as they were")
	}
}
