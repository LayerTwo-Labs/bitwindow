package orchestrator

import (
	"context"

	"connectrpc.com/connect/v2"
)

// EnforcerSynced returns nil once the enforcer has validated every mainchain
// block this install knows about, else the reason it has not.
func (o *Orchestrator) EnforcerSynced(ctx context.Context) error {
	status, err := o.GetSyncStatus(ctx)
	if err != nil {
		return connect.NewError(connect.CodeUnavailable, "read sync status: "+err.Error()).WithCause(err)
	}
	return EnforcerSyncBlocked(status, o.NodeMode() != NodeModeLight)
}

// EnforcerSyncBlocked returns the reason the enforcer is not synced in status,
// or nil when it is. readsCore is false for an install with no local Bitcoin
// Core, which reports a mainchain error at all times.
//
// The rule matches SyncInfo.isSynced on the frontend: GetSyncStatus fills the
// enforcer's Headers from the mainchain tip, leaving Blocks == Headers as
// "level with Core".
func EnforcerSyncBlocked(status *SyncStatus, readsCore bool) error {
	if status == nil || status.Enforcer == nil || (readsCore && status.Mainchain == nil) {
		return connect.Errorf(connect.CodeUnavailable, "sync status unavailable")
	}
	if readsCore && status.Mainchain.Error != "" {
		return connect.Errorf(connect.CodeFailedPrecondition,
			"bitcoin core is not available: %s", status.Mainchain.Error)
	}
	if msg := status.Enforcer.Error; msg != "" {
		return connect.Errorf(connect.CodeFailedPrecondition, "enforcer is not available: %s", msg)
	}
	if !readsCore {
		return enforcerLevelWithChainSource(status)
	}
	if status.Enforcer.Headers <= 0 || status.Enforcer.Blocks != status.Enforcer.Headers {
		return connect.Errorf(connect.CodeFailedPrecondition,
			"enforcer is still syncing: %d of %d blocks", status.Enforcer.Blocks, status.Enforcer.Headers,
		)
	}
	return nil
}

// enforcerLevelWithChainSource measures the remote enforcer against the wallet
// chain source. Without Core, GetSyncStatus fills the enforcer's Headers from
// its own Blocks, so that pair reports a stale enforcer as synced. The wallet
// chain source is the only other mainchain tip a light install reads.
func enforcerLevelWithChainSource(status *SyncStatus) error {
	source := status.ChainSource
	if source == nil || source.Error != "" || source.Blocks <= 0 {
		return connect.Errorf(connect.CodeUnavailable,
			"the wallet chain source reports no tip to measure the enforcer against")
	}
	if status.Enforcer.Blocks < source.Blocks {
		return connect.Errorf(connect.CodeFailedPrecondition,
			"enforcer is still syncing: %d of %d blocks", status.Enforcer.Blocks, source.Blocks,
		)
	}
	return nil
}
