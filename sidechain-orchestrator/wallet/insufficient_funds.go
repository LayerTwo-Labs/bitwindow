package wallet

import (
	"context"
	"errors"
	"fmt"
	"strings"

	"connectrpc.com/connect/v2"
	"github.com/samber/lo"
)

// InsufficientFundsError is a send that costs more than the coins it can spend.
type InsufficientFundsError struct {
	// NeedSats is the cost of the send. Zero when the backend does not report it.
	NeedSats int64
	// HaveSats is the value of the coins the send can spend.
	HaveSats int64
	// SelectedCoins is true when the send can spend only the coins the caller selected.
	SelectedCoins bool
	// HeldSats is the value of the coins that saved transactions, frozen coins and bids hold.
	HeldSats int64
	// PendingSats is the value of the unconfirmed coins that another wallet sent.
	PendingSats int64
}

func (e *InsufficientFundsError) Error() string {
	text := e.shortfall()
	if e.HeldSats > 0 {
		text += fmt.Sprintf(" Saved transactions and frozen coins hold %d sats.", e.HeldSats)
	}
	if e.PendingSats > 0 {
		text += fmt.Sprintf(" %d sats wait for 1 confirmation.", e.PendingSats)
	}
	return text
}

func (e *InsufficientFundsError) shortfall() string {
	switch {
	case e.SelectedCoins && e.NeedSats <= 0:
		return fmt.Sprintf("not enough coins. The send and its fee cost more than the %d sats that the selected coins hold.", e.HaveSats)
	case e.SelectedCoins:
		return fmt.Sprintf("not enough coins. The send costs %d sats, and the selected coins hold %d sats.", e.NeedSats, e.HaveSats)
	case e.NeedSats <= 0:
		return fmt.Sprintf("not enough coins. The send and its fee cost more than the %d sats that the wallet can spend.", e.HaveSats)
	default:
		return fmt.Sprintf("not enough coins. The send costs %d sats, and the wallet can spend %d sats.", e.NeedSats, e.HaveSats)
	}
}

// NewInsufficientFundsError returns the error of a send that costs needSats
// when the wallet can spend haveSats.
func NewInsufficientFundsError(needSats, haveSats int64) error {
	return failedPrecondition(&InsufficientFundsError{NeedSats: needSats, HaveSats: haveSats})
}

func selectedCoinsTooFew(needSats, haveSats int64) error {
	return failedPrecondition(&InsufficientFundsError{NeedSats: needSats, HaveSats: haveSats, SelectedCoins: true})
}

func failedPrecondition(err error) error {
	return connect.NewError(connect.CodeFailedPrecondition, err.Error()).WithCause(err)
}

// isCoreInsufficientFunds reports the error that Core gives when its own coin
// selection finds too few coins: -4 from the fund calls, -6 from the send calls.
func isCoreInsufficientFunds(err error) bool {
	var rpcErr *rpcError
	return errors.As(err, &rpcErr) &&
		(rpcErr.Code == -4 || rpcErr.Code == -6) &&
		strings.HasPrefix(rpcErr.Message, "Insufficient funds")
}

// coreFundError gives the error of a Core call that funds a send. Core does not
// tell the cost of the send, so the error holds only the value it could spend:
// the pinned inputs when it may add no other coins, else the selectable coins.
func (p *CoreBackend) coreFundError(ctx context.Context, walletID, name, action string, inputs []RawInput, err error) error {
	if !isCoreInsufficientFunds(err) {
		return fmt.Errorf("%s: %w", action, err)
	}
	if len(inputs) > 0 {
		required := lo.Map(inputs, func(in RawInput, _ int) RequiredInput { return RequiredInput{TxID: in.TxID, Vout: in.Vout} })
		haveSats, valueErr := p.requiredInputValueSats(ctx, name, required)
		if valueErr != nil {
			return fmt.Errorf("%s: %w", action, errors.Join(err, valueErr))
		}
		return failedPrecondition(&InsufficientFundsError{HaveSats: haveSats, SelectedCoins: true})
	}
	coins, listErr := p.selectableCoins(ctx, walletID)
	if listErr != nil {
		return fmt.Errorf("%s: %w", action, errors.Join(err, listErr))
	}
	return NewInsufficientFundsError(0, lo.SumBy(coins, func(c orderedCoin[UTXO]) int64 { return c.sats }))
}

// ExplainShortfall adds to a shortfall of the whole wallet the value of the
// coins the wallet holds but no send can spend now. A coin in pinned is part
// of the send already. Other errors pass through.
func (s *Service) ExplainShortfall(
	ctx context.Context, backend Backend, walletID string, pinned []RequiredInput, err error,
) error {
	var short *InsufficientFundsError
	if !errors.As(err, &short) || short.SelectedCoins {
		return err
	}
	utxos, listErr := backend.ListUnspent(ctx, walletID)
	if listErr != nil {
		return errors.Join(err, fmt.Errorf("list unspent: %w", listErr))
	}
	frozen, frozenErr := s.FrozenCoins(ctx, walletID, lo.Map(utxos, func(u UTXO, _ int) Outpoint {
		return Outpoint{TxID: u.TxID, Vout: u.Vout, Confirmed: u.Confirmations > 0}
	}))
	if frozenErr != nil {
		return errors.Join(err, frozenErr)
	}
	inSend := lo.SliceToMap(pinned, func(in RequiredInput) (string, bool) {
		return Outpoint{TxID: in.TxID, Vout: in.Vout}.Key(), true
	})
	explained := *short
	for _, u := range utxos {
		key := Outpoint{TxID: u.TxID, Vout: u.Vout}.Key()
		switch {
		case !u.Spendable && !u.Solvable, inSend[key]:
		case frozen[key]:
			explained.HeldSats += utxoSats(u)
		case !u.Safe:
			explained.PendingSats += utxoSats(u)
		}
	}
	return failedPrecondition(&explained)
}
