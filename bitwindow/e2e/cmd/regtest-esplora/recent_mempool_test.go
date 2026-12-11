package main

import (
	"fmt"
	"reflect"
	"testing"
)

func TestRecentMempool(t *testing.T) {
	stateWith := func(n int) *chainState {
		st := &chainState{txs: map[string]*tx{}}
		for i := range n {
			id := fmt.Sprintf("t%02d", i)
			st.txs[id] = &tx{TxID: id, Fee: int64(100 + i), Weight: 561, Vout: []vout{{Value: 1000}, {Value: 50}}}
			st.mempool = append(st.mempool, id)
		}
		return st
	}
	tests := []struct {
		name string
		st   *chainState
		want []recentTx
	}{
		{name: "an empty mempool gives an empty list", st: stateWith(0), want: []recentTx{}},
		{
			name: "rows come last first with fee, vsize and value",
			st:   stateWith(2),
			want: []recentTx{{TxID: "t01", Fee: 101, VSize: 141, Value: 1050}, {TxID: "t00", Fee: 100, VSize: 141, Value: 1050}},
		},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			if got := recentMempool(tt.st); !reflect.DeepEqual(got, tt.want) {
				t.Fatalf("recentMempool() = %+v, want %+v", got, tt.want)
			}
		})
	}
	t.Run("a large mempool gives the last ten", func(t *testing.T) {
		got := recentMempool(stateWith(15))
		if len(got) != recentMempoolLimit || got[0].TxID != "t14" || got[9].TxID != "t05" {
			t.Fatalf("recentMempool() = %+v, want t14 down to t05", got)
		}
	})
}
