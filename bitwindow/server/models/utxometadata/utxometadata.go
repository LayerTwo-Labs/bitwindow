package utxometadata

import (
	"context"
	"database/sql"
	"errors"
	"fmt"
	"time"

	sq "github.com/Masterminds/squirrel"
	"github.com/samber/lo"

	database "github.com/LayerTwo-Labs/sidesail/bitwindow/server/database"
)

type Entry struct {
	Outpoint string `db:"outpoint"`
	IsFrozen bool   `db:"is_frozen"`
	Label    string `db:"label"`
}

// Set saves the freeze mark and the label of a coin of walletID. A nil value
// keeps the stored one. A coin that another wallet labelled moves to walletID
// without that label; its freeze mark stays.
func Set(ctx context.Context, db *sql.DB, walletID, outpoint string, isFrozen *bool, label *string) error {
	if walletID == "" {
		return errors.New("set utxo metadata: no wallet")
	}
	now := time.Now().Unix()
	_, err := db.ExecContext(ctx, `
		INSERT INTO utxo_metadata (wallet_id, outpoint, is_frozen, label, created_at, updated_at)
		VALUES (?1, ?2, COALESCE(?3, 0), COALESCE(?4, ''), ?5, ?5)
		ON CONFLICT(outpoint) DO UPDATE SET
			is_frozen = COALESCE(?3, is_frozen),
			label = COALESCE(?4, CASE WHEN wallet_id IS NULL OR wallet_id = ?1 THEN label ELSE '' END),
			wallet_id = ?1,
			updated_at = excluded.updated_at`,
		walletID, outpoint, isFrozen, label, now,
	)
	return err
}

// Get retrieves the metadata walletID sees for specific outpoints, or for all
// of them when outpoints is empty. A wallet sees the labels it set and the
// labels saved before coins had a wallet. It sees each freeze, because every
// send leaves a frozen coin alone.
func Get(ctx context.Context, db *sql.DB, walletID string, outpoints []string) (map[string]Entry, error) {
	own := sq.Or{sq.Eq{"wallet_id": walletID}, sq.Eq{"wallet_id": nil}}
	ownSQL, ownArgs, err := own.ToSql()
	if err != nil {
		return nil, fmt.Errorf("build wallet filter: %w", err)
	}
	builder := sq.
		Select("outpoint", "is_frozen").
		Column(sq.Expr("CASE WHEN "+ownSQL+" THEN label ELSE '' END AS label", ownArgs...)).
		From("utxo_metadata").
		Where(sq.Or{own, sq.Eq{"is_frozen": true}}).
		PlaceholderFormat(sq.Question)
	if len(outpoints) > 0 {
		builder = builder.Where(sq.Eq{"outpoint": outpoints})
	}
	query, args := builder.MustSql()

	entries, err := database.Select[Entry](ctx, db, query, args...)
	if err != nil {
		return nil, fmt.Errorf("query utxo metadata: %w", err)
	}
	return lo.KeyBy(entries, func(e Entry) string { return e.Outpoint }), nil
}

// FrozenOutpoints names every outpoint the user froze in any wallet, as txid:vout.
func FrozenOutpoints(ctx context.Context, db *sql.DB) ([]string, error) {
	return database.Select[string](ctx, db,
		`SELECT outpoint FROM utxo_metadata WHERE is_frozen = 1`,
	)
}

// SetFrozen marks the freeze outpoints frozen and the thaw outpoints not frozen.
// A new frozen outpoint belongs to no wallet.
func SetFrozen(ctx context.Context, db *sql.DB, freeze, thaw []string) error {
	tx, err := db.BeginTx(ctx, nil)
	if err != nil {
		return fmt.Errorf("begin: %w", err)
	}
	defer tx.Rollback() //nolint:errcheck
	now := time.Now().Unix()
	for _, outpoint := range freeze {
		if _, err := tx.ExecContext(ctx, `
			INSERT INTO utxo_metadata (outpoint, is_frozen, label, created_at, updated_at)
			VALUES (?1, 1, '', ?2, ?2)
			ON CONFLICT(outpoint) DO UPDATE SET is_frozen = 1, updated_at = excluded.updated_at`,
			outpoint, now,
		); err != nil {
			return fmt.Errorf("freeze %s: %w", outpoint, err)
		}
	}
	for _, outpoint := range thaw {
		if _, err := tx.ExecContext(ctx,
			`UPDATE utxo_metadata SET is_frozen = 0, updated_at = ?2 WHERE outpoint = ?1`,
			outpoint, now,
		); err != nil {
			return fmt.Errorf("unfreeze %s: %w", outpoint, err)
		}
	}
	if err := tx.Commit(); err != nil {
		return fmt.Errorf("commit: %w", err)
	}
	return nil
}
