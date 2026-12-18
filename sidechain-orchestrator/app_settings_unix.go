//go:build !windows

package orchestrator

import (
	"io"
	"os"

	"golang.org/x/sys/unix"
)

// lockAppSettings takes the record lock the Dart apps take on the file. Close
// releases it.
func lockAppSettings(f *os.File) error {
	return unix.FcntlFlock(f.Fd(), unix.F_SETLKW, &unix.Flock_t{Type: unix.F_WRLCK, Whence: io.SeekStart})
}
