//go:build !windows

package localauth

import (
	"os"
	"syscall"
)

// privateFile reports whether info is a regular 0600 file of this user.
func privateFile(info os.FileInfo) bool {
	st, ok := info.Sys().(*syscall.Stat_t)
	return ok && info.Mode().IsRegular() && info.Mode().Perm() == 0600 && int(st.Uid) == os.Getuid()
}
