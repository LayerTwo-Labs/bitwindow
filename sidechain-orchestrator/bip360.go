package orchestrator

import (
	"context"
	"encoding/hex"
	"errors"
	"fmt"
	"time"

	"connectrpc.com/connect"
	"google.golang.org/protobuf/types/known/wrapperspb"

	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/config"
	commonpb "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/cusf/common/v1"
	enforcerpb "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/cusf/mainchain/v1"
	enforcerrpc "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/cusf/mainchain/v1/mainchainv1connect"
	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/wallet"
)

// bip360Timeout bounds one call to the BIP360+ enforcer.
const bip360Timeout = 5 * time.Second

// P2qhCoin is a post-quantum output the BIP360+ enforcer holds the key to.
type P2qhCoin struct {
	Txid             string
	Vout             uint32
	ValueSats        uint64
	Address          string
	Scheme           string
	Index            *uint32
	PendingSpendTxid string
}

// P2qhStatus is the enforcer's view of the installed root.
type P2qhStatus struct {
	EnforcerRunning  bool
	RootInstalled    bool
	Recovering       bool
	RecoveredOutputs uint32
	PendingSpends    uint32
}

// VaultCoin is a coin in the vault or waiting out a withdrawal.
type VaultCoin struct {
	Txid            string
	Vout            uint32
	ValueSats       uint64
	Address         string
	Unvaulting      bool
	ConfirmedHeight uint32
}

// p2qhRootKey names the wallet and network a root was sent for.
type p2qhRootKey struct {
	walletID string
	network  string
}

func (o *Orchestrator) bip360Client() (enforcerrpc.Bip360ServiceClient, bool) {
	cfg, ok := o.Configs()[bip360pName]
	if !ok || cfg.Port == 0 {
		return nil, false
	}
	return enforcerrpc.NewBip360ServiceClient(o.enforcerHTTP(), cfg.RPCURL(), connect.WithGRPC()), true
}

// bip360pValidator is the BIP360+ enforcer's validator client.
func (o *Orchestrator) bip360pValidator() (enforcerrpc.ValidatorServiceClient, error) {
	cfg, ok := o.Configs()[bip360pName]
	if !ok || cfg.Port == 0 {
		return nil, errors.New("bip360p enforcer not configured")
	}
	return enforcerrpc.NewValidatorServiceClient(o.enforcerHTTP(), cfg.RPCURL(), connect.WithGRPC()), nil
}

// bip360pDefaultEnabled reports whether the BIP360+ enforcer runs on a
// network with no preference set: the networks where its rules are active.
func bip360pDefaultEnabled(network string) bool {
	return network == string(config.NetworkSignet) || network == string(config.NetworkRegtest)
}

// Bip360pEnabled reports whether the BIP360+ enforcer runs with the L1 stack.
func (o *Orchestrator) Bip360pEnabled() bool {
	if o.Settings != nil {
		if v := o.Settings.Bip360pEnabled(); v != nil {
			return *v
		}
	}
	return bip360pDefaultEnabled(o.CurrentNetwork())
}

// Bip360pAvailable reports whether this install can run the BIP360+
// enforcer: it is configured and a local node runs.
func (o *Orchestrator) Bip360pAvailable() bool {
	_, ok := o.Configs()[bip360pName]
	return ok && o.NodeMode() != NodeModeLight
}

// SetBip360pEnabled persists the preference and starts or stops the enforcer
// to match, when the L1 stack runs.
func (o *Orchestrator) SetBip360pEnabled(ctx context.Context, enabled bool) error {
	if o.Settings == nil {
		return errors.New("orchestrator settings not initialised")
	}
	if err := o.Settings.SetBip360pEnabled(enabled); err != nil {
		return err
	}
	if !enabled {
		if o.process.IsRunning(bip360pName) {
			return o.Stop(ctx, bip360pName, false)
		}
		return nil
	}
	if o.Bip360pAvailable() && o.process.IsRunning("bitcoind") {
		o.startBip360p(context.Background())
	}
	return nil
}

// startBip360p boots the BIP360+ enforcer next to the running L1 stack and
// logs the outcome. Quiet when it is disabled or unavailable.
func (o *Orchestrator) startBip360p(ctx context.Context) {
	if !o.Bip360pEnabled() || !o.Bip360pAvailable() {
		return
	}
	cfg := o.Configs()[bip360pName]
	opts := o.startOptsFor(StartOpts{})
	o.prepareBip360pArgs(cfg, &opts)
	ch := make(chan StartupProgress, 100)
	go func() {
		for p := range ch {
			if p.Error != nil {
				o.log.Error().Err(p.Error).Msg("bip360p enforcer boot failed")
			}
		}
	}()
	o.startTargetOnly(ctx, cfg, opts, ch, o.prefetchBinary(ctx, cfg, false))
	close(ch)
}

// bip360Reachable reports whether the BIP360+ enforcer answers RPC.
func (o *Orchestrator) bip360Reachable() bool {
	o.monitorsMu.Lock()
	mon, ok := o.monitors[bip360pName]
	o.monitorsMu.Unlock()
	return ok && mon.Connected()
}

// ResetP2qhRootCache forgets which wallet the root was sent for, so the next
// EnsureP2qhRoot sends it again (network or wallet change).
func (o *Orchestrator) ResetP2qhRootCache() {
	o.p2qhRootMu.Lock()
	o.p2qhRootSent = nil
	o.p2qhRootMu.Unlock()
}

// EnsureP2qhRoot derives the P2QH root from the seed of the wallet the
// sidechains load and installs it in the BIP360+ enforcer, once per wallet
// and network. Quiet when the enforcer is not running or no wallet holds a
// seed.
func (o *Orchestrator) EnsureP2qhRoot(ctx context.Context) {
	if o.WalletSvc == nil || !o.bip360Reachable() {
		return
	}
	client, ok := o.bip360Client()
	if !ok {
		return
	}
	root, walletID, err := o.WalletSvc.P2qhRoot(o.NetParams.Resolve())
	if err != nil {
		o.log.Debug().Err(err).Msg("no P2QH root to install")
		return
	}
	key := p2qhRootKey{walletID: walletID, network: o.CurrentNetwork()}

	o.p2qhRootMu.Lock()
	defer o.p2qhRootMu.Unlock()
	if o.p2qhRootSent != nil && *o.p2qhRootSent == key {
		return
	}
	ctx, cancel := context.WithTimeout(ctx, 60*time.Second)
	defer cancel()
	res, err := client.SetP2QhRoot(ctx, connect.NewRequest(&enforcerpb.SetP2QhRootRequest{
		RootSecret: &commonpb.Hex{Hex: wrapperspb.String(hex.EncodeToString(root[:]))},
	}))
	if err != nil {
		o.log.Warn().Err(err).Msg("could not install the P2QH root in the bip360p enforcer")
		return
	}
	o.p2qhRootSent = &key
	o.log.Info().Str("wallet", walletID).Uint32("recovered_outputs", res.Msg.RecoveredOutputs).
		Msg("P2QH root set")
	go o.restoreVault(context.Background(), client, walletID)
}

// restoreVault configures the wallet's vault in an enforcer that has none:
// from the wallet file when it records one, else by probing the default
// Key #2 with each menu delay and taking the first that already holds coins.
func (o *Orchestrator) restoreVault(ctx context.Context, client enforcerrpc.Bip360ServiceClient, walletID string) {
	ctx, cancel := context.WithTimeout(ctx, 5*time.Minute)
	defer cancel()
	info, err := client.GetVaultInfo(ctx, connect.NewRequest(&enforcerpb.GetVaultInfoRequest{}))
	if err != nil {
		o.log.Warn().Err(err).Msg("vault restore: could not read the enforcer's vault")
		return
	}
	if info.Msg.Config != nil {
		return
	}
	configure := func(key string, delay uint32, probe bool) (*enforcerpb.ConfigureVaultResponse, error) {
		res, err := client.ConfigureVault(ctx, connect.NewRequest(&enforcerpb.ConfigureVaultRequest{
			RecoveryKey:      key,
			SpendDelayBlocks: delay,
			Probe:            probe,
		}))
		if err != nil {
			return nil, err
		}
		return res.Msg, nil
	}
	if cfg := o.WalletSvc.VaultConfig(walletID); cfg != nil {
		if _, err := configure(cfg.RecoveryKey, cfg.SpendDelayBlocks, false); err != nil {
			o.log.Warn().Err(err).Msg("vault restore: could not configure the recorded vault")
		}
		return
	}
	addr, _, err := o.WalletSvc.VaultDefaults(o.NetParams.Resolve())
	if err != nil {
		o.log.Debug().Err(err).Msg("vault restore: no default recovery address")
		return
	}
	for _, delay := range wallet.VaultDelayMenu {
		res, err := configure(addr, delay, true)
		if err != nil {
			o.log.Warn().Err(err).Uint32("delay", delay).Msg("vault restore: probe failed")
			return
		}
		if res.DiscoveredOutputs == 0 {
			continue
		}
		if _, err := configure(addr, delay, false); err != nil {
			o.log.Warn().Err(err).Msg("vault restore: could not configure the discovered vault")
			return
		}
		if err := o.WalletSvc.SetVaultConfig(walletID, wallet.VaultConfig{RecoveryKey: addr, SpendDelayBlocks: delay}); err != nil {
			o.log.Warn().Err(err).Msg("vault restore: could not record the vault")
		}
		o.log.Info().Uint32("delay", delay).Uint32("outputs", res.DiscoveredOutputs).Msg("vault restored")
		return
	}
}

// P2qhStatus reports the enforcer's view of the installed root. Only
// EnforcerRunning is set when the enforcer is not running.
func (o *Orchestrator) P2qhStatus(ctx context.Context) (P2qhStatus, error) {
	if !o.bip360Reachable() {
		return P2qhStatus{}, nil
	}
	client, ok := o.bip360Client()
	if !ok {
		return P2qhStatus{}, nil
	}
	ctx, cancel := context.WithTimeout(ctx, bip360Timeout)
	defer cancel()
	res, err := client.GetP2QhStatus(ctx, connect.NewRequest(&enforcerpb.GetP2QhStatusRequest{}))
	if err != nil {
		return P2qhStatus{EnforcerRunning: true}, fmt.Errorf("get P2QH status: %w", err)
	}
	return P2qhStatus{
		EnforcerRunning:  true,
		RootInstalled:    res.Msg.RootInstalled,
		Recovering:       res.Msg.Recovering,
		RecoveredOutputs: res.Msg.RecoveredOutputs,
		PendingSpends:    res.Msg.PendingSpends,
	}, nil
}

// ListMineP2qh lists the P2QH coins the enforcer holds keys to. Empty when
// the enforcer is not running.
func (o *Orchestrator) ListMineP2qh(ctx context.Context) ([]P2qhCoin, error) {
	if !o.bip360Reachable() {
		return nil, nil
	}
	client, ok := o.bip360Client()
	if !ok {
		return nil, nil
	}
	ctx, cancel := context.WithTimeout(ctx, bip360Timeout)
	defer cancel()
	res, err := client.ListP2QhOutputs(ctx, connect.NewRequest(&enforcerpb.ListP2QhOutputsRequest{}))
	if err != nil {
		return nil, fmt.Errorf("list P2QH outputs: %w", err)
	}
	var coins []P2qhCoin
	for _, out := range res.Msg.Outputs {
		if !out.IsMine {
			continue
		}
		coin := P2qhCoin{
			Txid:             out.GetTxid().GetHex().GetValue(),
			Vout:             out.Vout,
			ValueSats:        out.ValueSats,
			Address:          out.Address,
			Scheme:           p2qhSchemeLabel(out.Scheme),
			PendingSpendTxid: out.GetPendingSpendTxid().GetHex().GetValue(),
		}
		if out.Index != nil {
			v := out.Index.Value
			coin.Index = &v
		}
		coins = append(coins, coin)
	}
	return coins, nil
}

// VaultCoins lists the enforcer's vaulted and unvaulting outputs. Empty when
// the enforcer is not running.
func (o *Orchestrator) VaultCoins(ctx context.Context) ([]VaultCoin, error) {
	if !o.bip360Reachable() {
		return nil, nil
	}
	client, ok := o.bip360Client()
	if !ok {
		return nil, nil
	}
	ctx, cancel := context.WithTimeout(ctx, bip360Timeout)
	defer cancel()
	res, err := client.GetVaultInfo(ctx, connect.NewRequest(&enforcerpb.GetVaultInfoRequest{}))
	if err != nil {
		return nil, fmt.Errorf("get vault info: %w", err)
	}
	address := res.Msg.GetConfig().GetVaultAddress()
	var coins []VaultCoin
	for _, out := range res.Msg.Outputs {
		coins = append(coins, VaultCoin{
			Txid:            out.GetTxid().GetHex().GetValue(),
			Vout:            out.Vout,
			ValueSats:       out.ValueSats,
			Address:         address,
			Unvaulting:      out.State != enforcerpb.VaultOutput_STATE_VAULTED,
			ConfirmedHeight: out.ConfirmedHeight,
		})
	}
	return coins, nil
}

func p2qhSchemeLabel(scheme enforcerpb.P2QhScheme) string {
	switch scheme {
	case enforcerpb.P2QhScheme_P2QH_SCHEME_SCHNORR:
		return "Schnorr"
	case enforcerpb.P2QhScheme_P2QH_SCHEME_MLDSA:
		return "ML-DSA-44"
	case enforcerpb.P2QhScheme_P2QH_SCHEME_SLH:
		return "SLH-DSA"
	case enforcerpb.P2QhScheme_P2QH_SCHEME_HYBRID_EC_SLH:
		return "Hybrid EC+SLH"
	default:
		return "P2QH"
	}
}
