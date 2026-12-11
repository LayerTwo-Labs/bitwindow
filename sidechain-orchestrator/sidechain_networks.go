package orchestrator

import (
	"context"
	"fmt"
	"os"
	"os/exec"
	"slices"
	"strings"
	"sync"
	"time"

	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/config"
)

const cliHelpTimeout = 5 * time.Second

// parseCliNetworks reads the values that the --network option of a clap
// command accepts from its --help text. ok is false when the text has no
// --network option, or the option lists no possible values.
func parseCliNetworks(help string) (networks []string, ok bool) {
	lines := strings.Split(help, "\n")
	start := slices.IndexFunc(lines, func(line string) bool {
		return isCliOptionLine(line) && slices.Contains(strings.Fields(line), config.CliNetworkFlag)
	})
	if start < 0 {
		return nil, false
	}
	block := []string{lines[start]}
	for _, line := range lines[start+1:] {
		if isCliOptionLine(line) {
			break
		}
		block = append(block, line)
	}

	const inline = "[possible values:"
	text := strings.Join(block, " ")
	if from := strings.Index(text, inline); from >= 0 {
		rest := text[from+len(inline):]
		end := strings.Index(rest, "]")
		if end < 0 {
			return nil, false
		}
		for value := range strings.SplitSeq(rest[:end], ",") {
			if value = strings.TrimSpace(value); value != "" {
				networks = append(networks, value)
			}
		}
		return networks, len(networks) > 0
	}

	// The long form lists one value per line: "- signet" or "- signet: text".
	listed := false
	for _, line := range block {
		trimmed := strings.TrimSpace(line)
		if strings.HasPrefix(trimmed, "Possible values:") {
			listed = true
			continue
		}
		if value, found := strings.CutPrefix(trimmed, "- "); listed && found {
			name, _, _ := strings.Cut(value, ":")
			networks = append(networks, strings.TrimSpace(name))
		}
	}
	return networks, len(networks) > 0
}

// isCliOptionLine reports whether a help line starts an option, such as
// "--network <NETWORK>" or "-p, --port <PORT>". A "- value" list item is not one.
func isCliOptionLine(line string) bool {
	trimmed := strings.TrimSpace(line)
	return strings.HasPrefix(trimmed, "--") || (len(trimmed) > 1 && trimmed[0] == '-' && trimmed[1] != ' ')
}

// cliNetworkFlagValue gives the value of the --network flag in args, or "".
func cliNetworkFlagValue(args []string) string {
	for i, arg := range args {
		name, value, found := strings.Cut(arg, "=")
		if name != config.CliNetworkFlag {
			continue
		}
		if found {
			return value
		}
		if i+1 < len(args) {
			return args[i+1]
		}
	}
	return ""
}

// unsupportedNetworkReason gives why a build cannot run on wanted, or "" when
// it can or when the build does not list its networks.
func unsupportedNetworkReason(displayName, networkLabel, wanted string, networks []string, known bool) string {
	if wanted == "" || !known || slices.Contains(networks, wanted) {
		return ""
	}
	return fmt.Sprintf("%s has no build for %s yet.", displayName, networkLabel)
}

// cliNetworkCache holds the --network values of each binary, keyed by path and
// kept while the file keeps its size and modification time.
type cliNetworkCache struct {
	mu      sync.Mutex
	entries map[string]cliNetworkEntry
	// help runs a binary with --help. Tests replace it.
	help func(ctx context.Context, path string) (string, error)
}

type cliNetworkEntry struct {
	size     int64
	modTime  time.Time
	networks []string
	known    bool
}

func runCliHelp(ctx context.Context, path string) (string, error) {
	ctx, cancel := context.WithTimeout(ctx, cliHelpTimeout)
	defer cancel()
	out, err := exec.CommandContext(ctx, path, "--help").CombinedOutput()
	if err != nil {
		return "", fmt.Errorf("%s --help: %w", path, err)
	}
	return string(out), nil
}

// Networks gives the --network values that the binary at path accepts.
// known is false when the binary does not list them, or cannot run --help.
func (c *cliNetworkCache) Networks(ctx context.Context, path string) (networks []string, known bool, err error) {
	info, err := os.Stat(path)
	if err != nil {
		return nil, false, fmt.Errorf("read networks of %s: %w", path, err)
	}
	if !info.Mode().IsRegular() {
		return nil, false, nil
	}

	c.mu.Lock()
	entry, ok := c.entries[path]
	help := c.help
	c.mu.Unlock()
	if ok && entry.size == info.Size() && entry.modTime.Equal(info.ModTime()) {
		return entry.networks, entry.known, nil
	}
	if help == nil {
		help = runCliHelp
	}

	// A build that cannot answer --help lists no networks. Its start then
	// reports its own error.
	if text, err := help(ctx, path); err == nil {
		networks, known = parseCliNetworks(text)
	}

	c.mu.Lock()
	if c.entries == nil {
		c.entries = make(map[string]cliNetworkEntry)
	}
	c.entries[path] = cliNetworkEntry{size: info.Size(), modTime: info.ModTime(), networks: networks, known: known}
	c.mu.Unlock()
	return networks, known, nil
}

// networkLabel names the network the node runs, for a message to the user.
func (o *Orchestrator) networkLabel() string {
	id := o.CurrentNetwork()
	if id == string(config.NetworkECash) {
		id = config.ECashNetworkID()
	}
	if n, ok := o.Catalog.ByID(id); ok && n.DisplayName != "" {
		return n.DisplayName
	}
	return id
}

// sidechainUnavailable gives why the build at binPath cannot run on the
// network the node runs, or "" when it can.
func (o *Orchestrator) sidechainUnavailable(ctx context.Context, cfg BinaryConfig, binPath, wanted string) (string, error) {
	if cfg.ChainLayer != 2 || wanted == "" {
		return "", nil
	}
	networks, known, err := o.cliNetworks.Networks(ctx, binPath)
	if err != nil {
		return "", err
	}
	return unsupportedNetworkReason(cfg.DisplayName, o.networkLabel(), wanted, networks, known), nil
}

// wantedSidechainNetwork is the --network value a sidechain gets on the
// network the node runs.
func (o *Orchestrator) wantedSidechainNetwork() string {
	return config.CusfNetworkName(config.Network(o.CurrentNetwork()), config.ECashNetworkID())
}

// errSidechainNoBuild marks a start that stopped because the build has no
// network for the mainchain the node runs.
type errSidechainNoBuild struct{ reason string }

func (e errSidechainNoBuild) Error() string { return e.reason }

// checkSidechainBuild stops a launch of a build that refuses the --network
// value in args.
func (o *Orchestrator) checkSidechainBuild(ctx context.Context, cfg BinaryConfig, args []string, forceBackend bool) error {
	binPath, _ := o.process.resolvePaths(cfg, forceBackend)
	// Only the daemon build gets the probe: --help can open the window of an app build.
	if daemonPath, _ := o.process.resolvePaths(cfg, true); binPath != daemonPath {
		return nil
	}
	reason, err := o.sidechainUnavailable(ctx, cfg, binPath, cliNetworkFlagValue(args))
	if err != nil {
		return err
	}
	if reason != "" {
		return errSidechainNoBuild{reason: reason}
	}
	return nil
}
