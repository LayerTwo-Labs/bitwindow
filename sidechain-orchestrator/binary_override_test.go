package orchestrator

import (
	"path/filepath"
	"testing"

	"github.com/stretchr/testify/assert"
)

func TestBinaryPathOverride(t *testing.T) {
	dataDir := t.TempDir()
	assert.Equal(t, "ORCHESTRATOR_COINSHIFT_BIN", BinaryOverrideEnv("coinshift"))
	assert.Equal(t, "ORCHESTRATOR_COINSHIFT_CLI_BIN", BinaryOverrideEnv("coinshift-cli"))

	t.Setenv("ORCHESTRATOR_COINSHIFT_BIN", "/src/coinshift/target/release/coinshift_app")
	assert.Equal(t, "/src/coinshift/target/release/coinshift_app", BinaryPath(dataDir, "coinshift"))
	assert.Equal(t, filepath.Dir(BinaryPath(dataDir, "thunder")), BinDir(dataDir))
}
