package wallet

import (
	"context"
	"fmt"
)

// KeyUse is what one address received and holds.
type KeyUse struct {
	Used        bool
	BalanceSats int64 // unconfirmed coins included
}

func (p *CoreBackend) KeyUse(ctx context.Context, walletID string, addresses []string) (map[string]KeyUse, error) {
	received, err := p.ListReceivedByAddress(ctx, walletID)
	if err != nil {
		return nil, err
	}
	listed := make(map[string]ReceivedByAddress, len(received))
	for _, r := range received {
		listed[r.Address] = r
	}
	out := make(map[string]KeyUse, len(addresses))
	var unlisted []string
	for _, address := range addresses {
		r, ok := listed[address]
		if !ok {
			unlisted = append(unlisted, address)
			continue
		}
		out[address] = KeyUse{Used: len(r.TxIDs) > 0, BalanceSats: r.BalanceSats}
	}
	// Core watches a range of keys, and lists only the ones it gave out or saw paid.
	owned, err := p.OwnedAddresses(ctx, walletID, unlisted)
	if err != nil {
		return nil, err
	}
	for address := range owned {
		out[address] = KeyUse{}
	}
	return out, nil
}

// KeyUse asks the chain for each address past the gap that the scan walks.
func (p *ElectrumBackend) KeyUse(ctx context.Context, walletID string, addresses []string) (map[string]KeyUse, error) {
	scan, err := p.scanWallet(ctx, walletID)
	if err != nil {
		return nil, err
	}
	// The scan falls back to its cache when the server is down; old use must not show as current.
	if _, err := p.client.TipHeight(ctx); err != nil {
		return nil, err
	}
	immature, err := p.immatureCoinbase(ctx, scan)
	if err != nil {
		return nil, err
	}
	held := heldSats(scan, immature)
	out := make(map[string]KeyUse, len(addresses))
	for _, address := range addresses {
		if scan.owns(address) {
			out[address] = KeyUse{Used: scan.byAddr[address].stats.Used(), BalanceSats: held[address]}
			continue
		}
		stats, err := p.client.AddressStats(ctx, address)
		if err != nil {
			return nil, fmt.Errorf("address stats %s: %w", address, err)
		}
		balance := stats.ChainStats.FundedTxoSum + stats.MempoolStats.FundedTxoSum -
			stats.ChainStats.SpentTxoSum - stats.MempoolStats.SpentTxoSum
		out[address] = KeyUse{Used: stats.Used(), BalanceSats: int64(balance)}
	}
	return out, nil
}
