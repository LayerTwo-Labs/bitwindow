package bitwindowd

import (
	"connectrpc.com/connect/v2"

	"github.com/LayerTwo-Labs/sidesail/bitwindow/server/engines"
	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/wallet"
)

// coreDownError gives a chain read that failed because Core does not run the
// text of a refused dial. The other errors stay as they are.
func coreDownError(err error) error {
	if err == nil || !engines.IsCoreDown(err.Error()) {
		return err
	}
	unreachable := &wallet.CoreUnreachableError{Cause: err}
	return connect.NewError(connect.CodeUnavailable, unreachable.Error()).WithCause(unreachable)
}
