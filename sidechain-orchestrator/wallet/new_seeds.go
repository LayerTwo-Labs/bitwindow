package wallet

import (
	"crypto/sha256"
	"encoding/hex"
	"sync"
	"time"
)

// newSeeds remembers, by hash, the entropy this process drew from the OS and
// the mnemonics derived from it, with the time of the draw. Such a seed holds
// no coin older than that time.
type newSeeds struct {
	mu        sync.Mutex
	entropy   map[[32]byte]time.Time
	mnemonics map[[32]byte]time.Time
}

// RecordMintedEntropy notes entropy this process drew from the OS, and returns
// the time it notes.
func (s *Service) RecordMintedEntropy(entropy []byte) time.Time {
	s.newSeeds.mu.Lock()
	defer s.newSeeds.mu.Unlock()
	if s.newSeeds.entropy == nil {
		s.newSeeds.entropy = map[[32]byte]time.Time{}
	}
	now := time.Now()
	s.newSeeds.entropy[sha256.Sum256([]byte(hex.EncodeToString(entropy)))] = now
	return now
}

// MintedEntropyPrefix returns the time of the minted entropy whose hex starts
// text. Words hashed from such text are no older than that time.
func (s *Service) MintedEntropyPrefix(text string) (time.Time, bool) {
	s.newSeeds.mu.Lock()
	defer s.newSeeds.mu.Unlock()
	for _, strength := range []Strength{Strength128, Strength256} {
		n := strength.Bytes() * 2
		if len(text) < n {
			continue
		}
		if at, ok := s.newSeeds.entropy[sha256.Sum256([]byte(text[:n]))]; ok {
			return at, true
		}
	}
	return time.Time{}, false
}

// RecordNewSeed notes a mnemonic derived from entropy minted at birth.
func (s *Service) RecordNewSeed(mnemonic string, birth time.Time) {
	s.newSeeds.mu.Lock()
	defer s.newSeeds.mu.Unlock()
	if s.newSeeds.mnemonics == nil {
		s.newSeeds.mnemonics = map[[32]byte]time.Time{}
	}
	key := sha256.Sum256([]byte(mnemonic))
	if at, ok := s.newSeeds.mnemonics[key]; ok && at.Before(birth) {
		return
	}
	s.newSeeds.mnemonics[key] = birth
}

// cosignersBirth returns the oldest birth of the cosigner seeds, when this
// process minted each one. A key of unknown age can hold coins of any age.
func (s *Service) cosignersBirth(cosigners []MultisigCosigner) (time.Time, bool) {
	var oldest time.Time
	for _, c := range cosigners {
		if c.Mnemonic == "" {
			return time.Time{}, false
		}
		birth, ok := s.seedBirth(c.Mnemonic)
		if !ok {
			return time.Time{}, false
		}
		if oldest.IsZero() || birth.Before(oldest) {
			oldest = birth
		}
	}
	return oldest, !oldest.IsZero()
}

func (s *Service) seedBirth(mnemonic string) (time.Time, bool) {
	s.newSeeds.mu.Lock()
	defer s.newSeeds.mu.Unlock()
	at, ok := s.newSeeds.mnemonics[sha256.Sum256([]byte(mnemonic))]
	return at, ok
}
