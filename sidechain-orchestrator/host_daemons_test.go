package orchestrator

import (
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"testing"

	"github.com/stretchr/testify/require"
)

func TestStatusReportsDrivechaindItself(t *testing.T) {
	o := newTestOrchestrator(t)

	status := o.Status("drivechaind")
	require.True(t, status.Running)
	require.Equal(t, os.Getpid(), status.Pid)
	require.False(t, status.PortInUse)
}

func TestStatusReportsBitwindowdFromItsPidFile(t *testing.T) {
	if runtime.GOOS == "windows" {
		t.Skip("needs a sleep binary")
	}
	o := newTestOrchestrator(t)
	require.False(t, o.Status("bitwindowd").Running)

	// A live process of another name does not count.
	require.NoError(t, o.pidManager.WritePidFile("bitwindowd", os.Getpid()))
	require.False(t, o.Status("bitwindowd").Running)

	sleep, err := exec.LookPath("sleep")
	require.NoError(t, err)
	data, err := os.ReadFile(sleep)
	require.NoError(t, err)
	bin := filepath.Join(t.TempDir(), "bitwindowd")
	require.NoError(t, os.WriteFile(bin, data, 0o755))
	cmd := exec.Command(bin, "30")
	require.NoError(t, cmd.Start())
	t.Cleanup(func() {
		_ = cmd.Process.Kill()
		_ = cmd.Wait()
	})

	require.NoError(t, o.pidManager.WritePidFile("bitwindowd", cmd.Process.Pid))
	status := o.Status("bitwindowd")
	require.True(t, status.Running)
	require.Equal(t, cmd.Process.Pid, status.Pid)

	require.NoError(t, cmd.Process.Kill())
	_ = cmd.Wait()
	require.False(t, o.Status("bitwindowd").Running)
}
