package orchestrator

import (
	"context"
	"errors"
	"os"
	"path/filepath"
	"strings"
	"sync/atomic"
	"testing"
	"time"

	"github.com/stretchr/testify/require"

	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/config"
)

type logFileMessage struct {
	shrank bool
	lines  []string
}

func followInBackground(t *testing.T, path string, tail int) (<-chan logFileMessage, <-chan error) {
	t.Helper()
	ctx, cancel := context.WithCancel(context.Background())
	t.Cleanup(cancel)
	messages := make(chan logFileMessage, 100)
	done := make(chan error, 1)
	go func() {
		done <- FollowLogFile(ctx, func() (string, error) { return path, nil }, tail, func(shrank bool, lines []string) error {
			messages <- logFileMessage{shrank: shrank, lines: append([]string(nil), lines...)}
			return nil
		})
	}()
	return messages, done
}

func nextLogMessage(t *testing.T, messages <-chan logFileMessage) logFileMessage {
	t.Helper()
	select {
	case m := <-messages:
		return m
	case <-time.After(5 * time.Second):
		t.Fatal("no log message")
		return logFileMessage{}
	}
}

func TestFollowLogFileSendsTheTailThenNewLines(t *testing.T) {
	path := filepath.Join(t.TempDir(), "debug.log")
	require.NoError(t, os.WriteFile(path, []byte("one\ntwo\nthree\npart"), 0o644))

	messages, _ := followInBackground(t, path, 2)
	require.Equal(t, logFileMessage{lines: []string{"two", "three"}}, nextLogMessage(t, messages))

	f, err := os.OpenFile(path, os.O_APPEND|os.O_WRONLY, 0)
	require.NoError(t, err)
	_, err = f.WriteString("ial\nfour\r\n")
	require.NoError(t, err)
	require.NoError(t, f.Close())

	require.Equal(t, logFileMessage{lines: []string{"partial", "four"}}, nextLogMessage(t, messages))
}

func TestFollowLogFileSendsTheTailAgainAfterTheFileShrinks(t *testing.T) {
	path := filepath.Join(t.TempDir(), "debug.log")
	require.NoError(t, os.WriteFile(path, []byte("a long first line\na long second line\n"), 0o644))

	messages, _ := followInBackground(t, path, 10)
	require.Len(t, nextLogMessage(t, messages).lines, 2)

	require.NoError(t, os.WriteFile(path, []byte("new\n"), 0o644))
	require.Equal(t, logFileMessage{shrank: true, lines: []string{"new"}}, nextLogMessage(t, messages))
}

func TestFollowLogFileMovesToTheNextFileAfterARotation(t *testing.T) {
	dir := t.TempDir()
	first := filepath.Join(dir, "bip300301_enforcer.log.2026-12-17.0")
	require.NoError(t, os.WriteFile(first, []byte("old\n"), 0o644))
	var current atomic.Value
	current.Store(first)

	ctx, cancel := context.WithCancel(context.Background())
	t.Cleanup(cancel)
	messages := make(chan logFileMessage, 100)
	go func() {
		_ = FollowLogFile(ctx, func() (string, error) { return current.Load().(string), nil }, 10, func(shrank bool, lines []string) error {
			messages <- logFileMessage{shrank: shrank, lines: append([]string(nil), lines...)}
			return nil
		})
	}()
	require.Equal(t, logFileMessage{lines: []string{"old"}}, nextLogMessage(t, messages))

	second := filepath.Join(dir, "bip300301_enforcer.log.2026-12-18.0")
	require.NoError(t, os.WriteFile(second, []byte("new day\n"), 0o644))
	current.Store(second)
	require.Equal(t, logFileMessage{shrank: true, lines: []string{"new day"}}, nextLogMessage(t, messages))
}

func TestFollowLogFileReopensAFileReplacedAtThePath(t *testing.T) {
	path := filepath.Join(t.TempDir(), "bitwindow.log")
	require.NoError(t, os.WriteFile(path, []byte("before\n"), 0o644))
	messages, _ := followInBackground(t, path, 10)
	require.Equal(t, logFileMessage{lines: []string{"before"}}, nextLogMessage(t, messages))

	require.NoError(t, os.Rename(path, path+".1"))
	require.NoError(t, os.WriteFile(path, []byte("after rename, a longer line\n"), 0o644))
	require.Equal(t, logFileMessage{shrank: true, lines: []string{"after rename, a longer line"}}, nextLogMessage(t, messages))
}

func TestFollowLogFileReadsTheTailAcrossChunks(t *testing.T) {
	path := filepath.Join(t.TempDir(), "debug.log")
	line := strings.Repeat("x", 1000)
	var body strings.Builder
	for range 200 {
		body.WriteString(line + "\n")
	}
	body.WriteString("last\n")
	require.NoError(t, os.WriteFile(path, []byte(body.String()), 0o644))

	messages, _ := followInBackground(t, path, 150)
	got := nextLogMessage(t, messages).lines
	require.Len(t, got, 150)
	require.Equal(t, line, got[0])
	require.Equal(t, "last", got[149])
}

func TestFollowLogFileBatchesALongTail(t *testing.T) {
	path := filepath.Join(t.TempDir(), "debug.log")
	require.NoError(t, os.WriteFile(path, []byte(strings.Repeat("line\n", 1200)), 0o644))

	messages, _ := followInBackground(t, path, 1000)
	require.Len(t, nextLogMessage(t, messages).lines, logFileBatch)
	require.Len(t, nextLogMessage(t, messages).lines, 1000-logFileBatch)
}

func TestFollowLogFileReplacesBadUTF8(t *testing.T) {
	path := filepath.Join(t.TempDir(), "debug.log")
	require.NoError(t, os.WriteFile(path, []byte("ok \xff\n"), 0o644))

	messages, _ := followInBackground(t, path, 10)
	require.Equal(t, []string{"ok �"}, nextLogMessage(t, messages).lines)
}

func TestFollowLogFileGivesNotExistForAMissingFile(t *testing.T) {
	missing := filepath.Join(t.TempDir(), "none.log")
	err := FollowLogFile(context.Background(), func() (string, error) { return missing, nil }, 10, func(bool, []string) error { return nil })
	require.True(t, errors.Is(err, os.ErrNotExist), err)
}

func TestLatestEnforcerLogPicksTheNewestOfTheNetwork(t *testing.T) {
	root := t.TempDir()
	write := func(rel string) {
		p := filepath.Join(root, rel)
		require.NoError(t, os.MkdirAll(filepath.Dir(p), 0o755))
		require.NoError(t, os.WriteFile(p, nil, 0o644))
	}
	write("logs/bip300301_enforcer.log.2026-12-01.0")
	write("bitcoin/regtest/logs/bip300301_enforcer.log.2026-12-17.2")
	write("bitcoin/regtest/logs/bip300301_enforcer.log.2026-12-17.10")
	write("bitcoin/signet/logs/bip300301_enforcer.log.2026-12-18.0")
	write("bitcoin/regtest/logs/other.log")
	write("ecash/regtest/logs/bip300301_enforcer.log.2026-12-17.11")
	write("ecash/mainnet/logs/bip300301_enforcer.log.2026-12-19.0")

	require.Equal(t, filepath.Join(root, "ecash/regtest/logs/bip300301_enforcer.log.2026-12-17.11"), latestEnforcerLog(root, config.NetworkRegtest))
	require.Equal(t, filepath.Join(root, "bitcoin/signet/logs/bip300301_enforcer.log.2026-12-18.0"), latestEnforcerLog(root, config.NetworkSignet))
	require.Equal(t, filepath.Join(root, "logs/bip300301_enforcer.log.2026-12-01.0"), latestEnforcerLog(root, config.NetworkMainnet))
	require.Equal(t, filepath.Join(root, "ecash/mainnet/logs/bip300301_enforcer.log.2026-12-19.0"), latestEnforcerLog(root, config.NetworkECash))
	require.Equal(t, "", latestEnforcerLog(filepath.Join(root, "none"), config.NetworkRegtest))
}

func TestLatestVersionedLogPicksTheNewestVersionAndDate(t *testing.T) {
	dir := t.TempDir()
	for _, rel := range []string{"v0.9.1/2026-12-18.log", "v0.10.0/2026-12-16.log", "v0.10.0/2026-12-17.log", "v0.10.0/notes.txt"} {
		p := filepath.Join(dir, rel)
		require.NoError(t, os.MkdirAll(filepath.Dir(p), 0o755))
		require.NoError(t, os.WriteFile(p, nil, 0o644))
	}
	require.NoError(t, os.MkdirAll(filepath.Join(dir, "vnext"), 0o755))

	require.Equal(t, filepath.Join(dir, "v0.10.0", "2026-12-17.log"), latestVersionedLog(dir))
	require.Equal(t, filepath.Join(dir, "none", "unknown.log"), latestVersionedLog(filepath.Join(dir, "none")))
}

func TestLogFilePathOfBitwindowIsTheSharedLog(t *testing.T) {
	o := &Orchestrator{BitwindowDir: "/tmp/bw", Network: "regtest"}
	got, err := o.LogFilePath("bitwindowd")
	require.NoError(t, err)
	require.Equal(t, filepath.Join("/tmp/bw", "bitwindow.log"), got)

	_, err = o.LogFilePath("drivechaind")
	require.ErrorIs(t, err, ErrNoLogFile)
}

func TestLogFilePathOfCoreAndSidechains(t *testing.T) {
	o := &Orchestrator{Network: "regtest"}
	core, err := o.LogFilePath("bitcoind")
	require.NoError(t, err)
	require.Equal(t, filepath.Join(config.BitcoinCoreDirs.DatadirNetwork(config.NetworkRegtest, ""), "debug.log"), core)

	thunder, err := o.LogFilePath("thunder")
	require.NoError(t, err)
	require.True(t, strings.HasPrefix(thunder, filepath.Join(config.ThunderDirs.DatadirNetwork(config.NetworkRegtest, ""), "logs")), thunder)
}
