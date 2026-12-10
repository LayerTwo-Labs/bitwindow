package orchestrator

import (
	"context"
	"fmt"

	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/config"
)

// UpdateECashNode installs the newest published eCash node build when it is
// newer than the build on disk, and starts the node again if it ran.
func (o *Orchestrator) UpdateECashNode(ctx context.Context) error {
	if o.releases == nil || o.process.AppRuns.Hosts("bitcoind") {
		return nil
	}

	o.swapNetworkMu.Lock()
	defer o.swapNetworkMu.Unlock()
	o.coreVariantMu.Lock()
	defer o.coreVariantMu.Unlock()

	network := o.CurrentNetwork()
	if network != string(config.NetworkECash) {
		return nil
	}
	coreCfg, ok := o.Configs()["bitcoind"]
	if !ok {
		return nil
	}
	check, ok := o.releases.CheckDownloads(coreCfg, network, o.downloadOptsFor(DownloadOptions{}))
	if !ok || !check.UpdateAvailable() {
		return nil
	}
	if err := o.checkECashMigrationStart(ctx, coreCfg); err != nil {
		return fmt.Errorf("update eCash node: %w", err)
	}

	if !o.mayStopECashNode() {
		return nil
	}

	o.log.Info().Time("published", check.Remote).Time("installed", check.Local).Msg("updating the eCash node")

	wasRunning := o.process.IsRunning("bitcoind")
	if wasRunning {
		if err := o.stopBitcoindForVariantSwap(ctx); err != nil {
			return fmt.Errorf("stop bitcoind for eCash node update: %w", err)
		}
	}

	progressCh, err := o.download.DownloadWithOptions(ctx, coreCfg, network, true, o.downloadOptsFor(DownloadOptions{}))
	if err != nil {
		return o.restartAfterFailedECashUpdate(ctx, wasRunning, fmt.Errorf("download eCash node: %w", err))
	}
	for p := range progressCh {
		if p.Error != nil {
			return o.restartAfterFailedECashUpdate(ctx, wasRunning, fmt.Errorf("download eCash node: %w", p.Error))
		}
	}

	// A node that started during the download still runs the old build.
	if o.process.IsRunning("bitcoind") {
		if !o.mayStopECashNode() {
			return nil
		}
		if err := o.stopBitcoindForVariantSwap(ctx); err != nil {
			return fmt.Errorf("stop bitcoind to load the new eCash node: %w", err)
		}
	} else if !wasRunning {
		return nil
	}
	return drainBoot(o.bootBitcoindForVariantSwap(ctx))
}

// A failed download leaves the old build in place, so the node can run it.
func (o *Orchestrator) restartAfterFailedECashUpdate(ctx context.Context, wasRunning bool, cause error) error {
	if !wasRunning {
		return cause
	}
	if err := drainBoot(o.bootBitcoindForVariantSwap(ctx)); err != nil {
		return fmt.Errorf("%w; start the old build: %w", cause, err)
	}
	return cause
}

// An adopted node that this run does not own belongs to the user.
func (o *Orchestrator) mayStopECashNode() bool {
	return !o.process.IsAdopted("bitcoind") || o.mayStopAdopted("bitcoind")
}

func drainBoot(ch <-chan StartupProgress) error {
	var bootErr error
	for p := range ch {
		if p.Error != nil && bootErr == nil {
			bootErr = fmt.Errorf("restart bitcoind: %w", p.Error)
		}
	}
	return bootErr
}

func (o *Orchestrator) updateECashNodeAfterReleaseCheck(ctx context.Context) {
	if err := o.UpdateECashNode(ctx); err != nil {
		o.log.Error().Err(err).Msg("eCash node update failed, the next release check tries again")
	}
}
