package config

import (
	"errors"
	"fmt"
	"path/filepath"
	"strings"
	"unicode"
)

func hasControlChar(s string) bool {
	return strings.IndexFunc(s, unicode.IsControl) >= 0
}

func checkConfEntry(key, value string) error {
	if hasControlChar(key) || hasControlChar(value) {
		return fmt.Errorf("conf setting %q holds a control character", key)
	}
	return nil
}

func checkConfSettings(settings map[string]string) error {
	for key, value := range settings {
		if err := checkConfEntry(key, value); err != nil {
			return err
		}
	}
	return nil
}

// CleanDataDir returns the picked data directory, with shell-escaped spaces
// undone. It refuses a path with a control character, or one that is not
// absolute and clean. An empty pick returns "".
func CleanDataDir(raw string) (string, error) {
	dir := strings.ReplaceAll(strings.TrimSpace(raw), "\\ ", " ")
	if dir == "" {
		return "", nil
	}
	if hasControlChar(dir) {
		return "", errors.New("the data directory holds a control character")
	}
	if !filepath.IsAbs(dir) || filepath.Clean(dir) != dir {
		return "", errors.New("the data directory must be a clean absolute path")
	}
	return dir, nil
}

// CheckLines refuses a key or value that would break the line format.
func (c *BitcoinConfig) CheckLines() error {
	if err := checkConfSettings(c.GlobalSettings); err != nil {
		return err
	}
	for _, settings := range c.NetworkSettings {
		if err := checkConfSettings(settings); err != nil {
			return err
		}
	}
	for _, keys := range c.repeated {
		for key, values := range keys {
			for _, value := range values {
				if err := checkConfEntry(key, value); err != nil {
					return err
				}
			}
		}
	}
	for group, path := range c.DatadirSlots {
		if err := checkConfEntry(string(group), path); err != nil {
			return err
		}
	}
	return nil
}

// CheckLines refuses a key or value that would break the line format.
func (c *EnforcerConfig) CheckLines() error { return checkConfSettings(c.Settings) }

// CheckLines refuses a key or value that would break the line format.
func (c *GenericAppConfig) CheckLines() error { return checkConfSettings(c.Settings) }
