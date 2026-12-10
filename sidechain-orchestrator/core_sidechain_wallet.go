package orchestrator

import (
	"context"
	"errors"
	"fmt"
	"path/filepath"
	"strings"

	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/config"
	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/sidechain"
	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/sidechain/nodes"
	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/wallet"
)

// coreSidechainWallet is the Core wallet a run of a Core derived sidechain
// serves, and the BitWindow wallet it belongs to.
type coreSidechainWallet struct {
	walletID string
	name     string
	run      *ManagedProcess
}

func isCoreSidechain(cfg BinaryConfig) bool {
	return cfg.IsBitcoinCore && cfg.ChainLayer == 2 && cfg.Slot > 0
}

// coreSidechainWalletName is the Core wallet of walletID on a Core derived
// sidechain. The starter wallet keeps the wallet of the time before each
// wallet had its own.
func coreSidechainWalletName(walletID, starterID string) string {
	if walletID == starterID {
		return sidechain.CoreWalletName
	}
	return ownCoreSidechainWalletName(walletID)
}

func ownCoreSidechainWalletName(walletID string) string {
	return sidechain.CoreWalletName + "-" + walletID
}

func isSidechainCoreWalletName(name string) bool {
	return name == sidechain.CoreWalletName || strings.HasPrefix(name, sidechain.CoreWalletName+"-")
}

// CoreSidechainWallet names the Core wallet that the wallet RPCs of a Core
// derived sidechain go to. Empty for another chain, or when no wallet holds a
// seed.
func (o *Orchestrator) CoreSidechainWallet(cfg BinaryConfig) string {
	if !isCoreSidechain(cfg) || o.WalletSvc == nil {
		return ""
	}
	walletID := o.WalletSvc.SidechainWalletID()
	if walletID == "" {
		return ""
	}
	if loaded, ok := o.loadedCoreSidechainWallet(cfg); ok && loaded.walletID == walletID {
		return loaded.name
	}
	return coreSidechainWalletName(walletID, o.WalletSvc.StarterWalletID())
}

// SidechainNode returns the RPC client of a sidechain on network.
func (o *Orchestrator) SidechainNode(cfg BinaryConfig, network config.Network) (sidechain.Node, error) {
	return nodes.New(cfg.Name, cfg.RPCHost(), cfg.Port, cfg.IsBitcoinCore, network, o.CoreSidechainWallet(cfg))
}

// loadedCoreSidechainWallet is the Core wallet the current run of cfg serves.
// ok is false before the run loads one.
func (o *Orchestrator) loadedCoreSidechainWallet(cfg BinaryConfig) (coreSidechainWallet, bool) {
	value, ok := o.coreSidechainWallets.Load(cfg.Name)
	if !ok {
		return coreSidechainWallet{}, false
	}
	loaded := value.(coreSidechainWallet)
	run := o.process.Get(cfg.Name)
	return loaded, run != nil && run == loaded.run
}

// ensureCoreSidechainWallet loads, in a Core derived sidechain, the wallet
// the slot starter of the sidechain wallet describes, and unloads the wallets
// of the other BitWindow wallets. The node must answer RPC. Core creates no
// wallet on its own, so without this every wallet call answers "no wallet is
// loaded".
func (o *Orchestrator) ensureCoreSidechainWallet(ctx context.Context, cfg BinaryConfig) error {
	if !isCoreSidechain(cfg) || o.WalletSvc == nil {
		return nil
	}
	o.coreWalletMu.Lock()
	defer o.coreWalletMu.Unlock()

	walletID := o.WalletSvc.SidechainWalletID()
	if walletID == "" {
		return errors.New("no wallet holds a seed to derive the sidechain starter from")
	}
	mnemonic, err := o.WalletSvc.GetOrDeriveSidechainStarterFor(walletID, cfg.Slot, cfg.DisplayName)
	if err != nil {
		return fmt.Errorf("sidechain starter: %w", err)
	}
	dirs, ok := config.DirConfigByName(cfg.Name)
	if !ok {
		return fmt.Errorf("no directory config for %s", cfg.Name)
	}
	cookiePath := filepath.Join(dirs.DatadirNetwork(config.Network(o.CurrentNetwork()), ""), ".cookie")
	user, password, err := config.ReadCookieFile(cookiePath)
	if err != nil {
		return err
	}
	rpc := wallet.NewCoreRPCClient(wallet.StaticCoreEndpoint(cfg.RPCHost(), cfg.Port, user, password))
	netParams := o.NetParams.Resolve()

	name := coreSidechainWalletName(walletID, o.WalletSvc.StarterWalletID())
	err = wallet.EnsureCoreWalletFromMnemonic(ctx, rpc, o.log, name, mnemonic, netParams)
	// A deleted starter wallet made it, so the new starter wallet gets its own.
	if errors.Is(err, wallet.ErrCoreWalletOtherSeed) && name == sidechain.CoreWalletName {
		if err := rpc.UnloadWallet(ctx, name); err != nil {
			return fmt.Errorf("unload the core wallet %s of another seed: %w", name, err)
		}
		name = ownCoreSidechainWalletName(walletID)
		err = wallet.EnsureCoreWalletFromMnemonic(ctx, rpc, o.log, name, mnemonic, netParams)
	}
	if err != nil {
		return err
	}
	o.coreSidechainWallets.Store(cfg.Name, coreSidechainWallet{walletID: walletID, name: name, run: o.process.Get(cfg.Name)})

	loaded, err := rpc.ListWallets(ctx)
	if err != nil {
		return fmt.Errorf("list wallets: %w", err)
	}
	for _, other := range loaded {
		if other == name || !isSidechainCoreWalletName(other) {
			continue
		}
		if err := rpc.UnloadWallet(ctx, other); err != nil {
			return fmt.Errorf("unload the core wallet %s: %w", other, err)
		}
	}
	return nil
}

// reloadCoreSidechainWallets loads the wallet of walletID in each running Core
// derived sidechain that serves another. A node that does not answer yet gets
// it from its boot.
func (o *Orchestrator) reloadCoreSidechainWallets(ctx context.Context, walletID string) error {
	var errs []error
	for _, cfg := range o.Configs() {
		if !isCoreSidechain(cfg) || !o.process.IsRunning(cfg.Name) {
			continue
		}
		if loaded, ok := o.loadedCoreSidechainWallet(cfg); ok && loaded.walletID == walletID {
			continue
		}
		if mon := o.monitor(cfg.Name); mon == nil || !mon.Connected() {
			continue
		}
		if err := o.ensureCoreSidechainWallet(ctx, cfg); err != nil {
			errs = append(errs, fmt.Errorf("load the %s wallet: %w", cfg.Name, err))
		}
	}
	return errors.Join(errs...)
}

// loadCoreSidechainWalletWhenUp loads the sidechain wallet in a restarted Core
// derived sidechain once it answers. A wallet change while it was down found
// no node to load the wallet in.
func (o *Orchestrator) loadCoreSidechainWalletWhenUp(cfg BinaryConfig, mon *ConnectionMonitor) {
	run := o.process.Get(cfg.Name)
	go func() {
		ctx := context.Background()
		if err := o.waitForConnectedOrExit(ctx, mon, run); err != nil {
			o.log.Error().Err(err).Str("binary", cfg.Name).Msg("restarted sidechain did not answer, so its wallet did not load")
			return
		}
		if err := o.ensureCoreSidechainWallet(ctx, cfg); err != nil {
			o.log.Error().Err(err).Str("binary", cfg.Name).Msg("could not load the wallet of a restarted sidechain")
		}
	}()
}
