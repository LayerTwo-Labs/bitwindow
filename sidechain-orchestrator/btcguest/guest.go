// Package btcguest runs the BTC guest: a stock Bitcoin Core regtest node whose
// headers CoinShift tracks.
package btcguest

import (
	"bytes"
	"context"
	"encoding/base64"
	"encoding/json"
	"errors"
	"fmt"
	"net/http"
	"os"
	"os/exec"
	"path/filepath"
	"strconv"
	"strings"
	"sync"
	"time"

	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/config"
	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/instance"
	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/lease"
)

const (
	// BinEnv names the bitcoind binary of the guest.
	BinEnv = "ORCHESTRATOR_BTC_GUEST_BIN"
	// CoinShiftBinEnv names the local CoinShift build; only it understands --btc-rpc-*.
	CoinShiftBinEnv = "ORCHESTRATOR_COINSHIFT_BIN"
	// BlockVersion marks every guest block ("CSG1"), so CoinShift can tell them from ECX blocks.
	BlockVersion = 0x43534731
	// DirName is the guest datadir under the BitWindow datadir.
	DirName = "btc-guest"
	// Wallet receives the coinbases of the guest.
	Wallet = "guest"

	baseRPCPort  = 18843
	baseP2PPort  = 18844
	startTimeout = 60 * time.Second
	stopTimeout  = 30 * time.Second
)

// Guest is the BTC guest of one BitWindow install.
type Guest struct {
	bin     string
	root    string
	datadir string
	home    string
	rpcPort int
	p2pPort int
	http    *http.Client

	mu     sync.Mutex
	cmd    *exec.Cmd
	exited chan struct{}
}

// New returns the guest that runs bin in <bitwindowDir>/btc-guest.
func New(bin, bitwindowDir, home string) *Guest {
	return &Guest{
		bin:     bin,
		root:    bitwindowDir,
		datadir: filepath.Join(bitwindowDir, DirName),
		home:    home,
		rpcPort: instance.Port(baseRPCPort),
		p2pPort: instance.Port(baseP2PPort),
		http:    &http.Client{Timeout: 2 * time.Minute},
	}
}

// FromEnv returns the guest on regtest when both BinEnv and CoinShiftBinEnv are set.
func FromEnv(network, bitwindowDir string) (*Guest, bool) {
	bin := os.Getenv(BinEnv)
	if config.Network(network) != config.NetworkRegtest || bin == "" || os.Getenv(CoinShiftBinEnv) == "" || bitwindowDir == "" {
		return nil, false
	}
	return New(bin, bitwindowDir, config.AppHome()), true
}

// Datadir is the -datadir of the guest.
func (g *Guest) Datadir() string { return g.datadir }

// RPCURL is the JSON-RPC endpoint of the guest.
func (g *Guest) RPCURL() string { return "http://127.0.0.1:" + strconv.Itoa(g.rpcPort) }

// CookieFile is the RPC cookie of the guest.
func (g *Guest) CookieFile() string { return filepath.Join(g.datadir, "regtest", ".cookie") }

func (g *Guest) pidFile() string { return filepath.Join(g.datadir, "regtest", "bitcoind.pid") }

// Args is the command line of the guest, without the binary.
func (g *Guest) Args() []string {
	return []string{
		"-regtest",
		"-datadir=" + g.datadir,
		"-port=" + strconv.Itoa(g.p2pPort),
		"-listen=0",
		"-connect=0",
		"-dnsseed=0",
		"-fixedseeds=0",
		"-listenonion=0",
		"-rpcport=" + strconv.Itoa(g.rpcPort),
		"-rpcbind=127.0.0.1",
		"-rpcallowip=127.0.0.1",
		"-server",
		"-txindex",
		"-printtoconsole=0",
		"-blockversion=" + strconv.Itoa(BlockVersion),
		"-fallbackfee=0.0002",
		"-maxtipage=2000000000",
	}
}

// Start adopts a guest that answers, or spawns one, then loads its wallet.
func (g *Guest) Start(ctx context.Context) error {
	g.mu.Lock()
	defer g.mu.Unlock()
	if !g.up(ctx) && !g.spawned() {
		if err := g.spawn(); err != nil {
			return err
		}
	}
	if err := g.awaitRPC(ctx); err != nil {
		return err
	}
	return g.ensureWallet(ctx)
}

func (g *Guest) spawned() bool {
	if g.exited == nil {
		return false
	}
	select {
	case <-g.exited:
		return false
	default:
		return true
	}
}

func (g *Guest) spawn() error {
	if err := os.MkdirAll(g.datadir, 0o755); err != nil {
		return fmt.Errorf("create %s: %w", g.datadir, err)
	}
	out, err := os.OpenFile(filepath.Join(g.datadir, "guest.stdout"), os.O_CREATE|os.O_WRONLY|os.O_APPEND, 0o644)
	if err != nil {
		return err
	}
	cmd := exec.Command(g.bin, g.Args()...)
	cmd.Env = instance.Environ(g.home)
	cmd.Stdout = out
	cmd.Stderr = out
	if err := cmd.Start(); err != nil {
		_ = out.Close()
		return fmt.Errorf("start the BTC guest: %w", err)
	}
	exited := make(chan struct{})
	go func() {
		_ = cmd.Wait()
		_ = out.Close()
		close(exited)
	}()
	g.cmd, g.exited = cmd, exited
	return nil
}

func (g *Guest) awaitRPC(ctx context.Context) error {
	ctx, cancel := context.WithTimeout(ctx, startTimeout)
	defer cancel()
	for {
		if g.answers(ctx) {
			return nil
		}
		var exited <-chan struct{}
		if g.exited != nil {
			exited = g.exited
		}
		select {
		case <-exited:
			return fmt.Errorf("the BTC guest exited: %s", g.lastOutput())
		case <-ctx.Done():
			return fmt.Errorf("the BTC guest did not answer at %s: %w", g.RPCURL(), ctx.Err())
		case <-time.After(500 * time.Millisecond):
		}
	}
}

// lastOutput is the last line the guest printed.
func (g *Guest) lastOutput() string {
	out, _ := os.ReadFile(filepath.Join(g.datadir, "guest.stdout"))
	lines := strings.Split(strings.TrimSpace(string(out)), "\n")
	return lines[len(lines)-1]
}

func (g *Guest) answers(ctx context.Context) bool {
	return g.call(ctx, "", "getblockchaininfo", nil, nil) == nil
}

// up reports whether a guest process runs: its RPC replies (even while it warms up) or its pid file names a live process.
func (g *Guest) up(ctx context.Context) bool {
	var rpcErr *rpcError
	if err := g.call(ctx, "", "getblockchaininfo", nil, nil); err == nil || errors.As(err, &rpcErr) {
		return true
	}
	return g.pidAlive()
}

// pidAlive reports whether the pid file names a live guest on this datadir; a killed guest leaves a stale one whose pid may be reused.
func (g *Guest) pidAlive() bool {
	raw, err := os.ReadFile(g.pidFile())
	if err != nil {
		return false
	}
	pid, err := strconv.Atoi(strings.TrimSpace(string(raw)))
	return err == nil && pid > 0 && lease.Alive(pid) && runsDatadir(pid, "-datadir="+g.datadir)
}

func (g *Guest) ensureWallet(ctx context.Context) error {
	var loaded []string
	if err := g.call(ctx, "", "listwallets", nil, &loaded); err != nil {
		return err
	}
	for _, w := range loaded {
		if w == Wallet {
			return nil
		}
	}
	if err := g.call(ctx, "", "loadwallet", []any{Wallet}, nil); err == nil {
		return nil
	}
	return g.call(ctx, "", "createwallet", []any{Wallet}, nil)
}

// Running reports whether the guest answers on its RPC port.
func (g *Guest) Running(ctx context.Context) bool { return g.answers(ctx) }

// Stop asks the guest to stop and waits for it to exit, then kills a guest it spawned that does not.
func (g *Guest) Stop(ctx context.Context) error {
	g.mu.Lock()
	defer g.mu.Unlock()
	// a guest that does not reply needs no stop call; one that refuses it is an error
	var rpcErr *rpcError
	if err := g.call(ctx, "", "stop", nil, nil); errors.As(err, &rpcErr) {
		return fmt.Errorf("stop the BTC guest: %w", err)
	}
	deadline := time.Now().Add(stopTimeout)
	for time.Now().Before(deadline) {
		if !g.spawned() && !g.up(ctx) {
			return nil
		}
		select {
		case <-ctx.Done():
			return ctx.Err()
		case <-time.After(250 * time.Millisecond):
		}
	}
	if g.spawned() {
		_ = g.cmd.Process.Kill()
		<-g.exited
		return nil
	}
	return errors.New("the BTC guest did not stop")
}

// Info returns the height and tip hash of the guest.
func (g *Guest) Info(ctx context.Context) (int64, string, error) {
	var height int64
	if err := g.call(ctx, "", "getblockcount", nil, &height); err != nil {
		return 0, "", err
	}
	var tip string
	if err := g.call(ctx, "", "getbestblockhash", nil, &tip); err != nil {
		return 0, "", err
	}
	return height, tip, nil
}

// Mine mines n blocks to the guest wallet and returns their hashes.
func (g *Guest) Mine(ctx context.Context, n int) ([]string, error) {
	if n < 1 {
		return nil, fmt.Errorf("mine %d blocks: give at least 1", n)
	}
	var addr string
	if err := g.call(ctx, Wallet, "getnewaddress", nil, &addr); err != nil {
		return nil, err
	}
	var hashes []string
	if err := g.call(ctx, Wallet, "generatetoaddress", []any{n, addr}, &hashes); err != nil {
		return nil, err
	}
	return hashes, nil
}

// Reorg invalidates the last depth blocks and mines blocks (> depth) on the parent. It returns the replaced tip.
func (g *Guest) Reorg(ctx context.Context, depth, blocks int) (string, error) {
	height, tip, err := g.Info(ctx)
	if err != nil {
		return "", err
	}
	if depth < 1 || int64(depth) > height {
		return "", fmt.Errorf("reorg depth %d: give 1 to %d", depth, height)
	}
	if blocks <= depth {
		return "", fmt.Errorf("reorg %d blocks with %d: the new branch needs more blocks", depth, blocks)
	}
	var first string
	if err := g.call(ctx, "", "getblockhash", []any{height - int64(depth) + 1}, &first); err != nil {
		return "", err
	}
	if err := g.call(ctx, "", "invalidateblock", []any{first}, nil); err != nil {
		return "", err
	}
	if _, err := g.Mine(ctx, blocks); err != nil {
		return "", err
	}
	return tip, nil
}

// Wipe deletes the datadir of a stopped guest.
func (g *Guest) Wipe(ctx context.Context) error {
	if filepath.Base(g.datadir) != DirName {
		return fmt.Errorf("refuse to wipe %s: not a %s dir", g.datadir, DirName)
	}
	if g.answers(ctx) || g.spawned() {
		return errors.New("stop the BTC guest before the wipe")
	}
	inside, err := instance.ResolvesInside(g.root, g.datadir)
	if err != nil || !inside {
		return err
	}
	return os.RemoveAll(g.datadir)
}

// rpcError is a JSON-RPC error of Core.
type rpcError struct {
	Code    int    `json:"code"`
	Message string `json:"message"`
}

func (e *rpcError) Error() string { return fmt.Sprintf("%s (code %d)", e.Message, e.Code) }

// call runs one JSON-RPC call, on wallet when it is not empty.
func (g *Guest) call(ctx context.Context, wallet, method string, params []any, out any) error {
	cookie, err := os.ReadFile(g.CookieFile())
	if err != nil {
		return fmt.Errorf("read the BTC guest cookie: %w", err)
	}
	if params == nil {
		params = []any{}
	}
	body, err := json.Marshal(map[string]any{"jsonrpc": "1.0", "id": "btcguest", "method": method, "params": params})
	if err != nil {
		return err
	}
	url := g.RPCURL()
	if wallet != "" {
		url += "/wallet/" + wallet
	}
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, url, bytes.NewReader(body))
	if err != nil {
		return err
	}
	req.Header.Set("Content-Type", "application/json")
	req.Header.Set("Authorization", "Basic "+base64.StdEncoding.EncodeToString(bytes.TrimSpace(cookie)))
	resp, err := g.http.Do(req)
	if err != nil {
		return fmt.Errorf("%s: %w", method, err)
	}
	defer resp.Body.Close() //nolint:errcheck // read-only body
	var reply struct {
		Result json.RawMessage `json:"result"`
		Error  *rpcError       `json:"error"`
	}
	if err := json.NewDecoder(resp.Body).Decode(&reply); err != nil {
		return fmt.Errorf("%s: HTTP %d: %w", method, resp.StatusCode, err)
	}
	if reply.Error != nil {
		return fmt.Errorf("%s: %w", method, reply.Error)
	}
	if out == nil {
		return nil
	}
	return json.Unmarshal(reply.Result, out)
}
