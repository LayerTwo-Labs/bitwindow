package engines

import (
	"context"
	"encoding/json"
	"net"
	"net/http"
	"net/http/httptest"
	"strconv"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/rs/zerolog"
	"github.com/stretchr/testify/require"

	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/sidechain"
)

type revealCall struct {
	method string
	params string
}

type fakeTruthcoinNode struct {
	mu      sync.Mutex
	answers map[string]string
	errors  map[string]string
	// paramErrors fails each call whose params hold the key.
	paramErrors map[string]string
	calls       []revealCall
}

func (f *fakeTruthcoinNode) serve(t *testing.T) sidechain.Node {
	t.Helper()
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		var req struct {
			ID     json.RawMessage `json:"id"`
			Method string          `json:"method"`
			Params json.RawMessage `json:"params"`
		}
		if err := json.NewDecoder(r.Body).Decode(&req); err != nil {
			http.Error(w, err.Error(), http.StatusBadRequest)
			return
		}
		f.mu.Lock()
		f.calls = append(f.calls, revealCall{req.Method, string(req.Params)})
		answer, message := f.answers[req.Method], f.errors[req.Method]
		for key, m := range f.paramErrors {
			if strings.Contains(string(req.Params), key) {
				message = m
			}
		}
		f.mu.Unlock()

		w.Header().Set("Content-Type", "application/json")
		if message != "" {
			quoted, _ := json.Marshal(message)
			_, _ = w.Write([]byte(`{"jsonrpc":"2.0","id":` + string(req.ID) + `,"error":{"code":-32000,"message":` + string(quoted) + `}}`))
			return
		}
		if answer == "" {
			answer = "null"
		}
		_, _ = w.Write([]byte(`{"jsonrpc":"2.0","id":` + string(req.ID) + `,"result":` + answer + `}`))
	}))
	t.Cleanup(srv.Close)

	host, portText, err := net.SplitHostPort(srv.Listener.Addr().String())
	require.NoError(t, err)
	port, err := strconv.Atoi(portText)
	require.NoError(t, err)
	return sidechain.NewJSONRPCProxy(host, port)
}

func (f *fakeTruthcoinNode) set(method, answer string) {
	f.mu.Lock()
	defer f.mu.Unlock()
	f.answers[method] = answer
}

func (f *fakeTruthcoinNode) callCount() int {
	f.mu.Lock()
	defer f.mu.Unlock()
	return len(f.calls)
}

func (f *fakeTruthcoinNode) reveals() []string {
	f.mu.Lock()
	defer f.mu.Unlock()
	var params []string
	for _, c := range f.calls {
		if c.method == "vote_reveal" {
			params = append(params, c.params)
		}
	}
	return params
}

// Voting period 7 has closed and still takes reveals.
func sealedBallotNode() *fakeTruthcoinNode {
	return &fakeTruthcoinNode{answers: map[string]string{
		"decision_status": `{"is_testing_mode":true,"blocks_per_period":20,"current_period":8}`,
		"vote_period":     `{"period_id":7,"status":"Closed","decisions":[]}`,
		"voter_addresses": `[{"address":"3dWL5oSH54rxzXbU5RVi7bBkeuWd","votecoin_balance":250000,"total_votes":0,"is_active":false}]`,
		"list_mempool":    `[]`,
		"vote_list":       `[]`,
		"vote_reveal":     `"revealtx"`,
	}}
}

func TestBallotRevealRevealsASealedBallot(t *testing.T) {
	f := sealedBallotNode()

	txids, err := revealBallots(context.Background(), f.serve(t), 8)
	require.NoError(t, err)
	require.Equal(t, []string{"revealtx"}, txids)
	require.Equal(t, []string{`[7,null,"3dWL5oSH54rxzXbU5RVi7bBkeuWd"]`}, f.reveals())
}

func TestBallotRevealAsksForTheLastPeriod(t *testing.T) {
	f := sealedBallotNode()

	_, err := revealBallots(context.Background(), f.serve(t), 8)
	require.NoError(t, err)
	require.Equal(t, revealCall{"vote_period", `[7]`}, f.calls[0])
}

func TestBallotRevealSkipsARevealedBallot(t *testing.T) {
	f := sealedBallotNode()
	f.answers["vote_list"] = `[{"voter_address":"3dWL5oSH54rxzXbU5RVi7bBkeuWd","decision_id":"00060001","vote_value":1.0,"period_id":7,"block_height":90,"txid":"","is_batch_vote":false}]`

	txids, err := revealBallots(context.Background(), f.serve(t), 8)
	require.NoError(t, err)
	require.Empty(t, txids)
	require.Empty(t, f.reveals())
}

func TestBallotRevealSkipsARevealInTheMempool(t *testing.T) {
	f := sealedBallotNode()
	f.answers["list_mempool"] = `[{"txid":"aa","size":200,"raw":"","tx":{"inputs":[],"outputs":[],"proof":null,"data":{"RevealBallot":{"voter":"3dWL5oSH54rxzXbU5RVi7bBkeuWd","voting_period":7,"votes":[],"salt":[]}}}}]`

	txids, err := revealBallots(context.Background(), f.serve(t), 8)
	require.NoError(t, err)
	require.Empty(t, txids)
	require.Empty(t, f.reveals())
}

func TestBallotRevealSkipsAVoterWithNoBallot(t *testing.T) {
	f := sealedBallotNode()
	f.errors = map[string]string{"vote_reveal": "No sealed ballot for period 7"}

	txids, err := revealBallots(context.Background(), f.serve(t), 8)
	require.NoError(t, err)
	require.Empty(t, txids)
}

func TestBallotRevealReturnsARevealError(t *testing.T) {
	f := sealedBallotNode()
	f.errors = map[string]string{"vote_reveal": "This wallet does not hold the sealed ballot for period 7"}

	_, err := revealBallots(context.Background(), f.serve(t), 8)
	require.ErrorContains(t, err, "does not hold the sealed ballot")
}

func TestBallotRevealDoesNothingOutsideARevealWindow(t *testing.T) {
	f := sealedBallotNode()
	f.answers["vote_period"] = `{"period_id":7,"status":"Resolved","decisions":[]}`

	txids, err := revealBallots(context.Background(), f.serve(t), 8)
	require.NoError(t, err)
	require.Empty(t, txids)
	require.Len(t, f.calls, 1)
}

func TestBallotRevealTriesEveryVoter(t *testing.T) {
	f := sealedBallotNode()
	f.answers["voter_addresses"] = `[{"address":"voterA"},{"address":"voterB"},{"address":"voterC"}]`
	f.paramErrors = map[string]string{
		`"voterA"]`: "This wallet does not hold the sealed ballot for period 7",
		`"voterB"]`: "Voting period 7 is not revealing",
	}

	txids, err := revealBallots(context.Background(), f.serve(t), 8)
	require.Equal(t, []string{"revealtx"}, txids)
	require.ErrorContains(t, err, "ballot of voterA in period 7: rpc error -32000: This wallet does not hold the sealed ballot")
	require.ErrorContains(t, err, "ballot of voterB in period 7: rpc error -32000: Voting period 7 is not revealing")
	require.Len(t, f.reveals(), 3)
}

type runningNode struct {
	node sidechain.Node
}

func (r runningNode) RunningSidechainNode(name string) (sidechain.Node, bool, error) {
	if name != "truthcoin" || r.node == nil {
		return nil, false, nil
	}
	return r.node, true, nil
}

func TestBallotRevealWaitsForTheMainchainSync(t *testing.T) {
	f := sealedBallotNode()
	f.answers["mainchain_sync_progress"] = `{"phase":"headers","done":1,"total":2,"tip_height":2}`
	e := NewBallotRevealEngine(zerolog.Nop(), runningNode{f.serve(t)}, revealOn)

	require.NoError(t, e.tick(context.Background()))
	require.Empty(t, f.reveals())
}

func TestBallotRevealTickReveals(t *testing.T) {
	f := sealedBallotNode()
	f.answers["mainchain_sync_progress"] = idleSync
	e := NewBallotRevealEngine(zerolog.Nop(), runningNode{f.serve(t)}, revealOn)

	require.NoError(t, e.tick(context.Background()))
	require.Len(t, f.reveals(), 1)
}

func TestBallotRevealSkipsAStoppedNode(t *testing.T) {
	e := NewBallotRevealEngine(zerolog.Nop(), runningNode{}, revealOn)

	require.NoError(t, e.tick(context.Background()))
}

func revealOn() bool { return true }

func TestBallotRevealPassesOnEachNewTipInTestingMode(t *testing.T) {
	f := sealedBallotNode()
	f.answers["mainchain_sync_progress"] = idleSync
	f.answers["getblockcount"] = `5`
	e := NewBallotRevealEngine(zerolog.Nop(), runningNode{f.serve(t)}, revealOn)
	start := time.Now()

	require.NoError(t, e.poll(context.Background(), start))
	require.Len(t, f.reveals(), 1)
	require.NoError(t, e.poll(context.Background(), start.Add(ballotRevealTipPoll)))
	require.Len(t, f.reveals(), 2)
	require.NoError(t, e.poll(context.Background(), start.Add(2*ballotRevealTipPoll)))
	require.Len(t, f.reveals(), 2)

	f.set("getblockcount", `6`)
	require.NoError(t, e.poll(context.Background(), start.Add(3*ballotRevealTipPoll)))
	require.Len(t, f.reveals(), 3)
}

func TestBallotRevealWaitsForTheTickOutsideTestingMode(t *testing.T) {
	f := sealedBallotNode()
	f.answers["mainchain_sync_progress"] = idleSync
	f.answers["decision_status"] = `{"is_testing_mode":false,"current_period":8}`
	f.answers["getblockcount"] = `5`
	e := NewBallotRevealEngine(zerolog.Nop(), runningNode{f.serve(t)}, revealOn)
	start := time.Now()

	require.NoError(t, e.poll(context.Background(), start))
	calls := f.callCount()
	require.NoError(t, e.poll(context.Background(), start.Add(ballotRevealTipPoll)))
	require.Equal(t, calls, f.callCount())

	require.NoError(t, e.poll(context.Background(), start.Add(ballotRevealTickInterval)))
	require.Len(t, f.reveals(), 2)
}

func TestBallotRevealDoesNothingWhenTurnedOff(t *testing.T) {
	f := sealedBallotNode()
	f.answers["mainchain_sync_progress"] = idleSync
	e := NewBallotRevealEngine(zerolog.Nop(), runningNode{f.serve(t)}, func() bool { return false })

	require.NoError(t, e.tick(context.Background()))
	require.Empty(t, f.calls)
}
