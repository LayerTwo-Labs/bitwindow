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
}

func (e *InsufficientFundsError) Error() string {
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
