package orchestrator

import (
	"fmt"
	"maps"
	"os"

	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/config"
)

// BitNamesII starts the redesigned BitNames in place of BitNames, on regtest only.
// It keeps the slot, ports and process name of BitNames, and has its own datadir.
const BitNamesII = "bitnames-ii"

// selectBitNamesII makes "bitnames" run the local BitNames II build until the user stops it.
func (o *Orchestrator) selectBitNamesII() error {
	if network := config.Network(o.CurrentNetwork()); network != config.NetworkRegtest {
		return fmt.Errorf("BitNames II runs only on regtest, not on %s", network)
	}
	env := BinaryOverrideEnv(BitNamesII)
	path := os.Getenv(env)
	if path == "" {
		return fmt.Errorf("set %s to a BitNames II build, then restart BitWindow", env)
	}
	if _, err := os.Stat(path); err != nil {
		return fmt.Errorf("%s: %w", env, err)
	}
	if !o.bitNamesII.Load() && o.process.IsRunning("bitnames") {
		return fmt.Errorf("stop BitNames before you start BitNames II")
	}
	o.bitNamesII.Store(true)
	return nil
}

// withBitNamesII points the BitNames config at BitNames II while that is selected.
func (o *Orchestrator) withBitNamesII(cfg BinaryConfig) BinaryConfig {
	if cfg.Name != "bitnames" || !o.bitNamesII.Load() || config.Network(o.CurrentNetwork()) != config.NetworkRegtest {
		return cfg
	}
	cfg.BinaryName = BitNamesII
	cfg.DisplayName = "BitNames II"
	// A local build has nothing to download.
	cfg.Files, cfg.DownloadURLs = nil, nil
	cfg.CLIBinaryName, cfg.CLIFiles = "", nil
	cfg.AltBinaryName, cfg.AltFiles, cfg.AltDownloadURLs = "", nil, nil
	return cfg
}

// dirConfigOf returns the directories of the build that cfg runs.
func dirConfigOf(cfg BinaryConfig) (config.BinaryDirConfig, bool) {
	dirs, ok := config.DirConfigByName(cfg.Name)
	if !ok || cfg.BinaryName != BitNamesII {
		return dirs, ok
	}
	return bitNamesIIDirs(), true
}

func bitNamesIIDirs() config.BinaryDirConfig {
	dirs := config.BitNamesDirs
	dirs.DataDir = maps.Clone(dirs.DataDir)
	for name, dir := range dirs.DataDir {
		dirs.DataDir[name] = dir + "_ii"
	}
	dirs.DataDirMainnet = nil
	return dirs
}
