package wallet

import (
	"bytes"
	"context"
	"errors"
	"fmt"

	"github.com/btcsuite/btcd/txscript"
	"github.com/btcsuite/btcd/wire"
)

// AddressUnspent reports the UTXOs of an address the wallet does not own —
// a cheque address, whose coins have been given away. Each value comes from the
// raw funding tx, which must hash to its txid and pay the address.
func (p *ElectrumBackend) AddressUnspent(ctx context.Context, address string) ([]UTXO, int, error) {
	// An address from another network would silently return nothing, so reject
	// it against the params the electrum server is being asked about.
	addr, err := DecodeAddress(address, p.params())
	if err != nil {
		return nil, 0, fmt.Errorf("address %s is not valid on this network: %w", address, err)
	}
	pkScript, err := txscript.PayToAddrScript(addr)
	if err != nil {
		return nil, 0, fmt.Errorf("create script for %s: %w", address, err)
	}

	utxos, err := p.client.AddressUTXOs(ctx, address)
	if err != nil {
		return nil, 0, err
	}
	tip, err := p.client.TipHeight(ctx)
	if err != nil {
		return nil, 0, err
	}

	for _, u := range utxos {
		tip = max(tip, heightFor(u.Status))
	}

	prevTxs := map[string]*wire.MsgTx{}
	out := make([]UTXO, 0, len(utxos))
	for _, u := range utxos {
		prevTx, ok := prevTxs[u.TxID]
		if !ok {
			rawHex, err := p.client.TxHex(ctx, u.TxID)
			if err != nil {
				return nil, 0, fmt.Errorf("get tx %s: %w", u.TxID, err)
			}
			if prevTx, err = decodeTxWithID(u.TxID, rawHex); err != nil {
				return nil, 0, err
			}
			prevTxs[u.TxID] = prevTx
		}
		value, err := checkedOutputValue(prevTx, u.TxID, u.Vout, pkScript)
		if err != nil {
			return nil, 0, err
		}
		out = append(out, UTXO{
			TxID:          u.TxID,
			Vout:          u.Vout,
			Address:       address,
			Amount:        float64(value) / 1e8,
			Confirmations: confsFor(u.Status, tip),
			Solvable:      true,
			ReceivedAt:    u.Status.BlockTime,
		})
	}
	return out, tip, nil
}

// checkedOutputValue reads the value of output vout from the raw tx, and
// refuses an output that does not pay pkScript.
func checkedOutputValue(tx *wire.MsgTx, txid string, vout int, pkScript []byte) (int64, error) {
	if vout < 0 || vout >= len(tx.TxOut) {
		return 0, fmt.Errorf("tx %s has no output %d", txid, vout)
	}
	out := tx.TxOut[vout]
	if !bytes.Equal(out.PkScript, pkScript) {
		return 0, fmt.Errorf("output %s:%d does not pay the address", txid, vout)
	}
	return out.Value, nil
}

// SpentOutput is an output that paid an address, and the transaction that
// spends it.
type SpentOutput struct {
	TxID      string
	Vout      int
	ValueSats int64
	SpentBy   string
	// SpentByHeight is the block that confirmed SpentBy, 0 while it is unconfirmed.
	SpentByHeight uint32
}

// AddressSpends lists each output of address that a transaction spends,
// unconfirmed spends included.
func (p *ElectrumBackend) AddressSpends(ctx context.Context, address string) ([]SpentOutput, error) {
	if _, err := DecodeAddress(address, p.params()); err != nil {
		return nil, fmt.Errorf("address %s is not valid on this network: %w", address, err)
	}
	history, err := p.client.AddressTxs(ctx, address)
	if err != nil {
		return nil, err
	}
	var spent []SpentOutput
	for _, tx := range history {
		for _, in := range tx.Vin {
			if in.Prevout == nil || in.Prevout.ScriptPubKeyAddress != address {
				continue
			}
			spent = append(spent, SpentOutput{
				TxID:          in.TxID,
				Vout:          in.Vout,
				ValueSats:     in.Prevout.Value,
				SpentBy:       tx.TxID,
				SpentByHeight: uint32(heightFor(tx.Status)),
			})
		}
	}
	return spent, nil
}

// HasTransaction reports whether the electrum chain source holds txid, in a
// block or in the mempool. Only an answer of "no such transaction" gives false.
func (p *ElectrumBackend) HasTransaction(ctx context.Context, txid string) (bool, error) {
	_, err := p.Chain().GetRawTransaction(ctx, txid)
	switch {
	case errors.Is(err, ErrTxNotFound):
		return false, nil
	case err != nil:
		return false, err
	}
	return true, nil
}

// BroadcastRaw sends a signed transaction over the electrum chain source,
// regardless of which backend the active wallet uses.
func (p *ElectrumBackend) BroadcastRaw(ctx context.Context, txHex string) (string, error) {
	return p.client.Broadcast(ctx, txHex)
}

// AddressUnspent routes to the electrum backend: a cheque's funding is chain
// data about an address, not wallet state.
func (e *WalletEngine) AddressUnspent(ctx context.Context, address string) ([]UTXO, int, error) {
	eb, err := e.electrumBackend()
	if err != nil {
		return nil, 0, err
	}
	return eb.AddressUnspent(ctx, address)
}

// AddressSpends routes to the electrum backend, as AddressUnspent does.
func (e *WalletEngine) AddressSpends(ctx context.Context, address string) ([]SpentOutput, error) {
	eb, err := e.electrumBackend()
	if err != nil {
		return nil, err
	}
	return eb.AddressSpends(ctx, address)
}

// HasTransaction routes to the electrum backend, as AddressUnspent does.
func (e *WalletEngine) HasTransaction(ctx context.Context, txid string) (bool, error) {
	eb, err := e.electrumBackend()
	if err != nil {
		return false, err
	}
	return eb.HasTransaction(ctx, txid)
}

// BroadcastRaw sends a transaction over the electrum chain source.
func (e *WalletEngine) BroadcastRaw(ctx context.Context, txHex string) (string, error) {
	eb, err := e.electrumBackend()
	if err != nil {
		return "", err
	}
	return eb.BroadcastRaw(ctx, txHex)
}

// TxHexFrom gives the raw hex of txid from src. The error wraps ErrTxNotFound
// only when every source answers that the chain holds no such transaction.
func TxHexFrom(ctx context.Context, src ChainDataSource, txid string) (string, error) {
	rawHex, err := src.TxHex(ctx, txid)
	if err != nil {
		return "", esploraTxError(err, txid)
	}
	return rawHex, nil
}
