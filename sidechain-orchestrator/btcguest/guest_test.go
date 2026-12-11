package btcguest

import (
	"context"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"strconv"
	"testing"
	"time"

	"github.com/stretchr/testify/require"

	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/instance"
)

func enable(t *testing.T) {
	t.Helper()
	t.Setenv(BinEnv, "/opt/bitcoin/bitcoind")
	t.Setenv(CoinShiftBinEnv, "/opt/coinshift/coinshift_app")
}

func TestArgs(t *testing.T) {
	enable(t)
	t.Setenv(instance.PortOffsetEnv, "1000")
	dir := t.TempDir()

	g, ok := FromEnv("regtest", dir)
	require.True(t, ok)
	datadir := filepath.Join(dir, "btc-guest")
	require.Equal(t, datadir, g.Datadir())
	require.Equal(t, "http://127.0.0.1:19843", g.RPCURL())
	require.Equal(t, filepath.Join(datadir, "regtest", ".cookie"), g.CookieFile())
	require.Equal(t, []string{
		"-regtest",
		"-datadir=" + datadir,
		"-port=19844",
		"-listen=0",
		"-connect=0",
		"-dnsseed=0",
		"-fixedseeds=0",
		"-listenonion=0",
		"-rpcport=19843",
		"-rpcbind=127.0.0.1",
		"-rpcallowip=127.0.0.1",
		"-server",
		"-txindex",
		"-printtoconsole=0",
		"-blockversion=1129531185",
		"-fallbackfee=0.0002",
		"-maxtipage=2000000000",
	}, g.Args())
}

func TestArgsWithoutOffset(t *testing.T) {
	enable(t)
	t.Setenv(instance.PortOffsetEnv, "")
	g, ok := FromEnv("regtest", t.TempDir())
	require.True(t, ok)
	require.Equal(t, "http://127.0.0.1:18843", g.RPCURL())
	require.Contains(t, g.Args(), "-port=18844")
}

func TestDisabledOffRegtest(t *testing.T) {
	enable(t)
	for _, network := range []string{"signet", "mainnet", "forknet", ""} {
		_, ok := FromEnv(network, t.TempDir())
		require.False(t, ok, network)
	}
}

func TestDisabledWithoutEnv(t *testing.T) {
	for name, unset := range map[string]string{"guest": BinEnv, "coinshift": CoinShiftBinEnv} {
		t.Run(name, func(t *testing.T) {
			enable(t)
			t.Setenv(unset, "")
			_, ok := FromEnv("regtest", t.TempDir())
			require.False(t, ok)
		})
	}
	enable(t)
	_, ok := FromEnv("regtest", "")
	require.False(t, ok, "no BitWindow datadir")
}

func TestWipeRefusesOutsideOrSymlink(t *testing.T) {
	ctx := context.Background()

	t.Run("deletes a plain datadir", func(t *testing.T) {
		root := t.TempDir()
		g := New("bitcoind", root, "")
		require.NoError(t, os.MkdirAll(filepath.Join(g.Datadir(), "regtest", "blocks"), 0o755))
		require.NoError(t, g.Wipe(ctx))
		_, err := os.Stat(g.Datadir())
		require.True(t, os.IsNotExist(err))
	})

	t.Run("refuses a symlinked datadir", func(t *testing.T) {
		root := t.TempDir()
		elsewhere := filepath.Join(t.TempDir(), "chain")
		require.NoError(t, os.MkdirAll(filepath.Join(elsewhere, "regtest"), 0o755))
		g := New("bitcoind", root, "")
		require.NoError(t, os.Symlink(elsewhere, g.Datadir()))
		require.Error(t, g.Wipe(ctx))
		_, err := os.Stat(filepath.Join(elsewhere, "regtest"))
		require.NoError(t, err)
	})

	t.Run("refuses a datadir outside the root", func(t *testing.T) {
		g := New("bitcoind", t.TempDir(), "")
		g.datadir = filepath.Join(t.TempDir(), DirName)
		require.NoError(t, os.MkdirAll(g.datadir, 0o755))
		require.Error(t, g.Wipe(ctx))
		_, err := os.Stat(g.datadir)
		require.NoError(t, err)
	})

	t.Run("refuses another dir name", func(t *testing.T) {
		root := t.TempDir()
		g := New("bitcoind", root, "")
		g.datadir = filepath.Join(root, "blocks")
		require.NoError(t, os.MkdirAll(g.datadir, 0o755))
		require.Error(t, g.Wipe(ctx))
	})
}

func TestMineNeedsABlock(t *testing.T) {
	g := New("bitcoind", t.TempDir(), "")
	_, err := g.Mine(context.Background(), 0)
	require.ErrorContains(t, err, "at least 1")
}

// writePid puts pid in the guest's pid file.
func writePid(t *testing.T, g *Guest, pid int) {
	t.Helper()
	require.NoError(t, os.MkdirAll(filepath.Dir(g.pidFile()), 0o755))
	require.NoError(t, os.WriteFile(g.pidFile(), []byte(strconv.Itoa(pid)+"\n"), 0o644))
}

// fakeGuest runs a process with the guest's -datadir on its command line.
func fakeGuest(t *testing.T, g *Guest) int {
	t.Helper()
	cmd := exec.Command("sh", "-c", "while :; do sleep 1; done", "bitcoind", "-datadir="+g.datadir)
	require.NoError(t, cmd.Start())
	t.Cleanup(func() {
		_ = cmd.Process.Kill()
		_ = cmd.Wait()
	})
	return cmd.Process.Pid
}

func TestUpFollowsThePidFile(t *testing.T) {
	g := New("/opt/bitcoin/bitcoind", t.TempDir(), t.TempDir())
	ctx := context.Background()
	require.False(t, g.up(ctx))
	writePid(t, g, fakeGuest(t, g))
	// the kernel fills in the command line just after exec returns
	require.Eventually(t, func() bool { return g.up(ctx) }, 5*time.Second, 10*time.Millisecond,
		"a live pid means a guest that is still warming up")
}

func TestUpIgnoresAReusedPid(t *testing.T) {
	if runtime.GOOS != "linux" {
		t.Skip("needs /proc")
	}
	g := New("/opt/bitcoin/bitcoind", t.TempDir(), t.TempDir())
	writePid(t, g, os.Getpid())
	require.False(t, g.up(context.Background()), "a live pid of another program is a stale pid file")
}

func TestStopIgnoresAStalePidFile(t *testing.T) {
	g := New("/opt/bitcoin/bitcoind", t.TempDir(), t.TempDir())
	dead := exec.Command(os.Args[0], "-test.run=^$")
	require.NoError(t, dead.Run())
	writePid(t, g, dead.Process.Pid)

	start := time.Now()
	require.NoError(t, g.Stop(context.Background()))
	require.Less(t, time.Since(start), 5*time.Second)
}
