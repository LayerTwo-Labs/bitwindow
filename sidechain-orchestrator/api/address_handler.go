package api

import (
	"bytes"
	"cmp"
	"context"
	"encoding/hex"
	"errors"
	"fmt"
	"slices"

	"connectrpc.com/connect/v2"
	"github.com/btcsuite/btcd/chaincfg"
	"github.com/btcsuite/btcd/chaincfg/chainhash"
	"github.com/btcsuite/btcd/txscript"
	"github.com/btcsuite/btcd/wire"

	pb "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/orchestrator/v1"
	rpc "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/orchestrator/v1/orchestratorv1connect"
	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/wallet"
)

const (
	maxAddressesPerCall = 200
	maxFeeTargets       = 25
	maxFeeTargetBlocks  = 1008
	// maxTxBytes is the largest standard transaction: 400000 weight units.
	maxTxBytes = 400_000
)

var _ rpc.AddressServiceHandler = (*AddressHandler)(nil)

// AddressChain is the chain source AddressHandler reads from.
type AddressChain interface {
	wallet.ChainDataSource
	wallet.ParamsSource
}

// AddressHandler serves AddressService from the wallet chain source.
type AddressHandler struct {
	chain           AddressChain
	thunder         ThunderNode
	thunderDeposits ImmatureDeposits
}

// NewAddressHandler builds an AddressHandler on chain.
func NewAddressHandler(chain AddressChain) *AddressHandler {
	return &AddressHandler{chain: chain}
}

type addressScript struct {
	address string
	script  []byte
}

// addressScripts decodes the addresses on the current network, without duplicates.
func (h *AddressHandler) addressScripts(addresses []string) ([]addressScript, error) {
	if len(addresses) == 0 {
		return nil, connect.NewError(connect.CodeInvalidArgument, "no addresses")
	}
	if len(addresses) > maxAddressesPerCall {
		return nil, connect.Errorf(connect.CodeInvalidArgument, "%d addresses, the limit is %d", len(addresses), maxAddressesPerCall)
	}
	params, err := h.params()
	if err != nil {
		return nil, err
	}
	seen := make(map[string]bool, len(addresses))
	out := make([]addressScript, 0, len(addresses))
	for _, address := range addresses {
		addr, err := wallet.DecodeAddress(address, params)
		if err != nil {
			return nil, connect.Errorf(connect.CodeInvalidArgument, "address %q: %v", address, err)
		}
		script, err := txscript.PayToAddrScript(addr)
		if err != nil {
			return nil, connect.Errorf(connect.CodeInvalidArgument, "address %q: %v", address, err)
		}
		if seen[string(script)] {
			continue
		}
		seen[string(script)] = true
		out = append(out, addressScript{address: address, script: script})
	}
	return out, nil
}

func (h *AddressHandler) params() (*chaincfg.Params, error) {
	params := h.chain.Params()
	if params == nil {
		return nil, connect.NewError(connect.CodeUnavailable, "no chain source for the current network")
	}
	return params, nil
}

// chainError gives the caller the text of a chain source failure.
func chainError(err error, format string, args ...any) error {
	return connect.Errorf(connect.CodeUnavailable, "%s: %v", fmt.Sprintf(format, args...), err).WithCause(err)
}

func blockHeight(s wallet.EsploraStatus) uint32 {
	if !s.Confirmed || s.BlockHeight <= 0 {
		return 0
	}
	return uint32(s.BlockHeight)
}

func (h *AddressHandler) ListUtxos(ctx context.Context, req *pb.ListUtxosRequest) (*pb.ListUtxosResponse, error) {
	scripts, err := h.addressScripts(req.GetAddresses())
	if err != nil {
		return nil, err
	}
	out := &pb.ListUtxosResponse{}
	for _, a := range scripts {
		utxos, err := h.chain.AddressUTXOs(ctx, a.address)
		if err != nil {
			return nil, chainError(err, "list utxos of %s", a.address)
		}
		scriptHex := hex.EncodeToString(a.script)
		for _, u := range utxos {
			out.Utxos = append(out.Utxos, &pb.AddressUtxo{
				Txid:            u.TxID,
				Vout:            uint32(u.Vout),
				ValueSats:       uint64(u.Value),
				Address:         a.address,
				ScriptPubkeyHex: scriptHex,
				BlockHeight:     blockHeight(u.Status),
			})
		}
	}
	return out, nil
}

func (h *AddressHandler) ListTransactions(ctx context.Context, req *pb.ListTransactionsRequest) (*pb.ListTransactionsResponse, error) {
	scripts, err := h.addressScripts(req.GetAddresses())
	if err != nil {
		return nil, err
	}
	byTxid := map[string]*pb.AddressTransaction{}
	for _, a := range scripts {
		txs, err := h.chain.AddressTxs(ctx, a.address)
		if err != nil {
			return nil, chainError(err, "list transactions of %s", a.address)
		}
		for _, tx := range txs {
			amount, err := addressAmount(tx, a)
			if err != nil {
				return nil, chainError(err, "read transaction")
			}
			if amount.ReceivedSats == 0 && amount.SentSats == 0 {
				continue
			}
			out, ok := byTxid[tx.TxID]
			if !ok {
				out = &pb.AddressTransaction{
					Txid:        tx.TxID,
					BlockHeight: blockHeight(tx.Status),
					FeeSats:     uint64(tx.Fee),
				}
				if out.BlockHeight > 0 {
					out.BlockTime = tx.Status.BlockTime
				}
				byTxid[tx.TxID] = out
			}
			out.Amounts = append(out.Amounts, amount)
		}
	}

	txs := make([]*pb.AddressTransaction, 0, len(byTxid))
	for _, tx := range byTxid {
		txs = append(txs, tx)
	}
	slices.SortFunc(txs, func(a, b *pb.AddressTransaction) int {
		if (a.BlockHeight == 0) != (b.BlockHeight == 0) {
			if a.BlockHeight == 0 {
				return -1
			}
			return 1
		}
		return cmp.Or(cmp.Compare(b.BlockHeight, a.BlockHeight), cmp.Compare(a.Txid, b.Txid))
	})
	return &pb.ListTransactionsResponse{Transactions: txs}, nil
}

// addressAmount sums what tx pays to and spends from a.
func addressAmount(tx wallet.EsploraTx, a addressScript) (*pb.AddressAmount, error) {
	matches := func(out *wallet.EsploraVout) (bool, error) {
		script, err := hex.DecodeString(out.ScriptPubKey)
		if err != nil {
			return false, fmt.Errorf("tx %s: decode output script: %w", tx.TxID, err)
		}
		return bytes.Equal(script, a.script), nil
	}
	amount := &pb.AddressAmount{Address: a.address}
	for i := range tx.Vout {
		ok, err := matches(&tx.Vout[i])
		if err != nil {
			return nil, err
		}
		if ok {
			amount.ReceivedSats += uint64(tx.Vout[i].Value)
		}
	}
	for _, in := range tx.Vin {
		if in.Prevout == nil {
			continue
		}
		ok, err := matches(in.Prevout)
		if err != nil {
			return nil, err
		}
		if ok {
			amount.SentSats += uint64(in.Prevout.Value)
		}
	}
	return amount, nil
}

func (h *AddressHandler) GetFeeEstimates(ctx context.Context, req *pb.GetFeeEstimatesRequest) (*pb.GetFeeEstimatesResponse, error) {
	targets := req.GetTargetBlocks()
	if len(targets) == 0 {
		return nil, connect.NewError(connect.CodeInvalidArgument, "no targets")
	}
	if len(targets) > maxFeeTargets {
		return nil, connect.Errorf(connect.CodeInvalidArgument, "%d targets, the limit is %d", len(targets), maxFeeTargets)
	}
	out := &pb.GetFeeEstimatesResponse{}
	seen := map[uint32]bool{}
	for _, target := range targets {
		if target < 1 || target > maxFeeTargetBlocks {
			return nil, connect.Errorf(connect.CodeInvalidArgument, "target %d is not from 1 to %d blocks", target, maxFeeTargetBlocks)
		}
		if seen[target] {
			continue
		}
		seen[target] = true
		rate, err := h.chain.FeeRateForTarget(ctx, int(target))
		if err != nil {
			return nil, chainError(err, "fee estimate for %d blocks", target)
		}
		out.Estimates = append(out.Estimates, &pb.FeeEstimate{TargetBlocks: target, SatPerVbyte: rate})
	}
	return out, nil
}

func (h *AddressHandler) BroadcastTransaction(ctx context.Context, req *pb.BroadcastTransactionRequest) (*pb.BroadcastTransactionResponse, error) {
	rawHex := req.GetTxHex()
	if len(rawHex) > 2*maxTxBytes {
		return nil, connect.Errorf(connect.CodeInvalidArgument, "transaction is larger than %d bytes", maxTxBytes)
	}
	raw, err := hex.DecodeString(rawHex)
	if err != nil {
		return nil, connect.Errorf(connect.CodeInvalidArgument, "decode transaction hex: %v", err)
	}
	var tx wire.MsgTx
	if err := tx.Deserialize(bytes.NewReader(raw)); err != nil {
		return nil, connect.Errorf(connect.CodeInvalidArgument, "decode transaction: %v", err)
	}
	txid, err := h.chain.Broadcast(ctx, rawHex)
	if err != nil {
		return nil, connect.Errorf(connect.CodeUnknown, "broadcast: %v", err).WithCause(err)
	}
	return &pb.BroadcastTransactionResponse{Txid: txid}, nil
}

func (h *AddressHandler) GetTransactionHex(ctx context.Context, req *pb.GetTransactionHexRequest) (*pb.GetTransactionHexResponse, error) {
	hash, err := chainhash.NewHashFromStr(req.GetTxid())
	if err != nil || len(req.GetTxid()) != 2*chainhash.HashSize {
		return nil, connect.Errorf(connect.CodeInvalidArgument, "txid %q is not 64 hex characters", req.GetTxid())
	}
	rawHex, err := wallet.TxHexFrom(ctx, h.chain, hash.String())
	if errors.Is(err, wallet.ErrTxNotFound) {
		return nil, connect.Errorf(connect.CodeNotFound, "transaction %s not found", hash).WithCause(err)
	}
	if err != nil {
		return nil, chainError(err, "get transaction %s", hash)
	}
	return &pb.GetTransactionHexResponse{TxHex: rawHex}, nil
}
