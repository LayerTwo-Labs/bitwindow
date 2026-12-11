// Package chainactivity reads the newest mainchain blocks and mempool
// transactions from a hosted esplora index.
package chainactivity

import (
	"context"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"strings"
	"time"
)

// Block is one mainchain block header.
type Block struct {
	Height     uint32
	Hash       string
	PrevHash   string
	MerkleRoot string
	Time       time.Time
	TxCount    uint32
	SizeBytes  int64
	Weight     int64
	Version    int32
	Nonce      uint32
	Bits       uint32
	Difficulty float64
}

// Transaction is one mempool transaction.
type Transaction struct {
	Txid    string
	FeeSats int64
	VSize   uint32
}

// Activity is the newest blocks, newest first, and the newest mempool transactions.
type Activity struct {
	Blocks       []Block
	Transactions []Transaction
}

type esploraBlock struct {
	ID                string  `json:"id"`
	Height            uint32  `json:"height"`
	Version           int32   `json:"version"`
	Timestamp         int64   `json:"timestamp"`
	TxCount           uint32  `json:"tx_count"`
	Size              int64   `json:"size"`
	Weight            int64   `json:"weight"`
	MerkleRoot        string  `json:"merkle_root"`
	PreviousBlockHash string  `json:"previousblockhash"`
	Nonce             uint32  `json:"nonce"`
	Bits              uint32  `json:"bits"`
	Difficulty        float64 `json:"difficulty"`
}

type esploraMempoolTx struct {
	Txid  string `json:"txid"`
	Fee   int64  `json:"fee"`
	VSize uint32 `json:"vsize"`
}

// ParseBlocks reads the body of an esplora /blocks answer.
func ParseBlocks(body []byte) ([]Block, error) {
	var raw []esploraBlock
	if err := json.Unmarshal(body, &raw); err != nil {
		return nil, fmt.Errorf("decode the blocks: %w", err)
	}
	blocks := make([]Block, 0, len(raw))
	for _, b := range raw {
		if b.ID == "" {
			return nil, fmt.Errorf("block at height %d has no hash", b.Height)
		}
		blocks = append(blocks, Block{
			Height:     b.Height,
			Hash:       b.ID,
			PrevHash:   b.PreviousBlockHash,
			MerkleRoot: b.MerkleRoot,
			Time:       time.Unix(b.Timestamp, 0).UTC(),
			TxCount:    b.TxCount,
			SizeBytes:  b.Size,
			Weight:     b.Weight,
			Version:    b.Version,
			Nonce:      b.Nonce,
			Bits:       b.Bits,
			Difficulty: b.Difficulty,
		})
	}
	return blocks, nil
}

// ParseMempoolRecent reads the body of an esplora /mempool/recent answer.
func ParseMempoolRecent(body []byte) ([]Transaction, error) {
	var raw []esploraMempoolTx
	if err := json.Unmarshal(body, &raw); err != nil {
		return nil, fmt.Errorf("decode the mempool: %w", err)
	}
	txs := make([]Transaction, 0, len(raw))
	for _, tx := range raw {
		if tx.Txid == "" {
			return nil, fmt.Errorf("mempool transaction has no txid")
		}
		txs = append(txs, Transaction{Txid: tx.Txid, FeeSats: tx.Fee, VSize: tx.VSize})
	}
	return txs, nil
}

// Fetch reads the newest blocks and mempool transactions from the esplora at baseURL.
func Fetch(ctx context.Context, client *http.Client, baseURL string) (Activity, error) {
	base := strings.TrimRight(baseURL, "/")
	blocksBody, err := get(ctx, client, base+"/blocks")
	if err != nil {
		return Activity{}, err
	}
	blocks, err := ParseBlocks(blocksBody)
	if err != nil {
		return Activity{}, err
	}
	mempoolBody, err := get(ctx, client, base+"/mempool/recent")
	if err != nil {
		return Activity{}, err
	}
	txs, err := ParseMempoolRecent(mempoolBody)
	if err != nil {
		return Activity{}, err
	}
	return Activity{Blocks: blocks, Transactions: txs}, nil
}

func get(ctx context.Context, client *http.Client, url string) ([]byte, error) {
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, url, nil)
	if err != nil {
		return nil, err
	}
	resp, err := client.Do(req)
	if err != nil {
		return nil, err
	}
	defer resp.Body.Close() //nolint:errcheck // cleanup
	if resp.StatusCode != http.StatusOK {
		return nil, fmt.Errorf("%s answered %s", url, resp.Status)
	}
	return io.ReadAll(io.LimitReader(resp.Body, 1<<20))
}
