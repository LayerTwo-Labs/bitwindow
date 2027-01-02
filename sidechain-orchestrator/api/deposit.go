package api

import (
	"time"

	"context"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"math"
	"strconv"
	"strings"

	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/wallet"
	"github.com/samber/lo"

	"connectrpc.com/connect/v2"

	orchestrator "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator"
	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/config"
	enforcerpb "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/cusf/mainchain/v1"
	wpb "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/walletmanager/v1"
)

// CreateDeposit broadcasts a BIP300 deposit request: the amount to OP_DRIVECHAIN
// <slot> OP_TRUE, then the address in an OP_RETURN. It spends no CTIP; the block
// that mines it consolidates it into the slot's CTIP.
func (h *WalletHandler) CreateDeposit(
	ctx context.Context, req *wpb.CreateDepositRequest,
) (*wpb.CreateDepositResponse, error) {
	if req.FeeSats <= 0 {
		return nil, connect.Errorf(connect.CodeInvalidArgument, "fee_sats must be positive")
	}
	if req.Slot < 0 || req.Slot > 255 {
		return nil, connect.Errorf(connect.CodeInvalidArgument, "slot must be 0-255")
	}
	send, err := h.SendTransaction(ctx, &wpb.SendTransactionRequest{
		WalletId: req.WalletId,
		Deposits: []*wpb.SendDeposit{{
			Slot:        uint32(req.Slot),
			Destination: req.Destination,
			AmountSats:  req.AmountSats,
		}},
		FixedFeeSats: req.FeeSats,
	})
	if err != nil {
		return nil, err
	}
	return &wpb.CreateDepositResponse{Txid: send.Txid}, nil
}

// sendDeposits is the deposits of one send: the outputs that pay them and the
// records to store after the broadcast.
type sendDeposits struct {
	outputs []wallet.TxOutSpec
	records []wallet.SidechainDeposit
}

// resolveDeposits checks each deposit of a send and builds its outputs.
func (h *WalletHandler) resolveDeposits(ctx context.Context, walletID string, deposits []*wpb.SendDeposit) (sendDeposits, error) {
	var out sendDeposits
	if len(deposits) == 0 {
		return out, nil
	}
	network, known := config.LookupNetwork(h.svc.Network())
	if !known {
		return out, connect.Errorf(connect.CodeFailedPrecondition, "unknown network %q", h.svc.Network())
	}
	opDrivechain := h.opDrivechain(ctx, network)
	slots := map[uint32]bool{}
	for _, d := range deposits {
		if d.Slot > 255 {
			return out, connect.Errorf(connect.CodeInvalidArgument, "slot must be 0-255")
		}
		if d.AmountSats <= 0 {
			return out, connect.Errorf(connect.CodeInvalidArgument, "amount_sats must be positive")
		}
		if slots[d.Slot] {
			return out, connect.Errorf(connect.CodeInvalidArgument, "a transaction can hold one deposit to slot %d", d.Slot)
		}
		slots[d.Slot] = true
		slot := uint8(d.Slot)
		address, err := depositDestination(slot, d.Destination)
		if err != nil {
			return out, connect.NewError(connect.CodeInvalidArgument, err.Error()).WithCause(err)
		}
		if err := h.requireActiveSlot(ctx, d.Slot); err != nil {
			return out, err
		}
		out.outputs = append(out.outputs, depositRequestOutputs(opDrivechain, slot, address, d.AmountSats)...)
		out.records = append(out.records, wallet.SidechainDeposit{
			WalletID:    walletID,
			Slot:        d.Slot,
			Destination: address,
			AmountSats:  d.AmountSats,
		})
	}
	return out, nil
}

// depositRequestOutputs are the treasury output of a deposit request and the
// address OP_RETURN. The enforcer reads the address at the next index.
func depositRequestOutputs(opDrivechain byte, slot uint8, address string, amountSats int64) []wallet.TxOutSpec {
	return []wallet.TxOutSpec{
		{RawScriptHex: hex.EncodeToString(orchestrator.M8TreasuryScript(opDrivechain, slot)), AmountSats: amountSats},
		{OpReturnHex: hex.EncodeToString([]byte(address))},
	}
}

// recordDeposits stores the deposits of a send that is on the wire. The
// broadcast cannot be undone, so a failure only goes to the log.
func (h *WalletHandler) recordDeposits(ctx context.Context, txid string, fixedFeeSats int64, deposits sendDeposits) {
	if len(deposits.records) == 0 {
		return
	}
	feeSats := fixedFeeSats
	if feeSats <= 0 {
		tx, err := h.engine.Backend().GetWalletTransaction(ctx, deposits.records[0].WalletID, txid)
		if err != nil {
			h.svc.Log().Error().Err(err).Str("txid", txid).Msg("could not read the fee of the deposit")
		} else {
			feeSats = int64(math.Round(math.Abs(tx.Fee) * 1e8))
		}
	}
	for _, d := range deposits.records {
		d.Txid = txid
		d.FeeSats = feeSats
		h.svc.Log().Info().Str("txid", txid).Uint32("slot", d.Slot).Str("destination", d.Destination).
			Int64("amount_sats", d.AmountSats).Msg("broadcast the deposit request")
		if err := h.recordDeposit(ctx, d); err != nil {
			h.svc.Log().Error().Err(err).Str("txid", txid).Uint32("slot", d.Slot).
				Msg("could not record the deposit request")
		}
	}
}

// opDrivechain is the treasury opcode of the local node's fork, or of network when the node does not answer.
func (h *WalletHandler) opDrivechain(ctx context.Context, network config.Network) byte {
	call := h.core
	if call == nil {
		if h.orch == nil || h.orch.BitcoinConf == nil {
			return orchestrator.OpDrivechain(network)
		}
		call = NewHandler(h.orch).RawCoreCall
	}
	ctx, cancel := context.WithTimeout(ctx, 5*time.Second)
	defer cancel()
	raw, err := call(ctx, "getnetworkinfo", "[]", "")
	if err != nil {
		return orchestrator.OpDrivechain(network)
	}
	var info struct {
		Subversion string `json:"subversion"`
	}
	if err := json.Unmarshal(raw, &info); err != nil {
		return orchestrator.OpDrivechain(network)
	}
	return orchestrator.OpDrivechainForNode(network, info.Subversion)
}

// depositDestination unwraps the s<slot>_<address>_<checksum> deposit form to
// the bare address. The OP_RETURN must carry the bare address: the sidechain
// cannot parse the wrapped form and credits the coins to an unspendable address.
func depositDestination(slot uint8, destination string) (string, error) {
	if err := orchestrator.CheckDepositDestination(destination); err != nil {
		return "", err
	}
	if !strings.Contains(destination, "_") {
		return destination, nil
	}
	parts := strings.Split(destination, "_")
	if len(parts) > 3 || !strings.HasPrefix(parts[0], "s") {
		return "", fmt.Errorf("destination must be an address, s<slot>_<address>, or s<slot>_<address>_<checksum>")
	}
	prefixSlot, err := strconv.ParseUint(parts[0][1:], 10, 8)
	if err != nil {
		return "", fmt.Errorf("destination slot must be a number 0-255: %w", err)
	}
	if uint8(prefixSlot) != slot {
		return "", fmt.Errorf("destination is for slot %d, the request is for slot %d", prefixSlot, slot)
	}
	address := parts[1]
	if address == "" {
		return "", fmt.Errorf("destination holds no address")
	}
	if len(parts) == 3 {
		sum := sha256.Sum256(fmt.Appendf(nil, "s%d_%s_", slot, address))
		want := hex.EncodeToString(sum[:3])
		if strings.ToLower(parts[2]) != want {
			return "", fmt.Errorf("destination checksum mismatch: got %s, want %s", parts[2], want)
		}
	}
	return address, nil
}

// requireActiveSlot refuses a slot that holds no active sidechain: no sweep
// would ever consolidate a request to it.
func (h *WalletHandler) requireActiveSlot(ctx context.Context, slot uint32) error {
	if h.orch == nil {
		return connect.Errorf(connect.CodeFailedPrecondition, "orchestrator not wired")
	}
	validator, err := h.orch.EnforcerValidator()
	if err != nil {
		return connect.NewError(connect.CodeFailedPrecondition, err.Error()).WithCause(err)
	}
	sidechains, err := validator.GetSidechains(ctx, &enforcerpb.GetSidechainsRequest{})
	if err != nil {
		return connect.NewError(connect.CodeUnavailable, fmt.Errorf("get sidechains: %w", err).Error())
	}
	active := lo.ContainsBy(sidechains.GetSidechains(), func(s *enforcerpb.GetSidechainsResponse_SidechainInfo) bool {
		return s.GetSidechainNumber().GetValue() == slot
	})
	if !active {
		return connect.Errorf(connect.CodeFailedPrecondition, "slot %d holds no active sidechain", slot)
	}
	return nil
}

// depositRecordAttempts is how many times a broadcast deposit tries to reach
// the store. The broadcast cannot be undone, so a busy database gets a retry.
const depositRecordAttempts = 3

// recordDeposit stores a deposit that is already on the wire.
func (h *WalletHandler) recordDeposit(ctx context.Context, d wallet.SidechainDeposit) error {
	var err error
	for attempt := 0; attempt < depositRecordAttempts; attempt++ {
		if err = h.svc.RecordSidechainDeposit(ctx, d); err == nil {
			return nil
		}
		select {
		case <-ctx.Done():
			return ctx.Err()
		case <-time.After(time.Duration(attempt+1) * 100 * time.Millisecond):
		}
	}
	return err
}

// ListSidechainDeposits reports the deposits this install made to a slot. The
// enforcer used to keep a global list in its own wallet; it runs none, so only
// our own deposits are knowable.
func (h *WalletHandler) ListSidechainDeposits(
	ctx context.Context, req *wpb.ListSidechainDepositsRequest,
) (*wpb.ListSidechainDepositsResponse, error) {
	deposits, err := h.svc.SidechainDeposits(ctx, req.Slot, req.WalletId)
	if err != nil {
		return nil, connect.NewError(connect.CodeInternal, err.Error()).WithCause(err)
	}
	return &wpb.ListSidechainDepositsResponse{
		Deposits: lo.Map(deposits, func(d wallet.SidechainDeposit, _ int) *wpb.SidechainDeposit {
			return &wpb.SidechainDeposit{
				Txid:          d.Txid,
				WalletId:      d.WalletID,
				Slot:          d.Slot,
				Destination:   d.Destination,
				AmountSats:    d.AmountSats,
				FeeSats:       d.FeeSats,
				Confirmations: h.depositConfirmations(ctx, d),
				CreatedAt:     d.CreatedAt.Format(time.RFC3339),
				DroppedAt:     isoOrEmpty(d.DroppedAt),
			}
		}),
	}, nil
}

func isoOrEmpty(t time.Time) string {
	if t.IsZero() {
		return ""
	}
	return t.Format(time.RFC3339)
}

// depositConfirmations reads the chain rather than the store, because a
// confirmation count goes stale the moment a block arrives. Zero when the
// chain source cannot answer.
func (h *WalletHandler) depositConfirmations(ctx context.Context, d wallet.SidechainDeposit) int32 {
	// A dropped deposit is in no block, so zero is its real count and the
	// chain read would only confirm that.
	if !d.DroppedAt.IsZero() {
		return 0
	}
	if h.engine == nil {
		return 0
	}
	tx, err := h.readTx(ctx, d.WalletID, d.Txid, "")
	if err != nil || tx == nil {
		return 0
	}
	return tx.Confirmations
}

// GetSidechainDepositTotals sums what this install deposited. The wallet
// overview shows it, and only our own record knows it.
func (h *WalletHandler) GetSidechainDepositTotals(
	ctx context.Context, req *wpb.GetSidechainDepositTotalsRequest,
) (*wpb.GetSidechainDepositTotalsResponse, error) {
	total, recent, err := h.svc.SidechainDepositTotals(ctx, time.Unix(req.SinceUnix, 0), req.WalletId)
	if err != nil {
		return nil, connect.NewError(connect.CodeInternal, err.Error()).WithCause(err)
	}
	return &wpb.GetSidechainDepositTotalsResponse{
		TotalSats:  total,
		RecentSats: recent,
	}, nil
}
