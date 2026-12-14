package wallet

import (
	"context"
	"database/sql"
	"errors"
	"fmt"
	"slices"
)

type sqlExecer interface {
	ExecContext(ctx context.Context, query string, args ...any) (sql.Result, error)
}

func insertSpends(ctx context.Context, db sqlExecer, network, walletID string, tx EsploraTx) error {
	for _, in := range tx.Vin {
		if in.IsCoinbase {
			continue
		}
		if _, err := db.ExecContext(ctx,
			`INSERT OR IGNORE INTO electrum_spends (network, wallet_id, txid, prev_txid, prev_vout) VALUES (?,?,?,?,?)`,
			network, walletID, tx.TxID, in.TxID, in.Vout); err != nil {
			return fmt.Errorf("save the coins %s spends: %w", tx.TxID, err)
		}
	}
	return nil
}

// saveSpends stores the coins that each unconfirmed tx of txs spends.
func (s *Service) saveSpends(ctx context.Context, network, walletID string, txs []EsploraTx) error {
	db := s.db()
	if db == nil {
		return errors.New("the wallet database is not open")
	}
	for _, tx := range txs {
		if err := insertSpends(ctx, db, network, walletID, tx); err != nil {
			return err
		}
	}
	return nil
}

// replacedTxs maps each tx of live to the stored txs it took the place of:
// txs that live does not hold and that spent a coin the live tx spends.
func (s *Service) replacedTxs(ctx context.Context, network, walletID string, live map[string]EsploraTx) (map[string][]string, error) {
	db := s.db()
	if db == nil {
		return nil, errors.New("the wallet database is not open")
	}
	spender := make(map[string]string)
	for _, tx := range live {
		for _, in := range tx.Vin {
			if !in.IsCoinbase {
				spender[fmt.Sprintf("%s:%d", in.TxID, in.Vout)] = tx.TxID
			}
		}
	}
	rows, err := db.QueryContext(ctx,
		`SELECT txid, prev_txid, prev_vout FROM electrum_spends WHERE network = ? AND wallet_id = ?`,
		network, walletID)
	if err != nil {
		return nil, fmt.Errorf("list replaced transactions: %w", err)
	}
	defer rows.Close() //nolint:errcheck
	out := make(map[string][]string)
	for rows.Next() {
		var txid, prevTxID string
		var prevVout int
		if err := rows.Scan(&txid, &prevTxID, &prevVout); err != nil {
			return nil, fmt.Errorf("list replaced transactions: %w", err)
		}
		if _, ok := live[txid]; ok {
			continue
		}
		winner, ok := spender[fmt.Sprintf("%s:%d", prevTxID, prevVout)]
		if ok && !slices.Contains(out[winner], txid) {
			out[winner] = append(out[winner], txid)
		}
	}
	if err := rows.Err(); err != nil {
		return nil, fmt.Errorf("list replaced transactions: %w", err)
	}
	for _, replaced := range out {
		slices.Sort(replaced)
	}
	return out, nil
}
