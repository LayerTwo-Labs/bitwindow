package api

import (
	"context"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"math"
	"strings"
	"sync"
	"time"

	"connectrpc.com/connect/v2"

	pb "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/multisiglounge/v1"
	rpc "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/multisiglounge/v1/multisigloungev1connect"
	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/wallet"
)

var _ rpc.MultisigLoungeServiceHandler = new(MultisigLoungeHandler)

var errMissingGroup = errors.New("group is required")

// multisigGroupFundingSats funds the OP_RETURN-carrying broadcast, matching the
// Dart publish path (10000 sats to a fresh own address).
const multisigGroupFundingSats int64 = 10000

// CoreRawCaller invokes a bitcoind JSON-RPC method (params as a JSON array
// string), optionally scoped to a wallet. It is the same seam the orchestrator's
// CoreRawCall handler uses, so multisig signing/combine/broadcast hit the exact
// bitcoind the rest of the wallet already talks to.
type CoreRawCaller func(ctx context.Context, method, paramsJSON, wallet string) (json.RawMessage, error)

// MultisigLoungeHandler implements the MultisigLoungeService gRPC handler.
// BuildDescriptors and ValidatePsbt are pure stateless logic; PublishGroup and
// ImportGroupFromTxid need the wallet engine (broadcast + raw tx) and service
// (seed); SignTransaction and CombineAndBroadcast additionally need the Core RPC
// seam to drive bitcoind's descriptorprocesspsbt/combinepsbt/finalizepsbt.
type MultisigLoungeHandler struct {
	svc        *wallet.Service
	engine     *wallet.WalletEngine // nil until Core/Electrum RPC is configured
	coreCaller CoreRawCaller        // nil until Core RPC is configured
	// spendMu keeps the coin locks of one spend apart from the next.
	spendMu sync.Mutex
}

func NewMultisigLoungeHandler() *MultisigLoungeHandler {
	return &MultisigLoungeHandler{}
}

// SetService wires the wallet service so wallet-key detection can read seeds.
func (h *MultisigLoungeHandler) SetService(svc *wallet.Service) {
	h.svc = svc
}

// SetEngine wires the wallet engine (called once Core/Electrum RPC is available).
func (h *MultisigLoungeHandler) SetEngine(engine *wallet.WalletEngine) {
	h.engine = engine
}

// SetCoreCaller wires the bitcoind JSON-RPC seam used for multisig signing.
func (h *MultisigLoungeHandler) SetCoreCaller(c CoreRawCaller) {
	h.coreCaller = c
}

func (h *MultisigLoungeHandler) requireCoreCaller() error {
	if h.coreCaller == nil {
		return errors.New("bitcoin core RPC not configured")
	}
	return nil
}

func (h *MultisigLoungeHandler) requireEngine() error {
	if h.engine == nil {
		return errors.New("wallet engine not configured")
	}
	return nil
}

func (h *MultisigLoungeHandler) walletSeedHex(walletID string) string {
	if h.svc == nil {
		return ""
	}
	for _, w := range h.svc.GetAllWallets() {
		if w.ID == walletID {
			return w.Master.SeedHex
		}
	}
	return ""
}

func protoToLoungeGroup(g *pb.MultisigGroup) wallet.MultisigLoungeGroup {
	keys := make([]wallet.MultisigLoungeKey, 0, len(g.GetKeys()))
	for _, k := range g.GetKeys() {
		keys = append(keys, wallet.MultisigLoungeKey{
			Xpub:        k.GetXpub(),
			Fingerprint: k.GetFingerprint(),
			OriginPath:  k.GetOriginPath(),
			IsWallet:    k.GetIsWallet(),
		})
	}
	return wallet.MultisigLoungeGroup{
		M:    int(g.GetM()),
		N:    int(g.GetN()),
		Keys: keys,
	}
}

func (h *MultisigLoungeHandler) BuildDescriptors(
	ctx context.Context,
	req *pb.BuildDescriptorsRequest,
) (*pb.BuildDescriptorsResponse, error) {
	group := req.GetGroup()
	if group == nil {
		return nil, connect.NewError(connect.CodeInvalidArgument, errMissingGroup.Error()).WithCause(errMissingGroup)
	}
	receive, change, err := wallet.BuildMultisigLoungeDescriptorsTyped(protoToLoungeGroup(group), req.GetScriptType())
	if err != nil {
		return nil, connect.NewError(connect.CodeInvalidArgument, err.Error()).WithCause(err)
	}
	return &pb.BuildDescriptorsResponse{
		ReceiveDescriptor: receive,
		ChangeDescriptor:  change,
	}, nil
}

func (h *MultisigLoungeHandler) ValidatePsbt(
	ctx context.Context,
	req *pb.ValidatePsbtRequest,
) (*pb.ValidatePsbtResponse, error) {
	var group *wallet.MultisigLoungeGroup
	if g := req.GetGroup(); g != nil {
		lg := protoToLoungeGroup(g)
		group = &lg
	}

	res, err := wallet.ValidateMultisigPsbt(req.GetPsbtBase64(), int(req.GetRequiredSigs()), group)
	if err != nil {
		return &pb.ValidatePsbtResponse{Error: err.Error()}, nil
	}
	signed := make([]string, 0, len(res.SignedKeys))
	for _, k := range res.SignedKeys {
		signed = append(signed, group.Keys[k].Xpub)
	}
	return &pb.ValidatePsbtResponse{
		HasSignatures:  res.HasSignatures,
		SignatureCount: uint32(res.SignatureCount),
		IsComplete:     res.IsComplete,
		Finalizable:    res.Finalizable,
		SignedXpubs:    signed,
	}, nil
}

func optStr(s string) *string {
	if s == "" {
		return nil
	}
	return &s
}

func derefStr(p *string) string {
	if p == nil {
		return ""
	}
	return *p
}

// protoToGroupData maps the wire GroupData onto the codec struct whose JSON is
// byte-compatible with the BitWindow OP_RETURN format. Empty fingerprint/origin
// become JSON null, matching the Dart key serialization for non-wallet keys.
func protoToGroupData(g *pb.GroupData) wallet.MultisigGroupData {
	keys := make([]wallet.MultisigGroupKey, 0, len(g.GetKeys()))
	for _, k := range g.GetKeys() {
		keys = append(keys, wallet.MultisigGroupKey{
			Owner:          k.GetOwner(),
			Xpub:           k.GetXpub(),
			DerivationPath: k.GetDerivationPath(),
			Fingerprint:    optStr(k.GetFingerprint()),
			OriginPath:     optStr(k.GetOriginPath()),
			IsWallet:       k.GetIsWallet(),
		})
	}
	return wallet.MultisigGroupData{
		ID:                g.GetId(),
		Name:              g.GetName(),
		N:                 int(g.GetN()),
		M:                 int(g.GetM()),
		Keys:              keys,
		Created:           g.GetCreated(),
		DescriptorReceive: g.GetDescriptorReceive(),
		DescriptorChange:  g.GetDescriptorChange(),
		WatchWalletName:   g.GetWatchWalletName(),
		Txid:              g.GetTxid(),
	}
}

func groupDataToProto(g wallet.MultisigGroupData) *pb.GroupData {
	keys := make([]*pb.GroupKey, 0, len(g.Keys))
	for _, k := range g.Keys {
		keys = append(keys, &pb.GroupKey{
			Owner:          k.Owner,
			Xpub:           k.Xpub,
			DerivationPath: k.DerivationPath,
			Fingerprint:    derefStr(k.Fingerprint),
			OriginPath:     derefStr(k.OriginPath),
			IsWallet:       k.IsWallet,
		})
	}
	return &pb.GroupData{
		Id:                g.ID,
		Name:              g.Name,
		N:                 uint32(g.N),
		M:                 uint32(g.M),
		Keys:              keys,
		Created:           g.Created,
		DescriptorReceive: g.DescriptorReceive,
		DescriptorChange:  g.DescriptorChange,
		WatchWalletName:   g.WatchWalletName,
		Txid:              g.Txid,
	}
}

func (h *MultisigLoungeHandler) PublishGroup(
	ctx context.Context,
	req *pb.PublishGroupRequest,
) (*pb.PublishGroupResponse, error) {
	group := req.GetGroup()
	if group == nil {
		return nil, connect.NewError(connect.CodeInvalidArgument, errMissingGroup.Error()).WithCause(errMissingGroup)
	}
	if req.GetWalletId() == "" {
		return nil, connect.NewError(connect.CodeInvalidArgument, "wallet_id is required")
	}
	if err := h.requireEngine(); err != nil {
		return nil, connect.NewError(connect.CodeFailedPrecondition, err.Error()).WithCause(err)
	}

	walletID, err := h.engine.ResolveWalletID(req.GetWalletId())
	if err != nil {
		return nil, connect.NewError(connect.CodeInvalidArgument, err.Error()).WithCause(err)
	}

	message, err := wallet.EncodeGroupOpReturn(protoToGroupData(group), uint32(time.Now().Unix()))
	if err != nil {
		return nil, connect.NewError(connect.CodeInternal, fmt.Errorf("encode group op_return: %w", err).Error())
	}

	derived, err := h.engine.Backend().IssueReceiveAddress(ctx, walletID, wallet.ScriptNativeSegwit)
	if err != nil {
		return nil, connect.NewError(connect.CodeInternal, fmt.Errorf("get receive address: %w", err).Error())
	}

	send := wallet.SendRequest{
		DestinationsSats: map[string]int64{derived.Address: multisigGroupFundingSats},
		OpReturnHex:      hex.EncodeToString([]byte(message)),
	}
	if h.coreCaller != nil {
		rate, err := h.defaultFeeRate(ctx)
		if err != nil {
			return nil, connect.NewError(connect.CodeInternal, err.Error()).WithCause(err)
		}
		send.FeeRateSatPerVB = rate
	}
	txid, err := h.engine.Backend().Send(ctx, walletID, send)
	if err != nil {
		return nil, rpcError(err)
	}

	return &pb.PublishGroupResponse{Txid: txid}, nil
}

func (h *MultisigLoungeHandler) ImportGroupFromTxid(
	ctx context.Context,
	req *pb.ImportGroupFromTxidRequest,
) (*pb.ImportGroupFromTxidResponse, error) {
	if req.GetTxid() == "" {
		return nil, connect.NewError(connect.CodeInvalidArgument, "txid is required")
	}
	if err := h.requireEngine(); err != nil {
		return nil, connect.NewError(connect.CodeFailedPrecondition, err.Error()).WithCause(err)
	}

	walletID, err := h.engine.ResolveWalletID(req.GetWalletId())
	if err != nil {
		return nil, connect.NewError(connect.CodeInvalidArgument, err.Error()).WithCause(err)
	}

	rawTx, err := h.engine.ChainForWallet(walletID).GetRawTransaction(ctx, req.GetTxid())
	if err != nil {
		return nil, connect.NewError(connect.CodeInternal, fmt.Errorf("getrawtransaction: %w", err).Error())
	}

	message, err := wallet.ExtractOpReturnMessage(rawTx.Vout)
	if err != nil {
		return nil, connect.NewError(connect.CodeNotFound, err.Error()).WithCause(err)
	}

	groupData, err := wallet.DecodeGroupOpReturn(message)
	if err != nil {
		return nil, connect.NewError(connect.CodeInvalidArgument, err.Error()).WithCause(err)
	}

	indices, err := h.detectWalletKeys(walletID, groupData, true)
	if err != nil {
		return nil, connect.NewError(connect.CodeInvalidArgument, "Cannot derive a group key. Check the derivation path.").WithCause(err)
	}

	return &pb.ImportGroupFromTxidResponse{
		Group:            groupDataToProto(groupData),
		WalletKeyIndices: indices,
	}, nil
}

func (h *MultisigLoungeHandler) DeriveWalletKey(
	_ context.Context,
	req *pb.DeriveWalletKeyRequest,
) (*pb.DeriveWalletKeyResponse, error) {
	if err := h.requireEngine(); err != nil {
		return nil, connect.NewError(connect.CodeFailedPrecondition, err.Error()).WithCause(err)
	}
	if req.GetWalletId() == "" {
		return nil, connect.NewError(connect.CodeInvalidArgument, "wallet ID is necessary")
	}
	seedHex := h.walletSeedHex(req.GetWalletId())
	if seedHex == "" {
		return nil, connect.NewError(connect.CodeFailedPrecondition, "wallet has no seed")
	}
	key, err := wallet.DerivePublicAccount(seedHex, req.GetDerivationPath(), h.engine.Network())
	if err != nil {
		return nil, connect.NewError(connect.CodeInvalidArgument, err.Error()).WithCause(err)
	}
	return &pb.DeriveWalletKeyResponse{
		Xpub: key.Xpub, Fingerprint: key.Fingerprint, OriginPath: key.OriginPath,
	}, nil
}

func (h *MultisigLoungeHandler) FindWalletKeys(
	ctx context.Context,
	req *pb.FindWalletKeysRequest,
) (*pb.FindWalletKeysResponse, error) {
	if req.GetGroup() == nil {
		return nil, connect.NewError(connect.CodeInvalidArgument, errMissingGroup.Error()).WithCause(errMissingGroup)
	}
	if err := h.requireEngine(); err != nil {
		return nil, connect.NewError(connect.CodeFailedPrecondition, err.Error()).WithCause(err)
	}
	walletID, err := h.engine.ResolveWalletID(req.GetWalletId())
	if err != nil {
		return nil, connect.NewError(connect.CodeInvalidArgument, err.Error()).WithCause(err)
	}
	indices, err := h.detectWalletKeys(walletID, protoToGroupData(req.GetGroup()), false)
	if err != nil {
		return nil, connect.NewError(connect.CodeInvalidArgument, "Cannot derive a group key. Check the derivation path.").WithCause(err)
	}
	return &pb.FindWalletKeysResponse{WalletKeyIndices: indices}, nil
}

func (h *MultisigLoungeHandler) detectWalletKeys(
	walletID string,
	g wallet.MultisigGroupData,
	requireValidPaths bool,
) ([]uint32, error) {
	seedHex := h.walletSeedHex(walletID)
	if seedHex == "" || h.engine == nil {
		return nil, nil
	}
	net := h.engine.Network()
	var indices []uint32
	for i, k := range g.Keys {
		derived, err := wallet.DeriveAccountXpub(seedHex, k.DerivationPath, net)
		if err != nil {
			if !requireValidPaths {
				if _, pathErr := wallet.ParseKeystorePath(k.DerivationPath); pathErr != nil {
					continue
				}
			}
			return nil, fmt.Errorf("derive group key %d: %w", i, err)
		}
		if derived == k.Xpub {
			indices = append(indices, uint32(i))
		}
	}
	return indices, nil
}

// groupDataToLoungeGroup maps the full wire GroupData onto the descriptor-builder
// group (xpub + [fp/origin] + is_wallet), so SignTransaction can reuse the
// Phase-1 descriptor construction and ValidatePsbt's group membership check.
func groupDataToLoungeGroup(g *pb.GroupData) wallet.MultisigLoungeGroup {
	keys := make([]wallet.MultisigLoungeKey, 0, len(g.GetKeys()))
	for _, k := range g.GetKeys() {
		keys = append(keys, wallet.MultisigLoungeKey{
			Xpub:        k.GetXpub(),
			Fingerprint: k.GetFingerprint(),
			OriginPath:  k.GetOriginPath(),
			IsWallet:    k.GetIsWallet(),
		})
	}
	return wallet.MultisigLoungeGroup{
		M:    int(g.GetM()),
		N:    int(g.GetN()),
		Keys: keys,
	}
}

// coreCall invokes a bitcoind JSON-RPC method with positional params, wallet-less
// (matching the Dart multisig path), and unmarshals the result into out.
// defaultFeeRate is the sat/vB rate of a lounge tx with no rate from the user:
// Core's 6-block estimate, or the relay floor on a node with no fee history.
func (h *MultisigLoungeHandler) defaultFeeRate(ctx context.Context) (float64, error) {
	var estimate struct {
		FeeRate float64 `json:"feerate"`
	}
	if err := h.coreCall(ctx, "estimatesmartfee", []interface{}{6}, &estimate); err != nil {
		return 0, fmt.Errorf("estimatesmartfee: %w", err)
	}
	if estimate.FeeRate > 0 {
		return btcPerKvbToSatPerVb(estimate.FeeRate), nil
	}
	var mempool struct {
		MempoolMinFee float64 `json:"mempoolminfee"`
		MinRelayTxFee float64 `json:"minrelaytxfee"`
	}
	if err := h.coreCall(ctx, "getmempoolinfo", nil, &mempool); err != nil {
		return 0, fmt.Errorf("getmempoolinfo: %w", err)
	}
	return btcPerKvbToSatPerVb(max(mempool.MempoolMinFee, mempool.MinRelayTxFee)), nil
}

// btcPerKvbToSatPerVb rounds to 0.001 sat/vB, the finest rate Core takes.
func btcPerKvbToSatPerVb(btcPerKvb float64) float64 {
	return math.Round(btcPerKvb*1e8) / 1000
}

func (h *MultisigLoungeHandler) coreCall(ctx context.Context, method string, params []interface{}, out interface{}) error {
	return h.coreCallWallet(ctx, "", method, params, out)
}

// coreCallWallet invokes a bitcoind JSON-RPC method scoped to a named wallet
// (empty wallet = node-level), with positional params, decoding into out.
func (h *MultisigLoungeHandler) coreCallWallet(ctx context.Context, wallet, method string, params []interface{}, out interface{}) error {
	paramsJSON, err := json.Marshal(params)
	if err != nil {
		return fmt.Errorf("marshal %s params: %w", method, err)
	}
	raw, err := h.coreCaller(ctx, method, string(paramsJSON), wallet)
	if err != nil {
		return err
	}
	if out == nil {
		return nil
	}
	if err := json.Unmarshal(raw, out); err != nil {
		return fmt.Errorf("decode %s result: %w", method, err)
	}
	return nil
}

func (h *MultisigLoungeHandler) SignTransaction(
	ctx context.Context,
	req *pb.SignTransactionRequest,
) (*pb.SignTransactionResponse, error) {
	group := req.GetGroup()
	if group == nil {
		return nil, connect.NewError(connect.CodeInvalidArgument, errMissingGroup.Error()).WithCause(errMissingGroup)
	}
	if req.GetPsbtBase64() == "" {
		return nil, connect.NewError(connect.CodeInvalidArgument, "psbt_base64 is required")
	}
	if err := h.requireEngine(); err != nil {
		return nil, connect.NewError(connect.CodeFailedPrecondition, err.Error()).WithCause(err)
	}
	if err := h.requireCoreCaller(); err != nil {
		return nil, connect.NewError(connect.CodeFailedPrecondition, err.Error()).WithCause(err)
	}

	walletID, err := h.engine.ResolveWalletID(req.GetWalletId())
	if err != nil {
		return nil, connect.NewError(connect.CodeInvalidArgument, err.Error()).WithCause(err)
	}
	seedHex := h.walletSeedHex(walletID)
	if seedHex == "" {
		return nil, connect.NewError(connect.CodeFailedPrecondition, "wallet has no seed; cannot sign")
	}

	loungeGroup := groupDataToLoungeGroup(group)

	// Reject a PSBT that does not belong to this group before signing it.
	if _, err := wallet.ValidateMultisigPsbt(req.GetPsbtBase64(), int(group.GetM()), &loungeGroup); err != nil {
		return nil, connect.NewError(connect.CodeInvalidArgument, fmt.Errorf("psbt does not match group: %w", err).Error())
	}

	// Derive the wallet's xprv for every group key the wallet owns, keyed by xpub
	// for substitution into the signing descriptor.
	net := h.engine.Network()
	signWithXprv := map[string]string{}
	for _, k := range group.GetKeys() {
		if !k.GetIsWallet() {
			continue
		}
		xprv, xpub, derr := wallet.DeriveAccountXprv(seedHex, k.GetDerivationPath(), net)
		if derr != nil {
			continue
		}
		if xpub == k.GetXpub() {
			signWithXprv[xpub] = xprv
		}
	}
	if len(signWithXprv) == 0 {
		return nil, connect.NewError(connect.CodeFailedPrecondition, "wallet owns none of the group's keys; cannot sign")
	}

	receiveDesc, changeDesc, err := wallet.BuildMultisigSigningDescriptors(loungeGroup, signWithXprv)
	if err != nil {
		return nil, connect.NewError(connect.CodeInternal, fmt.Errorf("build signing descriptors: %w", err).Error())
	}

	before := countPsbtSignatures(req.GetPsbtBase64())

	// descriptorprocesspsbt(psbt, descriptors, sighashtype, bip32derivs, finalize=false)
	var res struct {
		PSBT     string `json:"psbt"`
		Complete bool   `json:"complete"`
	}
	if err := h.coreCall(ctx, "descriptorprocesspsbt", []interface{}{
		req.GetPsbtBase64(),
		[]string{receiveDesc, changeDesc},
		"ALL",
		true,
		false,
	}, &res); err != nil {
		return nil, connect.NewError(connect.CodeInternal, fmt.Errorf("descriptorprocesspsbt: %w", err).Error())
	}
	if res.PSBT == "" {
		return nil, connect.NewError(connect.CodeInternal, "descriptorprocesspsbt returned an empty psbt")
	}

	added := countPsbtSignatures(res.PSBT) - before
	if added < 0 {
		added = 0
	}

	return &pb.SignTransactionResponse{
		PsbtBase64:      res.PSBT,
		AddedSignatures: uint32(added),
		IsComplete:      res.Complete,
	}, nil
}

func (h *MultisigLoungeHandler) CombineAndBroadcast(
	ctx context.Context,
	req *pb.CombineAndBroadcastRequest,
) (*pb.CombineAndBroadcastResponse, error) {
	psbts := req.GetPsbts()
	if len(psbts) == 0 {
		return nil, connect.NewError(connect.CodeInvalidArgument, "no psbts provided")
	}
	if err := h.requireCoreCaller(); err != nil {
		return nil, connect.NewError(connect.CodeFailedPrecondition, err.Error()).WithCause(err)
	}

	// Reject any PSBT that does not belong to the group before combining, so a
	// foreign/stale PSBT can't poison the combined transaction.
	if group := req.GetGroup(); group != nil {
		loungeGroup := groupDataToLoungeGroup(group)
		for i, p := range psbts {
			if _, err := wallet.ValidateMultisigPsbt(p, int(group.GetM()), &loungeGroup); err != nil {
				return nil, connect.NewError(connect.CodeInvalidArgument, fmt.Errorf("psbt %d does not match group: %w", i, err).Error())
			}
		}
	}

	// Combine merges partial signatures (it never overwrites; bitcoind unions the
	// partial sigs across packets), so a stale PSBT can't clobber a newer sig.
	combined := psbts[0]
	if len(psbts) > 1 {
		unique := dedupeStrings(psbts)
		if len(unique) > 1 {
			if err := h.coreCall(ctx, "combinepsbt", []interface{}{unique}, &combined); err != nil {
				return nil, connect.NewError(connect.CodeInternal, fmt.Errorf("combinepsbt: %w", err).Error())
			}
		} else {
			combined = unique[0]
		}
	}

	var fin struct {
		Hex      string `json:"hex"`
		Complete bool   `json:"complete"`
	}
	if err := h.coreCall(ctx, "finalizepsbt", []interface{}{combined}, &fin); err != nil {
		return nil, connect.NewError(connect.CodeInternal, fmt.Errorf("finalizepsbt: %w", err).Error())
	}
	if !fin.Complete || fin.Hex == "" {
		return nil, connect.NewError(connect.CodeFailedPrecondition,
			"psbt is not finalizable (threshold of signatures not reached); not broadcasting")
	}

	var txid string
	if err := h.coreCall(ctx, "sendrawtransaction", []interface{}{fin.Hex}, &txid); err != nil {
		return nil, connect.NewError(connect.CodeInternal, fmt.Errorf("sendrawtransaction: %w", err).Error())
	}

	return &pb.CombineAndBroadcastResponse{Txid: txid}, nil
}

// watchWalletName returns the group's watch-only wallet name, defaulting to the
// Dart convention "multisig_<id>".
func watchWalletName(g *pb.GroupData) string {
	if n := g.GetWatchWalletName(); n != "" {
		return n
	}
	return "multisig_" + g.GetId()
}

// multisigWatchRangeChunk is the granularity the watch wallet's descriptor range
// grows in; the first import covers [0, 999].
const multisigWatchRangeChunk = 1000

// multisigWatchRangeLookahead keeps the imported range at least this far ahead of
// the next index the watch wallet hands out.
const multisigWatchRangeLookahead = 100

// watchRangeEnd is the descriptor range end covering next+lookahead, rounded up
// to a whole chunk so a growing wallet re-imports (and rescans) rarely.
func watchRangeEnd(next int) int {
	return ((next+multisigWatchRangeLookahead)/multisigWatchRangeChunk+1)*multisigWatchRangeChunk - 1
}

func (h *MultisigLoungeHandler) ensureWatchWallet(ctx context.Context, g *pb.GroupData) (string, error) {
	name := watchWalletName(g)

	// Already loaded? listwallets is the cheapest check.
	var loaded []string
	if err := h.coreCall(ctx, "listwallets", nil, &loaded); err != nil {
		return "", fmt.Errorf("listwallets: %w", err)
	}
	exists := false
	for _, w := range loaded {
		if w == name {
			exists = true
			break
		}
	}

	// Try to load it; on failure create it fresh.
	if !exists {
		if err := h.coreCall(ctx, "loadwallet", []interface{}{name}, nil); err == nil {
			exists = true
		}
	}
	if !exists {
		// createwallet(name, disable_private_keys=true, blank=true, "", false, true, false)
		if err := h.coreCall(ctx, "createwallet",
			[]interface{}{name, true, true, "", false, true, false}, nil); err != nil {
			// A concurrent create may have won the race; tolerate "already exists".
			if !strings.Contains(err.Error(), "already exists") && !strings.Contains(err.Error(), "Database already exists") {
				return "", fmt.Errorf("createwallet: %w", err)
			}
		}
	}

	var res struct {
		Descriptors []struct {
			Active    bool  `json:"active"`
			Internal  bool  `json:"internal"`
			Range     []int `json:"range"`
			Next      int   `json:"next"`
			Timestamp int64 `json:"timestamp"`
		} `json:"descriptors"`
	}
	if err := h.coreCallWallet(ctx, name, "listdescriptors", nil, &res); err != nil {
		return "", fmt.Errorf("listdescriptors: %w", err)
	}

	haveEnd, next := -1, 0
	var haveStart int64
	var haveReceive, haveChange bool
	for _, d := range res.Descriptors {
		if !d.Active || len(d.Range) != 2 {
			continue
		}
		if d.Internal {
			haveChange = true
		} else {
			haveReceive = true
		}
		if haveEnd < 0 || d.Range[1] < haveEnd {
			haveEnd = d.Range[1]
		}
		next = max(next, d.Next)
		haveStart = max(haveStart, d.Timestamp)
	}
	timestamp := max(g.GetCreated()/1000, 1)
	wantEnd := watchRangeEnd(next)
	if haveReceive && haveChange && haveEnd >= wantEnd && haveStart <= timestamp {
		return name, nil
	}

	receive, change, err := wallet.BuildMultisigLoungeDescriptors(groupDataToLoungeGroup(g))
	if err != nil {
		return "", fmt.Errorf("build descriptors: %w", err)
	}

	descs := []map[string]interface{}{
		{"desc": receive, "active": true, "internal": false, "timestamp": timestamp, "range": []int{0, wantEnd}},
		{"desc": change, "active": true, "internal": true, "timestamp": timestamp, "range": []int{0, wantEnd}},
	}
	for _, d := range res.Descriptors {
		if !d.Active || len(d.Range) != 2 {
			continue
		}
		i := 0
		if d.Internal {
			i = 1
		}
		descs[i]["range"] = []int{0, max(wantEnd, d.Range[1])}
		descs[i]["next_index"] = d.Next
		descs[i]["timestamp"] = min(timestamp, d.Timestamp)
	}
	var importRes []struct {
		Success bool `json:"success"`
		Error   struct {
			Message string `json:"message"`
		} `json:"error"`
	}
	if err := h.coreCallWallet(ctx, name, "importdescriptors", []interface{}{descs}, &importRes); err != nil {
		return "", fmt.Errorf("importdescriptors: %w", err)
	}
	for i, r := range importRes {
		if !r.Success {
			return "", fmt.Errorf("import %s descriptor failed: %s", map[int]string{0: "receive", 1: "change"}[i], r.Error.Message)
		}
	}
	return name, nil
}

func (h *MultisigLoungeHandler) SyncGroup(
	ctx context.Context,
	req *pb.SyncGroupRequest,
) (*pb.SyncGroupResponse, error) {
	return h.groupBalance(ctx, req.GetGroup(), h.ensureWatchWallet)
}

func (h *MultisigLoungeHandler) GetGroupBalance(
	ctx context.Context,
	req *pb.SyncGroupRequest,
) (*pb.SyncGroupResponse, error) {
	return h.groupBalance(ctx, req.GetGroup(), h.openWatchWallet)
}

// watchWalletOpener gives the name of the group's loaded watch-only wallet.
type watchWalletOpener func(ctx context.Context, g *pb.GroupData) (string, error)

// errWatchWalletMissing tells that Core has no watch-only wallet for the group.
var errWatchWalletMissing = errors.New("the watch-only wallet of the group does not exist")

func watchWalletError(err error) error {
	if errors.Is(err, errWatchWalletMissing) {
		return connect.NewError(connect.CodeNotFound, err.Error()).WithCause(err)
	}
	return connect.NewError(connect.CodeInternal, err.Error()).WithCause(err)
}

// openWatchWallet loads the group's watch-only wallet. It does not create it.
func (h *MultisigLoungeHandler) openWatchWallet(ctx context.Context, g *pb.GroupData) (string, error) {
	name := watchWalletName(g)
	var loaded []string
	if err := h.coreCall(ctx, "listwallets", nil, &loaded); err != nil {
		return "", fmt.Errorf("listwallets: %w", err)
	}
	for _, w := range loaded {
		if w == name {
			return name, nil
		}
	}
	var dir struct {
		Wallets []struct {
			Name string `json:"name"`
		} `json:"wallets"`
	}
	if err := h.coreCall(ctx, "listwalletdir", nil, &dir); err != nil {
		return "", fmt.Errorf("listwalletdir: %w", err)
	}
	for _, w := range dir.Wallets {
		if w.Name == name {
			if err := h.coreCall(ctx, "loadwallet", []interface{}{name}, nil); err != nil && !strings.Contains(err.Error(), "already loaded") {
				return "", fmt.Errorf("loadwallet: %w", err)
			}
			return name, nil
		}
	}
	return "", fmt.Errorf("%w: %s", errWatchWalletMissing, name)
}

func (h *MultisigLoungeHandler) groupBalance(
	ctx context.Context,
	group *pb.GroupData,
	open watchWalletOpener,
) (*pb.SyncGroupResponse, error) {
	if group == nil {
		return nil, connect.NewError(connect.CodeInvalidArgument, errMissingGroup.Error()).WithCause(errMissingGroup)
	}
	if err := h.requireCoreCaller(); err != nil {
		return nil, connect.NewError(connect.CodeFailedPrecondition, err.Error()).WithCause(err)
	}

	name, err := open(ctx, group)
	if err != nil {
		return nil, watchWalletError(err)
	}

	var reply wallet.CoreBalances
	if err := h.coreCallWallet(ctx, name, "getbalances", nil, &reply); err != nil {
		return nil, connect.NewError(connect.CodeInternal, fmt.Errorf("getbalances: %w", err).Error())
	}
	balances := reply.Balances()
	confirmed := balances.Trusted
	pending := balances.UntrustedPending

	var utxos []struct {
		Txid          string  `json:"txid"`
		Vout          uint32  `json:"vout"`
		Address       string  `json:"address"`
		Amount        float64 `json:"amount"`
		Confirmations uint32  `json:"confirmations"`
		ScriptPubKey  string  `json:"scriptPubKey"`
		Spendable     bool    `json:"spendable"`
		Solvable      bool    `json:"solvable"`
		Safe          bool    `json:"safe"`
	}
	// listunspent(minconf=0, maxconf=9999999, [], include_unsafe=true)
	if err := h.coreCallWallet(ctx, name, "listunspent",
		[]interface{}{0, 9999999, []string{}, true}, &utxos); err != nil {
		return nil, connect.NewError(connect.CodeInternal, fmt.Errorf("listunspent: %w", err).Error())
	}

	pbUtxos := make([]*pb.MultisigUtxo, 0, len(utxos))
	safeCount := uint32(0)
	for _, u := range utxos {
		// Safe coins are the coins that getbalances counts as trusted.
		if u.Safe {
			safeCount++
		}
		pbUtxos = append(pbUtxos, &pb.MultisigUtxo{
			Txid:          u.Txid,
			Vout:          u.Vout,
			Address:       u.Address,
			AmountSats:    btcToSatsInt(u.Amount),
			Confirmations: u.Confirmations,
			ScriptPubkey:  u.ScriptPubKey,
			Spendable:     u.Spendable,
			Solvable:      u.Solvable,
			Safe:          u.Safe,
		})
	}

	return &pb.SyncGroupResponse{
		ConfirmedSats: btcToSatsInt(confirmed),
		PendingSats:   btcToSatsInt(pending),
		UtxoCount:     safeCount,
		Utxos:         pbUtxos,
	}, nil
}

func (h *MultisigLoungeHandler) RestoreHistory(
	ctx context.Context,
	req *pb.RestoreHistoryRequest,
) (*pb.RestoreHistoryResponse, error) {
	return h.groupHistory(ctx, req.GetGroup(), h.ensureWatchWallet)
}

func (h *MultisigLoungeHandler) GetGroupHistory(
	ctx context.Context,
	req *pb.RestoreHistoryRequest,
) (*pb.RestoreHistoryResponse, error) {
	return h.groupHistory(ctx, req.GetGroup(), h.openWatchWallet)
}

func (h *MultisigLoungeHandler) groupHistory(
	ctx context.Context,
	group *pb.GroupData,
	open watchWalletOpener,
) (*pb.RestoreHistoryResponse, error) {
	if group == nil {
		return nil, connect.NewError(connect.CodeInvalidArgument, errMissingGroup.Error()).WithCause(errMissingGroup)
	}
	if err := h.requireCoreCaller(); err != nil {
		return nil, connect.NewError(connect.CodeFailedPrecondition, err.Error()).WithCause(err)
	}

	name, err := open(ctx, group)
	if err != nil {
		return nil, watchWalletError(err)
	}

	// listtransactions("*", 1000, 0, include_watchonly=true)
	var txs []struct {
		Txid          string  `json:"txid"`
		Address       string  `json:"address"`
		Category      string  `json:"category"`
		Amount        float64 `json:"amount"`
		Confirmations int32   `json:"confirmations"`
		Time          int64   `json:"time"`
	}
	if err := h.coreCallWallet(ctx, name, "listtransactions",
		[]interface{}{"*", 1000, 0, true}, &txs); err != nil {
		return nil, connect.NewError(connect.CodeInternal, fmt.Errorf("listtransactions: %w", err).Error())
	}

	loungeGroup := groupDataToLoungeGroup(group)
	seen := map[string]bool{}
	out := make([]*pb.MultisigHistoryTx, 0, len(txs))
	for _, wtx := range txs {
		if wtx.Txid == "" || seen[wtx.Txid] {
			continue
		}
		seen[wtx.Txid] = true

		// gettransaction holds every row of the txid; a listtransactions page can split them.
		walletTx, err := h.walletTx(ctx, name, wtx.Txid)
		if err != nil {
			return nil, connect.NewError(connect.CodeInternal, err.Error()).WithCause(err)
		}
		details, raw := walletTx.Details, walletTx.Decoded

		amount, isDeposit, payee, payees := historyPayment(details)
		destination := "Unknown"
		if payee != "" {
			destination = payee
		} else if len(raw.Vout) > 0 && raw.Vout[0].ScriptPubKey.Address != "" {
			destination = raw.Vout[0].ScriptPubKey.Address
		}

		inputs := make([]*pb.MultisigHistoryInput, 0, len(raw.Vin))
		for _, vin := range raw.Vin {
			inputs = append(inputs, &pb.MultisigHistoryInput{Txid: vin.TxID, Vout: uint32(vin.Vout)})
		}

		var feeSats *int64
		signers := []uint32{}
		if walletTx.Fee != nil {
			fee := btcToSatsInt(-*walletTx.Fee)
			feeSats = &fee
			if signers, err = h.txSigners(ctx, name, walletTx.Hex, loungeGroup); err != nil {
				return nil, connect.NewError(connect.CodeInternal, fmt.Errorf("signers of %s: %w", wtx.Txid, err).Error()).WithCause(err)
			}
		}
		out = append(out, &pb.MultisigHistoryTx{
			Txid:             wtx.Txid,
			FeeSats:          feeSats,
			AmountSats:       btcToSatsInt(amount),
			IsDeposit:        isDeposit,
			Destination:      destination,
			Confirmations:    uint32(maxInt32(wtx.Confirmations, 0)),
			SignerKeyIndices: signers,
			Payees:           payees,
			Status:           restoreStatus(wtx.Confirmations),
			Time:             wtx.Time,
			FinalHex:         walletTx.Hex,
			Inputs:           inputs,
		})
	}

	return &pb.RestoreHistoryResponse{Transactions: out}, nil
}

func (h *MultisigLoungeHandler) CreateSpendPsbt(
	ctx context.Context,
	req *pb.CreateSpendPsbtRequest,
) (*pb.CreateSpendPsbtResponse, error) {
	group := req.GetGroup()
	if group == nil {
		return nil, connect.NewError(connect.CodeInvalidArgument, errMissingGroup.Error()).WithCause(errMissingGroup)
	}
	if len(req.GetDestinations()) == 0 {
		return nil, connect.NewError(connect.CodeInvalidArgument, "at least one destination is required")
	}
	if err := h.requireCoreCaller(); err != nil {
		return nil, connect.NewError(connect.CodeFailedPrecondition, err.Error()).WithCause(err)
	}

	name, err := h.ensureWatchWallet(ctx, group)
	if err != nil {
		return nil, connect.NewError(connect.CodeInternal, err.Error()).WithCause(err)
	}

	// Destinations as {address: btc}, mirroring the Dart walletcreatefundedpsbt
	// call which passes BTC amounts.
	outputs := make(map[string]float64, len(req.GetDestinations()))
	for _, d := range req.GetDestinations() {
		if d.GetAddress() == "" || d.GetSats() <= 0 {
			return nil, connect.NewError(connect.CodeInvalidArgument, "each destination needs an address and a positive sats amount")
		}
		outputs[d.GetAddress()] = float64(d.GetSats()) / 1e8
	}

	rate := req.GetFeeRateSatVb()
	if rate <= 0 {
		if rate, err = h.defaultFeeRate(ctx); err != nil {
			return nil, connect.NewError(connect.CodeInternal, err.Error()).WithCause(err)
		}
	}
	options := map[string]interface{}{
		"includeWatching": true,
		"changePosition":  1,
		"fee_rate":        rate,
	}
	if req.GetSubtractFeeFromOutputs() {
		all := make([]int, len(outputs))
		for i := range all {
			all[i] = i
		}
		options["subtractFeeFromOutputs"] = all
	}

	var res struct {
		PSBT string  `json:"psbt"`
		Fee  float64 `json:"fee"`
	}
	if err := h.fundAroundHeldCoins(ctx, name, req.GetHeldInputs(), func() error {
		// walletcreatefundedpsbt([], outputs, 0, options)
		return h.coreCallWallet(ctx, name, "walletcreatefundedpsbt",
			[]interface{}{[]interface{}{}, outputs, 0, options}, &res)
	}); err != nil {
		return nil, connect.NewError(connect.CodeInternal, fmt.Errorf("walletcreatefundedpsbt: %w", err).Error())
	}
	if res.PSBT == "" {
		return nil, connect.NewError(connect.CodeInternal, "walletcreatefundedpsbt returned an empty psbt")
	}
	if res.PSBT, err = wallet.PsbtV0(res.PSBT); err != nil {
		return nil, connect.NewError(connect.CodeInternal, fmt.Errorf("walletcreatefundedpsbt: %w", err).Error())
	}
	outpoints, err := wallet.PsbtOutpoints(res.PSBT)
	if err != nil {
		return nil, connect.NewError(connect.CodeInternal, fmt.Errorf("read funded psbt: %w", err).Error())
	}
	inputs := make([]*pb.MultisigHistoryInput, 0, len(outpoints))
	for _, op := range outpoints {
		inputs = append(inputs, &pb.MultisigHistoryInput{Txid: op.Hash.String(), Vout: op.Index})
	}

	return &pb.CreateSpendPsbtResponse{
		PsbtBase64: res.PSBT,
		FeeSats:    btcToSatsInt(res.Fee),
		Inputs:     inputs,
	}, nil
}

type coreOutpoint struct {
	Txid string `json:"txid"`
	Vout uint32 `json:"vout"`
}

// fundAroundHeldCoins runs fund while the unspent coins in held are locked, so
// coin selection leaves them out.
func (h *MultisigLoungeHandler) fundAroundHeldCoins(
	ctx context.Context, watchWallet string, held []*pb.MultisigHistoryInput, fund func() error,
) error {
	h.spendMu.Lock()
	defer h.spendMu.Unlock()

	var unspent []coreOutpoint
	if err := h.coreCallWallet(ctx, watchWallet, "listunspent",
		[]interface{}{0, 9999999, []string{}, true}, &unspent); err != nil {
		return fmt.Errorf("listunspent: %w", err)
	}
	var locked []coreOutpoint
	if err := h.coreCallWallet(ctx, watchWallet, "listlockunspent", nil, &locked); err != nil {
		return fmt.Errorf("listlockunspent: %w", err)
	}
	isUnspent := make(map[coreOutpoint]bool, len(unspent))
	for _, u := range unspent {
		isUnspent[u] = true
	}
	isLocked := make(map[coreOutpoint]bool, len(locked))
	for _, l := range locked {
		isLocked[l] = true
	}
	var lock []coreOutpoint
	for _, in := range held {
		op := coreOutpoint{Txid: in.GetTxid(), Vout: in.GetVout()}
		if isUnspent[op] && !isLocked[op] {
			lock = append(lock, op)
			isLocked[op] = true
		}
	}
	if len(lock) == 0 {
		return fund()
	}

	var ok bool
	if err := h.coreCallWallet(ctx, watchWallet, "lockunspent", []interface{}{false, lock}, &ok); err != nil {
		return fmt.Errorf("lock held coins: %w", err)
	}
	fundErr := fund()
	// The unlock runs also when the client cancels the request.
	unlockCtx, cancel := context.WithTimeout(context.WithoutCancel(ctx), 30*time.Second)
	defer cancel()
	if err := h.coreCallWallet(unlockCtx, watchWallet, "lockunspent", []interface{}{true, lock}, &ok); err != nil {
		return errors.Join(fundErr, fmt.Errorf("unlock held coins: %w", err))
	}
	return fundErr
}

// historyPayment reads the payment of one wallet transaction from its rows.
// A spend pays the outputs outside the group. A spend with none pays the group
// itself, so its own send rows are the payment. A tx with no send row is a deposit.
func historyPayment(details []walletTxRow) (amount float64, isDeposit bool, payee string, payees []*pb.MultisigHistoryPayee) {
	owned := map[string]bool{}
	net := 0.0
	for _, r := range details {
		net += r.Amount
		if r.Category == "receive" && r.Address != "" {
			owned[r.Address] = true
		}
	}

	var external, self []walletTxRow
	for _, r := range details {
		// A data output has no address and pays no one.
		if r.Category != "send" || r.Address == "" {
			continue
		}
		if owned[r.Address] {
			self = append(self, r)
		} else {
			external = append(external, r)
		}
	}
	sends := external
	if len(sends) == 0 {
		sends = self
	}
	if len(sends) == 0 {
		for _, r := range details {
			if r.Address != "" {
				payee = r.Address
				break
			}
		}
		return absFloat(net), net > 0, payee, nil
	}
	for _, r := range sends {
		amount -= r.Amount
		if payee == "" {
			payee = r.Address
		}
		payees = append(payees, &pb.MultisigHistoryPayee{Address: r.Address, AmountSats: btcToSatsInt(-r.Amount)})
	}
	return amount, false, payee, payees
}

func btcToSatsInt(btc float64) int64 {
	return int64(math.Round(btc * 1e8))
}

func absFloat(f float64) float64 {
	if f < 0 {
		return -f
	}
	return f
}

func maxInt32(a, b int32) int32 {
	if a > b {
		return a
	}
	return b
}

// restoreStatus maps Core confirmations to a history status. Core gives a
// negative count to a tx that a conflicting tx replaced.
func restoreStatus(confirmations int32) string {
	switch {
	case confirmations < 0:
		return "conflicted"
	case confirmations >= 6:
		return "confirmed"
	}
	return "broadcasted"
}

func dedupeStrings(in []string) []string {
	seen := map[string]bool{}
	out := make([]string, 0, len(in))
	for _, s := range in {
		if seen[s] {
			continue
		}
		seen[s] = true
		out = append(out, s)
	}
	return out
}

// countPsbtSignatures returns the max partial-signature count across inputs, or
// 0 if the PSBT cannot be parsed.
func countPsbtSignatures(psbtBase64 string) int {
	res, err := wallet.ValidateMultisigPsbt(psbtBase64, 0, nil)
	if err != nil {
		return 0
	}
	return res.SignatureCount
}

// walletTxRow is one wallet-relevant output of a transaction.
type walletTxRow struct {
	Address  string  `json:"address"`
	Category string  `json:"category"`
	Amount   float64 `json:"amount"`
}

// walletTxData is one wallet transaction as gettransaction gives it.
type walletTxData struct {
	Fee     *float64              `json:"fee"`
	Details []walletTxRow         `json:"details"`
	Hex     string                `json:"hex"`
	Decoded wallet.RawTransaction `json:"decoded"`
}

// txSigners finds the group keys that signed a spend of the group. The watch
// wallet describes each group input of the tx, so the signatures can be checked.
func (h *MultisigLoungeHandler) txSigners(ctx context.Context, watchWallet, txHex string, group wallet.MultisigLoungeGroup) ([]uint32, error) {
	var unsigned string
	// converttopsbt(hexstring, permitsigdata=true)
	if err := h.coreCall(ctx, "converttopsbt", []interface{}{txHex, true}, &unsigned); err != nil {
		return nil, fmt.Errorf("converttopsbt: %w", err)
	}
	unsigned, err := wallet.PsbtV0(unsigned)
	if err != nil {
		return nil, fmt.Errorf("converttopsbt: %w", err)
	}
	var described struct {
		PSBT string `json:"psbt"`
	}
	// walletprocesspsbt(psbt, sign=false, sighashtype, bip32derivs=true, finalize=false)
	if err := h.coreCallWallet(ctx, watchWallet, "walletprocesspsbt",
		[]interface{}{unsigned, false, "DEFAULT", true, false}, &described); err != nil {
		return nil, fmt.Errorf("walletprocesspsbt: %w", err)
	}
	indices, err := wallet.MultisigTxSigners(txHex, described.PSBT, group)
	if err != nil {
		return nil, err
	}
	out := make([]uint32, len(indices))
	for i, k := range indices {
		out[i] = uint32(k)
	}
	return out, nil
}

// walletTx reads one transaction from the watch wallet. It needs no txindex,
// and it holds every wallet-relevant row, where a listtransactions page can
// cut a transaction in half.
func (h *MultisigLoungeHandler) walletTx(ctx context.Context, wallet, txid string) (walletTxData, error) {
	var res walletTxData
	// gettransaction(txid, include_watchonly=true, verbose=true)
	if err := h.coreCallWallet(ctx, wallet, "gettransaction",
		[]interface{}{txid, true, true}, &res); err != nil {
		return walletTxData{}, fmt.Errorf("gettransaction %s: %w", txid, err)
	}
	return res, nil
}
