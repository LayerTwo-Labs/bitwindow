//go:build integration

package orchestrator_test

import (
	"bytes"
	"context"
	"errors"
	"fmt"
	"net/http"
	"os"
	"os/exec"
	"path/filepath"
	"slices"
	"strings"
	"sync"
	"testing"
	"time"

	"connectrpc.com/connect/v2"
	"connectrpc.com/connect/v2/connecthttp"
	orchestrator "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator"
	bmmpb "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/bmm/v1"
	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/bmm/v1/bmmv1connect"
	orchpb "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/orchestrator/v1"
	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/orchestrator/v1/orchestratorv1connect"
	wmpb "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/walletmanager/v1"
	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/walletmanager/v1/walletmanagerv1connect"
	"github.com/stretchr/testify/require"
)

// appChain is the sidechain node that an app UI test runs through drivechaind.
type appChain struct {
	// name is drivechaind's name of the node binary, and the app directory.
	name    string
	slot    int
	rpcPort int
	binary  orchpb.BinaryType
	height  func(context.Context) (int64, error)
	address func(context.Context) (string, error)
}

// appStack is a regtest mainchain, an enforcer, drivechaind, and one sidechain
// node that drivechaind starts, as it does for the app.
type appStack struct {
	chain     appChain
	home      string
	enforcer  *jsonClient
	mainchain *coreRPC
	mainAddr  string
	wallets   walletmanagerv1connect.WalletManagerServiceClient
	bmm       bmmv1connect.BMMServiceClient
	orch      orchestratorv1connect.OrchestratorServiceClient
}

// drivechaindClient calls the drivechaind of the test stack.
func drivechaindClient() *connect.Client {
	httpClient := &http.Client{Timeout: 120 * time.Second}
	url := fmt.Sprintf("http://127.0.0.1:%d", orchestratorPort)
	return connect.NewClient(connecthttp.NewTransport(httpClient, url, connecthttp.WithReadMaxBytes(0)))
}

// startAppStack reads the binaries from <PREFIX>_BIN, <PREFIX>_CLI_BIN,
// <PREFIX>_MAINCHAIN_BITCOIND and BIP300301_ENFORCER.
func startAppStack(ctx context.Context, t *testing.T, client *connect.Client, chain appChain, prefix string) *appStack {
	t.Helper()
	nodeBin := os.Getenv(prefix + "_BIN")
	cliBin := os.Getenv(prefix + "_CLI_BIN")
	bitcoind := os.Getenv(prefix + "_MAINCHAIN_BITCOIND")
	enforcerBin := os.Getenv("BIP300301_ENFORCER")
	if nodeBin == "" || cliBin == "" || bitcoind == "" || enforcerBin == "" {
		t.Skipf("set %[1]s_BIN, %[1]s_CLI_BIN, %[1]s_MAINCHAIN_BITCOIND and BIP300301_ENFORCER to run", prefix)
	}

	requirePortsFree(t, mainchainRPCPort, mainchainZMQPort, enforcerPort,
		chain.rpcPort, orchestratorPort, enforcerRPCPort)

	orchBin := buildDrivechaind(t)

	home := t.TempDir()
	t.Setenv("HOME", home)
	t.Setenv("USERPROFILE", home)

	// The deposit pays an OP_DRIVECHAIN treasury output, which stock Core does
	// not relay as standard.
	mainDir, enforcer := startMainchain(ctx, t, home, bitcoind, enforcerBin, "-acceptnonstdtxn=1")
	activateSlot(ctx, t, enforcer, chain.slot, chain.name)

	orchDir := filepath.Join(home, "orchestrator")
	installBinary(t, nodeBin, orchestrator.BinaryPath(orchDir, chain.name))
	installBinary(t, cliBin, orchestrator.BinaryPath(orchDir, chain.name+"-cli"))

	startOrchestrator(t, orchBin, home, mainDir)
	stack := &appStack{
		chain:     chain,
		home:      home,
		enforcer:  enforcer,
		mainchain: newCoreRPC(t, filepath.Join(mainDir, "regtest"), mainchainRPCPort),
		wallets:   walletmanagerv1connect.NewWalletManagerServiceClient(client),
		bmm:       bmmv1connect.NewBMMServiceClient(client),
		orch:      orchestratorv1connect.NewOrchestratorServiceClient(client),
	}
	waitFor(t, 60*time.Second, "drivechaind", func() bool {
		_, err := stack.wallets.GetWalletStatus(ctx, &wmpb.GetWalletStatusRequest{})
		return err == nil
	})
	// Only a Bitcoin Core wallet can build the bare scriptPubKey an M8 needs.
	generateWallet(ctx, t, stack.wallets, "enforcer")
	coreWallet := generateWallet(ctx, t, stack.wallets, "core")
	_, err := stack.wallets.SwitchWallet(ctx, &wmpb.SwitchWalletRequest{WalletId: coreWallet})
	require.NoError(t, err)
	stack.startNode(ctx, t)
	// drivechaind dies by SIGKILL, so it cannot stop the node it started.
	t.Cleanup(func() {
		_, err := stack.orch.StopBinary(context.Background(), &orchpb.StopBinaryRequest{Name: chain.name, ForceBackend: true})
		require.NoError(t, err, "stop %s", chain.name)
	})

	mainAddr, err := stack.wallets.GetNewAddress(ctx, &wmpb.GetNewAddressRequest{})
	require.NoError(t, err)
	stack.mainAddr = mainAddr.Address
	mineMainchain(ctx, t, enforcer, 150, stack.mainAddr)
	waitFor(t, 60*time.Second, "bidding funds", func() bool {
		bal, err := stack.wallets.GetBalance(ctx, &wmpb.GetBalanceRequest{})
		return err == nil && bal.ConfirmedSats > 0
	})
	return stack
}

// fund deposits sats to the sidechain wallet and mines until the wallet can
// spend them.
func (s *appStack) fund(ctx context.Context, t *testing.T, sats int64) {
	t.Helper()
	// drivechaind takes a bid only once it sees the enforcer at the mainchain tip.
	waitFor(t, time.Minute, "the first BMM", func() bool {
		err := s.blindMergeMine(ctx)
		if err != nil {
			t.Logf("bmm: %v", err)
		}
		return err == nil
	})
	address, err := s.chain.address(ctx)
	require.NoError(t, err)
	deposit, err := s.wallets.CreateDeposit(ctx, &wmpb.CreateDepositRequest{
		Slot:        int32(s.chain.slot),
		Destination: formatDepositAddress(address, s.chain.slot),
		AmountSats:  sats,
		FeeSats:     10_000,
	})
	require.NoError(t, err, "create deposit")
	require.NotEmpty(t, deposit.Txid)
	mineMainchain(ctx, t, s.enforcer, 1, s.mainAddr)
	require.NoError(t, s.blindMergeMine(ctx))
	// The wallet spends a regtest deposit 50 mainchain blocks after it.
	mineMainchain(ctx, t, s.enforcer, 50, s.mainAddr)
	waitFor(t, 3*time.Minute, "a BMM after the deposit matures", func() bool {
		err := s.blindMergeMine(ctx)
		if err != nil {
			t.Logf("bmm: %v", err)
		}
		return err == nil
	})
}

// runApp runs one Flutter integration test file of the app while a goroutine
// adds a block every few seconds.
func (s *appStack) runApp(ctx context.Context, t *testing.T, testFile string, defines map[string]string) error {
	t.Helper()
	flutter := os.Getenv("FLUTTER")
	if flutter == "" {
		flutter = "flutter"
	}
	flutter, err := exec.LookPath(flutter)
	require.NoError(t, err, "find flutter")
	appDir, err := filepath.Abs(filepath.Join("..", s.chain.name))
	require.NoError(t, err)
	// Flutter and Xcode keep their caches under the real home.
	realHome, err := os.UserHomeDir()
	require.NoError(t, err)

	args := []string{"test", testFile, "-d", "macos", fmt.Sprintf("--dart-define=ORCHESTRATOR_PORT=%d", orchestratorPort)}
	for key, value := range defines {
		args = append(args, fmt.Sprintf("--dart-define=%s=%s", key, value))
	}

	bmmCtx, stopBMM := context.WithCancel(ctx)
	var bmmErr error
	var wg sync.WaitGroup
	wg.Go(func() {
		bmmErr = blindMergeMineEvery(bmmCtx, s.blindMergeMine, 4*time.Second)
	})
	cmd := exec.CommandContext(ctx, flutter, args...)
	cmd.Dir = appDir
	appData := strings.ToUpper(s.chain.name) + "_DATADIR=" + filepath.Join(s.home, s.chain.name+"-app")
	cmd.Env = append(withHome(os.Environ(), realHome), appData)
	var out bytes.Buffer
	cmd.Stdout = &out
	cmd.Stderr = &out
	runErr := cmd.Run()
	stopBMM()
	wg.Wait()
	t.Logf("--- flutter test %v ---\n%s", defines, out.String())
	require.NoError(t, bmmErr, "background BMM")
	return runErr
}

// startNode has drivechaind start the node, as it does for the app.
func (s *appStack) startNode(ctx context.Context, t *testing.T) {
	t.Helper()
	_, err := s.orch.StartWithL1(ctx, &orchpb.StartWithL1Request{
		Target: s.chain.name, Immediate: true, ForceBackend: true,
	})
	require.NoError(t, err, "start %s", s.chain.name)
	waitFor(t, 90*time.Second, s.chain.name+" through drivechaind", func() bool {
		_, err := s.chain.height(ctx)
		return err == nil
	})
}

func (s *appStack) restartNode(ctx context.Context, t *testing.T) {
	t.Helper()
	before, err := s.chain.height(ctx)
	require.NoError(t, err)
	_, err = s.orch.StopBinary(ctx, &orchpb.StopBinaryRequest{Name: s.chain.name, ForceBackend: true})
	require.NoError(t, err, "stop %s", s.chain.name)
	waitFor(t, 60*time.Second, s.chain.name+" to stop", func() bool {
		_, err := s.chain.height(ctx)
		return err != nil
	})
	s.startNode(ctx, t)
	after, err := s.chain.height(ctx)
	require.NoError(t, err)
	require.Equal(t, before, after, "the node must open its own chain again")
}

var errBidMissed = errors.New("the mainchain block missed the BMM bid")

// blindMergeMine adds one sidechain block through a BMM bid in a new mainchain block.
func (s *appStack) blindMergeMine(ctx context.Context) error {
	before, err := s.chain.height(ctx)
	if err != nil {
		return err
	}
	bid, err := s.bmm.CreateBid(ctx, &bmmpb.CreateBidRequest{Sidechain: s.chain.binary, BidSats: 1000})
	if err != nil {
		return fmt.Errorf("create bid: %w", err)
	}
	if bid.BmmTxid == "" {
		return fmt.Errorf("bid for %s has no BMM txid", bid.CriticalHash)
	}
	if err := s.enforcer.call(ctx, "MiningService/GenerateToAddress", map[string]any{
		"blocks": 1, "address": s.mainAddr,
	}, nil); err != nil {
		return fmt.Errorf("mine mainchain: %w", err)
	}
	var included string
	if err := s.mainchain.call(ctx, "getbestblockhash", nil, &included); err != nil {
		return err
	}
	var block struct {
		Tx []string `json:"tx"`
	}
	if err := s.mainchain.call(ctx, "getblock", []any{included, 1}, &block); err != nil {
		return err
	}
	// The block template can miss a bid the enforcer mempool has not seen yet.
	if !slices.Contains(block.Tx, bid.BmmTxid) {
		return errBidMissed
	}

	deadline := time.Now().Add(60 * time.Second)
	for {
		resp, err := s.bmm.ConnectBid(ctx, &bmmpb.ConnectBidRequest{
			Sidechain:     s.chain.binary,
			CriticalHash:  bid.CriticalHash,
			BlockJson:     bid.BlockJson,
			MainBlockHash: included,
		})
		if err != nil {
			return fmt.Errorf("connect bid %s: %w", bid.CriticalHash, err)
		}
		if resp.Connected {
			break
		}
		if time.Now().After(deadline) {
			return fmt.Errorf("bid %s for %s in block %s never connected", bid.BmmTxid, bid.CriticalHash, included)
		}
		time.Sleep(time.Second)
	}
	after, err := s.chain.height(ctx)
	if err != nil {
		return err
	}
	if after != before+1 {
		return fmt.Errorf("the bid must extend the %s chain: height %d, want %d", s.chain.name, after, before+1)
	}
	return nil
}
