package wallet

import (
	"bytes"
	"encoding/json"
	"errors"
	"fmt"
	"hash/fnv"
	"image/png"
	"os"
	"path/filepath"
	"time"

	"connectrpc.com/connect/v2"
)

// PictureDirName is the folder in the BitWindow dir that holds the wallet
// pictures. The app writes its pictures there too.
const PictureDirName = "wallet_pictures"

// MaxPictureBytes is the largest wallet picture the server stores or serves.
const MaxPictureBytes = 4 << 20

const picturePathKey = "picture_path"

// The avatar choices of the app, in its order.
var (
	avatarBackgrounds = []string{
		"background_blue.svg", "background_contact.svg", "background_fog.svg", "background_forest.svg",
		"background_hooked.svg", "background_ice.svg", "background_northern.svg", "background_northern_blue.svg",
		"background_northern_green.svg", "background_northern_dark_green.svg", "background_ocean.svg",
		"background_orange.svg", "background_purple.svg", "background_sphere.svg", "background_sunrise.svg",
		"background_swirl_green.svg", "background_swirl_orange.svg", "background_swirl_purple.svg",
	}
	avatarColors = [][]string{
		{"#FF6B35", "#FF8C42", "#1A1A1A"},
		{"#2E7D32", "#4CAF50", "#0D1F0D"},
		{"#1976D2", "#42A5F5", "#0A1929"},
		{"#C2185B", "#E91E63", "#1A0A12"},
		{"#F57C00", "#FFA726", "#1F1209"},
		{"#7B1FA2", "#AB47BC", "#1A0D1F"},
		{"#0097A7", "#26C6DA", "#0A1A1F"},
		{"#D32F2F", "#EF5350", "#1F0A0A"},
	}
)

func (s *Service) pictureDir() string {
	return filepath.Join(s.bitwindowDir, PictureDirName)
}

// ownsPicture reports whether path names a file directly in the picture
// folder. A wallet restored from another computer carries that computer's
// path, and no other file is the server's to read or delete.
func (s *Service) ownsPicture(path string) bool {
	if path == "" || !filepath.IsAbs(path) {
		return false
	}
	dir, err := filepath.Abs(s.pictureDir())
	if err != nil {
		return false
	}
	return filepath.Dir(filepath.Clean(path)) == dir
}

// WalletGradient returns a copy of the saved gradient of the wallet.
func (s *Service) WalletGradient(walletID string) (json.RawMessage, error) {
	s.mu.RLock()
	defer s.mu.RUnlock()
	for _, w := range s.wallets {
		if w.ID == walletID {
			return bytes.Clone(w.Gradient), nil
		}
	}
	return nil, connect.Errorf(connect.CodeNotFound, "wallet %s not found", walletID)
}

// PicturePath returns the picture path of a gradient, empty when it has none.
func PicturePath(gradient json.RawMessage) string {
	var fields struct {
		PicturePath string `json:"picture_path"`
	}
	if len(gradient) == 0 || json.Unmarshal(gradient, &fields) != nil {
		return ""
	}
	return fields.PicturePath
}

// WithPicturePath returns the gradient with its picture path set, or dropped
// when path is empty. A gradient the app cannot draw gets a full one, so the
// app shows the picture too.
func WithPicturePath(walletID string, gradient json.RawMessage, path string) (json.RawMessage, error) {
	fields := map[string]any{}
	if len(gradient) > 0 {
		if err := json.Unmarshal(gradient, &fields); err != nil {
			return nil, fmt.Errorf("gradient is not a JSON object: %w", err)
		}
	}
	if !completeGradient(fields) {
		fields = defaultGradient(walletID)
	}
	if path == "" {
		delete(fields, picturePathKey)
	} else {
		fields[picturePathKey] = path
	}
	return json.Marshal(fields)
}

// completeGradient reports whether the app can read the gradient.
func completeGradient(fields map[string]any) bool {
	background, _ := fields["background_svg"].(string)
	colors, _ := fields["colors"].([]any)
	stops, _ := fields["stops"].([]any)
	if background == "" || len(colors) == 0 || stops == nil {
		return false
	}
	for _, key := range []string{"center_x", "center_y", "radius", "seed"} {
		if _, ok := fields[key].(float64); !ok {
			return false
		}
	}
	return true
}

func defaultGradient(walletID string) map[string]any {
	h := fnv.New32a()
	_, _ = h.Write([]byte(walletID))
	seed := h.Sum32()
	return map[string]any{
		"background_svg": avatarBackgrounds[seed%uint32(len(avatarBackgrounds))],
		"colors":         avatarColors[seed%uint32(len(avatarColors))],
		"stops":          []float64{0, 0.4, 1},
		"center_x":       0.0,
		"center_y":       0.0,
		"radius":         1.2,
		"seed":           seed,
	}
}

// CheckPicture returns an error when data is not a PNG of an allowed size.
func CheckPicture(data []byte) error {
	if len(data) > MaxPictureBytes {
		return fmt.Errorf("the picture is larger than %d MB", MaxPictureBytes>>20)
	}
	if _, err := png.DecodeConfig(bytes.NewReader(data)); err != nil {
		return fmt.Errorf("the picture is not a PNG: %w", err)
	}
	return nil
}

// SaveWalletPicture writes a picture for the wallet and returns its path.
// Each save takes its own name, so it never overwrites the picture it
// replaces.
func (s *Service) SaveWalletPicture(walletID string, data []byte) (string, error) {
	if err := CheckPicture(data); err != nil {
		return "", err
	}
	if filepath.Base(walletID) != walletID || walletID == "." || walletID == "" {
		return "", fmt.Errorf("bad wallet id %q", walletID)
	}
	dir, err := filepath.Abs(s.pictureDir())
	if err != nil {
		return "", err
	}
	if err := os.MkdirAll(dir, 0o755); err != nil {
		return "", fmt.Errorf("create picture folder: %w", err)
	}
	path := filepath.Join(dir, fmt.Sprintf("%s-%d.png", walletID, time.Now().UnixMilli()))
	if err := os.WriteFile(path, data, 0o644); err != nil {
		return "", fmt.Errorf("write picture: %w", err)
	}
	return path, nil
}

// WalletPicture returns the PNG of the wallet picture, nil when the wallet
// has none or its file is gone.
func (s *Service) WalletPicture(walletID string) ([]byte, error) {
	gradient, err := s.WalletGradient(walletID)
	if err != nil {
		return nil, err
	}
	path := PicturePath(gradient)
	if !s.ownsPicture(path) {
		return nil, nil
	}
	data, err := os.ReadFile(path)
	if errors.Is(err, os.ErrNotExist) {
		return nil, nil
	}
	if err != nil {
		return nil, fmt.Errorf("read picture: %w", err)
	}
	if err := CheckPicture(data); err != nil {
		return nil, err
	}
	return data, nil
}

// RemoveWalletPicture deletes a picture file the app or the server wrote.
// Any other path stays.
func (s *Service) RemoveWalletPicture(path string) error {
	if !s.ownsPicture(path) {
		return nil
	}
	if err := os.Remove(path); err != nil && !errors.Is(err, os.ErrNotExist) {
		return fmt.Errorf("delete picture: %w", err)
	}
	return nil
}
