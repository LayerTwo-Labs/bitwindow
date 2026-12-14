package orchestrator

import (
	"context"
	"fmt"
)

// Stop acks immediately; the caller must wait for process exit for the flush.
func (c *CoreStatusClient) Stop(ctx context.Context) error {
	if _, err := c.call(ctx, "stop"); err != nil {
		return fmt.Errorf("bitcoind stop RPC: %w", err)
	}
	return nil
}
