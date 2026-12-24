package api_faucet

import (
	"context"
	"testing"

	"connectrpc.com/connect/v2"
	pb "github.com/LayerTwo-Labs/sidesail/dc-hub/server/gen/hub/v1"
	btcpb "github.com/barebitcoin/btc-buf/gen/bitcoin/bitcoind/v1"
	btcrpc "github.com/barebitcoin/btc-buf/gen/bitcoin/bitcoind/v1/bitcoindv1connect"
	"github.com/btcsuite/btcd/btcutil"
)

type fakeBitcoind struct {
	btcrpc.BitcoinServiceClient
	sent []float64
}

func (f *fakeBitcoind) SendToAddress(_ context.Context, req *btcpb.SendToAddressRequest) (*btcpb.SendToAddressResponse, error) {
	f.sent = append(f.sent, req.Amount)
	return &btcpb.SendToAddressResponse{Txid: "txid"}, nil
}

func dispense(s *Server, amount float64) error {
	_, err := s.DispenseCoins(context.Background(), &pb.DispenseCoinsRequest{
		Destination: "bc1qdestination",
		Amount:      amount,
	})
	return err
}

func TestDispenseCoins_WindowLimit(t *testing.T) {
	bitcoind := &fakeBitcoind{}
	s := New(bitcoind)

	for range 20 {
		if err := dispense(s, 4.9); err != nil {
			t.Fatalf("dispense below the limit: %v", err)
		}
	}
	err := dispense(s, 3)
	if connect.CodeOf(err) != connect.CodeResourceExhausted {
		t.Fatalf("dispense past the limit: got %v, want ResourceExhausted", err)
	}

	if err := dispense(s, 2); err != nil {
		t.Fatalf("dispense up to the limit: %v", err)
	}
	if s.totalDispensed != MaxCoinsPer5Min*btcutil.SatoshiPerBitcoin {
		t.Fatalf("total dispensed: got %v, want %d BTC", s.totalDispensed, MaxCoinsPer5Min)
	}
	if len(bitcoind.sent) != 21 {
		t.Fatalf("sent transactions: got %d, want 21", len(bitcoind.sent))
	}
}
