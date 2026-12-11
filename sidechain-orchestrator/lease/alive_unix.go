//go:build !windows

package lease

import (
	"os"
	"syscall"
)

// Alive reports whether the process with the given PID runs.
func Alive(pid int) bool {
	proc, err := os.FindProcess(pid)
	if err != nil {
		return false
	}
	return proc.Signal(syscall.Signal(0)) == nil
}
