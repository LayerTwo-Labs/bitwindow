package api_faucet

import (
	"context"
	"fmt"
	"net"
	"os/exec"
	"strings"
	"testing"
	"time"

	"connectrpc.com/connect/v2"
	pb "github.com/LayerTwo-Labs/sidesail/dc-hub/server/gen/hub/v1"
	coreproxy "github.com/barebitcoin/btc-buf/server"
)

// The faucet must pay every address type of the network Core runs on. Regtest
// shares its base58 version bytes with signet and testnet, so a legacy
// address here is rejected by anything that decodes against mainnet.
func TestDispenseCoins_AddressTypes(t *testing.T) {
	bitcoind, err := exec.LookPath("bitcoind")
	if err != nil {
		t.Skip("bitcoind is not installed")
	}
	bitcoinCLI, err := exec.LookPath("bitcoin-cli")
	if err != nil {
		t.Skip("bitcoin-cli is not installed")
	}

	const user, pass = "user", "pass"
	port := freePort(t)
	datadir := t.TempDir()

	node := exec.Command(bitcoind,
		"-regtest", "-datadir="+datadir,
		"-listen=0", "-fallbackfee=0.0001",
		fmt.Sprintf("-rpcport=%d", port),
		"-rpcuser="+user, "-rpcpassword="+pass,
	)
	if err := node.Start(); err != nil {
		t.Fatalf("start bitcoind: %v", err)
	}
	t.Cleanup(func() {
		_ = node.Process.Kill()
		_ = node.Wait()
	})

	cli := func(args ...string) string {
		t.Helper()
		base := []string{
			"-regtest", "-datadir=" + datadir, "-rpcwait", "-rpcwaittimeout=60",
			fmt.Sprintf("-rpcport=%d", port),
			"-rpcuser=" + user, "-rpcpassword=" + pass,
		}
		out, err := exec.Command(bitcoinCLI, append(base, args...)...).CombinedOutput()
		if err != nil {
			t.Fatalf("bitcoin-cli %s: %v: %s", strings.Join(args, " "), err, out)
		}
		return strings.TrimSpace(string(out))
	}

	cli("createwallet", "faucet")
	cli("generatetoaddress", "101", cli("getnewaddress"))

	ctx, cancel := context.WithTimeout(context.Background(), time.Minute)
	defer cancel()

	proxy, err := coreproxy.NewBitcoind(ctx, fmt.Sprintf("localhost:%d", port), user, pass)
	if err != nil {
		t.Fatalf("start core proxy: %v", err)
	}
	s := New(proxy)

	for _, addressType := range []string{"legacy", "p2sh-segwit", "bech32", "bech32m"} {
		t.Run(addressType, func(t *testing.T) {
			destination := cli("getnewaddress", "", addressType)

			res, err := s.DispenseCoins(ctx, &pb.DispenseCoinsRequest{
				Destination: destination,
				Amount:      1,
			})
			if err != nil {
				t.Fatalf("dispense to %s: %v", destination, err)
			}

			received := cli("getreceivedbyaddress", destination, "0")
			if received != "1.00000000" {
				t.Fatalf("received by %s in %s: got %s, want 1.00000000", destination, res.Txid, received)
			}
		})
	}

	t.Run("another network's address", func(t *testing.T) {
		_, err := s.DispenseCoins(ctx, &pb.DispenseCoinsRequest{
			Destination: "1BvBMSEYstWetqTFn5Au4m4GFg7xJaNVN2",
			Amount:      1,
		})
		if connect.CodeOf(err) != connect.CodeInvalidArgument {
			t.Fatalf("dispense to a mainnet address: got %v, want InvalidArgument", err)
		}
	})

	t.Run("claims", func(t *testing.T) {
		claims, err := s.ListClaims(ctx, &pb.ListClaimsRequest{})
		if err != nil {
			t.Fatalf("list claims: %v", err)
		}
		if len(claims.Transactions) != 4 {
			t.Fatalf("claims: got %d, want 4", len(claims.Transactions))
		}
		for _, claim := range claims.Transactions {
			if claim.Txid == "" || claim.Amount != 1 || claim.Time == nil {
				t.Fatalf("claim: got %v, want a txid, a time and an amount of 1", claim)
			}
		}
	})
}

func freePort(t *testing.T) int {
	t.Helper()

	listener, err := net.Listen("tcp", "localhost:0")
	if err != nil {
		t.Fatalf("find a free port: %v", err)
	}
	defer listener.Close() //nolint:errcheck

	return listener.Addr().(*net.TCPAddr).Port
}
