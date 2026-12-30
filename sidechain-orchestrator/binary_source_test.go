package orchestrator

import (
	"os"
	"os/exec"
	"path/filepath"
	"testing"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

// writeExecutable writes a small executable file at path.
func writeExecutable(t *testing.T, path string) {
	t.Helper()
	require.NoError(t, os.MkdirAll(filepath.Dir(path), 0o755))
	require.NoError(t, os.WriteFile(path, []byte("#!/bin/sh\n"), 0o755))
}

func TestSetBinaryPathRunsTheChosenFileAndKeepsIt(t *testing.T) {
	o := newTestOrchestrator(t)
	t.Cleanup(func() { ChooseBinaryPath("thunder", "") })
	chosen := filepath.Join(t.TempDir(), "my-thunder")
	writeExecutable(t, chosen)

	status, err := o.SetBinaryPath("thunder", chosen)
	require.NoError(t, err)
	assert.Equal(t, chosen, status.BinaryPath)
	assert.True(t, status.Downloaded)
	assert.True(t, status.BinaryPathChosen)
	assert.NotEmpty(t, status.SHA256)
	assert.Equal(t, chosen, BinaryPath(o.DataDir, "thunder"))

	// A new store over the same settings file runs the same file.
	ChooseBinaryPath("thunder", "")
	_, err = NewSettingsStore(o.BitwindowDir)
	require.NoError(t, err)
	assert.Equal(t, chosen, BinaryPath(o.DataDir, "thunder"))

	status, err = o.SetBinaryPath("thunder", "")
	require.NoError(t, err)
	assert.False(t, status.BinaryPathChosen)
	assert.Equal(t, filepath.Join(BinDir(o.DataDir), "thunder"), BinaryPath(o.DataDir, "thunder"))
}

func TestSetBinaryPathRefusesWhatCannotRun(t *testing.T) {
	o := newTestOrchestrator(t)
	t.Cleanup(func() { ChooseBinaryPath("thunder", "") })
	plain := filepath.Join(t.TempDir(), "notes.txt")
	require.NoError(t, os.WriteFile(plain, []byte("x"), 0o644))

	_, err := o.SetBinaryPath("thunder", plain)
	require.ErrorContains(t, err, "not executable")
	_, err = o.SetBinaryPath("thunder", t.TempDir())
	require.ErrorContains(t, err, "not a file")
	_, err = o.SetBinaryPath("thunder", filepath.Join(t.TempDir(), "missing"))
	require.Error(t, err)
	assert.Empty(t, ChosenBinaryPath("thunder"))
}

func TestArchiveHashIsKeptBesideTheBinary(t *testing.T) {
	dir := t.TempDir()
	bin := filepath.Join(dir, "thunder")
	archive := filepath.Join(dir, "thunder.zip")
	require.NoError(t, os.WriteFile(archive, []byte("archive"), 0o644))
	assert.Empty(t, archiveHashOf(bin))

	require.NoError(t, recordArchiveHash(bin, archive))
	want, _, err := hashFile(archive)
	require.NoError(t, err)
	assert.Equal(t, want, archiveHashOf(bin))
}

func TestCheckoutCommitReadsTheNearestCheckout(t *testing.T) {
	if _, err := exec.LookPath("git"); err != nil {
		t.Skip("no git")
	}
	repo := t.TempDir()
	git := func(args ...string) string {
		cmd := exec.Command("git", append([]string{"-C", repo, "-c", "user.name=t", "-c", "user.email=t@t"}, args...)...)
		out, err := cmd.Output()
		require.NoError(t, err, string(out))
		return string(out)
	}
	git("init", "-q")
	git("commit", "-q", "--allow-empty", "-m", "first")
	head := git("rev-parse", "HEAD")
	bin := filepath.Join(repo, "target", "release", "thunder_app")
	writeExecutable(t, bin)

	var cache gitCommitCache
	assert.Equal(t, head[:40], cache.Commit(bin))
	assert.Empty(t, checkoutCommit(t.TempDir()))
}
