package orchestrator

import (
	"encoding/json"
	"os"
	"path/filepath"
	"testing"

	"github.com/stretchr/testify/require"
)

func TestParanoidModeReadsAndWritesTheAppSettings(t *testing.T) {
	dir := t.TempDir()
	on, err := ParanoidMode(dir)
	require.NoError(t, err)
	require.False(t, on)

	path := filepath.Join(dir, appSettingsFile)
	require.NoError(t, os.WriteFile(path, []byte(`{"bitwindow_settings":"{\"paranoidMode\":false,\"themeStyle\":\"neon\"}","font_scale":"1.2"}`), 0o644))

	require.NoError(t, SetParanoidMode(dir, true))
	on, err = ParanoidMode(dir)
	require.NoError(t, err)
	require.True(t, on)

	var values map[string]string
	data, err := os.ReadFile(path)
	require.NoError(t, err)
	require.NoError(t, json.Unmarshal(data, &values))
	require.Equal(t, "1.2", values["font_scale"])
	var shared map[string]any
	require.NoError(t, json.Unmarshal([]byte(values[bitwindowSettingsKey]), &shared))
	require.Equal(t, map[string]any{"paranoidMode": true, "themeStyle": "neon"}, shared)

	require.NoError(t, SetParanoidMode(dir, false))
	on, err = ParanoidMode(dir)
	require.NoError(t, err)
	require.False(t, on)
}

func TestSetParanoidModeMovesAnUnreadableFileAside(t *testing.T) {
	dir := t.TempDir()
	path := filepath.Join(dir, appSettingsFile)
	require.NoError(t, os.WriteFile(path, []byte(`not json`), 0o644))

	on, err := ParanoidMode(dir)
	require.NoError(t, err)
	require.False(t, on)

	require.NoError(t, SetParanoidMode(dir, true))
	on, err = ParanoidMode(dir)
	require.NoError(t, err)
	require.True(t, on)

	aside, err := filepath.Glob(path + ".unreadable-*")
	require.NoError(t, err)
	require.Len(t, aside, 1)
	kept, err := os.ReadFile(aside[0])
	require.NoError(t, err)
	require.Equal(t, "not json", string(kept))
}
