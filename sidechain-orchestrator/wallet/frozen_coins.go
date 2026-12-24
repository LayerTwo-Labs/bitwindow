package wallet

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io/fs"
	"maps"
	"os"
	"path/filepath"
	"slices"
	"strconv"
	"strings"
	"sync"
	"time"

	"github.com/samber/lo"
)

// frozenHold counts the sends of one wallet that hold the frozen coins locked,
// and names the coins the first of them locked. mu runs the lock step of one
// send at a time, so a second send waits for the lock instead of racing it.
type frozenHold struct {
	mu      sync.Mutex
	senders int
	coins   []RawInput
}

// Outpoint names one transaction output, and says whether a block holds it.
type Outpoint struct {
	TxID      string
	Vout      int
	Confirmed bool
}

// Key names the outpoint as txid:vout. A txid is hexadecimal, and a caller can
// spell it in either case, so the key holds one spelling.
func (o Outpoint) Key() string { return fmt.Sprintf("%s:%d", strings.ToLower(o.TxID), o.Vout) }

// FrozenCoinsFunc names the candidates a live BMM bid can take away, keyed
// txid:vout. A coin the bid created dies with a replacement of that bid, and a
// coin the bid spends conflicts with a second spend of it.
type FrozenCoinsFunc func(ctx context.Context, walletID string, candidates []Outpoint) (map[string]bool, error)

// SetFrozenCoins wires the source that names the coins a live BMM bid holds.
// Coin selection leaves those coins alone. A pinned input still spends one,
// because a bid raise has to spend the inputs of the bid it replaces.
func (s *Service) SetFrozenCoins(fn FrozenCoinsFunc) {
	s.mu.Lock()
	defer s.mu.Unlock()
	s.frozenCoins = fn
}

// heldCoinsFile holds the coins a frontend froze, so a restart keeps them.
const heldCoinsFile = "frozen_coins.json"

// SetHeldCoins records the coins a frontend froze. The set replaces the one
// before it, so an unfreeze reaches coin selection too. An outpoint names one
// coin of one wallet, so this one set covers every wallet. A changed set goes
// to disk first, so a failed save keeps the set before it.
func (s *Service) SetHeldCoins(coins []Outpoint) error {
	changed, err := s.setHeldCoins(coins)
	if changed {
		s.notifyChanged()
	}
	return err
}

func (s *Service) setHeldCoins(coins []Outpoint) (bool, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	held := make(map[string]bool, len(coins))
	for _, coin := range coins {
		held[coin.Key()] = true
	}
	if maps.Equal(held, s.heldCoins) {
		return false, nil
	}
	data, err := json.Marshal(slices.Sorted(maps.Keys(held)))
	if err != nil {
		return false, fmt.Errorf("encode the frozen coins: %w", err)
	}
	if err := atomicWriteWithMode(filepath.Join(s.bitwindowDir, heldCoinsFile), data, 0o600); err != nil {
		return false, fmt.Errorf("save the frozen coins: %w", err)
	}
	s.heldCoins = held
	s.holdWrites++
	return true, nil
}

// loadHeldCoins reads the coins a frontend froze before a restart.
func (s *Service) loadHeldCoins() error {
	data, err := os.ReadFile(filepath.Join(s.bitwindowDir, heldCoinsFile))
	if errors.Is(err, fs.ErrNotExist) {
		return nil
	}
	if err != nil {
		return fmt.Errorf("read the frozen coins: %w", err)
	}
	var keys []string
	if err := json.Unmarshal(data, &keys); err != nil {
		return fmt.Errorf("decode the frozen coins: %w", err)
	}
	held := make(map[string]bool, len(keys))
	for _, key := range keys {
		if _, err := ParseOutpointKey(key); err != nil {
			return fmt.Errorf("decode the frozen coins: %w", err)
		}
		held[key] = true
	}
	s.mu.Lock()
	defer s.mu.Unlock()
	s.heldCoins = held
	return nil
}

// ParseOutpointKey reads a txid:vout key.
func ParseOutpointKey(key string) (Outpoint, error) {
	sep := strings.LastIndex(key, ":")
	if sep <= 0 {
		return Outpoint{}, fmt.Errorf("outpoint %q is not a txid:vout", key)
	}
	vout, err := strconv.ParseInt(key[sep+1:], 10, 32)
	if err != nil || vout < 0 {
		return Outpoint{}, fmt.Errorf("outpoint %q is not a txid:vout", key)
	}
	return Outpoint{TxID: key[:sep], Vout: int(vout)}, nil
}

// HeldCoins names the coins a frontend froze.
func (s *Service) HeldCoins() map[string]bool {
	s.mu.RLock()
	defer s.mu.RUnlock()
	return s.heldCoins
}

// SetDraftCoins records the inputs of the saved transactions that wait for a
// broadcast. The set replaces the one before it, so a discard frees its coins.
func (s *Service) SetDraftCoins(coins []Outpoint) {
	drafts := lo.SliceToMap(coins, func(coin Outpoint) (string, bool) { return coin.Key(), true })
	s.mu.Lock()
	changed := !maps.Equal(drafts, s.draftCoins)
	if changed {
		s.draftCoins = drafts
		s.holdWrites++
	}
	s.mu.Unlock()
	if changed {
		s.notifyChanged()
	}
}

// HoldWrites counts the changes of the frozen coins and of the coins of saved transactions.
func (s *Service) HoldWrites() uint64 {
	s.mu.RLock()
	defer s.mu.RUnlock()
	return s.holdWrites
}

// DraftCoins names the inputs of the saved transactions that wait for a broadcast.
func (s *Service) DraftCoins() map[string]bool {
	s.mu.RLock()
	defer s.mu.RUnlock()
	return s.draftCoins
}

// FreezesCoins says whether any source of frozen coins is wired.
func (s *Service) FreezesCoins() bool {
	s.mu.RLock()
	defer s.mu.RUnlock()
	return s.frozenCoins != nil || len(s.heldCoins) > 0 || len(s.draftCoins) > 0
}

// FrozenCoins names the candidates no send may take: the coins a live BMM bid
// holds, the coins a frontend froze, and the inputs of saved transactions. It
// names none while no source is wired.
func (s *Service) FrozenCoins(ctx context.Context, walletID string, candidates []Outpoint) (map[string]bool, error) {
	s.mu.RLock()
	fn := s.frozenCoins
	held := s.heldCoins
	drafts := s.draftCoins
	s.mu.RUnlock()
	if len(candidates) == 0 {
		return nil, nil
	}

	frozen := make(map[string]bool, len(held))
	for _, candidate := range candidates {
		if held[candidate.Key()] || drafts[candidate.Key()] {
			frozen[candidate.Key()] = true
		}
	}

	if fn != nil {
		bid, err := fn(ctx, walletID, candidates)
		if err != nil {
			return nil, fmt.Errorf("read the coins a bmm bid holds: %w", err)
		}
		for key, isFrozen := range bid {
			if isFrozen {
				frozen[key] = true
			}
		}
	}

	if len(frozen) == 0 {
		return nil, nil
	}
	return frozen, nil
}

func (p *ElectrumBackend) dropFrozenCoins(
	ctx context.Context, walletID string, pool []electrumUTXO,
) ([]electrumUTXO, error) {
	frozen, err := p.svc.FrozenCoins(ctx, walletID, lo.Map(pool, func(u electrumUTXO, _ int) Outpoint {
		return Outpoint{TxID: u.txid, Vout: u.vout, Confirmed: u.confirmed}
	}))
	if err != nil || len(frozen) == 0 {
		return pool, err
	}
	return lo.Filter(pool, func(u electrumUTXO, _ int) bool {
		return !frozen[Outpoint{TxID: u.txid, Vout: u.vout}.Key()]
	}), nil
}

// lockFrozenCoins locks the coins no send may take for the length of one send,
// frozen coins and the coins of a legacy twin, because Core picks the coins
// itself on most of its send paths. The caller
// unlocks them with the function it gets back.
//
// Every step of one wallet's freeze runs under the wallet's own hold, so a
// second send waits for the first to lock, and waits again for it to unlock.
// It then locks whatever Core still shows frozen, which covers a coin the user
// froze while the first send ran.
func (p *CoreBackend) lockFrozenCoins(ctx context.Context, walletID, walletName string) (func(), error) {
	left, err := p.leftAccount(walletID)
	if err != nil {
		return nil, err
	}
	freezes := p.svc.FreezesCoins()
	if !freezes && left == nil {
		return func() {}, nil
	}
	hold := p.holdFor(walletName)
	hold.mu.Lock()
	defer hold.mu.Unlock()
	hold.senders++

	// A coin an earlier send locked is already out of this list, and a coin
	// the user froze a moment ago is still in it. Core hides an unconfirmed
	// coin too, unless the call asks for it.
	utxos, err := p.rpc.ListUnspentMinConf(ctx, walletName, 0)
	if err != nil {
		hold.senders--
		return nil, fmt.Errorf("list unspent: %w", err)
	}
	frozen := map[string]bool{}
	if freezes {
		frozen, err = p.svc.FrozenCoins(ctx, walletID, lo.Map(utxos, func(u UTXO, _ int) Outpoint {
			return Outpoint{TxID: u.TxID, Vout: u.Vout, Confirmed: u.Confirmations > 0}
		}))
		if err != nil {
			hold.senders--
			return nil, err
		}
	}
	var held []RawInput
	for _, u := range utxos {
		take := frozen[Outpoint{TxID: u.TxID, Vout: u.Vout}.Key()]
		if !take && left != nil {
			info, err := p.cachedAddress(ctx, walletID, walletName, u.Address)
			if err != nil {
				hold.senders--
				return nil, err
			}
			take = onAccount(info.path, left)
		}
		if take {
			held = append(held, RawInput{TxID: u.TxID, Vout: u.Vout})
		}
	}
	if len(held) > 0 {
		if err := p.rpc.LockUnspent(ctx, walletName, false, held); err != nil {
			hold.senders--
			return nil, err
		}
		hold.coins = append(hold.coins, held...)
	}
	return func() { p.leaveFrozenHold(ctx, walletName) }, nil
}

// holdFor returns the hold of one wallet, and makes one on the first call.
func (p *CoreBackend) holdFor(walletName string) *frozenHold {
	p.holdMu.Lock()
	defer p.holdMu.Unlock()
	if p.frozenHolds == nil {
		p.frozenHolds = make(map[string]*frozenHold)
	}
	hold, ok := p.frozenHolds[walletName]
	if !ok {
		hold = &frozenHold{}
		p.frozenHolds[walletName] = hold
	}
	return hold
}

// leaveFrozenHold takes this send out, and gives the coins back once the last
// send leaves. It holds the wallet's hold across the unlock, so the next send
// reads a list that already shows those coins again.
func (p *CoreBackend) leaveFrozenHold(ctx context.Context, walletName string) {
	hold := p.holdFor(walletName)
	hold.mu.Lock()
	defer hold.mu.Unlock()

	hold.senders--
	if hold.senders > 0 || len(hold.coins) == 0 {
		return
	}
	// A canceled send must still give the coins back, or they stay locked
	// until the next restart.
	free, cancel := context.WithTimeout(context.WithoutCancel(ctx), 30*time.Second)
	defer cancel()
	if err := p.rpc.LockUnspent(free, walletName, true, hold.coins); err != nil {
		// Core hides a locked coin from listunspent, so this record is the
		// only way back to it. The next send out tries the unlock again.
		p.log.Warn().Err(err).Msg("unlock the coins no send may take")
		return
	}
	hold.coins = nil
}
