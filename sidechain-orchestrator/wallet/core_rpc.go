package wallet

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net"
	"net/http"
	"regexp"
	"runtime"
	"strconv"
	"strings"
	"syscall"
	"time"

	"connectrpc.com/connect/v2"

	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/config"
)

// CoreEndpoint is Bitcoin Core's JSON-RPC address and credentials. Port and
// credentials both move with the network, so they are resolved together.
type CoreEndpoint struct {
	Host     string
	Port     int
	User     string
	Password string
}

func (e CoreEndpoint) baseURL() string {
	return fmt.Sprintf("http://%s:%d", e.Host, e.Port)
}

// CoreEndpointFunc reports the endpoint for the network in use right now.
type CoreEndpointFunc func() CoreEndpoint

// StaticCoreEndpoint is a CoreEndpointFunc pinned to one endpoint.
func StaticCoreEndpoint(host string, port int, user, password string) CoreEndpointFunc {
	return func() CoreEndpoint {
		return CoreEndpoint{Host: host, Port: port, User: user, Password: password}
	}
}

// CoreUnreachableError is the error of a Core RPC that cannot connect to Core.
// Its text is for the user; Cause holds the network error.
type CoreUnreachableError struct {
	Method string
	Cause  error
}

func (e *CoreUnreachableError) Error() string {
	return "Bitcoin Core does not answer. Make sure it runs, then try again."
}

func (e *CoreUnreachableError) Unwrap() error { return e.Cause }

// CoreCredentialsError is the error of a Core call that got no credentials.
// A local Core with no cookie does not run, so it gets the text of a refused dial.
func CoreCredentialsError(method string, err error) error {
	if errors.Is(err, config.ErrNoRPCCookie) {
		return &CoreUnreachableError{Method: method, Cause: err}
	}
	return fmt.Errorf("core rpc credentials: %w", err)
}

func isCoreDialError(err error) bool {
	if errors.Is(err, syscall.ECONNREFUSED) || errors.Is(err, syscall.EHOSTUNREACH) {
		return true
	}
	var opErr *net.OpError
	return errors.As(err, &opErr) && opErr.Op == "dial"
}

// CoreRPCClient is a Bitcoin Core JSON-RPC client that supports wallet-specific endpoints.
type CoreRPCClient struct {
	resolve CoreEndpointFunc
	client  *http.Client
	// rescanClient has no timeout: Core answers an import only when its rescan ends.
	rescanClient *http.Client

	// OnWalletError sees every failed call that names a wallet. The backend
	// reads it to drop a wallet Core stopped holding, which reaches all of its
	// wallet calls rather than the few a reader remembers to change.
	OnWalletError func(walletName string, err error)

	// Cache answers repeated reads from memory. Nil sends every call to Core.
	Cache CallCache
}

// CallCache answers a Core read from memory, or reads it with fetch.
type CallCache interface {
	Call(ctx context.Context, walletName, method string, params []any, fetch func(context.Context) (json.RawMessage, error)) (json.RawMessage, error)
}

// NewCoreRPCClient creates a new Bitcoin Core RPC client.
func NewCoreRPCClient(resolve CoreEndpointFunc) *CoreRPCClient {
	// Use longer timeout on Windows due to slower disk I/O in CI environments
	timeout := 30 * time.Second
	if runtime.GOOS == "windows" {
		timeout = 60 * time.Second
	}

	return &CoreRPCClient{
		resolve:      resolve,
		client:       &http.Client{Timeout: timeout},
		rescanClient: &http.Client{},
	}
}

type rpcRequest struct {
	JSONRPC string        `json:"jsonrpc"`
	ID      string        `json:"id"`
	Method  string        `json:"method"`
	Params  []interface{} `json:"params"`
}

type rpcResponse struct {
	Result json.RawMessage `json:"result"`
	Error  *rpcError       `json:"error"`
}

type rpcError struct {
	Code    int    `json:"code"`
	Message string `json:"message"`
}

// Error keeps the wording the plain fmt.Errorf produced, so a caller that
// matches on the text still works while errors.As can read the code.
func (e *rpcError) Error() string {
	return fmt.Sprintf("RPC error %d: %s", e.Code, e.Message)
}

// call makes a JSON-RPC call to Bitcoin Core.
// If walletName is non-empty, routes to /wallet/<name>.
func (c *CoreRPCClient) call(ctx context.Context, walletName, method string, params ...interface{}) (json.RawMessage, error) {
	return c.callWith(ctx, c.client, walletName, method, params...)
}

func (c *CoreRPCClient) callWith(ctx context.Context, client *http.Client, walletName, method string, params ...interface{}) (json.RawMessage, error) {
	fetch := func(ctx context.Context) (json.RawMessage, error) {
		return c.callWallet(ctx, client, walletName, method, params...)
	}
	var raw json.RawMessage
	var err error
	if c.Cache != nil {
		raw, err = c.Cache.Call(ctx, walletName, method, params, fetch)
	} else {
		raw, err = fetch(ctx)
	}
	if err != nil && walletName != "" && c.OnWalletError != nil {
		c.OnWalletError(walletName, err)
	}
	return raw, err
}

func (c *CoreRPCClient) callWallet(ctx context.Context, client *http.Client, walletName, method string, params ...interface{}) (json.RawMessage, error) {
	if params == nil {
		params = []interface{}{}
	}

	body, err := json.Marshal(rpcRequest{
		JSONRPC: "1.0",
		ID:      "orchestrator",
		Method:  method,
		Params:  params,
	})
	if err != nil {
		return nil, fmt.Errorf("marshal %s request: %w", method, err)
	}

	endpoint := c.resolve()
	url := endpoint.baseURL()
	if walletName != "" {
		url = fmt.Sprintf("%s/wallet/%s", url, walletName)
	}

	req, err := http.NewRequestWithContext(ctx, http.MethodPost, url, bytes.NewReader(body))
	if err != nil {
		return nil, fmt.Errorf("create %s request: %w", method, err)
	}
	req.Header.Set("Content-Type", "application/json")
	if endpoint.User != "" {
		req.SetBasicAuth(endpoint.User, endpoint.Password)
	}

	resp, err := client.Do(req)
	if err != nil {
		if isCoreDialError(err) {
			unreachable := &CoreUnreachableError{Method: method, Cause: err}
			return nil, connect.NewError(connect.CodeUnavailable, unreachable.Error()).WithCause(unreachable)
		}
		return nil, fmt.Errorf("%s call: %w", method, err)
	}
	defer resp.Body.Close() //nolint:errcheck

	respBody, err := io.ReadAll(resp.Body)
	if err != nil {
		return nil, fmt.Errorf("read %s response: %w", method, err)
	}

	var rpcResp rpcResponse
	if err := json.Unmarshal(respBody, &rpcResp); err != nil {
		return nil, fmt.Errorf("decode %s response (status %d): %w", method, resp.StatusCode, err)
	}

	if rpcResp.Error != nil {
		return nil, fmt.Errorf("%s %w", method, rpcResp.Error)
	}

	return rpcResp.Result, nil
}

// ============================================================================
// Wallet management RPCs
// ============================================================================

// CreateWallet creates a new Bitcoin Core wallet.
func (c *CoreRPCClient) CreateWallet(ctx context.Context, name string, disablePrivateKeys, blank bool) error {
	// load_on_startup writes the wallet into Core's settings, so Core loads it
	// again by itself after a restart. Without it every restart drops the
	// wallet, and the next call answers -18.
	const (
		passphrase    = ""
		avoidReuse    = false
		descriptors   = true
		loadOnStartup = true
	)
	_, err := c.call(ctx, "", "createwallet",
		name, disablePrivateKeys, blank, passphrase, avoidReuse, descriptors, loadOnStartup)
	return err
}

// LoadWallet loads an existing Bitcoin Core wallet, and asks Core to load it on
// every later start.
func (c *CoreRPCClient) LoadWallet(ctx context.Context, name string) error {
	const loadOnStartup = true
	_, err := c.call(ctx, "", "loadwallet", name, loadOnStartup)
	return err
}

// UnloadWallet unloads a Bitcoin Core wallet, and takes it off Core's startup list.
func (c *CoreRPCClient) UnloadWallet(ctx context.Context, name string) error {
	const loadOnStartup = false
	_, err := c.call(ctx, "", "unloadwallet", name, loadOnStartup)
	return err
}

// ListWallets returns loaded wallet names.
func (c *CoreRPCClient) ListWallets(ctx context.Context) ([]string, error) {
	result, err := c.call(ctx, "", "listwallets")
	if err != nil {
		return nil, err
	}
	var wallets []string
	if err := json.Unmarshal(result, &wallets); err != nil {
		return nil, fmt.Errorf("decode listwallets: %w", err)
	}
	return wallets, nil
}

// ImportDescriptor represents a descriptor import request.
type ImportDescriptor struct {
	Desc   string `json:"desc"`
	Active bool   `json:"active"`
	// Timestamp accepts the string "now" or an int64 unix timestamp. Core's
	// importdescriptors rejects "0" as a string; pass int64(0) instead to
	// request a rescan from genesis.
	Timestamp any   `json:"timestamp"`
	Internal  bool  `json:"internal,omitempty"`
	Range     []int `json:"range,omitempty"`
}

// ImportDescriptorResult is the result of an importdescriptors call.
type ImportDescriptorResult struct {
	Success bool `json:"success"`
	Error   *struct {
		Code    int    `json:"code"`
		Message string `json:"message"`
	} `json:"error,omitempty"`
}

// ImportDescriptors imports descriptors into a Bitcoin Core wallet.
func (c *CoreRPCClient) ImportDescriptors(ctx context.Context, walletName string, descriptors []ImportDescriptor) ([]ImportDescriptorResult, error) {
	return c.importDescriptors(ctx, c.client, walletName, descriptors)
}

// ImportDescriptorsAndWait imports descriptors and waits for the rescan to end,
// however long it runs. Only ctx stops the wait.
func (c *CoreRPCClient) ImportDescriptorsAndWait(ctx context.Context, walletName string, descriptors []ImportDescriptor) ([]ImportDescriptorResult, error) {
	return c.importDescriptors(ctx, c.rescanClient, walletName, descriptors)
}

func (c *CoreRPCClient) importDescriptors(ctx context.Context, client *http.Client, walletName string, descriptors []ImportDescriptor) ([]ImportDescriptorResult, error) {
	result, err := c.callWith(ctx, client, walletName, "importdescriptors", descriptors)
	if err != nil {
		return nil, err
	}
	var results []ImportDescriptorResult
	if err := json.Unmarshal(result, &results); err != nil {
		return nil, fmt.Errorf("decode importdescriptors: %w", err)
	}
	// Core quotes the refused descriptor, and the caller logs and shows the message.
	for _, r := range results {
		if r.Error != nil {
			r.Error.Message = withoutPrivateKeys(r.Error.Message)
		}
	}
	return results, nil
}

var extendedPrivateKey = regexp.MustCompile(`[xt]prv[1-9A-HJ-NP-Za-km-z]{100,}`)

// withoutPrivateKeys returns text with each extended private key replaced.
func withoutPrivateKeys(text string) string {
	return extendedPrivateKey.ReplaceAllString(text, "<private key>")
}

// ============================================================================
// Balance/Address/Transaction RPCs
// ============================================================================

// WalletBalances is the wallet balance from getbalances, in BTC.
type WalletBalances struct {
	Trusted          float64 `json:"trusted"`
	UntrustedPending float64 `json:"untrusted_pending"`
	Immature         float64 `json:"immature"`
}

// CoreBalanceSet is one side of a getbalances reply, in BTC.
type CoreBalanceSet struct {
	Trusted          float64 `json:"trusted"`
	UntrustedPending float64 `json:"untrusted_pending"`
	Immature         float64 `json:"immature"`
	// Nonmempool is zero or negative: the coins that a wallet transaction
	// outside the mempool spends. Core 32.1 and later still count them in
	// the other fields.
	Nonmempool float64 `json:"nonmempool"`
}

// CoreBalances is the getbalances reply of Core.
type CoreBalances struct {
	Mine      CoreBalanceSet `json:"mine"`
	WatchOnly CoreBalanceSet `json:"watchonly"`
}

// Balances returns the coins that the wallet can spend. A coin that a
// transaction outside the mempool spends is in no balance.
func (b CoreBalances) Balances() WalletBalances {
	// A watch-only wallet reports its coins under watchonly, any other under mine.
	trusted := b.Mine.Trusted + b.Mine.Nonmempool + b.WatchOnly.Trusted + b.WatchOnly.Nonmempool
	pending := b.Mine.UntrustedPending + b.WatchOnly.UntrustedPending
	// Such a spend can take a pending coin, and Core does not tell which.
	if trusted < 0 {
		pending += trusted
		trusted = 0
	}
	return WalletBalances{
		Trusted:          trusted,
		UntrustedPending: pending,
		Immature:         b.Mine.Immature + b.WatchOnly.Immature,
	}
}

// GetBalances returns the wallet balance split into trusted, untrusted
// pending and immature coins.
func (c *CoreRPCClient) GetBalances(ctx context.Context, walletName string) (WalletBalances, error) {
	result, err := c.call(ctx, walletName, "getbalances")
	if err != nil {
		return WalletBalances{}, err
	}
	var balances CoreBalances
	if err := json.Unmarshal(result, &balances); err != nil {
		return WalletBalances{}, fmt.Errorf("decode getbalances: %w", err)
	}
	return balances.Balances(), nil
}

// GetNewAddress generates a new address.
func (c *CoreRPCClient) GetNewAddress(ctx context.Context, walletName, label, addressType string) (string, error) {
	params := []interface{}{label}
	if addressType != "" {
		params = append(params, addressType)
	}
	result, err := c.call(ctx, walletName, "getnewaddress", params...)
	if err != nil {
		return "", err
	}
	var address string
	if err := json.Unmarshal(result, &address); err != nil {
		return "", fmt.Errorf("decode getnewaddress: %w", err)
	}
	return address, nil
}

// SendToAddress sends bitcoin to an address.
func (c *CoreRPCClient) SendToAddress(ctx context.Context, walletName, address string, amount float64, subtractFee bool) (string, error) {
	// sendtoaddress "address" amount "comment" "comment_to" subtractfeefromamount
	result, err := c.call(ctx, walletName, "sendtoaddress", address, amount, "", "", subtractFee)
	if err != nil {
		return "", err
	}
	var txid string
	if err := json.Unmarshal(result, &txid); err != nil {
		return "", fmt.Errorf("decode sendtoaddress: %w", err)
	}
	return txid, nil
}

// SendMany sends to multiple addresses. The feePayers pay the fee out of
// their amounts.
func (c *CoreRPCClient) SendMany(ctx context.Context, walletName string, amounts map[string]float64, feePayers []string) (string, error) {
	params := []any{"", amounts}
	if len(feePayers) > 0 {
		params = append(params, 1, "", feePayers)
	}
	result, err := c.call(ctx, walletName, "sendmany", params...)
	if err != nil {
		return "", err
	}
	var txid string
	if err := json.Unmarshal(result, &txid); err != nil {
		return "", fmt.Errorf("decode sendmany: %w", err)
	}
	return txid, nil
}

// WalletTransaction represents a transaction from listtransactions.
// ListTransactions returns recent transactions.
func (c *CoreRPCClient) ListTransactions(ctx context.Context, walletName string, count int) ([]WalletTransaction, error) {
	return c.ListTransactionsRange(ctx, walletName, count, 0)
}

// ListTransactionsRange returns wallet transactions in a sliding window,
// skipping the first `skip` entries (cursor-based scan). Use to incrementally
// process new wallet activity without re-walking the entire history each tick.
// DescriptorSlot is a script form and a branch. Core holds at most one active
// descriptor for each slot.
type DescriptorSlot struct {
	Script   string
	Internal bool
}

var descriptorScript = regexp.MustCompile(`^(?:[a-z_]+\()+`)

// SlotOf returns the slot of desc, such as "wpkh(" or "sh(wpkh(" on its branch.
func SlotOf(desc string, internal bool) DescriptorSlot {
	return DescriptorSlot{Script: descriptorScript.FindString(desc), Internal: internal}
}

// HeldDescriptor is an active descriptor of a Core wallet.
type HeldDescriptor struct {
	Slot        DescriptorSlot
	Fingerprint string
}

// FingerprintOf returns the master key fingerprint of desc in lowercase hex,
// empty for a descriptor with no key origin.
func FingerprintOf(desc string) string {
	_, origin, ok := strings.Cut(desc, "[")
	if !ok {
		return ""
	}
	fp, _, _ := strings.Cut(origin, "/")
	return strings.ToLower(fp)
}

// ActiveDescriptors returns the active descriptors a wallet holds. A wallet
// whose import failed holds none.
func (c *CoreRPCClient) ActiveDescriptors(ctx context.Context, walletName string) ([]HeldDescriptor, error) {
	result, err := c.call(ctx, walletName, "listdescriptors")
	if err != nil {
		return nil, err
	}
	var res struct {
		Descriptors []struct {
			Desc     string `json:"desc"`
			Active   bool   `json:"active"`
			Internal bool   `json:"internal"`
		} `json:"descriptors"`
	}
	if err := json.Unmarshal(result, &res); err != nil {
		return nil, fmt.Errorf("decode listdescriptors: %w", err)
	}
	var held []HeldDescriptor
	for _, d := range res.Descriptors {
		if d.Active {
			held = append(held, HeldDescriptor{Slot: SlotOf(d.Desc, d.Internal), Fingerprint: FingerprintOf(d.Desc)})
		}
	}
	return held, nil
}

// ActiveDescriptorTimestamps returns the birthday of each active descriptor, in
// unix seconds.
func (c *CoreRPCClient) ActiveDescriptorTimestamps(ctx context.Context, walletName string) ([]int64, error) {
	result, err := c.call(ctx, walletName, "listdescriptors")
	if err != nil {
		return nil, err
	}
	var res struct {
		Descriptors []struct {
			Active    bool  `json:"active"`
			Timestamp int64 `json:"timestamp"`
		} `json:"descriptors"`
	}
	if err := json.Unmarshal(result, &res); err != nil {
		return nil, fmt.Errorf("decode listdescriptors: %w", err)
	}
	var stamps []int64
	for _, d := range res.Descriptors {
		if d.Active {
			stamps = append(stamps, d.Timestamp)
		}
	}
	return stamps, nil
}

// ActiveDescriptorFingerprints returns the master key fingerprint of each
// active descriptor, empty for a descriptor with no key origin.
func (c *CoreRPCClient) ActiveDescriptorFingerprints(ctx context.Context, walletName string) ([]string, error) {
	result, err := c.call(ctx, walletName, "listdescriptors")
	if err != nil {
		return nil, err
	}
	var res struct {
		Descriptors []struct {
			Desc   string `json:"desc"`
			Active bool   `json:"active"`
		} `json:"descriptors"`
	}
	if err := json.Unmarshal(result, &res); err != nil {
		return nil, fmt.Errorf("decode listdescriptors: %w", err)
	}
	var fingerprints []string
	for _, d := range res.Descriptors {
		if !d.Active {
			continue
		}
		fingerprints = append(fingerprints, FingerprintOf(d.Desc))
	}
	return fingerprints, nil
}

func (c *CoreRPCClient) ListTransactionsRange(ctx context.Context, walletName string, count, skip int) ([]WalletTransaction, error) {
	if count <= 0 {
		count = 100
	}
	if skip < 0 {
		skip = 0
	}
	result, err := c.call(ctx, walletName, "listtransactions", "*", count, skip)
	if err != nil {
		return nil, err
	}
	var txs []WalletTransaction
	if err := json.Unmarshal(result, &txs); err != nil {
		return nil, fmt.Errorf("decode listtransactions: %w", err)
	}
	setCoreMaturity(txs)
	return txs, nil
}

// ListUnspent returns unspent outputs.
func (c *CoreRPCClient) ListUnspent(ctx context.Context, walletName string) ([]UTXO, error) {
	result, err := c.call(ctx, walletName, "listunspent")
	if err != nil {
		return nil, err
	}
	var utxos []UTXO
	if err := json.Unmarshal(result, &utxos); err != nil {
		return nil, fmt.Errorf("decode listunspent: %w", err)
	}
	return utxos, nil
}

// ListUnspentMinConf is ListUnspent with an explicit minconf. CPFP passes 0 so
// the unconfirmed parent output it must spend is visible (default minconf 1
// hides it).
func (c *CoreRPCClient) ListUnspentMinConf(ctx context.Context, walletName string, minConf int) ([]UTXO, error) {
	result, err := c.call(ctx, walletName, "listunspent", minConf)
	if err != nil {
		return nil, err
	}
	var utxos []UTXO
	if err := json.Unmarshal(result, &utxos); err != nil {
		return nil, fmt.Errorf("decode listunspent: %w", err)
	}
	return utxos, nil
}

// ListUnspentWithImmature lists every coin of the wallet, unconfirmed ones and
// coinbase coins that cannot be spent yet included.
func (c *CoreRPCClient) ListUnspentWithImmature(ctx context.Context, walletName string) ([]UTXO, error) {
	result, err := c.call(ctx, walletName, "listunspent", 0, 9999999, []string{}, true,
		map[string]any{"include_immature_coinbase": true})
	if err != nil {
		return nil, err
	}
	var utxos []UTXO
	if err := json.Unmarshal(result, &utxos); err != nil {
		return nil, fmt.Errorf("decode listunspent: %w", err)
	}
	return utxos, nil
}

// ListLockUnspent lists the outputs that Core holds locked.
func (c *CoreRPCClient) ListLockUnspent(ctx context.Context, walletName string) ([]RawInput, error) {
	result, err := c.call(ctx, walletName, "listlockunspent")
	if err != nil {
		return nil, err
	}
	var locked []RawInput
	if err := json.Unmarshal(result, &locked); err != nil {
		return nil, fmt.Errorf("decode listlockunspent: %w", err)
	}
	return locked, nil
}

// LockUnspent locks or unlocks outputs, so Core's own coin selection leaves
// them alone. Core holds the locks in memory, and a restart drops them.
func (c *CoreRPCClient) LockUnspent(ctx context.Context, walletName string, unlock bool, outputs []RawInput) error {
	_, err := c.call(ctx, walletName, "lockunspent", unlock, outputs)
	return err
}

// CreateRawTransaction builds an unsigned transaction node-side. Outputs
// keep their given order; each entry is {address: btc} or {"data": hex}. A
// non-zero locktime is set on the tx, and Core lowers the given inputs'
// sequences below SEQUENCE_FINAL so the locktime takes effect.
func (c *CoreRPCClient) CreateRawTransaction(
	ctx context.Context,
	inputs []RawInput,
	outputs []map[string]interface{},
	locktime uint32,
) (string, error) {
	result, err := c.call(ctx, "", "createrawtransaction", inputs, outputs, locktime)
	if err != nil {
		return "", err
	}
	var hex string
	if err := json.Unmarshal(result, &hex); err != nil {
		return "", fmt.Errorf("decode createrawtransaction: %w", err)
	}
	return hex, nil
}

func (c *CoreRPCClient) FundRawTransaction(
	ctx context.Context,
	walletName, hexString string,
	options map[string]interface{},
) (*FundRawTransactionResult, error) {
	result, err := c.call(ctx, walletName, "fundrawtransaction", hexString, options)
	if err != nil {
		return nil, err
	}
	var resp FundRawTransactionResult
	if err := json.Unmarshal(result, &resp); err != nil {
		return nil, fmt.Errorf("decode fundrawtransaction: %w", err)
	}
	return &resp, nil
}

// WalletCreateFundedPSBT funds outputs from the wallet into an unsigned PSBT.
// Each output is {address: btc} or {"data": hex}.
func (c *CoreRPCClient) WalletCreateFundedPSBT(
	ctx context.Context,
	walletName string,
	inputs []RawInput,
	outputs []map[string]interface{},
	locktime uint32,
	options map[string]interface{},
) (*WalletCreateFundedPSBTResult, error) {
	if inputs == nil {
		inputs = []RawInput{}
	}
	result, err := c.call(ctx, walletName, "walletcreatefundedpsbt", inputs, outputs, locktime, options)
	if err != nil {
		return nil, err
	}
	var resp WalletCreateFundedPSBTResult
	if err := json.Unmarshal(result, &resp); err != nil {
		return nil, fmt.Errorf("decode walletcreatefundedpsbt: %w", err)
	}
	if resp.PSBT, err = PsbtV0(resp.PSBT); err != nil {
		return nil, fmt.Errorf("walletcreatefundedpsbt: %w", err)
	}
	return &resp, nil
}

// WalletProcessPSBT signs the wallet's inputs of a PSBT.
func (c *CoreRPCClient) WalletProcessPSBT(ctx context.Context, walletName, psbtBase64 string) (*WalletProcessPSBTResult, error) {
	return c.walletProcessPSBT(ctx, walletName, psbtBase64, true)
}

// WalletFillPSBT adds the wallet's coin records and key paths to a PSBT. It signs nothing.
func (c *CoreRPCClient) WalletFillPSBT(ctx context.Context, walletName, psbtBase64 string) (*WalletProcessPSBTResult, error) {
	return c.walletProcessPSBT(ctx, walletName, psbtBase64, false)
}

func (c *CoreRPCClient) walletProcessPSBT(
	ctx context.Context, walletName, psbtBase64 string, sign bool,
) (*WalletProcessPSBTResult, error) {
	// No finalize here: FinalizePSBT checks every signature before it extracts.
	result, err := c.call(ctx, walletName, "walletprocesspsbt", psbtBase64, sign, "DEFAULT", true, false)
	if err != nil {
		return nil, err
	}
	var resp WalletProcessPSBTResult
	if err := json.Unmarshal(result, &resp); err != nil {
		return nil, fmt.Errorf("decode walletprocesspsbt: %w", err)
	}
	return &resp, nil
}

func (c *CoreRPCClient) SignRawTransactionWithWallet(
	ctx context.Context,
	walletName, hexString string,
) (*SignRawTransactionResult, error) {
	result, err := c.call(ctx, walletName, "signrawtransactionwithwallet", hexString)
	if err != nil {
		return nil, err
	}
	var resp SignRawTransactionResult
	if err := json.Unmarshal(result, &resp); err != nil {
		return nil, fmt.Errorf("decode signrawtransactionwithwallet: %w", err)
	}
	return &resp, nil
}

func (c *CoreRPCClient) SendRawTransaction(ctx context.Context, hexString string) (string, error) {
	result, err := c.call(ctx, "", "sendrawtransaction", hexString)
	if err != nil {
		return "", err
	}
	var txid string
	if err := json.Unmarshal(result, &txid); err != nil {
		return "", fmt.Errorf("decode sendrawtransaction: %w", err)
	}
	return txid, nil
}

func (c *CoreRPCClient) GetRawChangeAddress(ctx context.Context, walletName, addressType string) (string, error) {
	result, err := c.call(ctx, walletName, "getrawchangeaddress", addressType)
	if err != nil {
		return "", err
	}
	var address string
	if err := json.Unmarshal(result, &address); err != nil {
		return "", fmt.Errorf("decode getrawchangeaddress: %w", err)
	}
	return address, nil
}

// GetTxOut reads one unspent output from the chain view, which a node without
// txindex answers. It returns nil when the chain holds no such output, as it
// does for a parent that still waits in the mempool.
func (c *CoreRPCClient) GetTxOut(ctx context.Context, txid string, vout int) (*RawTxOut, error) {
	const includeMempool = false
	result, err := c.call(ctx, "", "gettxout", txid, vout, includeMempool)
	if err != nil {
		return nil, err
	}
	if len(result) == 0 || string(result) == "null" {
		return nil, nil
	}
	var out RawTxOut
	if err := json.Unmarshal(result, &out); err != nil {
		return nil, fmt.Errorf("decode gettxout: %w", err)
	}
	out.N = vout
	return &out, nil
}

func (c *CoreRPCClient) GetRawTransaction(ctx context.Context, txid string) (*RawTransaction, error) {
	result, err := c.call(ctx, "", "getrawtransaction", txid, 2)
	if err != nil {
		return nil, err
	}
	var tx RawTransaction
	if err := json.Unmarshal(result, &tx); err != nil {
		return nil, fmt.Errorf("decode getrawtransaction: %w", err)
	}
	return &tx, nil
}

// GetBlockTransaction reads txid from the block blockhash, with the prevout of
// each input. It needs no txindex.
func (c *CoreRPCClient) GetBlockTransaction(ctx context.Context, txid, blockhash string) (*RawTransaction, error) {
	result, err := c.call(ctx, "", "getrawtransaction", txid, 2, blockhash)
	if err != nil {
		return nil, err
	}
	var tx RawTransaction
	if err := json.Unmarshal(result, &tx); err != nil {
		return nil, fmt.Errorf("decode getrawtransaction: %w", err)
	}
	return &tx, nil
}

// TxSpendingPrevout names the transaction that spends an outpoint, the mempool
// included. An empty txid means nothing spends it.
func (c *CoreRPCClient) TxSpendingPrevout(ctx context.Context, txid string, vout int) (string, error) {
	outputs := []map[string]any{{"txid": txid, "vout": vout}}
	result, err := c.call(ctx, "", "gettxspendingprevout", outputs)
	if err != nil {
		return "", err
	}
	var spends []struct {
		SpendingTxid string `json:"spendingtxid"`
	}
	if err := json.Unmarshal(result, &spends); err != nil {
		return "", fmt.Errorf("decode gettxspendingprevout: %w", err)
	}
	if len(spends) == 0 {
		return "", nil
	}
	return spends[0].SpendingTxid, nil
}

// TxIndexReady reports whether Core keeps a synced transaction index. Without
// one, getrawtransaction answers -5 for a confirmed transaction it simply
// cannot look up, which reads the same as a transaction that is gone.
func (c *CoreRPCClient) TxIndexReady(ctx context.Context) (bool, error) {
	result, err := c.call(ctx, "", "getindexinfo", "txindex")
	if err != nil {
		return false, err
	}
	var info struct {
		TxIndex *struct {
			Synced bool `json:"synced"`
		} `json:"txindex"`
	}
	if err := json.Unmarshal(result, &info); err != nil {
		return false, fmt.Errorf("decode getindexinfo: %w", err)
	}
	return info.TxIndex != nil && info.TxIndex.Synced, nil
}

// chainSynced reports whether Core holds every block of its best header.
func (c *CoreRPCClient) chainSynced(ctx context.Context) (bool, error) {
	raw, err := c.GetBlockchainInfo(ctx)
	if err != nil {
		return false, err
	}
	var info struct {
		Blocks               int64 `json:"blocks"`
		Headers              int64 `json:"headers"`
		InitialBlockDownload bool  `json:"initialblockdownload"`
	}
	if err := json.Unmarshal(raw, &info); err != nil {
		return false, fmt.Errorf("decode getblockchaininfo: %w", err)
	}
	return !info.InitialBlockDownload && info.Headers > 0 && info.Blocks >= info.Headers, nil
}

// ListReceivedByAddress returns the receive addresses of the wallet and what
// each received, immature coinbase included.
func (c *CoreRPCClient) ListReceivedByAddress(ctx context.Context, walletName string) ([]ReceivedByAddress, error) {
	return c.listReceivedByAddress(ctx, walletName, true)
}

func (c *CoreRPCClient) listReceivedByAddress(ctx context.Context, walletName string, includeImmatureCoinbase bool) ([]ReceivedByAddress, error) {
	params := []any{0, true}
	if includeImmatureCoinbase {
		params = append(params, nil, nil, true)
	}
	result, err := c.call(ctx, walletName, "listreceivedbyaddress", params...)
	if err != nil {
		return nil, err
	}
	var addrs []ReceivedByAddress
	if err := json.Unmarshal(result, &addrs); err != nil {
		return nil, fmt.Errorf("decode listreceivedbyaddress: %w", err)
	}
	return addrs, nil
}

// ReceivedByOneAddress returns what one wallet address received. It is nil
// when the address received nothing.
func (c *CoreRPCClient) ReceivedByOneAddress(ctx context.Context, walletName, address string) (*ReceivedByAddress, error) {
	result, err := c.call(ctx, walletName, "listreceivedbyaddress", 0, false, true, address)
	if err != nil {
		return nil, err
	}
	var addrs []ReceivedByAddress
	if err := json.Unmarshal(result, &addrs); err != nil {
		return nil, fmt.Errorf("decode listreceivedbyaddress: %w", err)
	}
	if len(addrs) == 0 {
		return nil, nil
	}
	return &addrs[0], nil
}

// GetTransaction returns details about a specific transaction.
func (c *CoreRPCClient) GetTransaction(ctx context.Context, walletName, txid string) (json.RawMessage, error) {
	return c.call(ctx, walletName, "gettransaction", txid, true)
}

// BumpFee bumps the fee on an unconfirmed transaction.
func (c *CoreRPCClient) BumpFee(ctx context.Context, walletName, txid string, newFeeRate int64) (string, error) {
	var options map[string]interface{}
	if newFeeRate > 0 {
		options = map[string]interface{}{"fee_rate": newFeeRate}
	}

	var result json.RawMessage
	var err error
	if options != nil {
		result, err = c.call(ctx, walletName, "bumpfee", txid, options)
	} else {
		result, err = c.call(ctx, walletName, "bumpfee", txid)
	}
	if err != nil {
		return "", err
	}

	var resp struct {
		TxID string `json:"txid"`
	}
	if err := json.Unmarshal(result, &resp); err != nil {
		return "", fmt.Errorf("decode bumpfee: %w", err)
	}
	return resp.TxID, nil
}

// MempoolEntry is the subset of getmempoolentry we use: the tx's virtual size
// and its absolute base fee in BTC.
type MempoolEntry struct {
	Vsize int64 `json:"vsize"`
	Fees  struct {
		Base float64 `json:"base"`
		// Descendant is the fee of this transaction and every child of it.
		Descendant float64 `json:"descendant"`
	} `json:"fees"`
	// DescendantCount counts this transaction and every child of it.
	DescendantCount int64 `json:"descendantcount"`
	// Depends lists the unconfirmed parents of this transaction.
	Depends []string `json:"depends"`
	// NotInMempool marks a wallet transaction that the node dropped from its mempool.
	NotInMempool bool `json:"-"`
}

// GetMempoolAncestors returns the mempool entry of every unconfirmed ancestor
// of txid, by txid.
func (c *CoreRPCClient) GetMempoolAncestors(ctx context.Context, txid string) (map[string]MempoolEntry, error) {
	result, err := c.call(ctx, "", "getmempoolancestors", txid, true)
	if err != nil {
		return nil, err
	}
	var entries map[string]MempoolEntry
	if err := json.Unmarshal(result, &entries); err != nil {
		return nil, fmt.Errorf("decode getmempoolancestors: %w", err)
	}
	return entries, nil
}

// GetMempoolEntry returns mempool metadata for an unconfirmed txid, including
// its vsize and base fee. Errors if the tx is not in the mempool.
func (c *CoreRPCClient) GetMempoolEntry(ctx context.Context, txid string) (*MempoolEntry, error) {
	result, err := c.call(ctx, "", "getmempoolentry", txid)
	if err != nil {
		return nil, err
	}
	var entry MempoolEntry
	if err := json.Unmarshal(result, &entry); err != nil {
		return nil, fmt.Errorf("decode getmempoolentry: %w", err)
	}
	return &entry, nil
}

// GetMempoolDescendants returns the txid of each mempool tx that spends txid,
// directly or through another one.
func (c *CoreRPCClient) GetMempoolDescendants(ctx context.Context, txid string) ([]string, error) {
	result, err := c.call(ctx, "", "getmempooldescendants", txid)
	if err != nil {
		return nil, err
	}
	var txids []string
	if err := json.Unmarshal(result, &txids); err != nil {
		return nil, fmt.Errorf("decode getmempooldescendants: %w", err)
	}
	return txids, nil
}

// InMempool reports whether the mempool holds txid.
func (c *CoreRPCClient) InMempool(ctx context.Context, txid string) (bool, error) {
	_, err := c.GetMempoolEntry(ctx, txid)
	switch {
	case err == nil:
		return true, nil
	case strings.Contains(err.Error(), "Transaction not in mempool"):
		return false, nil
	default:
		return false, err
	}
}

// ListAllTransactions returns every transaction the wallet holds. With
// includeChange, it also lists the outputs that pay the wallet's change.
func (c *CoreRPCClient) ListAllTransactions(ctx context.Context, walletName string, includeChange bool) ([]WalletTransaction, error) {
	result, err := c.call(ctx, walletName, "listsinceblock", "", 1, true, true, includeChange)
	if err != nil {
		return nil, err
	}
	var res struct {
		Transactions []WalletTransaction `json:"transactions"`
	}
	if err := json.Unmarshal(result, &res); err != nil {
		return nil, fmt.Errorf("decode listsinceblock: %w", err)
	}
	setCoreMaturity(res.Transactions)
	return res.Transactions, nil
}

// coreCoinbaseMaturity is the confirmations at which Core's wallet can spend a
// coinbase output, one more than the mempool asks for.
const coreCoinbaseMaturity = coinbaseMaturity + 1

func setCoreMaturity(txs []WalletTransaction) {
	for i := range txs {
		if txs[i].Category == "immature" {
			txs[i].MaturityConfirmations = coreCoinbaseMaturity
		}
	}
}

// DecodedWalletTransaction is a wallet transaction with its raw hex and the
// fields of the decoded form.
type DecodedWalletTransaction struct {
	TxID          string `json:"txid"`
	Hex           string `json:"hex"`
	Confirmations int    `json:"confirmations"`
	Decoded       struct {
		LockTime uint32              `json:"locktime"`
		Vin      []DecodedWalletTxIn `json:"vin"`
	} `json:"decoded"`
}

// DecodedWalletTxIn is one input of a DecodedWalletTransaction. A coinbase
// input has no TxID.
type DecodedWalletTxIn struct {
	TxID string `json:"txid"`
	Vout int    `json:"vout"`
}

// GetVerboseWalletTransaction returns the gettransaction answer for txid with
// its decoded form.
func (c *CoreRPCClient) GetVerboseWalletTransaction(ctx context.Context, walletName, txid string) (json.RawMessage, error) {
	return c.call(ctx, walletName, "gettransaction", txid, true, true)
}

// GetDecodedWalletTransaction returns a wallet transaction with its decoded form.
func (c *CoreRPCClient) GetDecodedWalletTransaction(ctx context.Context, walletName, txid string) (*DecodedWalletTransaction, error) {
	result, err := c.call(ctx, walletName, "gettransaction", txid, true, true)
	if err != nil {
		return nil, err
	}
	var tx DecodedWalletTransaction
	if err := json.Unmarshal(result, &tx); err != nil {
		return nil, fmt.Errorf("decode gettransaction: %w", err)
	}
	return &tx, nil
}

// TestMempoolAccept reports whether the mempool takes rawHex now, and the
// reject reason when it does not.
func (c *CoreRPCClient) TestMempoolAccept(ctx context.Context, rawHex string) (bool, string, error) {
	result, err := c.call(ctx, "", "testmempoolaccept", []string{rawHex})
	if err != nil {
		return false, "", err
	}
	var res []struct {
		Allowed      bool   `json:"allowed"`
		RejectReason string `json:"reject-reason"`
	}
	if err := json.Unmarshal(result, &res); err != nil {
		return false, "", fmt.Errorf("decode testmempoolaccept: %w", err)
	}
	if len(res) != 1 {
		return false, "", fmt.Errorf("testmempoolaccept returned %d results for one transaction", len(res))
	}
	return res[0].Allowed, res[0].RejectReason, nil
}

// OutputUnspent reports whether the chain or the mempool holds an output
// unspent.
func (c *CoreRPCClient) OutputUnspent(ctx context.Context, txid string, vout int) (bool, error) {
	const includeMempool = true
	result, err := c.call(ctx, "", "gettxout", txid, vout, includeMempool)
	if err != nil {
		return false, err
	}
	return len(result) > 0 && string(result) != "null", nil
}

// AbandonTransaction marks an unconfirmed transaction outside the mempool as
// abandoned, which frees the inputs it spends.
func (c *CoreRPCClient) AbandonTransaction(ctx context.Context, walletName, txid string) error {
	_, err := c.call(ctx, walletName, "abandontransaction", txid)
	return err
}

// IncrementalRelayFeeSatPerKvB is the rate a replacement pays on its own size,
// over the fees it evicts.
func (c *CoreRPCClient) IncrementalRelayFeeSatPerKvB(ctx context.Context) (int64, error) {
	result, err := c.call(ctx, "", "getnetworkinfo")
	if err != nil {
		return 0, fmt.Errorf("read the incremental relay fee: %w", err)
	}
	var info struct {
		IncrementalFee *float64 `json:"incrementalfee"`
	}
	if err := json.Unmarshal(result, &info); err != nil {
		return 0, fmt.Errorf("decode the incremental relay fee: %w", err)
	}
	if info.IncrementalFee == nil {
		return 0, fmt.Errorf("the node reports no incremental relay fee")
	}
	return btcToSats(*info.IncrementalFee), nil
}

// EstimateSmartFee returns the fee rate in sat/vB Core expects for a
// confirmation target in blocks. A node with no fee history answers an error.
func (c *CoreRPCClient) EstimateSmartFee(ctx context.Context, confTarget int) (float64, error) {
	rate, notes, err := c.smartFee(ctx, confTarget)
	if err != nil {
		return 0, err
	}
	if rate == 0 {
		return 0, fmt.Errorf("no fee estimate for %d blocks: %v", confTarget, notes)
	}
	return rate, nil
}

// smartFee returns the estimatesmartfee rate in sat/vB, or 0 and the notes of
// the node when it has no fee history for confTarget.
func (c *CoreRPCClient) smartFee(ctx context.Context, confTarget int) (float64, []string, error) {
	result, err := c.call(ctx, "", "estimatesmartfee", confTarget)
	if err != nil {
		return 0, nil, err
	}
	var resp struct {
		FeeRate float64  `json:"feerate"`
		Errors  []string `json:"errors"`
	}
	if err := json.Unmarshal(result, &resp); err != nil {
		return 0, nil, fmt.Errorf("decode estimatesmartfee: %w", err)
	}
	if resp.FeeRate <= 0 {
		return 0, resp.Errors, nil
	}
	return resp.FeeRate * 1e8 / 1000, nil, nil
}

// MempoolMinFeeRate returns the lowest fee rate in sat/vB the node relays. It
// reads both the dynamic mempool floor and the configured minrelaytxfee, and
// answers with the higher of the two.
func (c *CoreRPCClient) MempoolMinFeeRate(ctx context.Context) (float64, error) {
	result, err := c.call(ctx, "", "getmempoolinfo")
	if err != nil {
		return 0, err
	}
	var resp struct {
		MempoolMinFee float64 `json:"mempoolminfee"`
		MinRelayTxFee float64 `json:"minrelaytxfee"`
	}
	if err := json.Unmarshal(result, &resp); err != nil {
		return 0, fmt.Errorf("decode getmempoolinfo: %w", err)
	}
	rate := resp.MempoolMinFee
	if resp.MinRelayTxFee > rate {
		rate = resp.MinRelayTxFee
	}
	if rate <= 0 {
		return 0, fmt.Errorf("getmempoolinfo reports no relay floor")
	}
	return rate * 1e8 / 1000, nil
}

// GetBlockchainInfo returns blockchain info (used for health checks and sync).
func (c *CoreRPCClient) GetBlockchainInfo(ctx context.Context) (json.RawMessage, error) {
	return c.call(ctx, "", "getblockchaininfo")
}

// GenerateToAddress mines blocks to a given address (regtest only).
func (c *CoreRPCClient) GenerateToAddress(ctx context.Context, nblocks int, address string) ([]string, error) {
	result, err := c.call(ctx, "", "generatetoaddress", nblocks, address)
	if err != nil {
		return nil, err
	}
	var hashes []string
	if err := json.Unmarshal(result, &hashes); err != nil {
		return nil, fmt.Errorf("decode generatetoaddress: %w", err)
	}
	return hashes, nil
}

// AddNode adds a peer for p2p connection.
func (c *CoreRPCClient) AddNode(ctx context.Context, addr, command string) error {
	_, err := c.call(ctx, "", "addnode", addr, command)
	return err
}

// GetBlockCount returns the current block height.
func (c *CoreRPCClient) GetBlockCount(ctx context.Context) (int, error) {
	result, err := c.call(ctx, "", "getblockcount")
	if err != nil {
		return 0, err
	}
	var count int
	if err := json.Unmarshal(result, &count); err != nil {
		return 0, fmt.Errorf("decode getblockcount: %w", err)
	}
	return count, nil
}

// AddressInfo is a subset of getaddressinfo's response. We only need the
// HD derivation path so the orchestrator can rebuild the privkey from its
// seed for BIP47 ECDH blinding.
type AddressInfo struct {
	Address    string `json:"address"`
	HDKeyPath  string `json:"hdkeypath"`
	HDSeedID   string `json:"hdseedid"`
	IsMine     bool   `json:"ismine"`
	IsChange   bool   `json:"ischange"`
	Solvable   bool   `json:"solvable"`
	IsScript   bool   `json:"isscript"`
	IsWitness  bool   `json:"iswitness"`
	WitnessVer int    `json:"witness_version"`
	PubKey     string `json:"pubkey"`
	ParentDesc string `json:"parent_desc"`
	Desc       string `json:"desc"`
}

// Ranged reports whether the address comes from a ranged descriptor of the
// wallet seed. Core reports a key that the wallet imported alone with path "m".
func (a *AddressInfo) Ranged() bool {
	return strings.Contains(a.ParentDesc, "*")
}

// SeedPath is the BIP32 path of the address from the wallet seed, with ' for a
// hardened level, or "" for a key that the wallet imported alone.
func (a *AddressInfo) SeedPath() string {
	if !a.Ranged() {
		return ""
	}
	return apostropheHardened(a.HDKeyPath)
}

// apostropheHardened writes each hardened level of path with ', the form every
// other wallet backend uses. Core writes h.
func apostropheHardened(path string) string {
	levels := strings.Split(path, "/")
	for i, level := range levels {
		if trimmed, ok := strings.CutSuffix(level, "h"); ok {
			levels[i] = trimmed + "'"
		} else if trimmed, ok := strings.CutSuffix(level, "H"); ok {
			levels[i] = trimmed + "'"
		}
	}
	return strings.Join(levels, "/")
}

// keyOriginPath matches the path in a key origin of a descriptor.
var keyOriginPath = regexp.MustCompile(`\[[0-9a-f]{8}((?:/[0-9]+['h]?)+)\]`)

// Index is the address index on its ranged descriptor. Core gives a multisig
// address no hdkeypath, so its key origins hold the index.
func (a *AddressInfo) Index() (int32, bool) {
	if !a.Ranged() {
		return 0, false
	}
	path := a.HDKeyPath
	if path == "" {
		if origin := keyOriginPath.FindStringSubmatch(a.Desc); origin != nil {
			path = origin[1]
		}
	}
	index, err := strconv.ParseInt(path[strings.LastIndex(path, "/")+1:], 10, 32)
	return int32(index), err == nil
}

// GetAddressInfo returns information about an address in the wallet, including
// the HD derivation path when known.
func (c *CoreRPCClient) GetAddressInfo(ctx context.Context, walletName, address string) (*AddressInfo, error) {
	result, err := c.call(ctx, walletName, "getaddressinfo", address)
	if err != nil {
		return nil, err
	}
	var info AddressInfo
	if err := json.Unmarshal(result, &info); err != nil {
		return nil, fmt.Errorf("decode getaddressinfo: %w", err)
	}
	return &info, nil
}
