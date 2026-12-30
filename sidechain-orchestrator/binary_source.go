package orchestrator

import (
	"context"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"strings"
	"sync"
	"time"
)

// chosenBinaryPaths holds the file the user picked for a binary, by binary name.
var chosenBinaryPaths sync.Map

// ChooseBinaryPath makes BinaryPath return path for binaryName. An empty path clears the choice.
func ChooseBinaryPath(binaryName, path string) {
	if path == "" {
		chosenBinaryPaths.Delete(binaryName)
		return
	}
	chosenBinaryPaths.Store(binaryName, path)
}

// ChosenBinaryPath is the file the user picked for binaryName, or "".
func ChosenBinaryPath(binaryName string) string {
	path, _ := chosenBinaryPaths.Load(binaryName)
	s, _ := path.(string)
	return s
}

// checkRunnable fails unless path is a regular file this user may run.
func checkRunnable(path string) error {
	info, err := os.Stat(path)
	if err != nil {
		return fmt.Errorf("binary %s: %w", path, err)
	}
	if !info.Mode().IsRegular() {
		return fmt.Errorf("binary %s is not a file", path)
	}
	if runtime.GOOS != "windows" && info.Mode().Perm()&0o111 == 0 {
		return fmt.Errorf("binary %s is not executable", path)
	}
	return nil
}

// archiveHashPath names the file beside a download that keeps its archive's SHA256.
func archiveHashPath(binPath string) string {
	return filepath.Join(filepath.Dir(binPath), "."+filepath.Base(binPath)+".archive-sha256")
}

// recordArchiveHash keeps the SHA256 of archive beside the binary it held.
func recordArchiveHash(binPath, archive string) error {
	sum, _, err := hashFile(archive)
	if err != nil {
		return err
	}
	return os.WriteFile(archiveHashPath(binPath), []byte(sum+"\n"), 0o644)
}

// archiveHashOf is the archive SHA256 recorded for binPath, or "".
func archiveHashOf(binPath string) string {
	raw, err := os.ReadFile(archiveHashPath(binPath))
	if err != nil {
		return ""
	}
	sum := strings.TrimSpace(string(raw))
	if !isSHA256(sum) {
		return ""
	}
	return sum
}

// gitCommitCache holds the checkout commit of each local build, until the binary changes.
type gitCommitCache struct {
	mu      sync.Mutex
	entries map[string]gitCommitEntry
}

type gitCommitEntry struct {
	modTime time.Time
	commit  string
}

// Commit is HEAD of the git checkout that holds the binary at path, or "" outside one.
func (c *gitCommitCache) Commit(path string) string {
	info, err := os.Stat(path)
	if err != nil {
		return ""
	}
	c.mu.Lock()
	entry, ok := c.entries[path]
	c.mu.Unlock()
	if ok && entry.modTime.Equal(info.ModTime()) {
		return entry.commit
	}
	commit := checkoutCommit(filepath.Dir(path))
	c.mu.Lock()
	if c.entries == nil {
		c.entries = make(map[string]gitCommitEntry)
	}
	c.entries[path] = gitCommitEntry{modTime: info.ModTime(), commit: commit}
	c.mu.Unlock()
	return commit
}

// checkoutCommit is HEAD of the nearest git checkout at or above dir, or "".
func checkoutCommit(dir string) string {
	for {
		if _, err := os.Stat(filepath.Join(dir, ".git")); err == nil {
			ctx, cancel := context.WithTimeout(context.Background(), 2*time.Second)
			defer cancel()
			out, err := exec.CommandContext(ctx, "git", "-C", dir, "rev-parse", "HEAD").Output()
			if err != nil {
				return ""
			}
			return strings.TrimSpace(string(out))
		}
		parent := filepath.Dir(dir)
		if parent == dir {
			return ""
		}
		dir = parent
	}
}

// SetBinaryPath runs path as the binary of name from now on. An empty path returns to the default.
func (o *Orchestrator) SetBinaryPath(name, path string) (BinaryStatus, error) {
	config, err := o.getConfig(name)
	if err != nil {
		return BinaryStatus{}, err
	}
	if o.Settings == nil {
		return BinaryStatus{}, fmt.Errorf("no settings store to keep the binary path in")
	}
	if path != "" {
		if path, err = filepath.Abs(path); err != nil {
			return BinaryStatus{}, err
		}
		if err := checkRunnable(path); err != nil {
			return BinaryStatus{}, err
		}
	}
	if err := o.Settings.SetBinaryPath(config.BinaryName, path); err != nil {
		return BinaryStatus{}, err
	}
	return o.Status(name), nil
}
