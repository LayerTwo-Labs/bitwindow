package orchestrator

import (
	"context"
	"errors"
	"fmt"
	"sync"
	"time"
)

// sidechainAutoStartPoll is how often the boot auto-start reads whether the
// enforcer is synced.
const sidechainAutoStartPoll = 5 * time.Second

// StopByUser stops a binary at the request of the user. The boot auto-start
// then leaves it down for the rest of this run.
func (o *Orchestrator) StopByUser(ctx context.Context, name string, force bool, options ...StopOptions) error {
	o.userStopped.Store(name, struct{}{})
	if name == "bitnames" {
		defer o.bitNamesII.Store(false)
	}
	if pending, ok := o.autoStarts.LoadAndDelete(name); ok {
		pending.(context.CancelFunc)()
	}
	return o.Stop(ctx, name, force, options...)
}

// AutoStartSidechains waits until the enforcer is synced, then starts each
// downloaded sidechain that does not run, unless the setting is off. A failed
// start shows on the monitor of its sidechain and does not stop the others.
func (o *Orchestrator) AutoStartSidechains(ctx context.Context) error {
	return o.autoStartSidechains(ctx, o.EnforcerSynced, o.startSidechainInBackground, sidechainAutoStartPoll)
}

func (o *Orchestrator) autoStartSidechains(
	ctx context.Context,
	enforcerSynced func(context.Context) error,
	start func(context.Context, string) error,
	poll time.Duration,
) error {
	if err := awaitEnforcerSynced(ctx, enforcerSynced, poll); err != nil {
		return err
	}
	if !o.Settings.SidechainAutoStart() {
		return nil
	}
	names := o.sidechainsToAutoStart()
	errs := make([]error, len(names))
	var wg sync.WaitGroup
	for i, name := range names {
		startCtx, cancel := context.WithCancel(ctx)
		o.autoStarts.Store(name, cancel)
		wg.Go(func() {
			defer cancel()
			err := start(startCtx, name)
			o.autoStarts.Delete(name)
			if _, stopped := o.userStopped.Load(name); stopped && errors.Is(err, context.Canceled) {
				return
			}
			if err != nil {
				errs[i] = fmt.Errorf("start %s: %w", name, err)
			}
		})
	}
	wg.Wait()
	return errors.Join(errs...)
}

func awaitEnforcerSynced(ctx context.Context, enforcerSynced func(context.Context) error, poll time.Duration) error {
	ticker := time.NewTicker(poll)
	defer ticker.Stop()
	for enforcerSynced(ctx) != nil {
		select {
		case <-ctx.Done():
			return ctx.Err()
		case <-ticker.C:
		}
	}
	return nil
}

// sidechainsToAutoStart lists each sidechain whose daemon is on disk and does
// not answer, and that the user did not stop.
func (o *Orchestrator) sidechainsToAutoStart() []string {
	var names []string
	for name, cfg := range o.Configs() {
		if !cfg.IsSidechain() || cfg.External {
			continue
		}
		if _, stopped := o.userStopped.Load(name); stopped {
			continue
		}
		status := o.status(name, DownloadOptions{ForceBackend: true}, false)
		if !status.Downloaded || status.Running || status.Connected {
			continue
		}
		names = append(names, name)
	}
	return names
}

// startSidechainInBackground starts the daemon of a sidechain with no app
// window, and waits for the start to end.
func (o *Orchestrator) startSidechainInBackground(ctx context.Context, name string) error {
	progress, err := o.StartWithL1(ctx, name, StartOpts{ForceBackend: true})
	if err != nil {
		cfg, cfgErr := o.getConfig(name)
		if cfgErr != nil {
			return errors.Join(err, cfgErr)
		}
		o.getOrCreateMonitor(name, NewHealthChecker(cfg), nil).SetConnectionError(err.Error())
		return err
	}
	var startErr error
	for p := range progress {
		if p.Error != nil && startErr == nil {
			startErr = p.Error
		}
	}
	return startErr
}
