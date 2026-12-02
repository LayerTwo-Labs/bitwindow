package walletfile

import (
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"time"
)

// SnapshotDir names the folder in the bitwindow directory that holds the
// local wallet backups.
const SnapshotDir = "wallet_backups"

// MasterFiles names the files that make up the wallet of an install.
var MasterFiles = []string{Name, "wallet_encryption.json", "metadata.json"}

// Snapshot copies the master wallet files of dir into a new
// wallet_backups/<timestamp> folder. It does nothing when dir has no wallet file.
func Snapshot(dir string) error {
	if _, err := os.Stat(filepath.Join(dir, Name)); os.IsNotExist(err) {
		return nil
	} else if err != nil {
		return fmt.Errorf("stat wallet.json: %w", err)
	}

	root := filepath.Join(dir, SnapshotDir)
	if err := os.MkdirAll(root, 0o700); err != nil {
		return fmt.Errorf("create %s: %w", SnapshotDir, err)
	}
	name := time.Now().UTC().Format("20060102-150405")
	// The backup list skips hidden folders, so a partial copy never shows as a backup.
	hidden, err := os.MkdirTemp(root, "."+name+"-")
	if err != nil {
		return fmt.Errorf("create the snapshot dir: %w", err)
	}
	if err := fillSnapshot(dir, hidden, root, name); err != nil {
		return errors.Join(err, os.RemoveAll(hidden))
	}
	return nil
}

func fillSnapshot(dir, hidden, root, name string) error {
	for _, file := range MasterFiles {
		data, err := os.ReadFile(filepath.Join(dir, file))
		if os.IsNotExist(err) {
			continue
		}
		if err != nil {
			return fmt.Errorf("read %s: %w", file, err)
		}
		if err := AtomicWrite(filepath.Join(hidden, file), data); err != nil {
			return fmt.Errorf("copy %s: %w", file, err)
		}
	}

	dest := filepath.Join(root, name)
	for i := 1; ; i++ {
		_, err := os.Stat(dest)
		if os.IsNotExist(err) {
			break
		}
		if err != nil {
			return fmt.Errorf("stat %s: %w", dest, err)
		}
		dest = filepath.Join(root, fmt.Sprintf("%s-%d", name, i))
	}
	if err := os.Rename(hidden, dest); err != nil {
		return fmt.Errorf("move the snapshot in place: %w", err)
	}
	return nil
}
