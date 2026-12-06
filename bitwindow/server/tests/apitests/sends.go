package apitests

import (
	"bytes"
	"context"
	"encoding/hex"
	"fmt"
	"sync"

	"connectrpc.com/connect/v2"
	"github.com/btcsuite/btcd/txscript"
	"github.com/btcsuite/btcd/wire"
	"go.uber.org/mock/gomock"

	"github.com/LayerTwo-Labs/sidesail/bitwindow/server/tests/mocks"
	orchpb "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/walletmanager/v1"
)

// Sends answers SendTransaction with a real transaction, and
// GetTransactionDetails with that transaction.
type Sends struct {
	// OpReturnVout is the output index of the OP_RETURN in each new transaction.
	OpReturnVout int
	// FeeSats is the fee that GetTransactionDetails gives.
	FeeSats int64
	// OnSend, when set, sees each send request.
	OnSend func(*orchpb.SendTransactionRequest)

	mu            sync.Mutex
	raw           map[string]string
	confirmations map[string]int32
	replaced      map[string]bool
	holder        map[string]string
	walletErr     map[string]error
	detailsErr    error
	sent          []*orchpb.SendTransactionRequest
}

// ExpectSends makes mock answer each send with a transaction that holds the
// OP_RETURN of the request.
func ExpectSends(mock *mocks.MockWalletManagerServiceClient) *Sends {
	s := &Sends{FeeSats: 1000, raw: map[string]string{}, confirmations: map[string]int32{}, replaced: map[string]bool{}, holder: map[string]string{}, walletErr: map[string]error{}}
	mock.EXPECT().
		SendTransaction(gomock.Any(), gomock.Any()).
		DoAndReturn(func(_ context.Context, req *orchpb.SendTransactionRequest) (*orchpb.SendTransactionResponse, error) {
			return s.send(req)
		}).
		AnyTimes()
	mock.EXPECT().
		GetTransactionDetails(gomock.Any(), gomock.Any()).
		DoAndReturn(func(_ context.Context, req *orchpb.GetTransactionDetailsRequest) (*orchpb.GetTransactionDetailsResponse, error) {
			return s.details(req.WalletId, req.Txid)
		}).
		AnyTimes()
	return s
}

// Confirm gives the transaction txid this number of confirmations.
func (s *Sends) Confirm(txid string, confirmations int32) {
	s.mu.Lock()
	defer s.mu.Unlock()
	s.confirmations[txid] = confirmations
}

// Replace makes the chain lose the transaction txid to a replacement.
func (s *Sends) Replace(txid string) {
	s.mu.Lock()
	defer s.mu.Unlock()
	s.replaced[txid] = true
}

// HoldIn makes only the wallet walletID read the transaction txid.
func (s *Sends) HoldIn(txid, walletID string) {
	s.mu.Lock()
	defer s.mu.Unlock()
	s.holder[txid] = walletID
}

// FailWallet makes each later GetTransactionDetails of the wallet walletID return err.
func (s *Sends) FailWallet(walletID string, err error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	s.walletErr[walletID] = err
}

// FailDetails makes each later GetTransactionDetails return err.
func (s *Sends) FailDetails(err error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	s.detailsErr = err
}

// Sent returns the send requests, oldest first.
func (s *Sends) Sent() []*orchpb.SendTransactionRequest {
	s.mu.Lock()
	defer s.mu.Unlock()
	return append([]*orchpb.SendTransactionRequest(nil), s.sent...)
}

func (s *Sends) send(req *orchpb.SendTransactionRequest) (*orchpb.SendTransactionResponse, error) {
	data, err := hex.DecodeString(req.OpReturnHex)
	if err != nil {
		return nil, fmt.Errorf("decode op_return_hex: %w", err)
	}
	opReturn, err := txscript.NewScriptBuilder().
		AddOp(txscript.OP_RETURN).AddFullData(data).Script()
	if err != nil {
		return nil, fmt.Errorf("build OP_RETURN script: %w", err)
	}

	s.mu.Lock()
	defer s.mu.Unlock()
	tx := wire.NewMsgTx(2)
	tx.AddTxIn(&wire.TxIn{PreviousOutPoint: wire.OutPoint{Index: uint32(len(s.sent))}})
	change := &wire.TxOut{Value: 50_000, PkScript: []byte{txscript.OP_1, txscript.OP_DATA_32}}
	change.PkScript = append(change.PkScript, make([]byte, 32)...)
	for range s.OpReturnVout {
		tx.AddTxOut(change)
	}
	tx.AddTxOut(&wire.TxOut{PkScript: opReturn})
	if s.OpReturnVout == 0 {
		tx.AddTxOut(change)
	}
	var buf bytes.Buffer
	if err := tx.Serialize(&buf); err != nil {
		return nil, fmt.Errorf("serialise transaction: %w", err)
	}
	txid := tx.TxID()
	s.raw[txid] = hex.EncodeToString(buf.Bytes())
	s.sent = append(s.sent, req)
	if s.OnSend != nil {
		s.OnSend(req)
	}
	return &orchpb.SendTransactionResponse{Txid: txid}, nil
}

func (s *Sends) details(walletID, txid string) (*orchpb.GetTransactionDetailsResponse, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	if s.detailsErr != nil {
		return nil, s.detailsErr
	}
	if err := s.walletErr[walletID]; err != nil {
		return nil, err
	}
	if holder, ok := s.holder[txid]; s.replaced[txid] || (ok && holder != walletID) {
		return nil, connect.NewError(connect.CodeNotFound, "the chain holds no such transaction: "+txid)
	}
	raw, found := s.raw[txid]
	if !found {
		return nil, fmt.Errorf("no transaction %s", txid)
	}
	return &orchpb.GetTransactionDetailsResponse{RawHex: raw, FeeSats: s.FeeSats, Confirmations: s.confirmations[txid]}, nil
}
