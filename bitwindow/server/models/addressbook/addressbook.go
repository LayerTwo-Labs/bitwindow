package addressbook

import (
	"context"
	"database/sql"
	"errors"
	"fmt"
	"time"

	"github.com/mattn/go-sqlite3"

	database "github.com/LayerTwo-Labs/sidesail/bitwindow/server/database"
	pb "github.com/LayerTwo-Labs/sidesail/bitwindow/server/gen/bitwindowd/v1"
)

// ErrDuplicateAddress is the error of Create when the book holds the address
// and direction.
var ErrDuplicateAddress = errors.New("address book already holds this address and direction")

// ErrOtherWallet is the error of Upsert when another wallet owns the receive address.
var ErrOtherWallet = errors.New("the address belongs to another wallet")

type Entry struct {
	ID        int64     `db:"id"`
	Label     string    `db:"label"`
	Address   string    `db:"address"`
	Direction Direction `db:"direction"`
	WalletID  *string   `db:"wallet_id"`
	CreatedAt time.Time `db:"created_at"`
}

type Direction string

const (
	DirectionSend    Direction = "send"
	DirectionReceive Direction = "receive"
)

func Create(ctx context.Context, db *sql.DB, walletID *string, label, address string, direction Direction) error {
	_, err := db.ExecContext(ctx,
		`INSERT INTO address_book (wallet_id, label, address, direction) VALUES (?, ?, ?, ?)`,
		walletID, label, address, direction)
	var sqliteErr sqlite3.Error
	if errors.As(err, &sqliteErr) && sqliteErr.ExtendedCode == sqlite3.ErrConstraintUnique {
		return ErrDuplicateAddress
	}
	return err
}

// Upsert adds an entry, or sets the label of the entry that holds the address
// and direction. An entry with no wallet takes walletID. The entry of another
// wallet stays as it is, and Upsert returns ErrOtherWallet.
func Upsert(ctx context.Context, db *sql.DB, walletID *string, label, address string, direction Direction) error {
	res, err := db.ExecContext(ctx,
		`INSERT INTO address_book (wallet_id, label, address, direction) VALUES (?, ?, ?, ?)
		ON CONFLICT(address, direction) DO UPDATE SET label = excluded.label,
			wallet_id = COALESCE(address_book.wallet_id, excluded.wallet_id)
		WHERE excluded.wallet_id IS NULL OR address_book.wallet_id IS NULL OR address_book.wallet_id = excluded.wallet_id`,
		walletID, label, address, direction)
	if err != nil {
		return fmt.Errorf("upsert address book entry: %w", err)
	}
	changed, err := res.RowsAffected()
	if err != nil {
		return fmt.Errorf("upsert address book entry: %w", err)
	}
	if changed == 0 {
		return ErrOtherWallet
	}
	return nil
}

// List returns the entries that walletID sees: each send entry, and the
// receive entries of walletID or of no wallet.
func List(ctx context.Context, db *sql.DB, walletID string) ([]Entry, error) {
	return database.Select[Entry](ctx, db, `SELECT id, label, address, direction, COALESCE(wallet_id, '') AS wallet_id, created_at
		FROM address_book
		WHERE direction = ? OR wallet_id IS NULL OR wallet_id = ?
		ORDER BY id`, DirectionSend, walletID)
}

// ListAll returns the entries of every wallet.
func ListAll(ctx context.Context, db *sql.DB) ([]Entry, error) {
	return database.Select[Entry](ctx, db, `SELECT id, label, address, direction, COALESCE(wallet_id, '') AS wallet_id, created_at FROM address_book ORDER BY id`)
}

// LabelsByAddress maps each address that walletID sees to the label of its first entry.
func LabelsByAddress(ctx context.Context, db *sql.DB, walletID string) (map[string]string, error) {
	entries, err := List(ctx, db, walletID)
	if err != nil {
		return nil, err
	}
	labels := make(map[string]string, len(entries))
	for _, entry := range entries {
		if _, ok := labels[entry.Address]; !ok {
			labels[entry.Address] = entry.Label
		}
	}
	return labels, nil
}

func UpdateLabel(ctx context.Context, db *sql.DB, id int64, newLabel string) error {
	return database.CheckOne(db.ExecContext(ctx,
		`UPDATE address_book SET label = ? WHERE id = ?`,
		newLabel, id))
}

func Delete(ctx context.Context, db *sql.DB, id int64) error {
	return database.CheckOne(db.ExecContext(ctx,
		`DELETE FROM address_book WHERE id = ?`,
		id))
}

func DirectionFromProto(d pb.Direction) (Direction, error) {
	switch d {
	case pb.Direction_DIRECTION_SEND:
		return DirectionSend, nil
	case pb.Direction_DIRECTION_RECEIVE:
		return DirectionReceive, nil
	case pb.Direction_DIRECTION_UNSPECIFIED:
		fallthrough
	default:
		return "", fmt.Errorf("invalid direction: %s", d)
	}
}

func DirectionToProto(d Direction) pb.Direction {
	switch d {
	case DirectionSend:
		return pb.Direction_DIRECTION_SEND
	case DirectionReceive:
		return pb.Direction_DIRECTION_RECEIVE
	default:
		return pb.Direction_DIRECTION_UNSPECIFIED
	}
}
