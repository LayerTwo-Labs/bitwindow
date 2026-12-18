package orchestrator

import (
	"bytes"
	"context"
	"errors"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"regexp"
	"sort"
	"strconv"
	"strings"
	"time"

	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/config"
	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/logfile"
)

// ErrNoLogFile is the error of a binary that writes no log file.
var ErrNoLogFile = errors.New("the binary has no log file")

const (
	logFilePoll      = 200 * time.Millisecond
	logFileBatch     = 500
	logFileReadChunk = 64 * 1024
)

var enforcerLogName = regexp.MustCompile(`^bip300301_enforcer\.log\.(\d{4}-\d{2}-\d{2})\.(\d+)$`)

// LogFilePath returns the log file that the named binary writes on the active
// network. The file can be absent.
func (o *Orchestrator) LogFilePath(name string) (string, error) {
	if name == "bitwindowd" || name == "bitwindow" {
		dir := o.BitwindowDir
		if dir == "" {
			dir = DefaultBitwindowDir()
		}
		return logfile.Path(dir), nil
	}
	dc, ok := config.DirConfigByName(name)
	if !ok {
		return "", fmt.Errorf("%s: %w", name, ErrNoLogFile)
	}
	network := config.Network(o.CurrentNetwork())
	switch {
	case dc.BinaryName == config.BitcoinCoreDirs.BinaryName:
		return filepath.Join(o.bitcoindDatadir(), "debug.log"), nil
	case dc.IsBitcoinCore:
		return filepath.Join(dc.DatadirNetwork(network, ""), "debug.log"), nil
	case dc.BinaryName == config.EnforcerDirs.BinaryName:
		root := dc.DatadirNetwork(network, "")
		if path := latestEnforcerLog(root, network); path != "" {
			return path, nil
		}
		return filepath.Join(root, "bip300301_enforcer.log"), nil
	case dc.ChainLayer == 2:
		return latestVersionedLog(filepath.Join(dc.DatadirNetwork(network, ""), "logs")), nil
	default:
		return "", fmt.Errorf("%s: %w", name, ErrNoLogFile)
	}
}

// latestEnforcerLog returns the newest enforcer log of network under root, or
// "" when there is none. Releases before the --fork flag wrote to <root>/logs.
func latestEnforcerLog(root string, network config.Network) string {
	dirs := []string{filepath.Join(root, "logs")}
	forks, _ := os.ReadDir(root)
	for _, fork := range forks {
		if !fork.IsDir() {
			continue
		}
		chains, _ := os.ReadDir(filepath.Join(root, fork.Name()))
		for _, chain := range chains {
			if chain.IsDir() && enforcerChainDirMatches(network, fork.Name(), chain.Name()) {
				dirs = append(dirs, filepath.Join(root, fork.Name(), chain.Name(), "logs"))
			}
		}
	}

	newest := ""
	var newestMatch []string
	for _, dir := range dirs {
		entries, _ := os.ReadDir(dir)
		for _, e := range entries {
			if e.IsDir() {
				continue
			}
			match := enforcerLogName.FindStringSubmatch(e.Name())
			if match == nil {
				continue
			}
			if newestMatch == nil || compareEnforcerLogs(match, newestMatch) > 0 {
				newest = filepath.Join(dir, e.Name())
				newestMatch = match
			}
		}
	}
	return newest
}

// enforcerChainDirMatches reports whether <fork>/<chain> holds the logs of
// network. The test networks run on the bitcoin or the ecash fork.
func enforcerChainDirMatches(network config.Network, fork, chain string) bool {
	switch network {
	case config.NetworkECash:
		return fork == "ecash" && chain == "mainnet"
	case config.NetworkMainnet:
		return fork == "bitcoin" && chain == "mainnet"
	case config.NetworkSignet:
		return chain == "signet" || strings.HasPrefix(chain, "signet_")
	case config.NetworkRegtest:
		return chain == "regtest"
	case config.NetworkTestnet:
		return strings.HasPrefix(chain, "testnet")
	default:
		return false
	}
}

func compareEnforcerLogs(a, b []string) int {
	if c := strings.Compare(a[1], b[1]); c != 0 {
		return c
	}
	an, _ := strconv.Atoi(a[2])
	bn, _ := strconv.Atoi(b[2])
	return an - bn
}

// latestVersionedLog returns the newest dated log in the newest v<version>
// directory of a sidechain logs directory, or <dir>/unknown.log.
func latestVersionedLog(dir string) string {
	fallback := filepath.Join(dir, "unknown.log")
	entries, _ := os.ReadDir(dir)
	var versions [][]int
	names := map[int]string{}
	for _, e := range entries {
		if !e.IsDir() || !strings.HasPrefix(e.Name(), "v") {
			continue
		}
		parts, ok := versionParts(e.Name()[1:])
		if !ok {
			continue
		}
		names[len(versions)] = e.Name()
		versions = append(versions, parts)
	}
	if len(versions) == 0 {
		return fallback
	}
	newest := 0
	for i := range versions {
		if compareVersions(versions[i], versions[newest]) > 0 {
			newest = i
		}
	}
	versionDir := filepath.Join(dir, names[newest])

	files, _ := os.ReadDir(versionDir)
	var logs []string
	for _, f := range files {
		if !f.IsDir() && strings.HasSuffix(f.Name(), ".log") {
			logs = append(logs, f.Name())
		}
	}
	if len(logs) == 0 {
		return fallback
	}
	sort.Slice(logs, func(i, j int) bool {
		return strings.SplitN(logs[i], ".", 2)[0] > strings.SplitN(logs[j], ".", 2)[0]
	})
	return filepath.Join(versionDir, logs[0])
}

func versionParts(version string) ([]int, bool) {
	var parts []int
	for _, p := range strings.Split(version, ".") {
		n, err := strconv.Atoi(p)
		if err != nil {
			return nil, false
		}
		parts = append(parts, n)
	}
	return parts, true
}

func compareVersions(a, b []int) int {
	for i := 0; i < len(a) && i < len(b); i++ {
		if a[i] != b[i] {
			return a[i] - b[i]
		}
	}
	return len(a) - len(b)
}

// FollowLogFile sends the last tail lines of the file at path(), then each new
// line until ctx ends. A file that gets shorter, or another file at path(), sends
// shrank set and its last tail lines again. A missing file gives an error that
// wraps os.ErrNotExist.
func FollowLogFile(ctx context.Context, path func() (string, error), tail int, send func(shrank bool, lines []string) error) error {
	name, err := path()
	if err != nil {
		return err
	}
	f, err := os.Open(name)
	if err != nil {
		return err
	}
	defer func() { _ = f.Close() }()

	pos, err := sendLogTail(f, tail, false, send)
	if err != nil {
		return err
	}
	var partial []byte
	buf := make([]byte, logFileReadChunk)
	for {
		select {
		case <-ctx.Done():
			return ctx.Err()
		case <-time.After(logFilePoll):
		}
		info, err := f.Stat()
		if err != nil {
			return err
		}
		next, err := rotatedLogFile(path, info)
		if err != nil {
			return err
		}
		if next != nil {
			_ = f.Close()
			f = next
			partial = nil
			if pos, err = sendLogTail(f, tail, true, send); err != nil {
				return err
			}
			continue
		}
		if info.Size() < pos {
			partial = nil
			if pos, err = sendLogTail(f, tail, true, send); err != nil {
				return err
			}
			continue
		}
		var lines []string
		for pos < info.Size() {
			n, err := f.ReadAt(buf, pos)
			if err != nil && !errors.Is(err, io.EOF) {
				return err
			}
			if n == 0 {
				break
			}
			pos += int64(n)
			partial = append(partial, buf[:n]...)
			for {
				i := bytes.IndexByte(partial, '\n')
				if i < 0 {
					break
				}
				lines = append(lines, logLine(partial[:i]))
				partial = partial[i+1:]
			}
		}
		if err := sendLogLines(lines, false, send); err != nil {
			return err
		}
	}
}

// rotatedLogFile opens the file at path() when it is not the open file, else returns nil.
func rotatedLogFile(path func() (string, error), open os.FileInfo) (*os.File, error) {
	name, err := path()
	if err != nil {
		return nil, err
	}
	info, err := os.Stat(name)
	if errors.Is(err, os.ErrNotExist) {
		return nil, nil
	}
	if err != nil {
		return nil, err
	}
	if os.SameFile(open, info) {
		return nil, nil
	}
	return os.Open(name)
}

// sendLogTail sends the last tail whole lines of f and returns the size it read to.
func sendLogTail(f *os.File, tail int, shrank bool, send func(bool, []string) error) (int64, error) {
	info, err := f.Stat()
	if err != nil {
		return 0, err
	}
	size := info.Size()
	start := size
	var data []byte
	for start > 0 && bytes.Count(data, []byte{'\n'}) <= tail {
		n := min(int64(logFileReadChunk), start)
		start -= n
		chunk := make([]byte, n)
		if _, err := f.ReadAt(chunk, start); err != nil && !errors.Is(err, io.EOF) {
			return 0, err
		}
		data = append(chunk, data...)
	}
	end := bytes.LastIndexByte(data, '\n')
	if end < 0 {
		if err := send(shrank, nil); err != nil {
			return 0, err
		}
		return start, nil
	}
	whole := data[:end]
	var lines []string
	for _, l := range bytes.Split(whole, []byte{'\n'}) {
		lines = append(lines, logLine(l))
	}
	if start > 0 {
		lines = lines[1:]
	}
	if len(lines) > tail {
		lines = lines[len(lines)-tail:]
	}
	if len(lines) == 0 {
		if err := send(shrank, nil); err != nil {
			return 0, err
		}
	} else if err := sendLogLines(lines, shrank, send); err != nil {
		return 0, err
	}
	return start + int64(end) + 1, nil
}

func sendLogLines(lines []string, shrank bool, send func(bool, []string) error) error {
	for len(lines) > 0 {
		n := min(len(lines), logFileBatch)
		if err := send(shrank, lines[:n]); err != nil {
			return err
		}
		shrank = false
		lines = lines[n:]
	}
	return nil
}

func logLine(b []byte) string {
	return strings.ToValidUTF8(string(bytes.TrimRight(b, "\r")), "�")
}
