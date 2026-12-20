package orchestrator

import (
	"context"
	"errors"
	"fmt"
	"maps"
	"os"
	"path/filepath"
	"slices"
	"strings"

	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/config"
	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/sidechain"
	"github.com/samber/lo"
)

// NodeMode is how much of Bitcoin this install runs.
type NodeMode string

const (
	// NodeModeUnset means the user never picked. The frontend must ask before
	// it boots anything.
	NodeModeUnset NodeMode = ""
	// NodeModeFull runs Bitcoin Core and the enforcer on this machine.
	NodeModeFull NodeMode = "full"
	// NodeModeLight uses remote Bitcoin services and local sidechain daemons.
	NodeModeLight NodeMode = "light"
)

const nodeModeFileName = "node_mode"

// ParseNodeMode reads a stored value. Anything unknown reads as unset, so a
// damaged file makes the app ask again rather than boot the wrong stack.
func ParseNodeMode(s string) NodeMode {
	switch NodeMode(strings.ToLower(strings.TrimSpace(s))) {
	case NodeModeFull:
		return NodeModeFull
	case NodeModeLight:
		return NodeModeLight
	default:
		return NodeModeUnset
	}
}

func nodeModePath(bitwindowDir string) string {
	return filepath.Join(bitwindowDir, nodeModeFileName)
}

// parseNodeModes reads the stored mode of each network. A file from before
// modes per network holds one word, which is the mode of every network.
func parseNodeModes(body string) map[config.Network]NodeMode {
	modes := make(map[config.Network]NodeMode)
	body = strings.TrimSpace(body)
	if !strings.Contains(body, "=") {
		if mode := ParseNodeMode(body); mode != NodeModeUnset {
			for _, network := range config.AllNetworks() {
				modes[network] = mode
			}
		}
		return modes
	}
	for _, line := range strings.Split(body, "\n") {
		network, value, ok := strings.Cut(line, "=")
		if !ok {
			continue
		}
		if mode := ParseNodeMode(value); mode != NodeModeUnset {
			modes[config.Network(strings.TrimSpace(network))] = mode
		}
	}
	return modes
}

func readNodeModes(bitwindowDir string) (map[config.Network]NodeMode, error) {
	body, err := os.ReadFile(nodeModePath(bitwindowDir))
	if errors.Is(err, os.ErrNotExist) {
		return map[config.Network]NodeMode{}, nil
	}
	if err != nil {
		return nil, fmt.Errorf("read node mode: %w", err)
	}
	return parseNodeModes(string(body)), nil
}

// ReadNodeMode returns the mode the user picked for network, or NodeModeUnset.
func ReadNodeMode(bitwindowDir string, network config.Network) NodeMode {
	modes, err := readNodeModes(bitwindowDir)
	if err != nil {
		return NodeModeUnset
	}
	return modes[network]
}

// WriteNodeMode records the user's choice for network. The other networks keep theirs.
func WriteNodeMode(bitwindowDir string, network config.Network, mode NodeMode) error {
	if mode != NodeModeFull && mode != NodeModeLight {
		return fmt.Errorf("node mode %q is neither full nor light", mode)
	}
	modes, err := readNodeModes(bitwindowDir)
	if err != nil {
		return err
	}
	modes[network] = mode
	lines := make([]string, 0, len(modes))
	for _, n := range slices.Sorted(maps.Keys(modes)) {
		lines = append(lines, fmt.Sprintf("%s=%s", n, modes[n]))
	}
	if err := os.MkdirAll(bitwindowDir, 0o755); err != nil {
		return fmt.Errorf("create %s: %w", bitwindowDir, err)
	}
	if err := os.WriteFile(nodeModePath(bitwindowDir), []byte(strings.Join(lines, "\n")+"\n"), 0o644); err != nil {
		return fmt.Errorf("write node mode: %w", err)
	}
	return nil
}

// nodeModeOf returns the mode network runs. A network with no pick yet takes
// the pick of the network the node runs now.
func (o *Orchestrator) nodeModeOf(network config.Network) NodeMode {
	modes, err := readNodeModes(o.BitwindowDir)
	if err != nil {
		return NodeModeForNetwork(NodeModeUnset, network)
	}
	mode, ok := modes[network]
	if !ok {
		mode = modes[config.Network(o.CurrentNetwork())]
	}
	return NodeModeForNetwork(mode, network)
}

// carryNodeModeTo gives network the pick of the current network when it has none,
// so a swap boots the mode its plan read.
func (o *Orchestrator) carryNodeModeTo(network config.Network) error {
	modes, err := readNodeModes(o.BitwindowDir)
	if err != nil {
		return err
	}
	if _, ok := modes[network]; ok {
		return nil
	}
	mode, ok := modes[config.Network(o.CurrentNetwork())]
	if !ok {
		return nil
	}
	return WriteNodeMode(o.BitwindowDir, network, mode)
}

// NodeModeForNetwork resolves the mode a network can actually run. A network
// with no remote chain server — regtest and testnet — runs full mode whatever
// the file says, so the stored mode never applies there and the user is never
// asked.
func NodeModeForNetwork(mode NodeMode, network config.Network) NodeMode {
	if !config.SupportsLightMode(network) {
		return NodeModeFull
	}
	return mode
}

// fullModeBuildErr returns why a platform has no enforcer build for full mode,
// or nil when it has one.
func fullModeBuildErr(platform string) error {
	enforcer, ok := lo.Find(AllDefaults(), func(c BinaryConfig) bool { return c.Name == "enforcer" })
	if !ok {
		return nil
	}
	_, err := enforcer.fileFor(platform)
	return err
}

// NodeMode is the mode this install runs, already narrowed to what the current
// network can serve.
func (o *Orchestrator) NodeMode() NodeMode {
	network := config.Network(o.CurrentNetwork())
	return NodeModeForNetwork(ReadNodeMode(o.BitwindowDir, network), network)
}

// SetNodeMode changes the Bitcoin services and restarts active sidechain daemons.
func (o *Orchestrator) SetNodeMode(ctx context.Context, mode NodeMode) error {
	if mode != NodeModeFull && mode != NodeModeLight {
		return fmt.Errorf("select full or light mode")
	}
	if mode == NodeModeFull {
		if err := fullModeBuildErr(currentPlatform()); err != nil {
			return fmt.Errorf("full mode: %w", err)
		}
	}
	o.swapNetworkMu.Lock()
	defer o.swapNetworkMu.Unlock()
	if o.NodeMode() == mode {
		return WriteNodeMode(o.BitwindowDir, config.Network(o.CurrentNetwork()), mode)
	}
	if mode == NodeModeLight && !config.SupportsLightMode(config.Network(o.CurrentNetwork())) {
		return fmt.Errorf("%s does not support light mode", o.CurrentNetwork())
	}
	for _, cfg := range o.Configs() {
		if cfg.ChainLayer != 2 && (mode != NodeModeLight || (cfg.Name != "enforcer" && cfg.Name != "bitcoind")) {
			continue
		}
		if o.process.IsAdopted(cfg.Name) && !o.mayStopAdopted(cfg.Name) {
			return fmt.Errorf("stop %s in its own launcher before you change node mode", cfg.Name)
		}
	}

	sidechains := make(map[string]StartOpts)
	for _, cfg := range o.Configs() {
		if cfg.ChainLayer != 2 || !o.process.IsRunning(cfg.Name) {
			continue
		}
		if mode == NodeModeLight {
			spec, known := config.SidechainSpecByName(cfg.Name)
			if cfg.IsBitcoinCore || !known || spec.EnforcerArg == "" {
				return fmt.Errorf("stop %s before you select light mode; it uses local Bitcoin services", cfg.Name)
			}
			if o.RemoteEnforcerURL(config.Network(o.CurrentNetwork())) == "" {
				return fmt.Errorf("%s has no remote enforcer endpoint", o.CurrentNetwork())
			}
		}
		opts := StartOpts{ForceBackend: true}
		if proc := o.process.Get(cfg.Name); proc != nil && proc.Cmd != nil {
			opts.TargetArgs = append([]string(nil), proc.Cmd.Args[1:]...)
			opts.TargetEnv = make(map[string]string)
			for _, entry := range proc.Cmd.Env {
				if key, value, ok := strings.Cut(entry, "="); ok {
					opts.TargetEnv[key] = value
				}
			}
		}
		args, err := o.dropModeArgs(cfg, opts.TargetArgs)
		if err != nil {
			return err
		}
		opts.TargetArgs = args
		sidechains[cfg.Name] = opts
	}
	if mode == NodeModeFull && len(sidechains) > 0 {
		network := config.Network(o.CurrentNetwork())
		if o.BitcoinConf == nil || !o.BitcoinConf.HasDatadirForNetwork(network) {
			return fmt.Errorf("select a Bitcoin data directory for %s before full mode", network)
		}
	}
	for name := range sidechains {
		if err := o.stopForNetworkSwap(ctx, name, StopOptions{ForceBackend: true}); err != nil {
			return err
		}
	}
	if mode == NodeModeLight {
		for _, name := range []string{"enforcer", "bitcoind"} {
			if o.process.IsRunning(name) {
				if err := o.stopForNetworkSwap(ctx, name); err != nil {
					return err
				}
			}
		}
	}
	if err := o.closeRemoteEnforcer(); err != nil {
		return err
	}
	if err := WriteNodeMode(o.BitwindowDir, config.Network(o.CurrentNetwork()), mode); err != nil {
		return err
	}
	o.syncConnMu.Lock()
	o.enforcerSync = nil
	o.syncConnMu.Unlock()
	if err := o.ConnectRemoteEnforcer(context.Background()); err != nil {
		return err
	}
	for name, opts := range sidechains {
		ch, err := o.StartWithL1(context.Background(), name, opts)
		if err != nil {
			return fmt.Errorf("restart %s: %w", name, err)
		}
		go func() {
			for progress := range ch {
				if progress.Error != nil {
					o.log.Error().Err(progress.Error).Str("binary", name).Msg("sidechain restart failed after the mode change")
					return
				}
			}
		}()
	}
	return nil
}

// dropModeArgs removes the flags a start builds again for the node mode it
// runs in, from the command line of a running daemon.
func (o *Orchestrator) dropModeArgs(cfg BinaryConfig, args []string) ([]string, error) {
	flags := []string{"--mainchain-grpc-url", "--mainchain-grpc-host", "--mainchain-grpc-port", "--mnemonic-seed-phrase-path"}
	node, err := o.SidechainNode(cfg, config.Network(o.CurrentNetwork()))
	if err != nil {
		return nil, err
	}
	if byMode, ok := node.(sidechain.ModeArgsNode); ok {
		flags = append(flags, byMode.ModeArgs()...)
	}
	for _, flag := range flags {
		args = replaceCLIFlag(args, flag, "")
	}
	return args, nil
}
