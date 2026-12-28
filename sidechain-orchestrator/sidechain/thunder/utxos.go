package thunder

import (
	"encoding/json"
	"fmt"
)

// Utxo is one get_utxos entry, with the JSON the node sent for it.
type Utxo struct {
	JSON json.RawMessage
	// Kind is the OutPoint variant: Regular, Coinbase, Deposit or UnsuccessfulWithdrawal.
	Kind    string
	Txid    string
	Vout    uint32
	Address string
	// ValueSats is zero for a withdrawal output.
	ValueSats int64
}

// ParseUtxos parses a get_utxos result.
func ParseUtxos(raw json.RawMessage) ([]Utxo, error) {
	var entries []json.RawMessage
	if err := json.Unmarshal(raw, &entries); err != nil {
		return nil, fmt.Errorf("decode get_utxos: %w", err)
	}
	out := make([]Utxo, 0, len(entries))
	for _, entry := range entries {
		var p pointedOutput
		if err := json.Unmarshal(entry, &p); err != nil {
			return nil, fmt.Errorf("decode utxo %s: %w", entry, err)
		}
		txid, vout, ok := p.OutPoint.id()
		if !ok {
			return nil, fmt.Errorf("utxo %s has an unknown outpoint", entry)
		}
		out = append(out, Utxo{
			JSON:      entry,
			Kind:      p.OutPoint.kind(),
			Txid:      txid,
			Vout:      vout,
			Address:   p.Output.Address,
			ValueSats: p.Output.Content.valueSats(),
		})
	}
	return out, nil
}

func (o outPoint) kind() string {
	switch {
	case o.Regular != nil:
		return "Regular"
	case o.Coinbase != nil:
		return "Coinbase"
	case o.Deposit != nil:
		return "Deposit"
	case o.UnsuccessfulWithdrawal != nil:
		return "UnsuccessfulWithdrawal"
	default:
		return ""
	}
}
