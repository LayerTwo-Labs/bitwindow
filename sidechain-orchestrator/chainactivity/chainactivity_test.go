package chainactivity

import (
	"context"
	"net/http"
	"net/http/httptest"
	"testing"
	"time"

	"github.com/stretchr/testify/require"
)

func TestParseBlocks(t *testing.T) {
	tests := []struct {
		name    string
		body    string
		want    []Block
		wantErr bool
	}{
		{
			name: "a block keeps its header fields",
			body: `[{"id":"00ab","height":974512,"version":536870912,"timestamp":1765464720,"tx_count":3,"size":1024,"weight":4000,"merkle_root":"mr","previousblockhash":"00aa","mediantime":1765464000,"nonce":7,"bits":486604799,"difficulty":1.5}]`,
			want: []Block{{
				Height: 974512, Hash: "00ab", PrevHash: "00aa", MerkleRoot: "mr",
				Time: time.Unix(1765464720, 0).UTC(), TxCount: 3, SizeBytes: 1024, Weight: 4000,
				Version: 536870912, Nonce: 7, Bits: 486604799, Difficulty: 1.5,
			}},
		},
		{name: "an empty list gives no blocks", body: `[]`, want: []Block{}},
		{name: "a block with no hash is an error", body: `[{"height":1}]`, wantErr: true},
		{name: "a body that is not a list is an error", body: `{"error":"x"}`, wantErr: true},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			got, err := ParseBlocks([]byte(tt.body))
			if tt.wantErr {
				require.Error(t, err)
				return
			}
			require.NoError(t, err)
			require.Equal(t, tt.want, got)
		})
	}
}

func TestParseMempoolRecent(t *testing.T) {
	tests := []struct {
		name    string
		body    string
		want    []Transaction
		wantErr bool
	}{
		{
			name: "each transaction keeps its fee and size",
			body: `[{"txid":"t1","fee":226,"vsize":141,"value":5000},{"txid":"t2","fee":452,"vsize":110,"value":1}]`,
			want: []Transaction{{Txid: "t1", FeeSats: 226, VSize: 141}, {Txid: "t2", FeeSats: 452, VSize: 110}},
		},
		{name: "an empty mempool gives no transactions", body: `[]`, want: []Transaction{}},
		{name: "a transaction with no txid is an error", body: `[{"fee":1}]`, wantErr: true},
		{name: "a body that is not JSON is an error", body: `not json`, wantErr: true},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			got, err := ParseMempoolRecent([]byte(tt.body))
			if tt.wantErr {
				require.Error(t, err)
				return
			}
			require.NoError(t, err)
			require.Equal(t, tt.want, got)
		})
	}
}

func TestFetch(t *testing.T) {
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		switch r.URL.Path {
		case "/api/blocks":
			_, _ = w.Write([]byte(`[{"id":"00ab","height":2,"timestamp":10}]`))
		case "/api/mempool/recent":
			_, _ = w.Write([]byte(`[{"txid":"t1","fee":5,"vsize":100}]`))
		default:
			http.NotFound(w, r)
		}
	}))
	defer srv.Close()

	got, err := Fetch(context.Background(), srv.Client(), srv.URL+"/api/")
	require.NoError(t, err)
	require.Equal(t, []Block{{Height: 2, Hash: "00ab", Time: time.Unix(10, 0).UTC()}}, got.Blocks)
	require.Equal(t, []Transaction{{Txid: "t1", FeeSats: 5, VSize: 100}}, got.Transactions)
}

func TestFetchReportsAFailedAnswer(t *testing.T) {
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		http.Error(w, "down", http.StatusBadGateway)
	}))
	defer srv.Close()

	_, err := Fetch(context.Background(), srv.Client(), srv.URL)
	require.ErrorContains(t, err, "502")
}

func TestParseTxFee(t *testing.T) {
	tests := []struct {
		name    string
		body    string
		want    int64
		wantErr bool
	}{
		{name: "the fee is in sats", body: `{"txid":"t1","fee":2012,"weight":760}`, want: 2012},
		{name: "a zero fee is a fee", body: `{"txid":"t1","fee":0}`, want: 0},
		{name: "a transaction with no fee is an error", body: `{"txid":"t1"}`, wantErr: true},
		{name: "a body that is not JSON is an error", body: `not json`, wantErr: true},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			got, err := ParseTxFee([]byte(tt.body))
			if tt.wantErr {
				require.Error(t, err)
				return
			}
			require.NoError(t, err)
			require.Equal(t, tt.want, got)
		})
	}
}

func TestRawBlockAndTxFee(t *testing.T) {
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		switch r.URL.Path {
		case "/block/00ab/raw":
			_, _ = w.Write([]byte{0x01, 0x02})
		case "/tx/t1":
			_, _ = w.Write([]byte(`{"txid":"t1","fee":564}`))
		default:
			http.NotFound(w, r)
		}
	}))
	defer srv.Close()

	raw, err := RawBlock(context.Background(), srv.Client(), srv.URL+"/", "00ab")
	require.NoError(t, err)
	require.Equal(t, []byte{0x01, 0x02}, raw)

	fee, err := TxFee(context.Background(), srv.Client(), srv.URL, "t1")
	require.NoError(t, err)
	require.Equal(t, int64(564), fee)

	_, err = TxFee(context.Background(), srv.Client(), srv.URL, "t2")
	require.ErrorContains(t, err, "404")
}
