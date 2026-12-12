package wallet

import (
	"encoding/json"
	"testing"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

func TestWalletTransactionReplaced(t *testing.T) {
	const listed = `[
		{"txid": "old", "category": "send", "confirmations": 0, "mempoolconflicts": ["new"]},
		{"txid": "new", "category": "send", "confirmations": 0, "mempoolconflicts": []},
		{"txid": "gone", "category": "send", "confirmations": -1, "mempoolconflicts": []},
		{"txid": "mined", "category": "send", "confirmations": 2}
	]`
	var txs []WalletTransaction
	require.NoError(t, json.Unmarshal([]byte(listed), &txs))

	replaced := map[string]bool{}
	for _, tx := range txs {
		replaced[tx.TxID] = tx.Replaced()
	}
	assert.Equal(t, map[string]bool{"old": true, "new": false, "gone": false, "mined": false}, replaced)
}

func TestWalletTransactionReplacement(t *testing.T) {
	const listed = `[
		{"txid": "bumped", "category": "send", "confirmations": -1, "walletconflicts": ["bump"], "replaced_by_txid": "bump"},
		{"txid": "pushed-out", "category": "send", "confirmations": 0, "mempoolconflicts": ["rival"], "walletconflicts": ["rival"]},
		{"txid": "lost", "category": "send", "confirmations": -1, "walletconflicts": ["also-lost", "winner"], "mempoolconflicts": []},
		{"txid": "also-lost", "category": "send", "confirmations": -1, "walletconflicts": ["lost", "winner"]},
		{"txid": "mined", "category": "send", "confirmations": 2, "walletconflicts": []},
		{"txid": "waits", "category": "send", "confirmations": 0, "walletconflicts": ["rival"], "mempoolconflicts": []}
	]`
	var txs []WalletTransaction
	require.NoError(t, json.Unmarshal([]byte(listed), &txs))

	live := func(txid string) bool { return txid != "lost" && txid != "also-lost" }
	got := map[string]string{}
	for _, tx := range txs {
		got[tx.TxID] = tx.Replacement(live)
	}
	assert.Equal(t, map[string]string{
		"bumped":     "bump",
		"pushed-out": "rival",
		"lost":       "winner",
		"also-lost":  "winner",
		"mined":      "",
		"waits":      "",
	}, got)
}

func TestWalletTransactionReplacementSkipsDeadConflicts(t *testing.T) {
	a := WalletTransaction{TxID: "a", Confirmations: -1, WalletConflicts: []string{"b"}}
	b := WalletTransaction{TxID: "b", Confirmations: -1, WalletConflicts: []string{"a"}}
	dead := func(string) bool { return false }
	assert.Empty(t, a.Replacement(dead))
	assert.Empty(t, b.Replacement(dead))
}

func TestWalletTxRowsKeepTheReplacement(t *testing.T) {
	const tx = `{"txid": "old", "confirmations": -1, "walletconflicts": ["new"], "replaced_by_txid": "new",
		"details": [{"category": "send", "amount": -0.1, "vout": 0}]}`
	var wtx WalletTx
	require.NoError(t, json.Unmarshal([]byte(tx), &wtx))

	rows := wtx.Rows()
	require.Len(t, rows, 1)
	assert.Equal(t, "new", rows[0].Replacement(func(string) bool { return true }))
}

func TestWalletTransactionReplaces(t *testing.T) {
	const listed = `[
		{"txid": "mined", "category": "receive", "confirmations": 1, "walletconflicts": ["old"]},
		{"txid": "pending", "category": "receive", "confirmations": 0, "walletconflicts": ["old"]},
		{"txid": "replaced", "category": "send", "confirmations": 0, "walletconflicts": ["new"], "mempoolconflicts": ["new"]},
		{"txid": "conflicted", "category": "send", "confirmations": -1, "walletconflicts": ["new"]},
		{"txid": "abandoned", "category": "send", "confirmations": 0, "abandoned": true, "walletconflicts": ["new"]}
	]`
	var txs []WalletTransaction
	require.NoError(t, json.Unmarshal([]byte(listed), &txs))
	dropped := WalletTransaction{TxID: "dropped", Confirmations: 0, WalletConflicts: []string{"new"}, NotInMempool: true}

	got := map[string][]string{}
	for _, tx := range append(txs, dropped) {
		got[tx.TxID] = tx.Replaces()
	}
	assert.Equal(t, map[string][]string{
		"mined":      {"old"},
		"pending":    {"old"},
		"replaced":   nil,
		"conflicted": nil,
		"abandoned":  nil,
		"dropped":    nil,
	}, got)
}
