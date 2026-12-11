//go:build !linux

package btcguest

import "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/lease"

// runsDatadir reports whether process pid runs; without /proc it cannot check the command line.
func runsDatadir(pid int, _ string) bool { return lease.Alive(pid) }
