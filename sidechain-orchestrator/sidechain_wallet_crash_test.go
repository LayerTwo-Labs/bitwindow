package orchestrator

import (
	"os"
	"path/filepath"
	"strings"
	"testing"

	"github.com/stretchr/testify/require"
)

// writeFiles puts each name in dir with its content.
func writeFiles(t *testing.T, dir string, files map[string]string) {
	t.Helper()
	require.NoError(t, os.MkdirAll(dir, 0o755))
	for name, content := range files {
		require.NoError(t, os.WriteFile(filepath.Join(dir, name), []byte(content), 0o644))
	}
}

// filesByContent maps each content in dir to the names that hold it.
func filesByContent(t *testing.T, dir string) map[string][]string {
	t.Helper()
	entries, err := os.ReadDir(dir)
	require.NoError(t, err)
	found := map[string][]string{}
	for _, entry := range entries {
		content := readState(t, filepath.Join(dir, entry.Name()))
		found[content] = append(found[content], entry.Name())
	}
	return found
}

// requireCoinFiles checks that live holds the coin file of the wallet that
// starts, and that each other coin file is on disk one time, at its own
// parked name.
func requireCoinFiles(t *testing.T, dir, live string, parked map[string]string) {
	t.Helper()
	require.Equal(t, live, readState(t, filepath.Join(dir, sidechainWalletFile)))
	found := filesByContent(t, dir)
	require.Equal(t, []string{sidechainWalletFile}, found[live])
	for content, name := range parked {
		require.Equal(t, []string{name}, found[content], "coin file %q", content)
	}
}

// Each case is the disk after a crash at one step of a switch from wallet A to
// wallet B. The next start, for B or back to A, must put the right coin file
// in place, and keep every other one.
func TestWalletSwitchRecoversFromACrashAtEachStep(t *testing.T) {
	parkedA := "wallet.mdb.network-wallet-A"
	parkedB := "wallet.mdb.network-wallet-B"
	for _, tc := range []struct {
		name  string
		files map[string]string
	}{
		{"before the park", map[string]string{walletStampFile: "A\n", sidechainWalletFile: "coins A", parkedB: "coins B"}},
		{"after the park", map[string]string{walletStampFile: "A\n", parkedA: "coins A", parkedB: "coins B"}},
		{"in the stamp write", map[string]string{walletStampFile: "", parkedA: "coins A", parkedB: "coins B"}},
		{"after the stamp", map[string]string{walletStampFile: "B\n", parkedA: "coins A", parkedB: "coins B"}},
		{"after the restore", map[string]string{walletStampFile: "B\n", parkedA: "coins A", sidechainWalletFile: "coins B"}},
	} {
		t.Run(tc.name+", then a start for B", func(t *testing.T) {
			dir := t.TempDir()
			writeFiles(t, dir, tc.files)
			require.NoError(t, alignWalletState(dir, "", "B", "A"))
			requireCoinFiles(t, dir, "coins B", map[string]string{"coins A": parkedA})
			require.Equal(t, "B\n", readState(t, filepath.Join(dir, walletStampFile)))
		})
		t.Run(tc.name+", then a start for A", func(t *testing.T) {
			dir := t.TempDir()
			writeFiles(t, dir, tc.files)
			require.NoError(t, alignWalletState(dir, "", "A", "A"))
			requireCoinFiles(t, dir, "coins A", map[string]string{"coins B": parkedB})
			require.Equal(t, "A\n", readState(t, filepath.Join(dir, walletStampFile)))
		})
	}
}

// The same steps for the first switch of an install from before the stamp: the
// coin file is the starter wallet's, and the new wallet B has none yet.
func TestFirstWalletSwitchRecoversFromACrashAtEachStep(t *testing.T) {
	parkedA := "wallet.mdb.network-wallet-A"
	for _, tc := range []struct {
		name  string
		files map[string]string
	}{
		{"before the park", map[string]string{sidechainWalletFile: "coins A"}},
		{"after the park", map[string]string{parkedA: "coins A"}},
		{"after the stamp", map[string]string{walletStampFile: "B\n", parkedA: "coins A"}},
		{"after the node made B", map[string]string{walletStampFile: "B\n", parkedA: "coins A", sidechainWalletFile: "coins B"}},
	} {
		t.Run(tc.name+", then a start for A", func(t *testing.T) {
			dir := t.TempDir()
			writeFiles(t, dir, tc.files)
			require.NoError(t, alignWalletState(dir, "", "A", "A"))
			require.Equal(t, "coins A", readState(t, filepath.Join(dir, sidechainWalletFile)))
			found := filesByContent(t, dir)
			require.Equal(t, []string{sidechainWalletFile}, found["coins A"])
			if names, ok := found["coins B"]; ok {
				require.Equal(t, []string{"wallet.mdb.network-wallet-B"}, names)
			}
		})
		t.Run(tc.name+", then a start for B", func(t *testing.T) {
			dir := t.TempDir()
			writeFiles(t, dir, tc.files)
			require.NoError(t, alignWalletState(dir, "", "B", "A"))
			found := filesByContent(t, dir)
			require.Equal(t, []string{parkedA}, found["coins A"])
			if names, ok := found["coins B"]; ok {
				require.Equal(t, []string{sidechainWalletFile}, names)
			}
		})
	}
}

// Each case is the disk after a crash at one step of an eCash network switch
// from betanet to ecash, with wallet A on both networks.
func TestECashSwitchRecoversFromACrashAtEachStep(t *testing.T) {
	park := func(name, network string) string { return name + ".network-ecash-" + network }
	for _, tc := range []struct {
		name  string
		files map[string]string
	}{
		{"before the park", map[string]string{
			ecashStampFile: "betanet\n", "data.mdb": "chain betanet", sidechainWalletFile: "coins betanet", walletStampFile: "A\n",
			park("data.mdb", "ecash"): "chain ecash", park(sidechainWalletFile, "ecash"): "coins ecash", park(walletStampFile, "ecash"): "A\n",
		}},
		{"in the park", map[string]string{
			ecashStampFile: "betanet\n", park("data.mdb", "betanet"): "chain betanet", sidechainWalletFile: "coins betanet", walletStampFile: "A\n",
			park("data.mdb", "ecash"): "chain ecash", park(sidechainWalletFile, "ecash"): "coins ecash", park(walletStampFile, "ecash"): "A\n",
		}},
		{"after the park", map[string]string{
			ecashStampFile: "betanet\n", park("data.mdb", "betanet"): "chain betanet", park(sidechainWalletFile, "betanet"): "coins betanet", park(walletStampFile, "betanet"): "A\n",
			park("data.mdb", "ecash"): "chain ecash", park(sidechainWalletFile, "ecash"): "coins ecash", park(walletStampFile, "ecash"): "A\n",
		}},
		{"in the restore", map[string]string{
			ecashStampFile: "ecash\n", park("data.mdb", "betanet"): "chain betanet", park(sidechainWalletFile, "betanet"): "coins betanet", park(walletStampFile, "betanet"): "A\n",
			"data.mdb": "chain ecash", park(sidechainWalletFile, "ecash"): "coins ecash", park(walletStampFile, "ecash"): "A\n",
		}},
	} {
		for _, network := range []string{"ecash", "betanet"} {
			other := map[string]string{"ecash": "betanet", "betanet": "ecash"}[network]
			t.Run(tc.name+", then a start on "+network, func(t *testing.T) {
				dir := t.TempDir()
				writeFiles(t, dir, tc.files)
				require.NoError(t, alignECashState(dir, network))
				require.NoError(t, alignWalletState(dir, network, "A", "A"))

				require.Equal(t, "chain "+network, readState(t, filepath.Join(dir, "data.mdb")))
				found := filesByContent(t, dir)
				require.Equal(t, []string{sidechainWalletFile}, found["coins "+network])
				require.Equal(t, []string{park(sidechainWalletFile, other)}, found["coins "+other])
				require.Equal(t, []string{park("data.mdb", other)}, found["chain "+other])
				for _, names := range found {
					for _, name := range names {
						require.False(t, strings.Contains(name, "ecash-unstamped"), name)
					}
				}
			})
		}
	}
}
