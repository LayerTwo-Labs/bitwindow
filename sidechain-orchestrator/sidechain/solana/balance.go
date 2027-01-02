package solana

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
)

// LamportsPerSat is the lamports in one satoshi: 1 SOL is 1 BTC.
const LamportsPerSat = 10

// LamportsToSats returns the whole satoshis in lamports.
func LamportsToSats(lamports uint64) uint64 {
	return lamports / LamportsPerSat
}

// Balance returns the confirmed lamports of address from the Solana JSON-RPC
// at rpcURL.
func Balance(ctx context.Context, client *http.Client, rpcURL, address string) (uint64, error) {
	body, err := json.Marshal(map[string]any{
		"jsonrpc": "2.0",
		"id":      1,
		"method":  "getBalance",
		"params":  []any{address, map[string]string{"commitment": "confirmed"}},
	})
	if err != nil {
		return 0, fmt.Errorf("encode the getBalance request: %w", err)
	}
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, rpcURL, bytes.NewReader(body))
	if err != nil {
		return 0, fmt.Errorf("make the getBalance request: %w", err)
	}
	req.Header.Set("Content-Type", "application/json")
	resp, err := client.Do(req)
	if err != nil {
		return 0, fmt.Errorf("call the Solana RPC: %w", err)
	}
	defer resp.Body.Close() //nolint:errcheck // read-only body
	raw, err := io.ReadAll(io.LimitReader(resp.Body, 1<<16))
	if err != nil {
		return 0, fmt.Errorf("read the Solana RPC answer: %w", err)
	}
	if resp.StatusCode != http.StatusOK {
		return 0, fmt.Errorf("the Solana RPC answered HTTP %d", resp.StatusCode)
	}
	return ParseBalance(raw)
}

// ParseBalance returns the lamports of a getBalance answer.
func ParseBalance(raw []byte) (uint64, error) {
	var answer struct {
		Result *struct {
			Value uint64 `json:"value"`
		} `json:"result"`
		Error *struct {
			Code    int    `json:"code"`
			Message string `json:"message"`
		} `json:"error"`
	}
	if err := json.Unmarshal(raw, &answer); err != nil {
		return 0, fmt.Errorf("parse the Solana RPC answer: %w", err)
	}
	if answer.Error != nil {
		return 0, fmt.Errorf("the Solana RPC answered %d: %s", answer.Error.Code, answer.Error.Message)
	}
	if answer.Result == nil {
		return 0, fmt.Errorf("the Solana RPC answer holds no result")
	}
	return answer.Result.Value, nil
}
