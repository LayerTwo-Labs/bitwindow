package api

import (
	"bytes"
	"context"
	"image"
	"image/png"
	"io"
	"os"
	"path/filepath"
	"testing"

	"connectrpc.com/connect/v2"
	"github.com/rs/zerolog"
	"github.com/stretchr/testify/require"

	orchestrator "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator"
	pb "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/orchestrator/v1"
	walletpb "github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/gen/walletmanager/v1"
	"github.com/LayerTwo-Labs/sidesail/sidechain-orchestrator/wallet"
)

func TestGetBitcoinDataDirShowsTheDataDirOnly(t *testing.T) {
	bitwindowDir := t.TempDir()
	dataDir := t.TempDir()
	conf := "chain=signet\n[signet]\nrpcuser=trusty\nrpcpassword=hunter2\n"
	require.NoError(t, os.WriteFile(filepath.Join(bitwindowDir, "bitwindow-bitcoin.conf"), []byte(conf), 0o644))
	orch := orchestrator.New(t.TempDir(), "signet", bitwindowDir, []orchestrator.BinaryConfig{}, zerolog.New(io.Discard))
	h := NewBitcoinConfHandler(orch)
	ctx := context.Background()

	resp, err := h.GetBitcoinDataDir(ctx, &pb.GetBitcoinDataDirRequest{})
	require.NoError(t, err)
	require.Empty(t, resp.DataDir)

	_, err = h.SetBitcoinConfigDataDir(ctx, &pb.SetBitcoinConfigDataDirRequest{Network: "signet", DataDir: dataDir})
	require.NoError(t, err)
	resp, err = h.GetBitcoinDataDir(ctx, &pb.GetBitcoinDataDirRequest{})
	require.NoError(t, err)
	require.Equal(t, "signet", resp.Network)
	require.Equal(t, dataDir, resp.DataDir)
	require.Equal(t, dataDir, resp.PickedDir)
	require.False(t, resp.HasPrivateConf)

	_, err = h.SetBitcoinConfigDataDir(ctx, &pb.SetBitcoinConfigDataDirRequest{Network: "signet"})
	require.NoError(t, err)
	resp, err = h.GetBitcoinDataDir(ctx, &pb.GetBitcoinDataDirRequest{})
	require.NoError(t, err)
	require.Empty(t, resp.DataDir)

	_, err = NewBitcoinConfHandler(&orchestrator.Orchestrator{}).GetBitcoinDataDir(ctx, &pb.GetBitcoinDataDirRequest{})
	require.Equal(t, connect.CodeFailedPrecondition, connect.CodeOf(err))
}

func TestGetBitcoinDataDirGivesTheECashPickBack(t *testing.T) {
	bitwindowDir := t.TempDir()
	picked := t.TempDir()
	orch := orchestrator.New(t.TempDir(), "ecash", bitwindowDir, []orchestrator.BinaryConfig{}, zerolog.New(io.Discard))
	h := NewBitcoinConfHandler(orch)
	ctx := context.Background()

	_, err := h.SetBitcoinConfigDataDir(ctx, &pb.SetBitcoinConfigDataDirRequest{Network: "ecash", DataDir: picked})
	require.NoError(t, err)
	resp, err := h.GetBitcoinDataDir(ctx, &pb.GetBitcoinDataDirRequest{})
	require.NoError(t, err)
	require.Equal(t, filepath.Join(picked, "ecash"), resp.DataDir)
	require.Equal(t, picked, resp.PickedDir)

	_, err = h.SetBitcoinConfigDataDir(ctx, &pb.SetBitcoinConfigDataDirRequest{Network: "ecash", DataDir: resp.PickedDir})
	require.NoError(t, err)
	again, err := h.GetBitcoinDataDir(ctx, &pb.GetBitcoinDataDirRequest{})
	require.NoError(t, err)
	require.Equal(t, resp.DataDir, again.DataDir)
}

func TestParanoidModeHandlers(t *testing.T) {
	orch := orchestrator.New(t.TempDir(), "signet", t.TempDir(), []orchestrator.BinaryConfig{}, zerolog.New(io.Discard))
	h := NewHandler(orch)
	ctx := context.Background()

	got, err := h.GetParanoidMode(ctx, &pb.GetParanoidModeRequest{})
	require.NoError(t, err)
	require.False(t, got.Enabled)
	_, err = h.SetParanoidMode(ctx, &pb.SetParanoidModeRequest{Enabled: true})
	require.NoError(t, err)
	got, err = h.GetParanoidMode(ctx, &pb.GetParanoidModeRequest{})
	require.NoError(t, err)
	require.True(t, got.Enabled)
}

func pictureBytes(t *testing.T, side int) []byte {
	t.Helper()
	var buf bytes.Buffer
	require.NoError(t, png.Encode(&buf, image.NewRGBA(image.Rect(0, 0, side, side))))
	return buf.Bytes()
}

func TestUpdateWalletMetadataStoresAndReplacesThePicture(t *testing.T) {
	ctx := context.Background()
	dir := t.TempDir()
	svc := wallet.NewService(dir, zerolog.Nop())
	require.NoError(t, svc.Init())
	t.Cleanup(svc.Close)
	w, err := svc.CreateElectrumWallet("Pic", nil, nil, "", "", "", "", 0, "")
	require.NoError(t, err)
	h := NewWalletHandler(svc)

	first := pictureBytes(t, 2)
	_, err = h.UpdateWalletMetadata(ctx, &walletpb.UpdateWalletMetadataRequest{WalletId: w.ID, Name: "Pic", PicturePng: first})
	require.NoError(t, err)
	got, err := h.GetWalletPicture(ctx, &walletpb.GetWalletPictureRequest{WalletId: w.ID})
	require.NoError(t, err)
	require.Equal(t, first, got.Png)
	gradient, err := svc.WalletGradient(w.ID)
	require.NoError(t, err)
	firstPath := wallet.PicturePath(gradient)
	require.FileExists(t, firstPath)

	second := pictureBytes(t, 3)
	_, err = h.UpdateWalletMetadata(ctx, &walletpb.UpdateWalletMetadataRequest{WalletId: w.ID, Name: "Renamed", GradientJson: string(gradient), PicturePng: second})
	require.NoError(t, err)
	got, err = h.GetWalletPicture(ctx, &walletpb.GetWalletPictureRequest{WalletId: w.ID})
	require.NoError(t, err)
	require.Equal(t, second, got.Png)
	require.NoFileExists(t, firstPath)
	require.Equal(t, "Renamed", svc.GetWalletByID(w.ID).Name)

	gradient, err = svc.WalletGradient(w.ID)
	require.NoError(t, err)
	secondPath := wallet.PicturePath(gradient)
	_, err = h.UpdateWalletMetadata(ctx, &walletpb.UpdateWalletMetadataRequest{WalletId: w.ID, Name: "Renamed", GradientJson: string(gradient), RemovePicture: true})
	require.NoError(t, err)
	require.NoFileExists(t, secondPath)
	got, err = h.GetWalletPicture(ctx, &walletpb.GetWalletPictureRequest{WalletId: w.ID})
	require.NoError(t, err)
	require.Empty(t, got.Png)
}

func TestUpdateWalletMetadataRefusesABadPicture(t *testing.T) {
	ctx := context.Background()
	dir := t.TempDir()
	svc := wallet.NewService(dir, zerolog.Nop())
	require.NoError(t, svc.Init())
	t.Cleanup(svc.Close)
	w, err := svc.CreateElectrumWallet("Pic", nil, nil, "", "", "", "", 0, "")
	require.NoError(t, err)
	other, err := svc.CreateElectrumWallet("Other", nil, nil, "", "", "", "", 0, "")
	require.NoError(t, err)
	h := NewWalletHandler(svc)

	_, err = h.UpdateWalletMetadata(ctx, &walletpb.UpdateWalletMetadataRequest{WalletId: w.ID, Name: "Pic", PicturePng: []byte("<svg/>")})
	require.Equal(t, connect.CodeInvalidArgument, connect.CodeOf(err))

	_, err = h.UpdateWalletMetadata(ctx, &walletpb.UpdateWalletMetadataRequest{WalletId: w.ID, Name: other.Name, PicturePng: pictureBytes(t, 2)})
	require.Equal(t, connect.CodeAlreadyExists, connect.CodeOf(err))
	left, err := os.ReadDir(filepath.Join(dir, wallet.PictureDirName))
	require.NoError(t, err)
	require.Empty(t, left)
}
