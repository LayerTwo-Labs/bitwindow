package utxometadata_test

import (
	"testing"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/LayerTwo-Labs/sidesail/bitwindow/server/database"
	"github.com/LayerTwo-Labs/sidesail/bitwindow/server/models/utxometadata"
)

func TestGet(t *testing.T) {
	db := database.Test(t)
	frozen := true
	labelA, labelB := "a", "b"
	require.NoError(t, utxometadata.Set(t.Context(), db, "w1", "tx:0", &frozen, &labelA))
	require.NoError(t, utxometadata.Set(t.Context(), db, "w1", "tx:1", nil, &labelB))

	t.Run("all entries", func(t *testing.T) {
		got, err := utxometadata.Get(t.Context(), db, "w1", nil)
		require.NoError(t, err)
		require.Len(t, got, 2)
		assert.True(t, got["tx:0"].IsFrozen)
		assert.Equal(t, "a", got["tx:0"].Label)
		assert.False(t, got["tx:1"].IsFrozen)
		assert.Equal(t, "b", got["tx:1"].Label)
	})

	t.Run("named entries skip unknown outpoints", func(t *testing.T) {
		got, err := utxometadata.Get(t.Context(), db, "w1", []string{"tx:1", "tx:9"})
		require.NoError(t, err)
		require.Len(t, got, 1)
		assert.Equal(t, "b", got["tx:1"].Label)
	})
}

func TestSet(t *testing.T) {
	db := database.Test(t)
	frozen, thawed := true, false
	label, relabel := "cold", "hot"

	t.Run("new entry takes defaults for nil fields", func(t *testing.T) {
		require.NoError(t, utxometadata.Set(t.Context(), db, "w1", "set:0", nil, &label))

		got, err := utxometadata.Get(t.Context(), db, "w1", []string{"set:0"})
		require.NoError(t, err)
		assert.False(t, got["set:0"].IsFrozen)
		assert.Equal(t, "cold", got["set:0"].Label)
	})

	t.Run("partial update keeps the other field", func(t *testing.T) {
		require.NoError(t, utxometadata.Set(t.Context(), db, "w1", "set:0", &frozen, nil))

		got, err := utxometadata.Get(t.Context(), db, "w1", []string{"set:0"})
		require.NoError(t, err)
		assert.True(t, got["set:0"].IsFrozen)
		assert.Equal(t, "cold", got["set:0"].Label)

		require.NoError(t, utxometadata.Set(t.Context(), db, "w1", "set:0", nil, &relabel))

		got, err = utxometadata.Get(t.Context(), db, "w1", []string{"set:0"})
		require.NoError(t, err)
		assert.True(t, got["set:0"].IsFrozen)
		assert.Equal(t, "hot", got["set:0"].Label)
	})

	t.Run("frozen outpoints follow the flag", func(t *testing.T) {
		require.NoError(t, utxometadata.Set(t.Context(), db, "w1", "set:1", &frozen, nil))

		got, err := utxometadata.FrozenOutpoints(t.Context(), db)
		require.NoError(t, err)
		assert.ElementsMatch(t, []string{"set:0", "set:1"}, got)

		require.NoError(t, utxometadata.Set(t.Context(), db, "w1", "set:0", &thawed, nil))

		got, err = utxometadata.FrozenOutpoints(t.Context(), db)
		require.NoError(t, err)
		assert.Equal(t, []string{"set:1"}, got)
	})
}

func TestWalletScope(t *testing.T) {
	db := database.Test(t)
	frozen := true
	alpha, beta := "alpha savings", "beta rent"
	require.NoError(t, utxometadata.Set(t.Context(), db, "w1", "a:0", &frozen, &alpha))
	require.NoError(t, utxometadata.Set(t.Context(), db, "w2", "b:0", nil, &beta))

	t.Run("a wallet sees its own labels and each freeze", func(t *testing.T) {
		got, err := utxometadata.Get(t.Context(), db, "w2", nil)
		require.NoError(t, err)
		assert.Equal(t, map[string]utxometadata.Entry{
			"a:0": {Outpoint: "a:0", IsFrozen: true},
			"b:0": {Outpoint: "b:0", Label: beta},
		}, got)

		got, err = utxometadata.Get(t.Context(), db, "w1", []string{"b:0"})
		require.NoError(t, err)
		assert.Empty(t, got)
	})

	t.Run("rows without a wallet show in each wallet", func(t *testing.T) {
		_, err := db.ExecContext(t.Context(),
			`INSERT INTO utxo_metadata (outpoint, label, created_at, updated_at) VALUES ('old:0', 'old label', 0, 0)`)
		require.NoError(t, err)
		for _, walletID := range []string{"w1", "w2"} {
			got, err := utxometadata.Get(t.Context(), db, walletID, []string{"old:0"})
			require.NoError(t, err)
			assert.Equal(t, "old label", got["old:0"].Label, walletID)
		}
	})

	t.Run("a coin that moves to another wallet drops the old label and keeps the freeze", func(t *testing.T) {
		thawedLabel := "beta copy"
		require.NoError(t, utxometadata.Set(t.Context(), db, "w2", "a:0", nil, nil))

		got, err := utxometadata.Get(t.Context(), db, "w2", []string{"a:0"})
		require.NoError(t, err)
		assert.Equal(t, utxometadata.Entry{Outpoint: "a:0", IsFrozen: true}, got["a:0"])

		require.NoError(t, utxometadata.Set(t.Context(), db, "w2", "a:0", nil, &thawedLabel))
		got, err = utxometadata.Get(t.Context(), db, "w1", []string{"a:0"})
		require.NoError(t, err)
		assert.Equal(t, utxometadata.Entry{Outpoint: "a:0", IsFrozen: true}, got["a:0"])
	})

	t.Run("frozen outpoints cover every wallet", func(t *testing.T) {
		require.NoError(t, utxometadata.Set(t.Context(), db, "w1", "a:1", &frozen, nil))
		got, err := utxometadata.FrozenOutpoints(t.Context(), db)
		require.NoError(t, err)
		assert.ElementsMatch(t, []string{"a:0", "a:1"}, got)
	})

	t.Run("a write needs a wallet", func(t *testing.T) {
		require.ErrorContains(t, utxometadata.Set(t.Context(), db, "", "c:0", nil, &beta), "no wallet")
	})
}

func TestSetFrozen(t *testing.T) {
	db := database.Test(t)
	label := "rent"
	require.NoError(t, utxometadata.Set(t.Context(), db, "w1", "tx:0", nil, &label))
	require.NoError(t, utxometadata.SetFrozen(t.Context(), db, []string{"tx:0", "tx:1"}, nil))

	frozen, err := utxometadata.FrozenOutpoints(t.Context(), db)
	require.NoError(t, err)
	assert.ElementsMatch(t, []string{"tx:0", "tx:1"}, frozen)
	got, err := utxometadata.Get(t.Context(), db, "w1", []string{"tx:0"})
	require.NoError(t, err)
	assert.Equal(t, "rent", got["tx:0"].Label)

	require.NoError(t, utxometadata.SetFrozen(t.Context(), db, nil, []string{"tx:0"}))
	frozen, err = utxometadata.FrozenOutpoints(t.Context(), db)
	require.NoError(t, err)
	assert.Equal(t, []string{"tx:1"}, frozen)
}
