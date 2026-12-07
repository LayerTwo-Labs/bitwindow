package wallet

import (
	"bytes"
	"context"
	"encoding/hex"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/btcsuite/btcd/btcec/v2"
	"github.com/btcsuite/btcd/btcutil"
	"github.com/btcsuite/btcd/chaincfg"
	"github.com/btcsuite/btcd/txscript"
	"github.com/btcsuite/btcd/wire"
	"github.com/rs/zerolog"
	"github.com/stretchr/testify/require"
)

type addressUnspentFixture struct {
	backend *ElectrumBackend
	fake    *fakeEsplora
	address string
	prevID  string
}

// newAddressUnspentFixture funds an uncompressed p2pkh address with one tx
// that holds 150_000 sats at vout 0 and 250_000 sats at vout 1.
func newAddressUnspentFixture(t *testing.T) addressUnspentFixture {
	t.Helper()
	net := &chaincfg.SigNetParams
	priv, err := btcec.NewPrivateKey()
	require.NoError(t, err)
	addr, err := btcutil.NewAddressPubKeyHash(btcutil.Hash160(priv.PubKey().SerializeUncompressed()), net)
	require.NoError(t, err)
	script, err := txscript.PayToAddrScript(addr)
	require.NoError(t, err)

	prev := wire.NewMsgTx(2)
	prev.AddTxIn(wire.NewTxIn(&wire.OutPoint{Index: 1}, nil, nil))
	prev.AddTxOut(wire.NewTxOut(150_000, script))
	prev.AddTxOut(wire.NewTxOut(250_000, script))
	var buf bytes.Buffer
	require.NoError(t, prev.Serialize(&buf))

	fake := newFakeEsplora()
	prevID := prev.TxHash().String()
	fake.hexByID[prevID] = hex.EncodeToString(buf.Bytes())

	return addressUnspentFixture{
		backend: NewElectrumBackend(newTestService(t), fake, StaticParams(net), zerolog.Nop()),
		fake:    fake,
		address: addr.EncodeAddress(),
		prevID:  prevID,
	}
}

func (f addressUnspentFixture) serve(utxos ...EsploraUTXO) {
	f.fake.utxos[f.address] = utxos
}

func TestAddressUnspentReadsValuesFromTheRawTx(t *testing.T) {
	f := newAddressUnspentFixture(t)
	f.serve(
		EsploraUTXO{TxID: f.prevID, Vout: 0, Value: 150_000, Status: EsploraStatus{Confirmed: true, BlockHeight: 100}},
		EsploraUTXO{TxID: f.prevID, Vout: 1, Value: 250_000, Status: EsploraStatus{Confirmed: true, BlockHeight: 100}},
	)

	utxos, tip, err := f.backend.AddressUnspent(context.Background(), f.address)
	require.NoError(t, err)
	require.Equal(t, 110, tip)
	require.Len(t, utxos, 2)
	require.InDelta(t, 0.0015, utxos[0].Amount, 1e-12)
	require.InDelta(t, 0.0025, utxos[1].Amount, 1e-12)
	require.Equal(t, 11, utxos[0].Confirmations)
}

func TestAddressUnspentKeepsTheConfirmedHeight(t *testing.T) {
	f := newAddressUnspentFixture(t)
	f.serve(EsploraUTXO{
		TxID: f.prevID, Vout: 0, Value: 150_000,
		Status: EsploraStatus{Confirmed: true, BlockHeight: 112},
	})

	utxos, tip, err := f.backend.AddressUnspent(t.Context(), f.address)
	require.NoError(t, err)
	require.Len(t, utxos, 1)
	require.Equal(t, 112, tip)
	require.Equal(t, 1, utxos[0].Confirmations)
}

func TestAddressUnspentIgnoresALowServerValue(t *testing.T) {
	f := newAddressUnspentFixture(t)
	f.serve(
		EsploraUTXO{TxID: f.prevID, Vout: 0, Value: 1_000, Status: EsploraStatus{Confirmed: true, BlockHeight: 100}},
		EsploraUTXO{TxID: f.prevID, Vout: 1, Value: 2_000, Status: EsploraStatus{Confirmed: true, BlockHeight: 100}},
	)

	utxos, _, err := f.backend.AddressUnspent(context.Background(), f.address)
	require.NoError(t, err)
	require.Len(t, utxos, 2)
	require.InDelta(t, 0.0015, utxos[0].Amount, 1e-12)
	require.InDelta(t, 0.0025, utxos[1].Amount, 1e-12)
}

func TestAddressUnspentRefusesABadServer(t *testing.T) {
	other := wire.NewMsgTx(2)
	other.AddTxIn(wire.NewTxIn(&wire.OutPoint{Index: 2}, nil, nil))
	other.AddTxOut(wire.NewTxOut(150_000, []byte{txscript.OP_TRUE}))
	var otherBuf bytes.Buffer
	require.NoError(t, other.Serialize(&otherBuf))

	tests := []struct {
		name  string
		setup func(f addressUnspentFixture)
		want  string
	}{
		{
			name: "raw tx hashes to another txid",
			setup: func(f addressUnspentFixture) {
				f.fake.hexByID[f.prevID] = hex.EncodeToString(otherBuf.Bytes())
				f.serve(EsploraUTXO{TxID: f.prevID, Vout: 0, Value: 150_000})
			},
			want: "server answered tx",
		},
		{
			name: "vout out of range",
			setup: func(f addressUnspentFixture) {
				f.serve(EsploraUTXO{TxID: f.prevID, Vout: 2, Value: 150_000})
			},
			want: "has no output 2",
		},
		{
			name: "output pays another script",
			setup: func(f addressUnspentFixture) {
				otherID := other.TxHash().String()
				f.fake.hexByID[otherID] = hex.EncodeToString(otherBuf.Bytes())
				f.serve(EsploraUTXO{TxID: otherID, Vout: 0, Value: 150_000})
			},
			want: "does not pay the address",
		},
		{
			name: "raw tx is missing",
			setup: func(f addressUnspentFixture) {
				delete(f.fake.hexByID, f.prevID)
				f.serve(EsploraUTXO{TxID: f.prevID, Vout: 0, Value: 150_000})
			},
			want: "not found",
		},
	}

	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			f := newAddressUnspentFixture(t)
			tt.setup(f)

			_, _, err := f.backend.AddressUnspent(context.Background(), f.address)
			require.ErrorContains(t, err, tt.want)
		})
	}
}

func TestAddressSpendsListsEachSpentOutputOfTheAddress(t *testing.T) {
	f := newAddressUnspentFixture(t)
	f.fake.txs[f.address] = []EsploraTx{
		{TxID: "sweep", Vin: []EsploraVin{
			{TxID: "funding-a", Vout: 1, Prevout: &EsploraVout{ScriptPubKeyAddress: f.address, Value: 60_000}},
			{TxID: "other", Vout: 0, Prevout: &EsploraVout{ScriptPubKeyAddress: "another-address", Value: 5_000}},
			{TxID: "funding-b", Vout: 0, Prevout: &EsploraVout{ScriptPubKeyAddress: f.address, Value: 40_000}},
		}},
		{TxID: "funding-a", Vin: []EsploraVin{{TxID: "parent", Prevout: &EsploraVout{ScriptPubKeyAddress: "another-address"}}}},
		{TxID: "coinbase", Vin: []EsploraVin{{IsCoinbase: true}}},
	}

	spent, err := f.backend.AddressSpends(t.Context(), f.address)
	require.NoError(t, err)
	require.Equal(t, []SpentOutput{
		{TxID: "funding-a", Vout: 1, ValueSats: 60_000, SpentBy: "sweep"},
		{TxID: "funding-b", Vout: 0, ValueSats: 40_000, SpentBy: "sweep"},
	}, spent)

	_, err = f.backend.AddressSpends(t.Context(), "not-an-address")
	require.ErrorContains(t, err, "not valid on this network")
}

func TestAddressSpendsGivesTheBlockOfEachSpend(t *testing.T) {
	f := newAddressUnspentFixture(t)
	f.fake.txs[f.address] = []EsploraTx{
		{TxID: "in-mempool", Vin: []EsploraVin{
			{TxID: "funding-a", Vout: 0, Prevout: &EsploraVout{ScriptPubKeyAddress: f.address, Value: 60_000}},
		}},
		{TxID: "in-block", Status: EsploraStatus{Confirmed: true, BlockHeight: 812}, Vin: []EsploraVin{
			{TxID: "funding-b", Vout: 1, Prevout: &EsploraVout{ScriptPubKeyAddress: f.address, Value: 40_000}},
		}},
	}

	spent, err := f.backend.AddressSpends(t.Context(), f.address)
	require.NoError(t, err)
	require.Equal(t, []SpentOutput{
		{TxID: "funding-a", Vout: 0, ValueSats: 60_000, SpentBy: "in-mempool"},
		{TxID: "funding-b", Vout: 1, ValueSats: 40_000, SpentBy: "in-block", SpentByHeight: 812},
	}, spent)
}

func TestHasTransactionNeedsEveryRootToDenyIt(t *testing.T) {
	var hits int32
	holder := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		switch {
		case strings.HasSuffix(r.URL.Path, "/hex"):
			_, _ = w.Write([]byte("00"))
			return
		case strings.HasSuffix(r.URL.Path, "/tip/height"):
			_, _ = w.Write([]byte("100"))
			return
		}
		_, _ = w.Write([]byte(`{"txid":"aa","status":{"confirmed":false}}`))
	}))
	t.Cleanup(holder.Close)
	absent := countingServer(t, http.StatusNotFound, "Transaction not found", &hits)
	alsoAbsent := countingServer(t, http.StatusNotFound, "Transaction not found", &hits)
	down := countingServer(t, http.StatusServiceUnavailable, "busy", &hits)
	backend := func(roots ...string) *ElectrumBackend {
		c := NewEsploraClient(roots, zerolog.Nop())
		c.minInterval = 0
		return NewElectrumBackend(newTestService(t), c, StaticParams(&chaincfg.SigNetParams), zerolog.Nop())
	}

	found, err := backend(absent.URL, alsoAbsent.URL).HasTransaction(t.Context(), "aa")
	require.NoError(t, err)
	require.False(t, found)

	found, err = backend(absent.URL, holder.URL).HasTransaction(t.Context(), "aa")
	require.NoError(t, err)
	require.True(t, found)

	_, err = backend(absent.URL, down.URL).HasTransaction(t.Context(), "aa")
	require.Error(t, err)
}
