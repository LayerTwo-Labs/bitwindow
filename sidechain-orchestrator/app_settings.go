package orchestrator

import (
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"sync"
	"time"
)

// appSettingsFile is the settings file of the BitWindow app. The app and
// every sidechain app read and write it, under a lock on appSettingsFile.lock.
const appSettingsFile = "settings.json"

// bitwindowSettingsKey holds the settings every app shares, as a JSON string.
const bitwindowSettingsKey = "bitwindow_settings"

var appSettingsMu sync.Mutex

// ParanoidMode reports whether the apps lock chains_config.json against updates.
func ParanoidMode(bitwindowDir string) (bool, error) {
	values, err := readAppSettings(filepath.Join(bitwindowDir, appSettingsFile))
	if err != nil {
		return false, err
	}
	return bitwindowSettings(values)["paranoidMode"] == true, nil
}

// SetParanoidMode stores paranoid mode where the apps read it at launch.
func SetParanoidMode(bitwindowDir string, enabled bool) error {
	return updateAppSettings(bitwindowDir, func(values map[string]string) error {
		settings := bitwindowSettings(values)
		settings["paranoidMode"] = enabled
		text, err := json.Marshal(settings)
		if err != nil {
			return fmt.Errorf("encode bitwindow settings: %w", err)
		}
		values[bitwindowSettingsKey] = string(text)
		return nil
	})
}

// bitwindowSettings decodes the shared settings. A bad value reads as the
// defaults, as in the apps.
func bitwindowSettings(values map[string]string) map[string]any {
	settings := map[string]any{}
	if err := json.Unmarshal([]byte(values[bitwindowSettingsKey]), &settings); err != nil || settings == nil {
		return map[string]any{}
	}
	return settings
}

// readAppSettings reads the file as the apps do: a missing or bad file reads
// as empty.
func readAppSettings(path string) (map[string]string, error) {
	data, err := os.ReadFile(path)
	if errors.Is(err, os.ErrNotExist) {
		return map[string]string{}, nil
	}
	if err != nil {
		return nil, fmt.Errorf("read app settings: %w", err)
	}
	values := map[string]string{}
	if err := json.Unmarshal(data, &values); err != nil || values == nil {
		return map[string]string{}, nil
	}
	return values, nil
}

// updateAppSettings reads, changes and writes the file under the lock the
// apps take, so a change of another app is never lost.
func updateAppSettings(bitwindowDir string, change func(map[string]string) error) (err error) {
	appSettingsMu.Lock()
	defer appSettingsMu.Unlock()

	path := filepath.Join(bitwindowDir, appSettingsFile)
	lock, err := os.OpenFile(path+".lock", os.O_CREATE|os.O_WRONLY, 0o644)
	if err != nil {
		return fmt.Errorf("open app settings lock: %w", err)
	}
	defer func() {
		if closeErr := lock.Close(); closeErr != nil && err == nil {
			err = fmt.Errorf("unlock app settings: %w", closeErr)
		}
	}()
	if err := lockAppSettings(lock); err != nil {
		return fmt.Errorf("lock app settings: %w", err)
	}

	values := map[string]string{}
	data, err := os.ReadFile(path)
	switch {
	case errors.Is(err, os.ErrNotExist):
	case err != nil:
		return fmt.Errorf("read app settings: %w", err)
	default:
		if err := json.Unmarshal(data, &values); err != nil || values == nil {
			// The apps move an unreadable file aside the same way.
			aside := fmt.Sprintf("%s.unreadable-%d", path, time.Now().UnixMilli())
			if err := os.Rename(path, aside); err != nil {
				return fmt.Errorf("move unreadable app settings: %w", err)
			}
			values = map[string]string{}
		}
	}
	if err := change(values); err != nil {
		return err
	}
	text, err := json.Marshal(values)
	if err != nil {
		return fmt.Errorf("encode app settings: %w", err)
	}
	temp := fmt.Sprintf("%s.%d.tmp", path, os.Getpid())
	if err := os.WriteFile(temp, text, 0o644); err != nil {
		return fmt.Errorf("write app settings: %w", err)
	}
	if err := os.Rename(temp, path); err != nil {
		_ = os.Remove(temp)
		return fmt.Errorf("replace app settings: %w", err)
	}
	return nil
}
