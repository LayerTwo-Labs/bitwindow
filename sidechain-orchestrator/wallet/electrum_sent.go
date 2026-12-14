package wallet

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"maps"
	"sort"

	"connectrpc.com/connect/v2"
	"github.com/samber/lo"
)

var _ SendAgainer = (*ElectrumBackend)(nil)

// sentTx is a transaction an Electrum wallet sent: the tx as the wallet built
// it, with the coins it spends, and the signed hex to send it again.
type sentTx struct {
	tx  EsploraTx
	raw string
}

// saveSentTx stores a transaction the wallet is about to send. Its send time
// is the time the wallet first saw it.
func (s *Service) saveSentTx(ctx context.Context, network, walletID string, tx EsploraTx, raw string) error {
	db := s.db()
	if db == nil {
		return errors.New("the wallet database is not open")
	}
	encoded, err := json.Marshal(tx)
	if err != nil {
		return fmt.Errorf("encode sent transaction %s: %w", tx.TxID, err)
	}
	dbTx, err := db.BeginTx(ctx, nil)
	if err != nil {
		return fmt.Errorf("save sent transaction %s: %w", tx.TxID, err)
	}
	defer dbTx.Rollback() //nolint:errcheck
	if _, err := dbTx.ExecContext(ctx,
		`INSERT OR REPLACE INTO electrum_sent (network, wallet_id, txid, raw, tx) VALUES (?,?,?,?,?)`,
		network, walletID, tx.TxID, raw, string(encoded)); err != nil {
		return fmt.Errorf("save sent transaction %s: %w", tx.TxID, err)
	}
	if _, err := dbTx.ExecContext(ctx,
		`INSERT OR IGNORE INTO electrum_seen (network, wallet_id, txid, seen_at) VALUES (?,?,?,?)`,
		network, walletID, tx.TxID, tx.Status.BlockTime); err != nil {
		return fmt.Errorf("save send time of %s: %w", tx.TxID, err)
	}
	if err := insertSpends(ctx, dbTx, network, walletID, tx); err != nil {
		return err
	}
	if err := dbTx.Commit(); err != nil {
		return fmt.Errorf("save sent transaction %s: %w", tx.TxID, err)
	}
	return nil
}

// deleteSentTx removes a transaction that no node took.
func (s *Service) deleteSentTx(ctx context.Context, network, walletID, txid string) error {
	db := s.db()
	if db == nil {
		return errors.New("the wallet database is not open")
	}
	for _, table := range []string{"electrum_sent", "electrum_spends"} {
		if _, err := db.ExecContext(ctx,
			"DELETE FROM "+table+" WHERE network = ? AND wallet_id = ? AND txid = ?",
			network, walletID, txid); err != nil {
			return fmt.Errorf("delete sent transaction %s: %w", txid, err)
		}
	}
	return nil
}

// sentTxs lists the transactions the wallet sent on network, the newest first.
func (s *Service) sentTxs(ctx context.Context, network, walletID string) ([]sentTx, error) {
	db := s.db()
	if db == nil {
		return nil, errors.New("the wallet database is not open")
	}
	rows, err := db.QueryContext(ctx,
		`SELECT raw, tx FROM electrum_sent WHERE network = ? AND wallet_id = ? ORDER BY rowid DESC`, network, walletID)
	if err != nil {
		return nil, fmt.Errorf("list sent transactions: %w", err)
	}
	defer rows.Close() //nolint:errcheck
	var out []sentTx
	for rows.Next() {
		var raw, encoded string
		if err := rows.Scan(&raw, &encoded); err != nil {
			return nil, fmt.Errorf("list sent transactions: %w", err)
		}
		sent := sentTx{raw: raw}
		if err := json.Unmarshal([]byte(encoded), &sent.tx); err != nil {
			return nil, fmt.Errorf("decode a sent transaction: %w", err)
		}
		out = append(out, sent)
	}
	if err := rows.Err(); err != nil {
		return nil, fmt.Errorf("list sent transactions: %w", err)
	}
	return out, nil
}

// firstSeenAt returns when the wallet first saw the unconfirmed txid. A txid
// the wallet did not see before gets at.
func (s *Service) firstSeenAt(ctx context.Context, network, walletID, txid string, at int64) (int64, error) {
	db := s.db()
	if db == nil {
		return 0, errors.New("the wallet database is not open")
	}
	if _, err := db.ExecContext(ctx,
		`INSERT OR IGNORE INTO electrum_seen (network, wallet_id, txid, seen_at) VALUES (?,?,?,?)`,
		network, walletID, txid, at); err != nil {
		return 0, fmt.Errorf("save first seen time of %s: %w", txid, err)
	}
	var seen int64
	if err := db.QueryRowContext(ctx,
		`SELECT seen_at FROM electrum_seen WHERE network = ? AND wallet_id = ? AND txid = ?`,
		network, walletID, txid).Scan(&seen); err != nil {
		return 0, fmt.Errorf("read first seen time of %s: %w", txid, err)
	}
	return seen, nil
}

// droppedSends returns the sends of walletID that the index does not know
// while each coin they spend is still there: the mempool dropped them. A coin
// is still there when the wallet holds it, or when another dropped send makes
// it. Of two sends that spend the same coin, the newer one replaced the older,
// so only the newer one counts. Parents come before their children.
func (p *ElectrumBackend) droppedSends(ctx context.Context, walletID string, scan *electrumScan, known map[string]EsploraTx) ([]sentTx, error) {
	sent, err := p.svc.sentTxs(ctx, p.svc.Network(), walletID)
	if err != nil {
		return nil, err
	}
	candidates := lo.Filter(sent, func(s sentTx, _ int) bool {
		_, ok := known[s.tx.TxID]
		return !ok
	})
	sort.SliceStable(candidates, func(i, j int) bool {
		return candidates[i].tx.Status.BlockTime > candidates[j].tx.Status.BlockTime
	})
	held := make(map[string]bool)
	for _, a := range scan.addrs {
		for _, u := range a.utxos {
			held[fmt.Sprintf("%s:%d", u.TxID, u.Vout)] = true
		}
	}
	ownInputs := func(tx EsploraTx) []string {
		var own []string
		for _, vin := range tx.Vin {
			if vin.Prevout != nil && scan.owns(vin.Prevout.ScriptPubKeyAddress) {
				own = append(own, fmt.Sprintf("%s:%d", vin.TxID, vin.Vout))
			}
		}
		return own
	}

	alive := lo.SliceToMap(candidates, func(s sentTx) (string, bool) { return s.tx.TxID, true })
	for changed := true; changed; {
		changed = false
		there := maps.Clone(held)
		for _, s := range candidates {
			if alive[s.tx.TxID] {
				for vout := range s.tx.Vout {
					there[fmt.Sprintf("%s:%d", s.tx.TxID, vout)] = true
				}
			}
		}
		claimed := make(map[string]bool)
		for _, s := range candidates {
			if !alive[s.tx.TxID] {
				continue
			}
			own := ownInputs(s.tx)
			if len(own) == 0 || lo.SomeBy(own, func(o string) bool { return !there[o] || claimed[o] }) {
				delete(alive, s.tx.TxID)
				changed = true
				break
			}
			for _, o := range own {
				claimed[o] = true
			}
		}
	}

	byID := make(map[string]sentTx, len(alive))
	for _, s := range candidates {
		if alive[s.tx.TxID] {
			byID[s.tx.TxID] = s
		}
	}
	var dropped []sentTx
	placed := make(map[string]bool, len(byID))
	var place func(s sentTx)
	place = func(s sentTx) {
		if placed[s.tx.TxID] {
			return
		}
		placed[s.tx.TxID] = true
		for _, vin := range s.tx.Vin {
			if parent, ok := byID[vin.TxID]; ok {
				place(parent)
			}
		}
		dropped = append(dropped, s)
	}
	for i := len(candidates) - 1; i >= 0; i-- {
		if s, ok := byID[candidates[i].tx.TxID]; ok {
			place(s)
		}
	}
	return dropped, nil
}

// SendAgain gives a dropped send of walletID to the chain source again. The
// dropped sends it spends from go first.
func (p *ElectrumBackend) SendAgain(ctx context.Context, walletID, txid string) error {
	if err := p.requireElectrum(walletID); err != nil {
		return err
	}
	scan, err := p.scanWallet(ctx, walletID)
	if err != nil {
		return err
	}
	dropped, err := p.droppedSends(ctx, walletID, scan, scanTxs(scan))
	if err != nil {
		return err
	}
	byID := lo.KeyBy(dropped, func(s sentTx) string { return s.tx.TxID })
	if _, ok := byID[txid]; !ok {
		return connect.Errorf(connect.CodeFailedPrecondition, "transaction %s is not a dropped send of this wallet", txid)
	}
	family := make(map[string]bool)
	var mark func(id string)
	mark = func(id string) {
		if family[id] {
			return
		}
		family[id] = true
		for _, vin := range byID[id].tx.Vin {
			if _, ok := byID[vin.TxID]; ok {
				mark(vin.TxID)
			}
		}
	}
	mark(txid)
	defer func() {
		p.invalidate(walletID)
		p.svc.notifyChanged()
	}()
	for _, s := range dropped {
		if !family[s.tx.TxID] {
			continue
		}
		if _, err := p.client.Broadcast(ctx, s.raw); err != nil {
			return fmt.Errorf("send %s again: %w", s.tx.TxID, err)
		}
	}
	return nil
}
