package solana

import (
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"testing"
)

func TestLamportsToSats(t *testing.T) {
	for lamports, sats := range map[uint64]uint64{0: 0, 9: 0, 10: 1, 2_500_000_000: 250_000_000, 1_000_000_000: 100_000_000} {
		if got := LamportsToSats(lamports); got != sats {
			t.Errorf("LamportsToSats(%d) = %d, want %d", lamports, got, sats)
		}
	}
}

func TestBalanceAsksForTheConfirmedBalance(t *testing.T) {
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		var req struct {
			Method string `json:"method"`
			Params []json.RawMessage
		}
		if err := json.NewDecoder(r.Body).Decode(&req); err != nil {
			t.Fatal(err)
		}
		if r.Method != http.MethodPost || req.Method != "getBalance" || len(req.Params) != 2 {
			t.Errorf("request %s %s %d params", r.Method, req.Method, len(req.Params))
		}
		if string(req.Params[0]) != `"HAgk14JpMQLgt6rVgv7cBQFJWFto5Dqxi472uT3DKpqk"` || string(req.Params[1]) != `{"commitment":"confirmed"}` {
			t.Errorf("params %s %s", req.Params[0], req.Params[1])
		}
		_, _ = w.Write([]byte(`{"jsonrpc":"2.0","result":{"context":{"slot":5},"value":2500000000},"id":1}`))
	}))
	defer srv.Close()
	lamports, err := Balance(context.Background(), srv.Client(), srv.URL, "HAgk14JpMQLgt6rVgv7cBQFJWFto5Dqxi472uT3DKpqk")
	if err != nil {
		t.Fatal(err)
	}
	if lamports != 2_500_000_000 {
		t.Errorf("lamports %d", lamports)
	}
}

func TestParseBalanceReturnsTheRPCError(t *testing.T) {
	if _, err := ParseBalance([]byte(`{"jsonrpc":"2.0","error":{"code":-32602,"message":"Invalid param"},"id":1}`)); err == nil {
		t.Fatal("no error")
	}
}
