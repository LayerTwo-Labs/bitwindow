package engines

import (
	"context"
	"encoding/json"
	"fmt"
	"strings"
	"time"

	"github.com/rs/zerolog"

	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/sidechain"
)

const ballotRevealTickInterval = 30 * time.Second

// SidechainNodes finds a running sidechain node by name.
type SidechainNodes interface {
	RunningSidechainNode(name string) (sidechain.Node, bool, error)
}

// BallotRevealEngine reveals each sealed truthcoin ballot of the wallet once
// its period enters the reveal window. A sealed ballot that is not revealed
// counts no vote, and the node does not reveal it by itself.
type BallotRevealEngine struct {
	log     zerolog.Logger
	nodes   SidechainNodes
	enabled func() bool
}

// NewBallotRevealEngine reveals only while enabled answers true.
func NewBallotRevealEngine(log zerolog.Logger, nodes SidechainNodes, enabled func() bool) *BallotRevealEngine {
	return &BallotRevealEngine{
		log:     log.With().Str("component", "ballot-reveal").Logger(),
		nodes:   nodes,
		enabled: enabled,
	}
}

func (e *BallotRevealEngine) Run(ctx context.Context) error {
	ticker := time.NewTicker(ballotRevealTickInterval)
	defer ticker.Stop()

	for {
		if err := e.tick(ctx); err != nil {
			e.log.Error().Err(err).Msg("could not reveal the sealed ballots")
		}
		select {
		case <-ctx.Done():
			return ctx.Err()
		case <-ticker.C:
		}
	}
}

func (e *BallotRevealEngine) tick(ctx context.Context) error {
	if !e.enabled() {
		return nil
	}
	node, ok, err := e.nodes.RunningSidechainNode("truthcoin")
	if err != nil {
		return fmt.Errorf("find the truthcoin node: %w", err)
	}
	if !ok {
		return nil
	}
	synced, err := mainchainSynced(ctx, node)
	if err != nil {
		return err
	}
	if !synced {
		return nil
	}
	txids, err := revealBallots(ctx, node)
	for _, txid := range txids {
		e.log.Info().Str("txid", txid).Msg("revealed a sealed ballot")
	}
	return err
}

// noSealedBallot is the start of the vote_reveal error for a voter that
// sealed no ballot in the period.
const noSealedBallot = "No sealed ballot for period"

// revealBallots reveals the sealed ballot of each wallet voter in each period
// that reveals, and returns the txids it sent. It reads every fact from the
// node, so a restart loses nothing.
func revealBallots(ctx context.Context, node sidechain.Node) ([]string, error) {
	periods, err := revealingPeriods(ctx, node)
	if err != nil || len(periods) == 0 {
		return nil, err
	}

	raw, err := node.CallRaw(ctx, "voter_addresses", nil)
	if err != nil {
		return nil, fmt.Errorf("list the voter addresses: %w", err)
	}
	var voters []struct {
		Address string `json:"address"`
	}
	if err := json.Unmarshal(raw, &voters); err != nil {
		return nil, fmt.Errorf("decode the voter addresses: %w", err)
	}
	if len(voters) == 0 {
		return nil, nil
	}

	pending, err := mempoolReveals(ctx, node)
	if err != nil {
		return nil, err
	}

	var txids []string
	for _, period := range periods {
		for _, voter := range voters {
			if pending[ballotKey{voter.Address, period}] {
				continue
			}
			revealed, err := ballotRevealed(ctx, node, voter.Address, period)
			if err != nil {
				return txids, err
			}
			if revealed {
				continue
			}
			raw, err := node.CallRaw(ctx, "vote_reveal", []any{period, nil, voter.Address})
			if err != nil && strings.Contains(err.Error(), noSealedBallot) {
				continue
			}
			if err != nil {
				return txids, fmt.Errorf("reveal the ballot of %s in period %d: %w", voter.Address, period, err)
			}
			var txid string
			if err := json.Unmarshal(raw, &txid); err != nil {
				return txids, fmt.Errorf("decode the reveal txid: %w", err)
			}
			txids = append(txids, txid)
		}
	}
	return txids, nil
}

// revealingPeriods lists the voting periods that take reveals. Only the
// period before the current one can: it reads Closed until its window ends.
func revealingPeriods(ctx context.Context, node sidechain.Node) ([]uint32, error) {
	raw, err := node.CallRaw(ctx, "decision_status", nil)
	if err != nil {
		return nil, fmt.Errorf("read the current period: %w", err)
	}
	var status struct {
		CurrentPeriod uint32 `json:"current_period"`
	}
	if err := json.Unmarshal(raw, &status); err != nil {
		return nil, fmt.Errorf("decode the current period: %w", err)
	}
	if status.CurrentPeriod == 0 {
		return nil, nil
	}

	last := status.CurrentPeriod - 1
	raw, err = node.CallRaw(ctx, "vote_period", []any{last})
	if err != nil {
		return nil, fmt.Errorf("read voting period %d: %w", last, err)
	}
	var period *struct {
		Status string `json:"status"`
	}
	if err := json.Unmarshal(raw, &period); err != nil {
		return nil, fmt.Errorf("decode voting period %d: %w", last, err)
	}
	if period == nil || !strings.EqualFold(period.Status, "Closed") {
		return nil, nil
	}
	return []uint32{last}, nil
}

type ballotKey struct {
	voter  string
	period uint32
}

// mempoolReveals are the reveals that wait for a block. A second reveal of
// the same ballot would fail once the first one confirms.
func mempoolReveals(ctx context.Context, node sidechain.Node) (map[ballotKey]bool, error) {
	raw, err := node.CallRaw(ctx, "list_mempool", nil)
	if err != nil {
		return nil, fmt.Errorf("read the mempool: %w", err)
	}
	var txs []struct {
		Tx struct {
			Data *struct {
				RevealBallot *struct {
					Voter        string `json:"voter"`
					VotingPeriod uint32 `json:"voting_period"`
				} `json:"RevealBallot"`
			} `json:"data"`
		} `json:"tx"`
	}
	if err := json.Unmarshal(raw, &txs); err != nil {
		return nil, fmt.Errorf("decode the mempool: %w", err)
	}
	pending := make(map[ballotKey]bool)
	for _, tx := range txs {
		if tx.Tx.Data == nil || tx.Tx.Data.RevealBallot == nil {
			continue
		}
		reveal := tx.Tx.Data.RevealBallot
		pending[ballotKey{reveal.Voter, reveal.VotingPeriod}] = true
	}
	return pending, nil
}

// ballotRevealed reports whether a block holds the votes of this ballot. The
// node writes the votes of a ballot only when it is revealed.
func ballotRevealed(ctx context.Context, node sidechain.Node, voter string, period uint32) (bool, error) {
	raw, err := node.CallRaw(ctx, "vote_list", []any{map[string]any{"voter": voter, "decision_id": nil, "period_id": period}})
	if err != nil {
		return false, fmt.Errorf("list the votes of %s in period %d: %w", voter, period, err)
	}
	var votes []json.RawMessage
	if err := json.Unmarshal(raw, &votes); err != nil {
		return false, fmt.Errorf("decode the votes of %s: %w", voter, err)
	}
	return len(votes) > 0, nil
}
