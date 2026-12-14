package api

import (
	"bytes"
	"context"
	"encoding/hex"
	"fmt"
	"testing"

	"github.com/btcsuite/btcd/btcutil"
	"github.com/btcsuite/btcd/chaincfg"
	"github.com/btcsuite/btcd/chaincfg/chainhash"
	"github.com/btcsuite/btcd/txscript"
	"github.com/btcsuite/btcd/wire"
	"github.com/rs/zerolog"
	"github.com/stretchr/testify/require"

	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/config"
	pb "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/walletmanager/v1"
	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/wallet"
)

const txTestAddress = "1BoatSLRHtKNngkdXEeobR76b53LETtpyT"
const txTestDataAddress = "bc1qcr8te4kr609gcawutmrza0j4xv80jy8z306fyu"

type txTestBackend struct {
	detailsProvider
	transactions []wallet.WalletTransaction
	hexByID      map[string]string
	readIDs      []string
	walletID     string
	readError    error
}

func (f *txTestBackend) ListTransactions(_ context.Context, _ string, count int) ([]wallet.WalletTransaction, error) {
	if count > 0 && count < len(f.transactions) {
		return f.transactions[:count], nil
	}
	return f.transactions, nil
}

func (f *txTestBackend) GetWalletTransaction(_ context.Context, walletID, txid string) (*wallet.WalletTx, error) {
	f.readIDs = append(f.readIDs, txid)
	f.walletID = walletID
	if f.readError != nil {
		return nil, f.readError
	}
	raw, ok := f.hexByID[txid]
	if !ok {
		return nil, fmt.Errorf("transaction %s is absent", txid)
	}
	return &wallet.WalletTx{TxID: txid, Hex: raw}, nil
}

func newTxTestHandler(t *testing.T, backend *txTestBackend) (*WalletHandler, string) {
	t.Helper()
	log := zerolog.New(zerolog.NewTestWriter(t))
	svc := wallet.NewService(t.TempDir(), log)
	svc.SetNetwork(string(config.NetworkECash))
	require.NoError(t, svc.Init())
	t.Cleanup(func() { svc.Close() })
	w, err := svc.GenerateWallet("Test", "", "", nil)
	require.NoError(t, err)
	h := NewWalletHandler(svc)
	h.SetEngine(wallet.NewWalletEngine(svc, backend, wallet.StaticParams(&chaincfg.MainNetParams), log))
	return h, w.ID
}

// txTestOutputs returns a payment output and an OP_RETURN output.
func txTestOutputs(t *testing.T) []*pb.TransactionOutput {
	t.Helper()
	address, err := btcutil.DecodeAddress(txTestAddress, &chaincfg.MainNetParams)
	require.NoError(t, err)
	script, err := txscript.PayToAddrScript(address)
	require.NoError(t, err)
	data, err := txscript.NewScriptBuilder().AddOp(txscript.OP_RETURN).AddData([]byte(txTestDataAddress)).Script()
	require.NoError(t, err)
	return []*pb.TransactionOutput{
		{ValueSats: 1, Address: txTestAddress, ScriptPubkeyHex: hex.EncodeToString(script)},
		{ValueSats: 0, ScriptPubkeyHex: hex.EncodeToString(data)},
	}
}

func txTestTransaction(t *testing.T, outputs []*pb.TransactionOutput) (string, *wallet.RawTransaction) {
	t.Helper()
	tx := wire.NewMsgTx(2)
	tx.AddTxIn(wire.NewTxIn(wire.NewOutPoint(&chainhash.Hash{1}, 0), nil, nil))
	rawTx := &wallet.RawTransaction{}
	for _, output := range outputs {
		script, err := hex.DecodeString(output.ScriptPubkeyHex)
		require.NoError(t, err)
		tx.AddTxOut(wire.NewTxOut(output.ValueSats, script))
		rawTx.Vout = append(rawTx.Vout, wallet.RawTxOut{
			Value:        float64(output.ValueSats) / 1e8,
			ScriptPubKey: wallet.ScriptPubKey{Address: output.Address, Hex: output.ScriptPubkeyHex},
		})
	}
	rawTx.TxID = tx.TxHash().String()
	var raw bytes.Buffer
	require.NoError(t, tx.Serialize(&raw))
	rawTx.Hex = hex.EncodeToString(raw.Bytes())
	return rawTx.Hex, rawTx
}
