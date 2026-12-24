package commands

import (
	"context"
	"flag"
	"io"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"testing"

	pb "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/walletmanager/v1"
	"github.com/btcsuite/btcd/btcutil/psbt"
	"github.com/stretchr/testify/require"
	"github.com/urfave/cli/v2"
)

const signTestWarning = "This transaction spends a coin of another network."

func newSignTestContext(t *testing.T, f *psbtTestFlow, args ...string) *cli.Context {
	t.Helper()
	set := flag.NewFlagSet("sign-psbt", flag.ContinueOnError)
	for _, value := range walletSignPSBTCommand.Flags {
		require.NoError(t, value.Apply(set))
	}
	require.NoError(t, set.Parse(args))
	ctx := cli.NewContext(f.app, set, nil)
	ctx.Context = context.Background()
	return ctx
}

func newSignTestFlow(t *testing.T, args ...string) (*psbtTestFlow, *cli.Context, psbtTestPackets, string) {
	t.Helper()
	packets := newPSBTTestPackets(t)
	dir := t.TempDir()
	input, output := filepath.Join(dir, "unsigned.psbt"), filepath.Join(dir, "signed.psbt")
	writePSBTTestPacket(t, input, packets.original, true)
	f := newPSBTTestFlow(t)
	setPSBTMultisig(f)
	f.daemon.wallets.Wallets[0].Multisig.Cosigners[0].Held = true
	f.daemon.wallets.Wallets[0].Multisig.Cosigners[1].Held = true
	f.daemon.signedPSBT = packets.complete
	f.daemon.preview.WarningMessage = signTestWarning
	f.daemon.preview.Outputs[0].Address = psbtTestAddress
	for index, output := range f.daemon.preview.Outputs {
		output.Index = int32(index)
	}
	ctx := newSignTestContext(t, f, append([]string{"--psbt-in", input, "--psbt-out", output}, args...)...)
	return f, ctx, packets, output
}

func TestWalletSignPSBTCommandIsPublic(t *testing.T) {
	app := &cli.App{Commands: []*cli.Command{walletCommand}, Writer: io.Discard, ErrWriter: io.Discard}
	require.ErrorContains(t, app.Run([]string{"drivechain-cli", "wallet", "sign-psbt"}), "psbt-in")
}

func TestWalletSignPSBTChecksInputsBeforeWalletCalls(t *testing.T) {
	f, ctx, packets, path := newSignTestFlow(t, "--yes")
	packet, err := psbt.NewFromRawBytes(strings.NewReader(packets.original), true)
	require.NoError(t, err)
	packet.Inputs[0].WitnessUtxo = nil
	text, err := packet.B64Encode()
	require.NoError(t, err)
	writePSBTTestPacket(t, ctx.String("psbt-in"), text, true)

	require.ErrorContains(t, runWalletSignPSBT(ctx, f.client), "PSBT input 0 has no previous-output data")

	require.Empty(t, f.daemon.calls)
	require.Empty(t, f.output.String())
	require.NoFileExists(t, path)
}

func TestWalletSignPSBTShowsThePreviewBeforeApproval(t *testing.T) {
	f, ctx, packets, path := newSignTestFlow(t)
	ctx.App.Reader = psbtReaderFunc(func(p []byte) (int, error) {
		require.Nil(t, f.daemon.signed)
		text := f.output.String()
		for _, value := range []string{
			"Wallet: active-wallet", "Output 0: 100000001 satoshis", "Address: " + psbtTestAddress,
			"Output 1: 0 satoshis", "OP_RETURN data: " + strconv.Quote(psbtTestReceiveAddress),
			"Output 2: 10000 satoshis", "Script: 0014deadbeef", "Network fee: 452 satoshis",
		} {
			require.Contains(t, text, value)
		}
		warning := strings.Index(text, "Warning: "+signTestWarning)
		prompt := strings.Index(text, "Sign this PSBT with the local wallet keys? [y/N]")
		require.GreaterOrEqual(t, warning, 0)
		require.Greater(t, prompt, warning)
		return copy(p, "yes\n"), nil
	})

	require.NoError(t, runWalletSignPSBT(ctx, f.client))

	require.Equal(t, "active-wallet", f.daemon.decoded.WalletId)
	require.Equal(t, f.daemon.decoded.Input, f.daemon.signed.PsbtBase64)
	require.Equal(t, packets.original, f.daemon.signed.PsbtBase64)
	require.Equal(t, "active-wallet", f.daemon.signed.WalletId)
	packet, err := readPSBTFile(path)
	require.NoError(t, err)
	require.Equal(t, packets.complete, packet)
	info, err := os.Stat(path)
	require.NoError(t, err)
	require.Equal(t, os.FileMode(0o600), info.Mode().Perm())
	require.Nil(t, f.daemon.finalized)
	require.Nil(t, f.daemon.broadcast)
	require.Contains(t, f.output.String(), "The command did not broadcast the transaction.")
}

func TestWalletSignPSBTReadsBase64WithAnExplicitWallet(t *testing.T) {
	f, ctx, packets, path := newSignTestFlow(t, "--yes", "other-wallet")
	writePSBTTestPacket(t, ctx.String("psbt-in"), packets.original, false)
	ctx.App.Reader = psbtErrorReader{}

	require.NoError(t, runWalletSignPSBT(ctx, f.client))

	require.Equal(t, "other-wallet", f.daemon.decoded.WalletId)
	require.Equal(t, "other-wallet", f.daemon.signed.WalletId)
	require.Equal(t, packets.original, f.daemon.signed.PsbtBase64)
	require.NotContains(t, f.daemon.calls, "status")
	require.NotContains(t, f.output.String(), "[y/N]")
	require.Contains(t, f.output.String(), "Warning: "+signTestWarning)
	packet, err := readPSBTFile(path)
	require.NoError(t, err)
	require.Equal(t, packets.complete, packet)
}

func TestWalletSignPSBTKeepsWarningText(t *testing.T) {
	for _, message := range []string{"", strings.Repeat(signTestWarning+" ", 4)} {
		t.Run(strconv.Quote(message), func(t *testing.T) {
			f, ctx, _, _ := newSignTestFlow(t, "--yes")
			f.daemon.preview.WarningMessage = message
			require.NoError(t, runWalletSignPSBT(ctx, f.client))
			if message == "" {
				require.NotContains(t, f.output.String(), "Warning:")
			} else {
				require.Contains(t, f.output.String(), "Warning: "+message+"\n")
			}
		})
	}
}

func TestWalletSignPSBTChecksApproval(t *testing.T) {
	for _, answer := range []string{"y\n", "YES\n", " yes \n", "no\n", "\n", ""} {
		t.Run(strconv.Quote(answer), func(t *testing.T) {
			f, ctx, _, path := newSignTestFlow(t)
			ctx.App.Reader = strings.NewReader(answer)
			err := runWalletSignPSBT(ctx, f.client)
			if strings.EqualFold(strings.TrimSpace(answer), "y") || strings.EqualFold(strings.TrimSpace(answer), "yes") {
				require.NoError(t, err)
				require.NotNil(t, f.daemon.signed)
			} else {
				require.Error(t, err)
				require.Nil(t, f.daemon.signed)
				_, err := os.Stat(path)
				require.ErrorIs(t, err, os.ErrNotExist)
			}
			require.Nil(t, f.daemon.broadcast)
		})
	}
}

func TestWalletSignPSBTRejectsUnsupportedWallets(t *testing.T) {
	for _, walletType := range []pb.WalletType{
		pb.WalletType_WALLET_TYPE_ENFORCER, pb.WalletType_WALLET_TYPE_UNSPECIFIED,
	} {
		t.Run(walletType.String(), func(t *testing.T) {
			f, ctx, _, _ := newSignTestFlow(t, "--yes")
			f.daemon.wallets.Wallets[0].WalletType = walletType
			require.ErrorContains(t, runWalletSignPSBT(ctx, f.client), "Electrum or Bitcoin Core wallet")
			require.Nil(t, f.daemon.decoded)
			require.Nil(t, f.daemon.signed)
		})
	}
}

func TestWalletSignPSBTRejectsCoreWalletsWithoutLocalKeys(t *testing.T) {
	cases := map[string]struct {
		watchOnly    bool
		hardwareType string
		fingerprint  string
	}{
		"watch-only":           {watchOnly: true},
		"hardware device":      {hardwareType: "ledger"},
		"hardware fingerprint": {fingerprint: "12345678"},
	}
	for name, tc := range cases {
		t.Run(name, func(t *testing.T) {
			f, ctx, packets, path := newSignTestFlow(t, "--yes")
			selected := f.daemon.wallets.Wallets[0]
			selected.WalletType = pb.WalletType_WALLET_TYPE_BITCOIN_CORE
			selected.Multisig = nil
			selected.WatchOnly = tc.watchOnly
			selected.HardwareDeviceType = tc.hardwareType
			selected.HardwareFingerprint = tc.fingerprint
			f.daemon.signedPSBT = packets.original

			require.ErrorContains(t, runWalletSignPSBT(ctx, f.client), "local private keys")
			require.Nil(t, f.daemon.decoded)
			require.Nil(t, f.daemon.signed)
			require.NoFileExists(t, path)
		})
	}
}

func TestWalletSignPSBTKeepsPartialElectrumSignatures(t *testing.T) {
	f, ctx, packets, path := newSignTestFlow(t, "--yes")
	f.daemon.wallets.Wallets[0].WatchOnly = false
	f.daemon.wallets.Wallets[0].Multisig.Cosigners[1].Held = false
	f.daemon.signedPSBT = packets.first

	require.NoError(t, runWalletSignPSBT(ctx, f.client))
	stored, err := readPSBTFile(path)
	require.NoError(t, err)
	require.Equal(t, packets.first, stored)
	require.Nil(t, f.daemon.finalized)
	require.Nil(t, f.daemon.broadcast)
}

func TestWalletSignPSBTReturnsRPCFailures(t *testing.T) {
	for _, stage := range []string{"status", "wallets", "decode", "sign"} {
		t.Run(stage, func(t *testing.T) {
			f, ctx, _, path := newSignTestFlow(t, "--yes")
			f.daemon.fail = stage
			require.ErrorContains(t, runWalletSignPSBT(ctx, f.client), "RPC failed")
			require.Nil(t, f.daemon.broadcast)
			_, err := os.Stat(path)
			require.ErrorIs(t, err, os.ErrNotExist)
		})
	}
}

func TestWalletSignPSBTReturnsInputAndFileFailures(t *testing.T) {
	for _, failure := range []string{"missing input", "invalid input", "missing output directory", "approval", "signed data"} {
		t.Run(failure, func(t *testing.T) {
			f, ctx, _, path := newSignTestFlow(t)
			switch failure {
			case "missing input":
				require.NoError(t, os.Remove(ctx.String("psbt-in")))
			case "invalid input":
				require.NoError(t, os.WriteFile(ctx.String("psbt-in"), []byte("invalid"), 0o600))
			case "missing output directory":
				require.NoError(t, ctx.Set("psbt-out", filepath.Join(path, "missing", "signed.psbt")))
			case "approval":
				ctx.App.Reader = psbtErrorReader{}
			case "signed data":
				f.daemon.signedPSBT = "invalid base64"
			}
			require.Error(t, runWalletSignPSBT(ctx, f.client))
			require.Nil(t, f.daemon.broadcast)
		})
	}
}

func TestWalletSignPSBTReturnsOutputFailures(t *testing.T) {
	for _, failAt := range []int{1, 2, 3, 4} {
		t.Run(strconv.Itoa(failAt), func(t *testing.T) {
			f, ctx, _, path := newSignTestFlow(t)
			ctx.App.Writer = &psbtErrorWriter{failAt: failAt}
			err := runWalletSignPSBT(ctx, f.client)
			require.ErrorContains(t, err, "write failed")
			if failAt < 4 {
				require.Nil(t, f.daemon.signed)
			} else {
				require.NotNil(t, f.daemon.signed)
				_, err := readPSBTFile(path)
				require.NoError(t, err)
			}
			require.Nil(t, f.daemon.broadcast)
		})
	}
}

func TestWalletSignPSBTKeepsAnOldOutputFile(t *testing.T) {
	for _, afterPreview := range []bool{false, true} {
		t.Run(strconv.FormatBool(afterPreview), func(t *testing.T) {
			f, ctx, _, path := newSignTestFlow(t)
			old := []byte("old file")
			if afterPreview {
				ctx.App.Reader = psbtReaderFunc(func(p []byte) (int, error) {
					require.NoError(t, os.WriteFile(path, old, 0o600))
					return copy(p, "yes\n"), nil
				})
			} else {
				require.NoError(t, os.WriteFile(path, old, 0o600))
			}
			require.Error(t, runWalletSignPSBT(ctx, f.client))
			actual, err := os.ReadFile(path)
			require.NoError(t, err)
			require.Equal(t, old, actual)
			if !afterPreview {
				require.Empty(t, f.daemon.calls)
			}
			require.Nil(t, f.daemon.broadcast)
		})
	}
}

func TestWalletSignPSBTRejectsAnIncompletePreview(t *testing.T) {
	for name, change := range map[string]func(*pb.DecodeTransactionResponse){
		"raw transaction": func(p *pb.DecodeTransactionResponse) { p.IsPsbt = false },
		"unknown fee":     func(p *pb.DecodeTransactionResponse) { p.HasFee = false },
		"negative fee":    func(p *pb.DecodeTransactionResponse) { p.FeeSats = -1 },
		"script hex":      func(p *pb.DecodeTransactionResponse) { p.Outputs[0].ScriptPubkeyHex = "xx" },
		"return data":     func(p *pb.DecodeTransactionResponse) { p.Outputs[1].ScriptPubkeyHex = "6a4c" },
	} {
		t.Run(name, func(t *testing.T) {
			f, ctx, _, _ := newSignTestFlow(t, "--yes")
			change(f.daemon.preview)
			require.Error(t, runWalletSignPSBT(ctx, f.client))
			require.Nil(t, f.daemon.signed)
		})
	}
}
