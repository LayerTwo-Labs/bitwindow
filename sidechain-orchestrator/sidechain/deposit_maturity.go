package sidechain

import (
	"context"
	"encoding/json"
	"fmt"
	"sync"

	commonpb "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/cusf/common/v1"
	enforcerpb "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/cusf/mainchain/v1"
	enforcerrpc "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/cusf/mainchain/v1/mainchainv1connect"
	"google.golang.org/protobuf/types/known/wrapperspb"
)

// DepositMaturityBlocks is the number of mainchain blocks on top of a deposit
// before a sidechain lets the wallet spend it.
const DepositMaturityBlocks = 50

// DepositMaturity finds the deposits of one sidechain slot that are not
// mature yet.
type DepositMaturity struct {
	validator func() (enforcerrpc.ValidatorServiceClient, error)
	slot      uint32
	blocks    func() uint32
	mu        sync.Mutex
	tip       string
	immature  map[string]uint32
}

// NewDepositMaturity reads deposits through the enforcer validator. blocks
// gives the mainchain blocks a deposit waits on the network the node runs.
func NewDepositMaturity(validator func() (enforcerrpc.ValidatorServiceClient, error), slot uint32, blocks func() uint32) *DepositMaturity {
	return &DepositMaturity{validator: validator, slot: slot, blocks: blocks}
}

// Immature returns the mainchain blocks until each immature deposit becomes
// spendable, by its outpoint as "txid:vout".
func (m *DepositMaturity) Immature(ctx context.Context) (map[string]uint32, error) {
	if m == nil || m.validator == nil {
		return nil, fmt.Errorf("read deposit maturity: no validator")
	}
	m.mu.Lock()
	defer m.mu.Unlock()
	validator, err := m.validator()
	if err != nil {
		return nil, err
	}
	chainTip, err := validator.GetChainTip(ctx, &enforcerpb.GetChainTipRequest{})
	if err != nil {
		return nil, err
	}
	tip := chainTip.GetBlockHeaderInfo().GetBlockHash().GetHex().GetValue()
	tipHeight := chainTip.GetBlockHeaderInfo().GetHeight()
	if tip == "" {
		return nil, fmt.Errorf("read deposit maturity: no mainchain tip")
	}
	if m.immature != nil && m.tip == tip {
		return m.immature, nil
	}
	blocks := m.blocks()
	immature := make(map[string]uint32)
	from := tip
	remaining := blocks
	for remaining > 0 {
		ancestors := remaining - 1
		resp, err := validator.GetBlockInfo(ctx, &enforcerpb.GetBlockInfoRequest{
			BlockHash:   &commonpb.ReverseHex{Hex: wrapperspb.String(from)},
			SidechainId: wrapperspb.UInt32(m.slot), MaxAncestors: &ancestors,
		})
		if err != nil {
			return nil, err
		}
		if len(resp.GetInfos()) == 0 {
			return nil, fmt.Errorf("read deposit maturity: no block %s", from)
		}
		oldest := resp.GetInfos()[0].GetHeaderInfo()
		for _, info := range resp.GetInfos() {
			header := info.GetHeaderInfo()
			if header.GetHeight() < oldest.GetHeight() {
				oldest = header
			}
			if tipHeight-header.GetHeight() >= blocks {
				continue
			}
			for _, event := range info.GetBlockInfo().GetEvents() {
				if deposit := event.GetDeposit(); deposit != nil {
					point := deposit.GetOutpoint()
					immature[fmt.Sprintf("%s:%d", point.GetTxid().GetHex().GetValue(), point.GetVout().GetValue())] = header.GetHeight() + blocks - tipHeight
				}
			}
		}
		if oldest.GetHeight() == 0 || tipHeight-oldest.GetHeight() >= blocks-1 {
			break
		}
		remaining = blocks - (tipHeight - oldest.GetHeight() + 1)
		from = oldest.GetPrevBlockHash().GetHex().GetValue()
	}
	m.tip = tip
	m.immature = immature
	return immature, nil
}

// WalletCoins sums the wallet coins in get_wallet_utxos form. spendable leaves
// out withdrawals and immature deposits; immature holds the immature deposits.
func (m *DepositMaturity) WalletCoins(ctx context.Context, coins json.RawMessage) (spendable, immature int64, err error) {
	var rows []struct {
		Outpoint struct {
			Deposit *string `json:"Deposit"`
		} `json:"outpoint"`
		Output struct {
			Content json.RawMessage `json:"content"`
		} `json:"output"`
	}
	if err := json.Unmarshal(coins, &rows); err != nil {
		return 0, 0, fmt.Errorf("read the wallet coins: %w", err)
	}
	var pending map[string]uint32
	for _, row := range rows {
		if IsWithdrawal(row.Output.Content) {
			continue
		}
		value := OutputValueSats(row.Output.Content)
		if row.Outpoint.Deposit != nil {
			if pending == nil {
				if pending, err = m.Immature(ctx); err != nil {
					return 0, 0, err
				}
			}
			if _, ok := pending[*row.Outpoint.Deposit]; ok {
				immature += value
				continue
			}
		}
		spendable += value
	}
	return spendable, immature, nil
}

// MarkWalletCoins marks each immature deposit in coins, in get_wallet_utxos
// form, with "spendable": false and its "l1_blocks_left".
func (m *DepositMaturity) MarkWalletCoins(ctx context.Context, coins json.RawMessage) (json.RawMessage, error) {
	var rows []map[string]json.RawMessage
	if err := json.Unmarshal(coins, &rows); err != nil {
		return nil, fmt.Errorf("read the wallet coins: %w", err)
	}
	var immature map[string]uint32
	for _, row := range rows {
		var point struct {
			Deposit *string `json:"Deposit"`
		}
		if err := json.Unmarshal(row["outpoint"], &point); err != nil {
			return nil, fmt.Errorf("read the wallet coins: %w", err)
		}
		if point.Deposit == nil {
			continue
		}
		if immature == nil {
			var err error
			if immature, err = m.Immature(ctx); err != nil {
				return nil, err
			}
		}
		blocks, ok := immature[*point.Deposit]
		if !ok {
			continue
		}
		row["spendable"] = json.RawMessage("false")
		row["l1_blocks_left"] = json.RawMessage(fmt.Sprintf("%d", blocks))
	}
	if immature == nil {
		return coins, nil
	}
	return json.Marshal(rows)
}
