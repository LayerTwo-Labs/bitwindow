package wallet

import (
	"bytes"
	"encoding/json"
	"image"
	"image/png"
	"os"
	"path/filepath"
	"testing"

	"github.com/stretchr/testify/require"
)

func testPNG(t *testing.T) []byte {
	t.Helper()
	var buf bytes.Buffer
	require.NoError(t, png.Encode(&buf, image.NewRGBA(image.Rect(0, 0, 4, 4))))
	return buf.Bytes()
}

func TestWithPicturePathKeepsADrawableGradient(t *testing.T) {
	gradient := json.RawMessage(`{"background_svg":"background_glacier.svg","colors":["#000"],"stops":[0],"center_x":0.1,"center_y":0.2,"radius":1,"seed":7}`)
	out, err := WithPicturePath("w1", gradient, "/pics/w1-1.png")
	require.NoError(t, err)
	var fields map[string]any
	require.NoError(t, json.Unmarshal(out, &fields))
	require.Equal(t, "background_glacier.svg", fields["background_svg"])
	require.Equal(t, 0.1, fields["center_x"])
	require.Equal(t, "/pics/w1-1.png", PicturePath(out))

	out, err = WithPicturePath("w1", out, "")
	require.NoError(t, err)
	require.Empty(t, PicturePath(out))
	require.NoError(t, json.Unmarshal(out, &fields))
	require.Equal(t, "background_glacier.svg", fields["background_svg"])
}

func TestWithPicturePathFillsAGradientTheAppCannotDraw(t *testing.T) {
	for _, gradient := range []json.RawMessage{nil, json.RawMessage(`{"background_svg":""}`)} {
		out, err := WithPicturePath("w1", gradient, "/pics/w1-1.png")
		require.NoError(t, err)
		var fields map[string]any
		require.NoError(t, json.Unmarshal(out, &fields))
		require.True(t, completeGradient(fields), string(out))
		require.Equal(t, "/pics/w1-1.png", PicturePath(out))
	}
	_, err := WithPicturePath("w1", json.RawMessage(`[1]`), "/p.png")
	require.Error(t, err)
}

func TestWalletPictureRoundTrip(t *testing.T) {
	svc := newTestService(t)
	w, err := svc.CreateElectrumWallet("Pic", nil, nil, "", "", "", "", 0, "")
	require.NoError(t, err)

	none, err := svc.WalletPicture(w.ID)
	require.NoError(t, err)
	require.Nil(t, none)

	data := testPNG(t)
	path, err := svc.SaveWalletPicture(w.ID, data)
	require.NoError(t, err)
	require.Equal(t, filepath.Join(svc.bitwindowDir, PictureDirName), filepath.Dir(path))
	gradient, err := WithPicturePath(w.ID, nil, path)
	require.NoError(t, err)
	require.NoError(t, svc.UpdateWalletMetadata(w.ID, "Pic", gradient))

	got, err := svc.WalletPicture(w.ID)
	require.NoError(t, err)
	require.Equal(t, data, got)

	require.NoError(t, svc.RemoveWalletPicture(path))
	_, err = os.Stat(path)
	require.ErrorIs(t, err, os.ErrNotExist)
	got, err = svc.WalletPicture(w.ID)
	require.NoError(t, err)
	require.Nil(t, got)

	_, err = svc.WalletPicture("missing")
	require.Error(t, err)
}

func TestWalletPictureReadsOnlyItsOwnFolder(t *testing.T) {
	svc := newTestService(t)
	w, err := svc.CreateElectrumWallet("Pic", nil, nil, "", "", "", "", 0, "")
	require.NoError(t, err)

	outside := filepath.Join(t.TempDir(), "secret.png")
	require.NoError(t, os.WriteFile(outside, testPNG(t), 0o644))
	gradient, err := WithPicturePath(w.ID, nil, outside)
	require.NoError(t, err)
	require.NoError(t, svc.UpdateWalletMetadata(w.ID, "Pic", gradient))

	got, err := svc.WalletPicture(w.ID)
	require.NoError(t, err)
	require.Nil(t, got)

	require.NoError(t, svc.RemoveWalletPicture(outside))
	_, err = os.Stat(outside)
	require.NoError(t, err)

	nested := filepath.Join(svc.bitwindowDir, PictureDirName, "sub", "x.png")
	require.False(t, svc.ownsPicture(nested))
	require.False(t, svc.ownsPicture(filepath.Join(svc.bitwindowDir, PictureDirName, "..", "wallet.json")))
	require.False(t, svc.ownsPicture("wallet_pictures/x.png"))
}

func TestSaveWalletPictureRefusesBadInput(t *testing.T) {
	svc := newTestService(t)
	_, err := svc.SaveWalletPicture("w1", []byte("not a png"))
	require.Error(t, err)
	_, err = svc.SaveWalletPicture("../w1", testPNG(t))
	require.Error(t, err)
	_, err = svc.SaveWalletPicture("w1", make([]byte, MaxPictureBytes+1))
	require.Error(t, err)
}
