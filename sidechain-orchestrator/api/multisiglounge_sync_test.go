package api

import (
	"bytes"
	"context"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"net"
	"os/exec"
	"sort"
	"strings"
	"testing"
	"time"

	"connectrpc.com/connect/v2"
	"github.com/btcsuite/btcd/btcutil"
	"github.com/btcsuite/btcd/btcutil/hdkeychain"
	"github.com/btcsuite/btcd/btcutil/psbt"
	"github.com/btcsuite/btcd/chaincfg"
	"github.com/btcsuite/btcd/wire"
	"github.com/stretchr/testify/require"

	pb "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/multisiglounge/v1"
	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/wallet"
)

const syncTestMnemonic = "abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about"

// loungeRegtest is a throwaway regtest bitcoind for handler e2e tests. It bridges
// the handler's CoreRawCaller to a real node via bitcoin-cli.
type loungeRegtest struct {
	t       *testing.T
	cli     string
	dataDir string
	port    int
	cmd     *exec.Cmd
}

func newLoungeRegtest(t *testing.T) *loungeRegtest {
	t.Helper()
	return startLoungeRegtest(t, "-fallbackfee=0.0001", "-txindex=1")
}

// startLoungeRegtest starts a regtest node with extra bitcoind args.
func startLoungeRegtest(t *testing.T, extraArgs ...string) *loungeRegtest {
	t.Helper()
	cli, err := exec.LookPath("bitcoin-cli")
	if err != nil {
		t.Skip("bitcoin-cli not on PATH; skipping multisig sync e2e")
	}
	daemon, err := exec.LookPath("bitcoind")
	if err != nil {
		t.Skip("bitcoind not on PATH; skipping multisig sync e2e")
	}
	dir := t.TempDir()
	rpcPort := freePort(t)
	p2pPort := freePort(t)
	// -txindex mirrors the bitwindow node: RestoreHistory fetches arbitrary
	// historical txs by id via getrawtransaction, which needs the tx index.
	// Per-node RPC and P2P ports keep concurrent regtest nodes (e.g. the wallet
	// package's e2e running in parallel) from colliding on the defaults.
	args := append([]string{"-regtest", "-datadir=" + dir, "-server=1",
		"-rpcuser=u", "-rpcpassword=p",
		fmt.Sprintf("-rpcport=%d", rpcPort), fmt.Sprintf("-port=%d", p2pPort),
		fmt.Sprintf("-bind=127.0.0.1:%d", p2pPort), "-listen=1"}, extraArgs...)
	cmd := exec.Command(daemon, args...)
	require.NoError(t, cmd.Start())
	rt := &loungeRegtest{t: t, cli: cli, dataDir: dir, port: rpcPort, cmd: cmd}
	t.Cleanup(rt.stop)

	deadline := time.Now().Add(20 * time.Second)
	for time.Now().Before(deadline) {
		if _, err := rt.cliCall("", "getblockchaininfo", ""); err == nil {
			return rt
		}
		time.Sleep(300 * time.Millisecond)
	}
	t.Fatal("bitcoind regtest RPC did not come up")
	return nil
}

func (rt *loungeRegtest) stop() {
	_, stopErr := rt.cliCall("", "stop", "")
	done := make(chan error, 1)
	go func() { done <- rt.cmd.Wait() }()
	select {
	case err := <-done:
		require.NoError(rt.t, err)
	case <-time.After(10 * time.Second):
		require.NoError(rt.t, rt.cmd.Process.Kill())
		require.Error(rt.t, <-done)
		rt.t.Error("the test node did not stop within ten seconds")
	}
	require.NoError(rt.t, stopErr)
}

// freePort returns an OS-assigned free TCP port for the node's RPC.
func freePort(t *testing.T) int {
	t.Helper()
	l, err := net.Listen("tcp", "127.0.0.1:0")
	require.NoError(t, err)
	defer l.Close() //nolint:errcheck
	return l.Addr().(*net.TCPAddr).Port
}

// cliCall invokes bitcoin-cli with positional params (JSON array string). Objects
// and arrays are passed as their compact JSON; scalars as their literal text.
func (rt *loungeRegtest) cliCall(wallet, method, paramsJSON string) ([]byte, error) {
	args := []string{"-regtest", "-datadir=" + rt.dataDir, "-rpcuser=u", "-rpcpassword=p",
		fmt.Sprintf("-rpcport=%d", rt.port)}
	if wallet != "" {
		args = append(args, "-rpcwallet="+wallet)
	}
	args = append(args, method)
	if paramsJSON != "" {
		var params []interface{}
		if err := json.Unmarshal([]byte(paramsJSON), &params); err != nil {
			return nil, err
		}
		for _, p := range params {
			args = append(args, cliArg(p))
		}
	}
	return exec.Command(rt.cli, args...).Output()
}

func cliArg(p interface{}) string {
	switch v := p.(type) {
	case string:
		return v
	case bool:
		if v {
			return "true"
		}
		return "false"
	case float64:
		// Integers come through as float64; render without a trailing ".0".
		if v == float64(int64(v)) {
			return fmt.Sprintf("%d", int64(v))
		}
		return fmt.Sprintf("%v", v)
	default:
		b, _ := json.Marshal(v)
		return string(b)
	}
}

// coreCaller adapts the regtest node to the handler's CoreRawCaller signature.
func (rt *loungeRegtest) coreCaller() CoreRawCaller {
	return func(_ context.Context, method, paramsJSON, wallet string) (json.RawMessage, error) {
		out, err := rt.cliCall(wallet, method, paramsJSON)
		if err != nil {
			return nil, fmt.Errorf("%s: %w", method, err)
		}
		trimmed := strings.TrimSpace(string(out))
		if trimmed == "" {
			return json.RawMessage("null"), nil
		}
		// bitcoin-cli prints bare strings/numbers; wrap a non-JSON scalar so the
		// handler's json.Unmarshal into a string target succeeds.
		if !json.Valid([]byte(trimmed)) {
			b, _ := json.Marshal(trimmed)
			return b, nil
		}
		return json.RawMessage(trimmed), nil
	}
}

func (rt *loungeRegtest) rpcInto(t *testing.T, wallet, method, paramsJSON string, out interface{}) {
	t.Helper()
	res, err := rt.cliCall(wallet, method, paramsJSON)
	require.NoError(t, err, "%s", method)
	if out == nil {
		return
	}
	if sp, ok := out.(*string); ok {
		*sp = strings.TrimSpace(string(res))
		return
	}
	require.NoError(t, json.Unmarshal(res, out), "decode %s: %s", method, res)
}

// loungeSyncTestGroup builds the standard abandon-seed 2-of-3 group used by the
// sync/restore e2e tests, with all three keys owned by the wallet.
func loungeSyncTestGroup(t *testing.T) *pb.GroupData {
	t.Helper()
	net := &chaincfg.SigNetParams
	const h = hdkeychain.HardenedKeyStart
	master, err := hdkeychain.NewMaster(wallet.MnemonicToSeed(syncTestMnemonic, ""), net)
	require.NoError(t, err)
	mpub, err := master.ECPubKey()
	require.NoError(t, err)
	fp := hex.EncodeToString(btcutil.Hash160(mpub.SerializeCompressed())[:4])

	keys := make([]*pb.GroupKey, 0, 3)
	for acct := uint32(2); acct <= 4; acct++ {
		k := master
		for _, p := range []uint32{h + 48, h + 1, h + 0, h + acct} {
			k, err = k.Derive(p)
			require.NoError(t, err)
		}
		pub, nerr := k.Neuter()
		require.NoError(t, nerr)
		keys = append(keys, &pb.GroupKey{
			Owner:          fmt.Sprintf("owner%d", acct),
			Xpub:           pub.String(),
			DerivationPath: fmt.Sprintf("m/48'/1'/0'/%d'", acct),
			Fingerprint:    fp,
			OriginPath:     fmt.Sprintf("48'/1'/0'/%d'", acct),
			IsWallet:       true,
		})
	}
	return &pb.GroupData{Id: "synctest", Name: "Sync Test", N: 3, M: 2, Keys: keys, WatchWalletName: "ms_sync"}
}

func newSyncHandler(rt *loungeRegtest) *MultisigLoungeHandler {
	h := NewMultisigLoungeHandler()
	h.SetCoreCaller(rt.coreCaller())
	return h
}

func TestSyncGroupBalanceE2E(t *testing.T) {
	rt := newLoungeRegtest(t)
	h := newSyncHandler(rt)
	group := loungeSyncTestGroup(t)
	created := time.Now().Add(-24 * time.Hour)
	group.Created = created.UnixMilli()
	rt.rpcInto(t, "", "setmocktime", fmt.Sprintf(`[%d]`, created.Unix()), nil)

	// First SyncGroup creates the watch-only wallet from the Phase-1 descriptors.
	resp, err := h.SyncGroup(context.Background(), &pb.SyncGroupRequest{Group: group})
	require.NoError(t, err)
	require.Equal(t, int64(0), resp.ConfirmedSats)
	require.Equal(t, uint32(0), resp.UtxoCount)

	// Fund the multisig wallet.
	rt.rpcInto(t, "", "createwallet", `["fund"]`, nil)
	var fundAddr string
	rt.rpcInto(t, "fund", "getnewaddress", "", &fundAddr)
	rt.rpcInto(t, "", "generatetoaddress", fmt.Sprintf(`[101,%q]`, fundAddr), nil)

	var msAddr string
	rt.rpcInto(t, "ms_sync", "getnewaddress", "", &msAddr)
	rt.rpcInto(t, "fund", "sendtoaddress", fmt.Sprintf(`[%q,"1.0"]`, msAddr), nil)
	rt.rpcInto(t, "", "generatetoaddress", fmt.Sprintf(`[1,%q]`, fundAddr), nil)

	resp, err = h.SyncGroup(context.Background(), &pb.SyncGroupRequest{Group: group})
	require.NoError(t, err)
	require.Equal(t, int64(100_000_000), resp.ConfirmedSats, "1 BTC confirmed")
	require.Equal(t, uint32(1), resp.UtxoCount)
	require.Len(t, resp.Utxos, 1)
	require.Equal(t, int64(100_000_000), resp.Utxos[0].AmountSats)
	require.Equal(t, msAddr, resp.Utxos[0].Address)

	rt.rpcInto(t, "", "setmocktime", fmt.Sprintf(`[%d]`, time.Now().Unix()), nil)
	rt.rpcInto(t, "", "generatetoaddress", fmt.Sprintf(`[11,%q]`, fundAddr), nil)
	for _, tc := range []struct {
		name     string
		imported bool
	}{
		{name: "ms_restore"},
		{name: "ms_old", imported: true},
	} {
		t.Run(tc.name, func(t *testing.T) {
			group.WatchWalletName = tc.name
			if tc.imported {
				rt.rpcInto(t, "", "createwallet", fmt.Sprintf(`[%q,true,true,"",false,true,false]`, tc.name), nil)
				receive, change, err := wallet.BuildMultisigLoungeDescriptors(groupDataToLoungeGroup(group))
				require.NoError(t, err)
				descs, err := json.Marshal([]map[string]interface{}{
					{"desc": receive, "active": true, "internal": false, "timestamp": "now", "range": []int{0, 1999}, "next_index": 5},
					{"desc": change, "active": true, "internal": true, "timestamp": "now", "range": []int{0, 2999}, "next_index": 7},
				})
				require.NoError(t, err)
				rt.rpcInto(t, tc.name, "importdescriptors", fmt.Sprintf(`[%s]`, descs), nil)
			}

			imports := 0
			caller := rt.coreCaller()
			h.SetCoreCaller(func(ctx context.Context, method, params, name string) (json.RawMessage, error) {
				if method == "importdescriptors" {
					imports++
				}
				return caller(ctx, method, params, name)
			})
			defer h.SetCoreCaller(caller)

			for range 2 {
				resp, err := h.SyncGroup(t.Context(), &pb.SyncGroupRequest{Group: group})
				require.NoError(t, err)
				require.Equal(t, int64(100_000_000), resp.ConfirmedSats)
				require.Len(t, resp.Utxos, 1)
			}
			require.Equal(t, 1, imports)
			history, err := h.RestoreHistory(t.Context(), &pb.RestoreHistoryRequest{Group: group})
			require.NoError(t, err)
			require.Len(t, history.Transactions, 1)
			require.Equal(t, int64(100_000_000), history.Transactions[0].AmountSats)
			require.True(t, history.Transactions[0].IsDeposit)
			if tc.imported {
				var state struct {
					Descriptors []struct {
						Internal bool  `json:"internal"`
						Range    []int `json:"range"`
						Next     int   `json:"next"`
					} `json:"descriptors"`
				}
				rt.rpcInto(t, tc.name, "listdescriptors", "", &state)
				require.Len(t, state.Descriptors, 2)
				for _, d := range state.Descriptors {
					if d.Internal {
						require.Equal(t, []int{0, 2999}, d.Range)
						require.Equal(t, 7, d.Next)
					} else {
						require.Equal(t, []int{0, 1999}, d.Range)
						require.Equal(t, 5, d.Next)
					}
				}
			}
		})
	}
}

func TestRestoreHistoryE2E(t *testing.T) {
	rt := newLoungeRegtest(t)
	h := newSyncHandler(rt)
	group := loungeSyncTestGroup(t)
	ctx := context.Background()

	// Create + fund the watch-only wallet.
	_, err := h.SyncGroup(ctx, &pb.SyncGroupRequest{Group: group})
	require.NoError(t, err)

	rt.rpcInto(t, "", "createwallet", `["fund"]`, nil)
	var fundAddr string
	rt.rpcInto(t, "fund", "getnewaddress", "", &fundAddr)
	rt.rpcInto(t, "", "generatetoaddress", fmt.Sprintf(`[101,%q]`, fundAddr), nil)
	var msAddr string
	rt.rpcInto(t, "ms_sync", "getnewaddress", "", &msAddr)
	rt.rpcInto(t, "fund", "sendtoaddress", fmt.Sprintf(`[%q,"1.0"]`, msAddr), nil)
	rt.rpcInto(t, "", "generatetoaddress", fmt.Sprintf(`[1,%q]`, fundAddr), nil)

	// Build a 2-of-3 spend PSBT and sign with two keys via the Phase-3 path.
	var dest string
	rt.rpcInto(t, "fund", "getnewaddress", "", &dest)
	outs, _ := json.Marshal([]map[string]float64{{dest: 0.5}})
	opts, _ := json.Marshal(map[string]interface{}{"includeWatching": true, "changeAddress": msAddr})
	var funded struct {
		PSBT string `json:"psbt"`
	}
	rt.rpcInto(t, "ms_sync", "walletcreatefundedpsbt", fmt.Sprintf(`["[]",%s,0,%s]`, string(outs), string(opts)), &funded)

	loungeGroup := groupDataToLoungeGroup(group)
	seedHex := hex.EncodeToString(wallet.MnemonicToSeed(syncTestMnemonic, ""))
	net := &chaincfg.SigNetParams
	signOnce := func(acct uint32, base string) string {
		xprv, xpub, derr := wallet.DeriveAccountXprv(seedHex, fmt.Sprintf("m/48'/1'/0'/%d'", acct), net)
		require.NoError(t, derr)
		recv, chg, berr := wallet.BuildMultisigSigningDescriptors(loungeGroup, map[string]string{xpub: xprv})
		require.NoError(t, berr)
		descs, _ := json.Marshal([]string{recv, chg})
		var res struct {
			PSBT string `json:"psbt"`
		}
		rt.rpcInto(t, "", "descriptorprocesspsbt", fmt.Sprintf(`[%q,%s,"ALL",true,false]`, base, string(descs)), &res)
		return res.PSBT
	}
	signedA := signOnce(2, funded.PSBT)
	signedB := signOnce(4, funded.PSBT)

	// Combine + broadcast via the handler.
	cab, err := h.CombineAndBroadcast(ctx, &pb.CombineAndBroadcastRequest{
		Psbts: []string{signedA, signedB},
		Group: group,
	})
	require.NoError(t, err)
	spendTxid := cab.Txid
	require.Len(t, spendTxid, 64)

	// Confirm to 6 blocks so the spend reconstructs as "confirmed".
	rt.rpcInto(t, "", "generatetoaddress", fmt.Sprintf(`[6,%q]`, fundAddr), nil)

	resp, err := h.RestoreHistory(ctx, &pb.RestoreHistoryRequest{Group: group})
	require.NoError(t, err)

	var spend, deposit *pb.MultisigHistoryTx
	for _, tx := range resp.Transactions {
		if tx.Txid == spendTxid {
			spend = tx
		} else if tx.IsDeposit {
			deposit = tx
		}
	}
	require.NotNil(t, spend, "the broadcast spend must appear in restored history")
	var coreTx struct {
		Fee float64 `json:"fee"`
	}
	rt.rpcInto(t, "ms_sync", "gettransaction", fmt.Sprintf(`[%q,true]`, spendTxid), &coreTx)
	fee := btcToSatsInt(-coreTx.Fee)
	require.Positive(t, fee)
	require.Equal(t, fee, spend.GetFeeSats())
	require.NotNil(t, deposit)
	require.Nil(t, deposit.FeeSats)
	// Change lands on the group's own receive address, so Core emits a receive row
	// for this txid too. The restored row must still read as an outgoing 0.5 BTC
	// payment to dest, not as an inbound deposit of the change.
	require.False(t, spend.IsDeposit, "an outgoing spend must not restore as a deposit")
	require.Equal(t, int64(50_000_000), spend.AmountSats, "net amount sent, not the change output")
	require.Equal(t, dest, spend.Destination, "the payee, not the group's own change address")
	require.Equal(t, "confirmed", spend.Status)
	require.GreaterOrEqual(t, spend.Confirmations, uint32(6))
	require.NotEmpty(t, spend.FinalHex, "reconstructed tx must carry the raw hex")
	require.NotEmpty(t, spend.Inputs, "reconstructed tx must carry its inputs")
	require.Equal(t, []uint32{0, 2}, spend.SignerKeyIndices, "the keys of accounts 2 and 4 signed, not account 3")
	require.Empty(t, deposit.SignerKeyIndices, "no group key signs a deposit")
}

// TestRestoreHistoryNetsRowsPerTxid pins the row aggregation without a node:
// listtransactions returns one row per wallet-relevant output, receive rows
// first, so direction, amount and payee must come from all rows of a txid.
func TestRestoreHistoryNetsRowsPerTxid(t *testing.T) {
	// 1 BTC in, 0.5 to an external payee, change back to a group address (which
	// Core reports as a send row plus a receive row, not as change).
	const spendRows = `[
		{"txid":"aa","address":"grp","category":"receive","amount":0.4999,"confirmations":7,"time":100},
		{"txid":"aa","address":"grp","category":"send","amount":-0.4999,"confirmations":7,"time":100},
		{"txid":"aa","address":"payee","category":"send","amount":-0.5,"confirmations":7,"time":100}
	]`
	const depositRows = `[{"txid":"aa","address":"grp","category":"receive","amount":1.0,"confirmations":7,"time":100}]`
	// The group pays 0.1 to its own receive address; Core omits the change.
	const selfRows = `[
		{"txid":"aa","address":"grp","category":"receive","amount":0.1,"confirmations":7,"time":100},
		{"txid":"aa","address":"grp","category":"send","amount":-0.1,"confirmations":7,"time":100}
	]`
	const twoPayeeRows = `[
		{"txid":"aa","address":"payee","category":"send","amount":-0.1,"confirmations":7,"time":100},
		{"txid":"aa","address":"other","category":"send","amount":-0.2,"confirmations":7,"time":100}
	]`
	const dataOutputRows = `[
		{"txid":"aa","address":"payee","category":"send","amount":-0.1,"confirmations":7,"time":100},
		{"txid":"aa","category":"send","amount":0,"confirmations":7,"time":100}
	]`
	// The group's own address is vout[0], as when Core randomises change first.
	const raw = `{"txid":"aa","hex":"0100","vin":[{"txid":"bb","vout":0}],
		"vout":[{"scriptPubKey":{"address":"grp"}},{"scriptPubKey":{"address":"payee"}}]}`

	tests := []struct {
		name        string
		rows        string
		isDeposit   bool
		amountSats  int64
		destination string
		payees      map[string]int64
	}{
		{"spend with change to a group address", spendRows, false, 50_000_000, "payee", map[string]int64{"payee": 50_000_000}},
		{"deposit", depositRows, true, 100_000_000, "grp", map[string]int64{}},
		{"payment to the group itself", selfRows, false, 10_000_000, "grp", map[string]int64{"grp": 10_000_000}},
		{"payment to two payees", twoPayeeRows, false, 30_000_000, "payee", map[string]int64{"payee": 10_000_000, "other": 20_000_000}},
		{"payment with a data output", dataOutputRows, false, 10_000_000, "payee", map[string]int64{"payee": 10_000_000}},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			h := NewMultisigLoungeHandler()
			h.SetCoreCaller(func(_ context.Context, method, _, _ string) (json.RawMessage, error) {
				switch method {
				case "listwallets":
					return json.RawMessage(`["ms_test"]`), nil
				case "listtransactions":
					return json.RawMessage(tt.rows), nil
				case "gettransaction":
					// The complete detail set, which a listtransactions page
					// may split across its count boundary.
					return json.RawMessage(`{"details":` + tt.rows + `}`), nil
				case "getrawtransaction":
					return json.RawMessage(raw), nil
				case "listdescriptors":
					// The watch wallet already covers the indices it hands out.
					return json.RawMessage(`{"descriptors":[
						{"desc":"wsh(x)","active":true,"internal":false,"range":[0,999],"next":0},
						{"desc":"wsh(y)","active":true,"internal":true,"range":[0,999],"next":0}
					]}`), nil
				}
				return nil, fmt.Errorf("unexpected method %s", method)
			})

			resp, err := h.RestoreHistory(context.Background(), &pb.RestoreHistoryRequest{
				Group: &pb.GroupData{Id: "restore", WatchWalletName: "ms_test"},
			})
			require.NoError(t, err)
			require.Len(t, resp.Transactions, 1)
			tx := resp.Transactions[0]
			require.Equal(t, tt.isDeposit, tx.IsDeposit)
			require.Equal(t, tt.amountSats, tx.AmountSats)
			require.Equal(t, tt.destination, tx.Destination)
			payees := map[string]int64{}
			require.Len(t, tx.Payees, len(tt.payees))
			for _, p := range tx.Payees {
				payees[p.Address] += p.AmountSats
			}
			require.Equal(t, tt.payees, payees)
		})
	}
}

// foreignSpend is a signed tx with no group input, and its PSBT.
func foreignSpend(t *testing.T) (txHex, psbtBase64 string) {
	t.Helper()
	tx := wire.NewMsgTx(2)
	tx.AddTxIn(wire.NewTxIn(&wire.OutPoint{Index: 0}, nil, wire.TxWitness{{0x01}}))
	tx.AddTxOut(wire.NewTxOut(30_000_000, []byte{0x51}))
	var buf bytes.Buffer
	require.NoError(t, tx.Serialize(&buf))
	unsigned := tx.Copy()
	unsigned.TxIn[0].Witness = nil
	packet, err := psbt.NewFromUnsignedTx(unsigned)
	require.NoError(t, err)
	b64, err := packet.B64Encode()
	require.NoError(t, err)
	return hex.EncodeToString(buf.Bytes()), b64
}

func TestRestoreHistoryStatus(t *testing.T) {
	tests := []struct {
		name          string
		confirmations int
		status        string
	}{
		{"in the mempool", 0, "broadcasted"},
		{"five blocks", 5, "broadcasted"},
		{"six blocks", 6, "confirmed"},
		{"replaced by a conflicting tx", -7, "conflicted"},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			rows := fmt.Sprintf(`[{"txid":"aa","address":"payee","category":"send","amount":-0.3,"confirmations":%d,"time":100}]`, tt.confirmations)
			spendHex, spendPsbt := foreignSpend(t)
			h := NewMultisigLoungeHandler()
			h.SetCoreCaller(func(_ context.Context, method, _, _ string) (json.RawMessage, error) {
				switch method {
				case "listwallets":
					return json.RawMessage(`["ms_test"]`), nil
				case "listtransactions":
					return json.RawMessage(rows), nil
				case "gettransaction":
					return json.RawMessage(`{"fee":-0.0000019,"hex":"` + spendHex + `","details":` + rows + `,"decoded":{"txid":"aa","vin":[{"txid":"bb","vout":0}]}}`), nil
				case "converttopsbt":
					return json.Marshal(spendPsbt)
				case "walletprocesspsbt":
					return json.Marshal(map[string]string{"psbt": spendPsbt})
				case "listdescriptors":
					return json.RawMessage(`{"descriptors":[
						{"desc":"wsh(x)","active":true,"internal":false,"range":[0,999],"next":0},
						{"desc":"wsh(y)","active":true,"internal":true,"range":[0,999],"next":0}
					]}`), nil
				}
				return nil, fmt.Errorf("unexpected method %s", method)
			})

			resp, err := h.RestoreHistory(context.Background(), &pb.RestoreHistoryRequest{
				Group: &pb.GroupData{Id: "restore", WatchWalletName: "ms_test"},
			})
			require.NoError(t, err)
			require.Len(t, resp.Transactions, 1)
			require.Equal(t, tt.status, resp.Transactions[0].Status)
			require.Equal(t, uint32(max(tt.confirmations, 0)), resp.Transactions[0].Confirmations)
		})
	}
}

// oldBuggyFundGroupDescriptor reproduces the pre-Phase-6 fund_group_modal inline
// descriptor: BIP67-sorted keys joined, with the range suffix appended ONCE to
// the whole join (so only the last key ranges). This is the consensus bug; the
// fix routes fund_group through BuildDescriptors instead.
func oldBuggyFundGroupDescriptor(g *pb.GroupData, change bool) string {
	keys := append([]*pb.GroupKey(nil), g.GetKeys()...)
	sort.SliceStable(keys, func(i, j int) bool { return keys[i].GetXpub() < keys[j].GetXpub() })
	parts := make([]string, len(keys))
	for i, k := range keys {
		if k.GetIsWallet() && k.GetFingerprint() != "" && k.GetOriginPath() != "" {
			parts[i] = fmt.Sprintf("[%s/%s]%s", k.GetFingerprint(), k.GetOriginPath(), k.GetXpub())
		} else {
			parts[i] = k.GetXpub()
		}
	}
	branch := "0"
	if change {
		branch = "1"
	}
	return fmt.Sprintf("wsh(sortedmulti(%d,%s/%s/*))", g.GetM(), strings.Join(parts, ","), branch)
}

// TestFundGroupDescriptorFix proves the fund_group fix: the descriptor it now
// uses (BuildDescriptors) is the standard per-key-ranged form and derives a
// DIFFERENT address set than the old inline single-key-ranged descriptor — i.e.
// the consensus bug is gone, and fund_group now agrees with everything else.
func TestFundGroupDescriptorFix(t *testing.T) {
	rt := newLoungeRegtest(t)
	group := loungeSyncTestGroup(t)

	correctReceive, _, err := wallet.BuildMultisigLoungeDescriptors(groupDataToLoungeGroup(group))
	require.NoError(t, err)
	buggyReceive := oldBuggyFundGroupDescriptor(group, false)

	checksum := func(desc string) string {
		var info struct {
			Descriptor string `json:"descriptor"`
		}
		rt.rpcInto(t, "", "getdescriptorinfo", fmt.Sprintf(`[%q]`, desc), &info)
		return info.Descriptor
	}
	deriveFirst := func(descWithChecksum string) []string {
		var addrs []string
		rt.rpcInto(t, "", "deriveaddresses", fmt.Sprintf(`[%q,[0,3]]`, descWithChecksum), &addrs)
		return addrs
	}

	correctAddrs := deriveFirst(correctReceive) // already carries a checksum
	buggyAddrs := deriveFirst(checksum(buggyReceive))

	require.NotEqual(t, buggyAddrs, correctAddrs,
		"the corrected fund_group descriptor must derive a different address set than the old buggy one")
	// Every cosigner ranges in the corrected form, so addresses differ per index.
	require.NotEqual(t, correctAddrs[0], correctAddrs[1], "corrected descriptor ranges all keys")
}

// TestCreateSpendPsbtE2E proves the CreateSpendPsbt RPC builds a valid fundable
// unsigned PSBT, then chains it through the Go sign→combine→broadcast path to
// confirm the whole flow spends real multisig coins.
func TestCreateSpendPsbtE2E(t *testing.T) {
	rt := newLoungeRegtest(t)
	h := newSyncHandler(rt)
	group := loungeSyncTestGroup(t)
	ctx := context.Background()

	_, err := h.SyncGroup(ctx, &pb.SyncGroupRequest{Group: group})
	require.NoError(t, err)

	rt.rpcInto(t, "", "createwallet", `["fund"]`, nil)
	var fundAddr string
	rt.rpcInto(t, "fund", "getnewaddress", "", &fundAddr)
	rt.rpcInto(t, "", "generatetoaddress", fmt.Sprintf(`[101,%q]`, fundAddr), nil)
	var msAddr string
	rt.rpcInto(t, "ms_sync", "getnewaddress", "", &msAddr)
	rt.rpcInto(t, "fund", "sendtoaddress", fmt.Sprintf(`[%q,"1.0"]`, msAddr), nil)
	rt.rpcInto(t, "", "generatetoaddress", fmt.Sprintf(`[1,%q]`, fundAddr), nil)

	var dest string
	rt.rpcInto(t, "fund", "getnewaddress", "", &dest)

	resp, err := h.CreateSpendPsbt(ctx, &pb.CreateSpendPsbtRequest{
		Group:        group,
		Destinations: []*pb.SpendDestination{{Address: dest, Sats: 50_000_000}},
	})
	require.NoError(t, err)
	require.NotEmpty(t, resp.PsbtBase64)
	require.Positive(t, resp.FeeSats)

	// The returned PSBT decodes, draws inputs from the watch wallet, and pays the
	// destination.
	var decoded struct {
		Tx struct {
			Vin []struct {
				Txid string `json:"txid"`
				Vout uint32 `json:"vout"`
			} `json:"vin"`
			Vout []struct {
				Value        float64 `json:"value"`
				ScriptPubKey struct {
					Address string `json:"address"`
				} `json:"scriptPubKey"`
			} `json:"vout"`
		} `json:"tx"`
	}
	rt.rpcInto(t, "", "decodepsbt", fmt.Sprintf(`[%q]`, resp.PsbtBase64), &decoded)
	require.NotEmpty(t, decoded.Tx.Vin, "PSBT must spend wallet inputs")
	require.Len(t, resp.Inputs, len(decoded.Tx.Vin))
	for i, in := range decoded.Tx.Vin {
		require.Equal(t, in.Txid, resp.Inputs[i].Txid)
		require.Equal(t, in.Vout, resp.Inputs[i].Vout)
	}
	var paysDest bool
	for _, o := range decoded.Tx.Vout {
		if o.ScriptPubKey.Address == dest {
			paysDest = true
			require.InDelta(t, 0.5, o.Value, 1e-8)
		}
	}
	require.True(t, paysDest, "PSBT must pay the requested destination")

	// Chain it through the full Go path: sign with two keys, combine, broadcast.
	loungeGroup := groupDataToLoungeGroup(group)
	seedHex := hex.EncodeToString(wallet.MnemonicToSeed(syncTestMnemonic, ""))
	net := &chaincfg.SigNetParams
	signOnce := func(acct uint32, base string) string {
		xprv, xpub, derr := wallet.DeriveAccountXprv(seedHex, fmt.Sprintf("m/48'/1'/0'/%d'", acct), net)
		require.NoError(t, derr)
		recv, chg, berr := wallet.BuildMultisigSigningDescriptors(loungeGroup, map[string]string{xpub: xprv})
		require.NoError(t, berr)
		descs, _ := json.Marshal([]string{recv, chg})
		var r struct {
			PSBT string `json:"psbt"`
		}
		rt.rpcInto(t, "", "descriptorprocesspsbt", fmt.Sprintf(`[%q,%s,"ALL",true,false]`, base, string(descs)), &r)
		return r.PSBT
	}
	cab, err := h.CombineAndBroadcast(ctx, &pb.CombineAndBroadcastRequest{
		Psbts: []string{signOnce(2, resp.PsbtBase64), signOnce(3, resp.PsbtBase64)},
		Group: group,
	})
	require.NoError(t, err)
	require.Len(t, cab.Txid, 64, "the CreateSpendPsbt output must sign+combine+broadcast end to end")
}

// The node runs with no fee estimate and no txindex, like a new node.
func TestCreateSpendPsbtWithNoFeeEstimateE2E(t *testing.T) {
	rt := startLoungeRegtest(t)
	h := newSyncHandler(rt)
	group := loungeSyncTestGroup(t)
	ctx := t.Context()

	_, err := h.SyncGroup(ctx, &pb.SyncGroupRequest{Group: group})
	require.NoError(t, err)

	rt.rpcInto(t, "", "createwallet", `["fund"]`, nil)
	var fundAddr string
	rt.rpcInto(t, "fund", "getnewaddress", "", &fundAddr)
	rt.rpcInto(t, "", "generatetoaddress", fmt.Sprintf(`[101,%q]`, fundAddr), nil)
	var msAddr string
	rt.rpcInto(t, "ms_sync", "getnewaddress", "", &msAddr)
	rt.rpcInto(t, "fund", "sendtoaddress",
		fmt.Sprintf(`[%q,"1.0","","",false,true,null,"unset",false,2]`, msAddr), nil)

	resp, err := h.SyncGroup(ctx, &pb.SyncGroupRequest{Group: group})
	require.NoError(t, err)
	require.Zero(t, resp.ConfirmedSats, "a coin from another wallet is not trusted before a block")
	require.Equal(t, int64(100_000_000), resp.PendingSats)
	require.Zero(t, resp.UtxoCount, "the count holds only the coins of the balance")

	rt.rpcInto(t, "", "generatetoaddress", fmt.Sprintf(`[1,%q]`, fundAddr), nil)
	resp, err = h.SyncGroup(ctx, &pb.SyncGroupRequest{Group: group})
	require.NoError(t, err)
	require.Equal(t, int64(100_000_000), resp.ConfirmedSats)
	require.Equal(t, uint32(1), resp.UtxoCount)

	rt.rpcInto(t, "", "generatetoaddress", fmt.Sprintf(`[2,%q]`, fundAddr), nil)
	history, err := h.RestoreHistory(ctx, &pb.RestoreHistoryRequest{Group: group})
	require.NoError(t, err)
	require.Len(t, history.Transactions, 1, "a confirmed deposit lists with no txindex")
	require.EqualValues(t, 3, history.Transactions[0].Confirmations)
	require.Equal(t, int64(100_000_000), history.Transactions[0].AmountSats)
	require.NotEmpty(t, history.Transactions[0].FinalHex)

	var dest string
	rt.rpcInto(t, "fund", "getnewaddress", "", &dest)
	destValue := func(psbt string) float64 {
		var decoded struct {
			Tx struct {
				Vout []struct {
					Value        float64 `json:"value"`
					ScriptPubKey struct {
						Address string `json:"address"`
					} `json:"scriptPubKey"`
				} `json:"vout"`
			} `json:"tx"`
		}
		rt.rpcInto(t, "", "decodepsbt", fmt.Sprintf(`[%q]`, psbt), &decoded)
		for _, o := range decoded.Tx.Vout {
			if o.ScriptPubKey.Address == dest {
				return o.Value
			}
		}
		t.Fatalf("psbt pays no output to %s", dest)
		return 0
	}

	spend, err := h.CreateSpendPsbt(ctx, &pb.CreateSpendPsbtRequest{
		Group:        group,
		Destinations: []*pb.SpendDestination{{Address: dest, Sats: 50_000_000}},
	})
	require.NoError(t, err, "a node with no fee estimate pays the relay floor")
	require.Positive(t, spend.FeeSats)
	require.InDelta(t, 0.5, destValue(spend.PsbtBase64), 1e-9)

	all, err := h.CreateSpendPsbt(ctx, &pb.CreateSpendPsbtRequest{
		Group:                  group,
		Destinations:           []*pb.SpendDestination{{Address: dest, Sats: 100_000_000}},
		SubtractFeeFromOutputs: true,
	})
	require.NoError(t, err, "the full balance funds when the fee comes from the amount")
	require.InDelta(t, float64(100_000_000-all.FeeSats)/1e8, destValue(all.PsbtBase64), 1e-9)
}

// A spend leaves out the coins that open drafts hold.
func TestCreateSpendPsbtLeavesHeldCoinsE2E(t *testing.T) {
	rt := newLoungeRegtest(t)
	h := newSyncHandler(rt)
	group := loungeSyncTestGroup(t)
	ctx := t.Context()

	_, err := h.SyncGroup(ctx, &pb.SyncGroupRequest{Group: group})
	require.NoError(t, err)

	rt.rpcInto(t, "", "createwallet", `["fund"]`, nil)
	var fundAddr string
	rt.rpcInto(t, "fund", "getnewaddress", "", &fundAddr)
	rt.rpcInto(t, "", "generatetoaddress", fmt.Sprintf(`[101,%q]`, fundAddr), nil)
	for range 2 {
		var msAddr string
		rt.rpcInto(t, "ms_sync", "getnewaddress", "", &msAddr)
		rt.rpcInto(t, "fund", "sendtoaddress", fmt.Sprintf(`[%q,"0.5"]`, msAddr), nil)
	}
	rt.rpcInto(t, "", "generatetoaddress", fmt.Sprintf(`[1,%q]`, fundAddr), nil)

	var dest string
	rt.rpcInto(t, "fund", "getnewaddress", "", &dest)
	spend := func(held []*pb.MultisigHistoryInput) (*pb.CreateSpendPsbtResponse, error) {
		return h.CreateSpendPsbt(ctx, &pb.CreateSpendPsbtRequest{
			Group:        group,
			Destinations: []*pb.SpendDestination{{Address: dest, Sats: 20_000_000}},
			HeldInputs:   held,
		})
	}
	outpoints := func(ins []*pb.MultisigHistoryInput) []string {
		var out []string
		for _, in := range ins {
			out = append(out, fmt.Sprintf("%s:%d", in.Txid, in.Vout))
		}
		return out
	}

	first, err := spend(nil)
	require.NoError(t, err)
	require.Len(t, first.Inputs, 1)

	for range 3 {
		next, err := spend(first.Inputs)
		require.NoError(t, err)
		require.NotEmpty(t, next.Inputs)
		require.NotContains(t, outpoints(next.Inputs), outpoints(first.Inputs)[0],
			"a new draft must not spend the coin of an open draft")
	}

	second, err := spend(first.Inputs)
	require.NoError(t, err)
	_, err = spend(append(first.Inputs, second.Inputs...))
	require.Error(t, err, "no free coin is left")

	var locked []coreOutpoint
	rt.rpcInto(t, "ms_sync", "listlockunspent", "", &locked)
	require.Empty(t, locked, "the held coins are unlocked after each spend")

	cli := rt.coreCaller()
	h.SetCoreCaller(func(ctx context.Context, method, paramsJSON, wallet string) (json.RawMessage, error) {
		if err := ctx.Err(); err != nil {
			return nil, err
		}
		return cli(ctx, method, paramsJSON, wallet)
	})
	canceled, cancel := context.WithCancel(ctx)
	err = h.fundAroundHeldCoins(canceled, "ms_sync", first.Inputs, func() error {
		cancel()
		return canceled.Err()
	})
	require.ErrorIs(t, err, context.Canceled)
	rt.rpcInto(t, "ms_sync", "listlockunspent", "", &locked)
	require.Empty(t, locked, "a canceled request unlocks the held coins")

	spent := &pb.MultisigHistoryInput{Txid: strings.Repeat("ab", 32), Vout: 7}
	_, err = spend([]*pb.MultisigHistoryInput{spent})
	require.NoError(t, err, "a held coin that is spent or unknown is left out")
}

func TestBtcPerKvbToSatPerVb(t *testing.T) {
	for _, tc := range []struct {
		btcPerKvb float64
		want      string
	}{
		{0.00001, "1"},
		{0.000001, "0.1"},
		{0.00012345678, "12.346"},
	} {
		got, err := json.Marshal(btcPerKvbToSatPerVb(tc.btcPerKvb))
		require.NoError(t, err)
		require.Equal(t, tc.want, string(got), "Core rejects a rate with more than 3 decimals")
	}
}

func TestGetGroupBalanceReadsWithoutCreatingTheWallet(t *testing.T) {
	rt := newLoungeRegtest(t)
	h := newSyncHandler(rt)
	group := loungeSyncTestGroup(t)
	ctx := t.Context()

	var writes []string
	caller := rt.coreCaller()
	h.SetCoreCaller(func(ctx context.Context, method, params, name string) (json.RawMessage, error) {
		if method == "createwallet" || method == "importdescriptors" {
			writes = append(writes, method)
		}
		return caller(ctx, method, params, name)
	})

	_, err := h.GetGroupBalance(ctx, &pb.SyncGroupRequest{Group: group})
	require.Equal(t, connect.CodeNotFound, connect.CodeOf(err), "%v", err)
	_, err = h.GetGroupHistory(ctx, &pb.RestoreHistoryRequest{Group: group})
	require.Equal(t, connect.CodeNotFound, connect.CodeOf(err), "%v", err)
	require.Empty(t, writes)

	_, err = h.SyncGroup(ctx, &pb.SyncGroupRequest{Group: group})
	require.NoError(t, err)
	writes = nil

	rt.rpcInto(t, "", "createwallet", `["fund"]`, nil)
	var fundAddr, msAddr string
	rt.rpcInto(t, "fund", "getnewaddress", "", &fundAddr)
	rt.rpcInto(t, "", "generatetoaddress", fmt.Sprintf(`[101,%q]`, fundAddr), nil)
	rt.rpcInto(t, "ms_sync", "getnewaddress", "", &msAddr)
	rt.rpcInto(t, "fund", "sendtoaddress", fmt.Sprintf(`[%q,"0.5"]`, msAddr), nil)
	rt.rpcInto(t, "", "generatetoaddress", fmt.Sprintf(`[1,%q]`, fundAddr), nil)
	rt.rpcInto(t, "", "unloadwallet", `["ms_sync"]`, nil)

	balance, err := h.GetGroupBalance(ctx, &pb.SyncGroupRequest{Group: group})
	require.NoError(t, err)
	require.Equal(t, int64(50_000_000), balance.ConfirmedSats)
	require.Equal(t, uint32(1), balance.UtxoCount)
	history, err := h.GetGroupHistory(ctx, &pb.RestoreHistoryRequest{Group: group})
	require.NoError(t, err)
	require.Len(t, history.Transactions, 1)
	require.True(t, history.Transactions[0].IsDeposit)
	require.Empty(t, writes)
}
