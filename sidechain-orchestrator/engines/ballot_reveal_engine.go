package engines

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"strings"
	"time"

	"github.com/rs/zerolog"

	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/sidechain"
)

const (
	ballotRevealTickInterval = 30 * time.Second
	// ballotRevealTipPoll is how often a node with block-length periods is
	// asked for its tip: its reveal window can last only a few blocks.
	ballotRevealTipPoll = 2 * time.Second
)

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

	lastPass  time.Time
	followTip bool
	tip       int64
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
	ticker := time.NewTicker(ballotRevealTipPoll)
	defer ticker.Stop()

	for {
		if err := e.poll(ctx, time.Now()); err != nil {
			e.log.Error().Err(err).Msg("could not reveal the sealed ballots")
		}
		select {
		case <-ctx.Done():
			return ctx.Err()
		case <-ticker.C:
		}
	}
}

// poll does a reveal pass every ballotRevealTickInterval, and also on each
// new tip of a node with block-length periods.
func (e *BallotRevealEngine) poll(ctx context.Context, now time.Time) error {
	if !e.lastPass.IsZero() && now.Sub(e.lastPass) < ballotRevealTickInterval {
		if !e.followTip {
			return nil
		}
		moved, err := e.tipMoved(ctx)
		if err != nil || !moved {
			return err
		}
	}
	e.lastPass = now
	return e.tick(ctx)
}

func (e *BallotRevealEngine) tipMoved(ctx context.Context) (bool, error) {
	node, ok, err := e.nodes.RunningSidechainNode("truthcoin")
	if err != nil {
		return false, fmt.Errorf("find the truthcoin node: %w", err)
	}
	if !ok {
		return false, nil
	}
	tip, err := node.GetBlockCount(ctx)
	if err != nil {
		return false, fmt.Errorf("read the truthcoin tip: %w", err)
	}
	if tip == e.tip {
		return false, nil
	}
	e.tip = tip
	return true, nil
}

func (e *BallotRevealEngine) tick(ctx context.Context) error {
	e.followTip = false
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
	status, err := decisionStatus(ctx, node)
	if err != nil {
		return err
	}
	e.followTip = status.IsTestingMode
	txids, err := revealBallots(ctx, node, status.CurrentPeriod)
	for _, txid := range txids {
		e.log.Info().Str("txid", txid).Msg("revealed a sealed ballot")
	}
	return err
}

// noSealedBallot is the start of the vote_reveal error for a voter that
// sealed no ballot in the period.
const noSealedBallot = "No sealed ballot for period"

type decisionPeriodStatus struct {
	IsTestingMode bool   `json:"is_testing_mode"`
	CurrentPeriod uint32 `json:"current_period"`
}

func decisionStatus(ctx context.Context, node sidechain.Node) (decisionPeriodStatus, error) {
	var status decisionPeriodStatus
	raw, err := node.CallRaw(ctx, "decision_status", nil)
	if err != nil {
		return status, fmt.Errorf("read the current period: %w", err)
	}
	if err := json.Unmarshal(raw, &status); err != nil {
		return status, fmt.Errorf("decode the current period: %w", err)
	}
	return status, nil
}

// revealBallots reveals the sealed ballot of each wallet voter in each period
// that reveals, and returns the txids it sent. A voter that fails does not
// stop the others. It reads every fact from the node, so a restart loses
// nothing.
func revealBallots(ctx context.Context, node sidechain.Node, currentPeriod uint32) ([]string, error) {
	periods, err := revealingPeriods(ctx, node, currentPeriod)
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
	var errs []error
	for _, period := range periods {
		for _, voter := range voters {
			if pending[ballotKey{voter.Address, period}] {
				continue
			}
			txid, err := revealBallot(ctx, node, voter.Address, period)
			if err != nil {
				errs = append(errs, err)
				continue
			}
			if txid != "" {
				txids = append(txids, txid)
			}
		}
	}
	return txids, errors.Join(errs...)
}

// revealBallot reveals the sealed ballot of one voter, and returns no txid
// when the voter has no ballot to reveal.
func revealBallot(ctx context.Context, node sidechain.Node, voter string, period uint32) (string, error) {
	revealed, err := ballotRevealed(ctx, node, voter, period)
	if err != nil || revealed {
		return "", err
	}
	raw, err := node.CallRaw(ctx, "vote_reveal", []any{period, nil, voter})
	if err != nil && strings.Contains(err.Error(), noSealedBallot) {
		return "", nil
	}
	if err != nil {
		return "", fmt.Errorf("reveal the ballot of %s in period %d: %w", voter, period, err)
	}
	var txid string
	if err := json.Unmarshal(raw, &txid); err != nil {
		return "", fmt.Errorf("decode the reveal txid of %s: %w", voter, err)
	}
	return txid, nil
}

// revealingPeriods lists the voting periods that take reveals. Only the
// period before the current one can: it reads Closed until its window ends.
func revealingPeriods(ctx context.Context, node sidechain.Node, currentPeriod uint32) ([]uint32, error) {
	if currentPeriod == 0 {
		return nil, nil
	}

	last := currentPeriod - 1
	raw, err := node.CallRaw(ctx, "vote_period", []any{last})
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
