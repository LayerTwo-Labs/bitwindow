package engines

import (
	"context"

	"github.com/samber/lo"

	orchpb "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/walletmanager/v1"
)

// ChequeUTXO is one output paying a cheque address.
type ChequeUTXO struct {
	TxID          string
	Vout          int32
	ValueSats     int64
	Confirmations int32
	// Height is the block that confirmed the output, 0 while unconfirmed.
	Height uint32
}

// ChequeSpend is an output that paid a cheque address, and the transaction
// that spends it.
type ChequeSpend struct {
	TxID      string
	Vout      int32
	ValueSats int64
	SpentBy   string
	// SpentHeight is the block that holds SpentBy, 0 while it is unconfirmed.
	SpentHeight uint32
}

// ChequeChain is the chain access a cheque needs: reads of an address the
// wallet does not own, a fee estimate, and a broadcast.
type ChequeChain interface {
	AddressUnspent(ctx context.Context, address string) ([]ChequeUTXO, error)
	// AddressSpends lists each output of an address that a transaction spends.
	AddressSpends(ctx context.Context, address string) ([]ChequeSpend, error)
	// HasTransaction is false only when the chain holds no such transaction,
	// in a block or in the mempool.
	HasTransaction(ctx context.Context, txid string) (bool, error)
	FeeRateSatPerVByte(ctx context.Context, confTarget int32) (float64, error)
	Broadcast(ctx context.Context, txHex string) (string, error)
}

// ElectrumChequeChain reads cheque addresses over the orchestrator's electrum
// backend, which indexes every address — no wallet, no import, no rescan.
type ElectrumChequeChain struct {
	engine *WalletEngine
}

func NewElectrumChequeChain(engine *WalletEngine) *ElectrumChequeChain {
	return &ElectrumChequeChain{engine: engine}
}

func (c *ElectrumChequeChain) AddressUnspent(ctx context.Context, address string) ([]ChequeUTXO, error) {
	utxos, tip, err := c.engine.ChequeAddressUnspent(ctx, address)
	if err != nil {
		return nil, err
	}
	return lo.Map(utxos, func(u *orchpb.AddressUnspentOutput, _ int) ChequeUTXO {
		return ChequeUTXO{
			TxID:          u.Txid,
			Vout:          u.Vout,
			ValueSats:     u.ValueSats,
			Confirmations: u.Confirmations,
			Height:        ConfirmedHeight(tip, u.Confirmations),
		}
	}), nil
}

func (c *ElectrumChequeChain) AddressSpends(ctx context.Context, address string) ([]ChequeSpend, error) {
	spent, err := c.engine.ChequeAddressSpends(ctx, address)
	if err != nil {
		return nil, err
	}
	return lo.Map(spent, func(s *orchpb.AddressSpentOutput, _ int) ChequeSpend {
		return ChequeSpend{TxID: s.Txid, Vout: s.Vout, ValueSats: s.ValueSats, SpentBy: s.SpentByTxid, SpentHeight: s.SpentByHeight}
	}), nil
}

func (c *ElectrumChequeChain) HasTransaction(ctx context.Context, txid string) (bool, error) {
	return c.engine.ChequeHasTransaction(ctx, txid)
}

// ConfirmedHeight is the block that holds a transaction with this many
// confirmations, or 0 while it is unconfirmed.
func ConfirmedHeight(tip, confirmations int32) uint32 {
	if confirmations <= 0 || tip < confirmations {
		return 0
	}
	return uint32(tip - confirmations + 1)
}

func (c *ElectrumChequeChain) FeeRateSatPerVByte(ctx context.Context, confTarget int32) (float64, error) {
	return c.engine.EstimateFeeRate(ctx, confTarget)
}

func (c *ElectrumChequeChain) Broadcast(ctx context.Context, txHex string) (string, error) {
	return c.engine.BroadcastChequeTx(ctx, txHex)
}
