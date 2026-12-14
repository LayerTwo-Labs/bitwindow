// Package webgateway serves the BitWindow browser UI and a session-protected
// subset of the orchestrator APIs on a separate listener.
package webgateway

import (
	"crypto/rand"
	"encoding/hex"
	"errors"
	"fmt"
	"io/fs"
	"os"
	"path/filepath"
	"strings"
)

// TokenFile is the name of the login token file in the orchestrator data directory.
const TokenFile = "web-token"

const tokenBytes = 32

// TokenPath returns the path of the login token file in dataDir.
func TokenPath(dataDir string) string { return filepath.Join(dataDir, TokenFile) }

// LoadOrCreateToken returns the login token in dataDir. It writes a new random
// token with mode 0600 when the file does not exist. Delete the file to rotate.
func LoadOrCreateToken(dataDir string) (string, error) {
	path := TokenPath(dataDir)
	token, err := readToken(path)
	if err == nil {
		return token, nil
	}
	if !errors.Is(err, fs.ErrNotExist) {
		return "", err
	}

	buf := make([]byte, tokenBytes)
	if _, err := rand.Read(buf); err != nil {
		return "", fmt.Errorf("generate web token: %w", err)
	}
	token = hex.EncodeToString(buf)

	if err := os.MkdirAll(dataDir, 0o700); err != nil {
		return "", fmt.Errorf("create web token dir: %w", err)
	}
	f, err := os.OpenFile(path, os.O_WRONLY|os.O_CREATE|os.O_EXCL, 0o600)
	if err != nil {
		return "", fmt.Errorf("create web token: %w", err)
	}
	if _, err := f.WriteString(token); err != nil {
		_ = f.Close()
		return "", fmt.Errorf("write web token: %w", err)
	}
	if err := f.Close(); err != nil {
		return "", fmt.Errorf("close web token: %w", err)
	}
	return token, nil
}

func readToken(path string) (string, error) {
	raw, err := os.ReadFile(path)
	if err != nil {
		return "", err
	}
	token := strings.TrimSpace(string(raw))
	if decoded, err := hex.DecodeString(token); err != nil || len(decoded) != tokenBytes {
		return "", fmt.Errorf("web token %s is not %d hex-encoded bytes; delete it to make a new one", path, tokenBytes)
	}
	return token, nil
}
