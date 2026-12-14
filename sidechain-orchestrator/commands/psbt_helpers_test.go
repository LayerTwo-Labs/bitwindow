package commands

import (
	"bytes"
	"context"
	"crypto/sha256"
	"encoding/base64"
	"encoding/hex"
	"errors"
	"net/http"
	"net/http/httptest"
	"os"
	"strings"
	"testing"

	"connectrpc.com/connect/v2"
	"connectrpc.com/connect/v2/connecthttp"
	pb "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/walletmanager/v1"
	rpc "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/walletmanager/v1/walletmanagerv1connect"
	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/wallet"
	"github.com/btcsuite/btcd/btcec/v2"
	"github.com/btcsuite/btcd/btcutil"
	"github.com/btcsuite/btcd/btcutil/psbt"
	"github.com/btcsuite/btcd/chaincfg"
	"github.com/btcsuite/btcd/chaincfg/chainhash"
	"github.com/btcsuite/btcd/txscript"
	"github.com/btcsuite/btcd/wire"
	"github.com/stretchr/testify/require"
	"github.com/urfave/cli/v2"
	"google.golang.org/protobuf/proto"
)

const psbtTestAddress = "1BoatSLRHtKNngkdXEeobR76b53LETtpyT"
const psbtTestReceiveAddress = "bc1qcr8te4kr609gcawutmrza0j4xv80jy8z306fyu"

type psbtTestDaemon struct {
	rpc.UnimplementedWalletManagerServiceHandler
	status     *pb.GetWalletStatusResponse
	wallets    *pb.ListWalletsResponse
	preview    *pb.DecodeTransactionResponse
	fail       string
	calls      []string
	decoded    *pb.DecodeTransactionRequest
	signed     *pb.SignPsbtRequest
	finalized  *pb.FinalizePsbtRequest
	broadcast  *pb.BroadcastTransactionRequest
	signedPSBT string
}

func (d *psbtTestDaemon) step(name string) error {
	d.calls = append(d.calls, name)
	if d.fail == name {
		return connect.NewError(connect.CodeUnavailable, "RPC failed")
	}
	return nil
}

func (d *psbtTestDaemon) GetWalletStatus(context.Context, *pb.GetWalletStatusRequest) (*pb.GetWalletStatusResponse, error) {
	if err := d.step("status"); err != nil {
		return nil, err
	}
	return d.status, nil
}

func (d *psbtTestDaemon) ListWallets(context.Context, *pb.ListWalletsRequest) (*pb.ListWalletsResponse, error) {
	if err := d.step("wallets"); err != nil {
		return nil, err
	}
	return d.wallets, nil
}

func (d *psbtTestDaemon) DecodeTransaction(_ context.Context, req *pb.DecodeTransactionRequest) (*pb.DecodeTransactionResponse, error) {
	d.decoded = proto.Clone(req).(*pb.DecodeTransactionRequest)
	if err := d.step("decode"); err != nil {
		return nil, err
	}
	return d.preview, nil
}

func (d *psbtTestDaemon) SignPsbt(_ context.Context, req *pb.SignPsbtRequest) (*pb.SignPsbtResponse, error) {
	d.signed = proto.Clone(req).(*pb.SignPsbtRequest)
	if err := d.step("sign"); err != nil {
		return nil, err
	}
	packet := d.signedPSBT
	if packet == "" {
		packet = "signed-psbt"
	}
	return &pb.SignPsbtResponse{PsbtBase64: packet}, nil
}

func (d *psbtTestDaemon) FinalizePsbt(_ context.Context, req *pb.FinalizePsbtRequest) (*pb.FinalizePsbtResponse, error) {
	d.finalized = proto.Clone(req).(*pb.FinalizePsbtRequest)
	if err := d.step("finalize"); err != nil {
		return nil, err
	}
	return &pb.FinalizePsbtResponse{RawTxHex: "final-transaction"}, nil
}

func (d *psbtTestDaemon) BroadcastTransaction(_ context.Context, req *pb.BroadcastTransactionRequest) (*pb.BroadcastTransactionResponse, error) {
	d.broadcast = proto.Clone(req).(*pb.BroadcastTransactionRequest)
	if err := d.step("broadcast"); err != nil {
		return nil, err
	}
	return &pb.BroadcastTransactionResponse{Txid: "txid"}, nil
}

type psbtTestFlow struct {
	app    *cli.App
	daemon *psbtTestDaemon
	client rpc.WalletManagerServiceClient
	output *bytes.Buffer
}

func newPSBTTestFlow(t *testing.T) *psbtTestFlow {
	t.Helper()
	payee, err := btcutil.DecodeAddress(psbtTestAddress, &chaincfg.MainNetParams)
	require.NoError(t, err)
	payeeScript, err := txscript.PayToAddrScript(payee)
	require.NoError(t, err)
	dataScript, err := txscript.NewScriptBuilder().AddOp(txscript.OP_RETURN).AddData([]byte(psbtTestReceiveAddress)).Script()
	require.NoError(t, err)
	daemon := &psbtTestDaemon{
		status: &pb.GetWalletStatusResponse{State: pb.WalletState_WALLET_STATE_UNLOCKED, ActiveWalletId: "active-wallet"},
		wallets: &pb.ListWalletsResponse{
			ActiveWalletId: "active-wallet",
			Wallets: []*pb.WalletMetadata{
				{Id: "active-wallet", WalletType: pb.WalletType_WALLET_TYPE_ELECTRUM},
				{Id: "other-wallet", WalletType: pb.WalletType_WALLET_TYPE_ELECTRUM},
			},
		},
		preview: &pb.DecodeTransactionResponse{
			IsPsbt: true, HasFee: true, HasTotalInput: true,
			Inputs:  []*pb.TransactionInput{{Sequence: 0xfffffffe}},
			FeeSats: 452, TotalInputSats: 100010453, TotalOutputSats: 100010001,
			Outputs: []*pb.TransactionOutput{
				{ValueSats: 100000001, ScriptPubkeyHex: hex.EncodeToString(payeeScript)},
				{ScriptPubkeyHex: hex.EncodeToString(dataScript)},
				{ValueSats: 10000, ScriptPubkeyHex: "0014deadbeef", IsChange: true, IsMine: true},
			},
		},
	}
	mux := http.NewServeMux()
	rpcServer := connect.NewServer()
	rpc.RegisterWalletManagerServiceHandler(rpcServer, daemon)
	connecthttp.Mount(mux, rpcServer, connecthttp.WithReadMaxBytes(0))
	server := httptest.NewServer(mux)
	t.Cleanup(server.Close)
	output := &bytes.Buffer{}
	return &psbtTestFlow{
		app: &cli.App{Reader: strings.NewReader("yes\n"), Writer: output}, daemon: daemon, output: output,
		client: rpc.NewWalletManagerServiceClient(connect.NewClient(connecthttp.NewTransport(server.Client(), server.URL, connecthttp.WithReadMaxBytes(0)))),
	}
}

func setPSBTMultisig(f *psbtTestFlow) {
	f.daemon.wallets.Wallets[0].WatchOnly = true
	f.daemon.wallets.Wallets[0].Multisig = &pb.MultisigInfo{
		M: 2, N: 3,
		Cosigners: []*pb.MultisigCosignerInfo{{Held: false}, {Held: false}, {Held: false}},
	}
}

type psbtTestPackets struct {
	original string
	first    string
	second   string
	complete string
}

// newPSBTTestPackets builds a 2-of-3 multisig spend and its partial signatures.
func newPSBTTestPackets(t *testing.T) psbtTestPackets {
	t.Helper()
	keys := make([]*btcec.PrivateKey, 3)
	addresses := make([]*btcutil.AddressPubKey, 3)
	for i := range keys {
		keys[i], _ = btcec.PrivKeyFromBytes([]byte{byte(i + 1)})
		var err error
		addresses[i], err = btcutil.NewAddressPubKey(keys[i].PubKey().SerializeCompressed(), &chaincfg.MainNetParams)
		require.NoError(t, err)
	}
	witnessScript, err := txscript.MultiSigScript(addresses, 2)
	require.NoError(t, err)
	hash := sha256.Sum256(witnessScript)
	inputScript, err := txscript.NewScriptBuilder().AddOp(txscript.OP_0).AddData(hash[:]).Script()
	require.NoError(t, err)
	payee, err := btcutil.DecodeAddress(psbtTestAddress, &chaincfg.MainNetParams)
	require.NoError(t, err)
	payeeScript, err := txscript.PayToAddrScript(payee)
	require.NoError(t, err)
	dataScript, err := txscript.NewScriptBuilder().AddOp(txscript.OP_RETURN).AddData([]byte(psbtTestReceiveAddress)).Script()
	require.NoError(t, err)
	changeAddress, err := btcutil.DecodeAddress(psbtTestReceiveAddress, &chaincfg.MainNetParams)
	require.NoError(t, err)
	changeScript, err := txscript.PayToAddrScript(changeAddress)
	require.NoError(t, err)
	transaction := wire.NewMsgTx(2)
	transaction.AddTxIn(wire.NewTxIn(wire.NewOutPoint(&chainhash.Hash{1}, 0), nil, nil))
	transaction.TxIn[0].Sequence = 0xfffffffe
	transaction.AddTxOut(wire.NewTxOut(100000001, payeeScript))
	transaction.AddTxOut(wire.NewTxOut(0, dataScript))
	transaction.AddTxOut(wire.NewTxOut(10000, changeScript))
	packet, err := psbt.NewFromUnsignedTx(transaction)
	require.NoError(t, err)
	packet.Inputs[0].WitnessUtxo = wire.NewTxOut(100010453, inputScript)
	packet.Inputs[0].WitnessScript = witnessScript
	original, err := packet.B64Encode()
	require.NoError(t, err)
	hashes := txscript.NewTxSigHashes(transaction, txscript.NewCannedPrevOutputFetcher(inputScript, 100010453))
	partials := make([]string, 2)
	for i := range partials {
		copy, err := psbt.NewFromRawBytes(strings.NewReader(original), true)
		require.NoError(t, err)
		signature, err := txscript.RawTxInWitnessSignature(transaction, hashes, 0, 100010453, witnessScript, txscript.SigHashAll, keys[i])
		require.NoError(t, err)
		copy.Inputs[0].PartialSigs = []*psbt.PartialSig{{PubKey: keys[i].PubKey().SerializeCompressed(), Signature: signature}}
		partials[i], err = copy.B64Encode()
		require.NoError(t, err)
	}
	complete, err := (&wallet.ElectrumBackend{}).CombinePSBT([]string{original, partials[0], partials[1]})
	require.NoError(t, err)
	return psbtTestPackets{original: original, first: partials[0], second: partials[1], complete: complete}
}

func writePSBTTestPacket(t *testing.T, path, packet string, binary bool) {
	t.Helper()
	data := []byte(" \n" + packet + "\n")
	if binary {
		var err error
		data, err = base64.StdEncoding.DecodeString(packet)
		require.NoError(t, err)
	}
	require.NoError(t, os.WriteFile(path, data, 0o600))
}

type psbtErrorReader struct{}

func (psbtErrorReader) Read([]byte) (int, error) { return 0, errors.New("read failed") }

type psbtReaderFunc func([]byte) (int, error)

func (f psbtReaderFunc) Read(p []byte) (int, error) { return f(p) }

type psbtErrorWriter struct {
	writes int
	failAt int
}

func (w *psbtErrorWriter) Write(p []byte) (int, error) {
	w.writes++
	if w.writes == w.failAt {
		return 0, errors.New("write failed")
	}
	return len(p), nil
}
