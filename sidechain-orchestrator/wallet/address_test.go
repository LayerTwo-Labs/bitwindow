package wallet

import (
	"context"
	"testing"

	"github.com/btcsuite/btcd/chaincfg"
	"github.com/stretchr/testify/require"
)

const (
	mainnetSegwitAddress = "bc1qw508d6qejxtdg4y5r3zarvary0c5xw7kv8f3t4"
	mainnetLegacyAddress = "1A1zP1eP5QGefi2DMPTfTL5SLmv7DivfNa"
	testnetSegwitAddress = "tb1qw508d6qejxtdg4y5r3zarvary0c5xw7kxpjzsx"
	regtestSegwitAddress = "bcrt1qw508d6qejxtdg4y5r3zarvary0c5xw7kygt080"
)

func TestDecodeAddressRefusesAnotherNetwork(t *testing.T) {
	cases := []struct {
		name    string
		address string
		net     *chaincfg.Params
		ok      bool
	}{
		{"regtest segwit on regtest", regtestSegwitAddress, &chaincfg.RegressionNetParams, true},
		{"mainnet segwit on regtest", mainnetSegwitAddress, &chaincfg.RegressionNetParams, false},
		{"testnet segwit on regtest", testnetSegwitAddress, &chaincfg.RegressionNetParams, false},
		{"mainnet legacy on regtest", mainnetLegacyAddress, &chaincfg.RegressionNetParams, false},
		{"testnet segwit on mainnet", testnetSegwitAddress, &chaincfg.MainNetParams, false},
		{"regtest segwit on signet", regtestSegwitAddress, &chaincfg.SigNetParams, false},
		{"mainnet segwit on mainnet", mainnetSegwitAddress, &chaincfg.MainNetParams, true},
		{"mainnet legacy on mainnet", mainnetLegacyAddress, &chaincfg.MainNetParams, true},
		{"testnet segwit on signet", testnetSegwitAddress, &chaincfg.SigNetParams, true},
	}
	for _, c := range cases {
		t.Run(c.name, func(t *testing.T) {
			addr, err := DecodeAddress(c.address, c.net)
			if c.ok {
				require.NoError(t, err)
				require.Equal(t, c.address, addr.EncodeAddress())
				return
			}
			require.Error(t, err)
			require.Nil(t, addr)
		})
	}
}

func TestElectrumCreatePSBTRefusesAnAddressOfAnotherNetwork(t *testing.T) {
	p, fake, w, addr := newElectrumFixture(t)
	fake.stats[addr] = EsploraAddressStats{
		Address:    addr,
		ChainStats: EsploraTxoStats{FundedTxoCount: 1, FundedTxoSum: 200_000, TxCount: 1},
	}
	fake.utxos[addr] = []EsploraUTXO{{
		TxID: "4444444444444444444444444444444444444444444444444444444444444444",
		Vout: 0, Value: 200_000,
		Status: EsploraStatus{Confirmed: true, BlockHeight: 100},
	}}

	for _, dest := range []string{mainnetSegwitAddress, regtestSegwitAddress} {
		t.Run(dest, func(t *testing.T) {
			psbt, err := p.CreatePSBT(context.Background(), w.ID, SendRequest{
				DestinationsSats: map[string]int64{dest: 50_000},
				FeeRateSatPerVB:  2,
			})
			require.ErrorContains(t, err, "is not a signet address")
			require.Empty(t, psbt)
		})
	}
}

func TestBuildUnsignedTransactionRefusesAnAddressOfAnotherNetwork(t *testing.T) {
	_, err := BuildUnsignedTransaction(
		[]RawInput{{TxID: "aa00000000000000000000000000000000000000000000000000000000000001", Vout: 0}},
		[]TxOutSpec{{Address: testnetSegwitAddress, AmountBTC: 0.5}},
		&chaincfg.MainNetParams,
	)
	require.ErrorContains(t, err, "is not a mainnet address")
}

func TestAddressUnspentRefusesAnAddressOfAnotherNetwork(t *testing.T) {
	f := newAddressUnspentFixture(t)
	_, _, err := f.backend.AddressUnspent(context.Background(), mainnetSegwitAddress)
	require.ErrorContains(t, err, "is not a signet address")
	_, err = f.backend.AddressSpends(context.Background(), mainnetSegwitAddress)
	require.ErrorContains(t, err, "is not a signet address")
}
