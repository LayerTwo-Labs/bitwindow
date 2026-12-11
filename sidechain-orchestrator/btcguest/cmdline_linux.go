package btcguest

import (
	"bytes"
	"os"
	"strconv"
)

// runsDatadir reports whether process pid has arg on its command line.
func runsDatadir(pid int, arg string) bool {
	cmdline, err := os.ReadFile("/proc/" + strconv.Itoa(pid) + "/cmdline")
	if err != nil {
		return false
	}
	for _, a := range bytes.Split(cmdline, []byte{0}) {
		if string(a) == arg {
			return true
		}
	}
	return false
}
