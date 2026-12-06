package consolidation

import (
	"context"
	"crypto/rand"
	"database/sql"
	"encoding/hex"
	"errors"
	"fmt"
	"time"

	"github.com/samber/lo"

	"github.com/LayerTwo-Labs/sidesail/bitwindow/server/database"
)

type Status int

const (
	StatusQueued Status = iota + 1
	StatusSending
	StatusPending
	StatusConfirmed
	StatusFailed
	StatusStopped
)

// Run is one transaction of a consolidation.
type Run struct {
	ID          string `db:"id"`
	Status      Status `db:"status"`
	Vbytes      int64  `db:"vbytes"`
	OutputSats  int64  `db:"output_sats"`
	Address     string `db:"address"`
	Txid        string `db:"txid"`
	Error       string `db:"error"`
	CoinsFrozen bool   `db:"coins_frozen"`
	// Outpoints names the coins the run spends, as txid:vout.
	Outpoints []string `db:"-"`
}

var (
	// ErrCoinsFrozen is returned when a replace drops a run that holds frozen coins.
	ErrCoinsFrozen = errors.New("a consolidation run still holds frozen coins")
	// ErrUnknownRun is returned when no run has the id.
	ErrUnknownRun = errors.New("unknown consolidation run")
)

// Store provides DB access for consolidation runs.
type Store struct {
	db *sql.DB
}

func NewStore(db *sql.DB) *Store {
	return &Store{db: db}
}

// List returns the runs of a wallet in plan order.
func (s *Store) List(ctx context.Context, walletID string) ([]Run, error) {
	runs, err := database.Select[Run](ctx, s.db, `
		SELECT id, status, vbytes, output_sats, address, txid, error, coins_frozen
		FROM consolidation_runs WHERE wallet_id = ? ORDER BY position`, walletID)
	if err != nil {
		return nil, fmt.Errorf("list runs: %w", err)
	}
	for i := range runs {
		runs[i].Outpoints, err = database.Select[string](ctx, s.db,
			`SELECT outpoint FROM consolidation_coins WHERE run_id = ? ORDER BY rowid`, runs[i].ID)
		if err != nil {
			return nil, fmt.Errorf("list coins of run %s: %w", runs[i].ID, err)
		}
	}
	return runs, nil
}

// Replace drops the runs of the wallet, stores the new ones and freezes their
// coins. It returns the runs with their ids.
func (s *Store) Replace(ctx context.Context, walletID string, runs []Run) ([]Run, error) {
	saved := make([]Run, 0, len(runs))
	err := s.inTx(ctx, func(tx *sql.Tx) error {
		frozen, err := database.Select[string](ctx, tx,
			`SELECT id FROM consolidation_runs WHERE wallet_id = ? AND coins_frozen = 1`, walletID)
		if err != nil {
			return fmt.Errorf("read the frozen runs: %w", err)
		}
		if len(frozen) > 0 {
			return ErrCoinsFrozen
		}
		if err := deleteRuns(ctx, tx, walletID); err != nil {
			return err
		}
		for position, run := range runs {
			if run.ID, err = newID(); err != nil {
				return err
			}
			if err := insert(ctx, tx, walletID, position, run); err != nil {
				return err
			}
			saved = append(saved, run)
		}
		return nil
	})
	return saved, err
}

// Save updates the run, and the freeze marks of its coins when they change.
func (s *Store) Save(ctx context.Context, run Run) error {
	return s.inTx(ctx, func(tx *sql.Tx) error {
		wasFrozen, err := database.Get[bool](ctx, tx,
			`SELECT coins_frozen FROM consolidation_runs WHERE id = ?`, run.ID)
		if errors.Is(err, sql.ErrNoRows) {
			return fmt.Errorf("run %s: %w", run.ID, ErrUnknownRun)
		}
		if err != nil {
			return fmt.Errorf("read run %s: %w", run.ID, err)
		}
		if _, err := tx.ExecContext(ctx, `
			UPDATE consolidation_runs
			SET status = ?, vbytes = ?, output_sats = ?, address = ?, txid = ?, error = ?, coins_frozen = ?
			WHERE id = ?`,
			run.Status, run.Vbytes, run.OutputSats, run.Address, run.Txid, run.Error, run.CoinsFrozen, run.ID,
		); err != nil {
			return fmt.Errorf("update run %s: %w", run.ID, err)
		}
		if wasFrozen == run.CoinsFrozen {
			return nil
		}
		return mark(ctx, tx, run.ID, run.CoinsFrozen)
	})
}

// Drop deletes the runs of the wallet and unfreezes the coins they hold.
func (s *Store) Drop(ctx context.Context, walletID string) error {
	return s.inTx(ctx, func(tx *sql.Tx) error {
		ids, err := database.Select[string](ctx, tx,
			`SELECT id FROM consolidation_runs WHERE wallet_id = ? AND coins_frozen = 1`, walletID)
		if err != nil {
			return fmt.Errorf("read the frozen runs: %w", err)
		}
		for _, id := range ids {
			if err := mark(ctx, tx, id, false); err != nil {
				return err
			}
		}
		return deleteRuns(ctx, tx, walletID)
	})
}

func (s *Store) inTx(ctx context.Context, fn func(tx *sql.Tx) error) error {
	tx, err := s.db.BeginTx(ctx, nil)
	if err != nil {
		return fmt.Errorf("begin: %w", err)
	}
	defer database.SafeDefer(ctx, tx.Rollback)
	if err := fn(tx); err != nil {
		return err
	}
	if err := tx.Commit(); err != nil {
		return fmt.Errorf("commit: %w", err)
	}
	return nil
}

func insert(ctx context.Context, tx *sql.Tx, walletID string, position int, run Run) error {
	if _, err := tx.ExecContext(ctx, `
		INSERT INTO consolidation_runs
			(id, wallet_id, position, status, vbytes, output_sats, address, txid, error, coins_frozen)
		VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
		run.ID, walletID, position, run.Status, run.Vbytes, run.OutputSats, run.Address, run.Txid, run.Error, run.CoinsFrozen,
	); err != nil {
		return fmt.Errorf("insert run: %w", err)
	}
	for _, outpoint := range lo.Uniq(run.Outpoints) {
		if _, err := tx.ExecContext(ctx,
			`INSERT INTO consolidation_coins (run_id, outpoint) VALUES (?, ?)`, run.ID, outpoint,
		); err != nil {
			return fmt.Errorf("insert coin %s: %w", outpoint, err)
		}
	}
	if !run.CoinsFrozen {
		return nil
	}
	return mark(ctx, tx, run.ID, true)
}

// mark sets the freeze mark of each coin of the run and keeps its label.
func mark(ctx context.Context, tx *sql.Tx, runID string, frozen bool) error {
	if _, err := tx.ExecContext(ctx, `
		INSERT INTO utxo_metadata (wallet_id, outpoint, is_frozen, label, created_at, updated_at)
		SELECT r.wallet_id, c.outpoint, ?1, '', ?2, ?2
		FROM consolidation_coins c JOIN consolidation_runs r ON r.id = c.run_id
		WHERE c.run_id = ?3
		ON CONFLICT(outpoint) DO UPDATE SET
			is_frozen = excluded.is_frozen,
			wallet_id = COALESCE(utxo_metadata.wallet_id, excluded.wallet_id),
			updated_at = excluded.updated_at`,
		frozen, time.Now().Unix(), runID,
	); err != nil {
		return fmt.Errorf("mark the coins of run %s: %w", runID, err)
	}
	return nil
}

func deleteRuns(ctx context.Context, tx *sql.Tx, walletID string) error {
	if _, err := tx.ExecContext(ctx, `
		DELETE FROM consolidation_coins
		WHERE run_id IN (SELECT id FROM consolidation_runs WHERE wallet_id = ?)`, walletID,
	); err != nil {
		return fmt.Errorf("delete coins: %w", err)
	}
	if _, err := tx.ExecContext(ctx, `DELETE FROM consolidation_runs WHERE wallet_id = ?`, walletID); err != nil {
		return fmt.Errorf("delete runs: %w", err)
	}
	return nil
}

func newID() (string, error) {
	buf := make([]byte, 8)
	if _, err := rand.Read(buf); err != nil {
		return "", fmt.Errorf("generate run id: %w", err)
	}
	return hex.EncodeToString(buf), nil
}
