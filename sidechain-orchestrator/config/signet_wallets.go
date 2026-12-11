package config

import (
	"bytes"
	"crypto/sha256"
	"encoding/binary"
	"encoding/hex"
	"errors"
	"fmt"
	"io"
	"os"
	"path/filepath"

	"github.com/rs/zerolog"
)

// SignetMessageStart returns the network magic Bitcoin Core derives from a
// signet challenge, read big-endian. Core also stamps it on each SQLite wallet
// as PRAGMA application_id.
func SignetMessageStart(challengeHex string) (uint32, error) {
	challenge, err := hex.DecodeString(challengeHex)
	if err != nil {
		return 0, fmt.Errorf("decode signet challenge: %w", err)
	}
	first := sha256.New()
	first.Write(compactSize(uint64(len(challenge))))
	first.Write(challenge)
	second := sha256.Sum256(first.Sum(nil))
	return binary.BigEndian.Uint32(second[:4]), nil
}

func compactSize(n uint64) []byte {
	switch {
	case n < 0xfd:
		return []byte{byte(n)}
	case n <= 0xffff:
		return binary.LittleEndian.AppendUint16([]byte{0xfd}, uint16(n))
	case n <= 0xffffffff:
		return binary.LittleEndian.AppendUint32([]byte{0xfe}, uint32(n))
	default:
		return binary.LittleEndian.AppendUint64([]byte{0xff}, n)
	}
}

// ParkForeignSignetWallets moves aside each signet wallet that Core stamped for
// another signet challenge. Core refuses to load or create a wallet over such a
// file. Call it only while no bitcoind runs on the datadir.
func (m *BitcoinConfManager) ParkForeignSignetWallets() error {
	if m.Network != NetworkSignet || m.Config == nil || m.getConfigFileInfo().hasPrivateConf {
		return nil
	}
	section := CoreSectionForNetwork(NetworkSignet)
	challenge := m.Config.GetEffectiveSetting("signetchallenge", section)
	if challenge == "" {
		return nil
	}
	magic, err := SignetMessageStart(challenge)
	if err != nil {
		return err
	}
	walletDir, err := coreWalletDir(m.DataDir(), m.Config.GetEffectiveSetting("walletdir", section))
	if err != nil || walletDir == "" {
		return err
	}
	return parkForeignSQLiteWallets(walletDir, walletDir+"-retired", magic, m.log)
}

// coreWalletDir returns the folder Core reads wallets from, as Core resolves
// it: -walletdir, else <networkdir>/wallets, else the network dir. Empty means
// a relative walletdir, which Core resolves against its own working directory.
func coreWalletDir(networkDir, walletdir string) (string, error) {
	if walletdir != "" {
		if !filepath.IsAbs(walletdir) {
			return "", nil
		}
		return walletdir, nil
	}
	wallets := filepath.Join(networkDir, "wallets")
	info, err := os.Stat(wallets)
	switch {
	case err == nil && info.IsDir():
		return wallets, nil
	case err == nil || errors.Is(err, os.ErrNotExist):
		return networkDir, nil
	default:
		return "", fmt.Errorf("read wallet dir %s: %w", wallets, err)
	}
}

func parkForeignSQLiteWallets(walletDir, retiredDir string, magic uint32, log zerolog.Logger) error {
	entries, err := os.ReadDir(walletDir)
	if err != nil {
		if errors.Is(err, os.ErrNotExist) {
			return nil
		}
		return fmt.Errorf("read wallet dir %s: %w", walletDir, err)
	}
	for _, entry := range entries {
		var (
			name  = entry.Name()
			moves []string
			file  string
		)
		switch {
		case entry.IsDir():
			file = filepath.Join(walletDir, name, "wallet.dat")
			moves = []string{filepath.Join(walletDir, name)}
		case name == "wallet.dat" && entry.Type().IsRegular():
			name = "default"
			file = filepath.Join(walletDir, "wallet.dat")
			moves = []string{file, file + "-journal"}
		default:
			continue
		}
		id, ok, err := sqliteApplicationID(file)
		if err != nil {
			return err
		}
		if !ok || id == magic {
			continue
		}
		target, err := parkWallet(moves, retiredDir, fmt.Sprintf("%s-%08x", name, id), entry.IsDir())
		if err != nil {
			return err
		}
		log.Warn().Str("wallet", file).Str("moved_to", target).
			Str("wallet_magic", fmt.Sprintf("%08x", id)).Str("signet_magic", fmt.Sprintf("%08x", magic)).
			Msg("signet wallet belongs to another signet challenge, moved it aside")
	}
	return nil
}

var sqliteHeader = []byte("SQLite format 3\x00")

// sqliteApplicationID reads the application_id of a SQLite file. ok is false
// when the file is absent or is not SQLite.
func sqliteApplicationID(path string) (id uint32, ok bool, err error) {
	f, err := os.Open(path)
	if err != nil {
		if errors.Is(err, os.ErrNotExist) {
			return 0, false, nil
		}
		return 0, false, fmt.Errorf("open wallet %s: %w", path, err)
	}
	defer f.Close() //nolint:errcheck // read-only file
	header := make([]byte, 72)
	if _, err := io.ReadFull(f, header); err != nil {
		if errors.Is(err, io.EOF) || errors.Is(err, io.ErrUnexpectedEOF) {
			return 0, false, nil
		}
		return 0, false, fmt.Errorf("read wallet %s: %w", path, err)
	}
	if !bytes.Equal(header[:len(sqliteHeader)], sqliteHeader) {
		return 0, false, nil
	}
	return binary.BigEndian.Uint32(header[68:72]), true, nil
}

// parkWallet moves a wallet into a new folder under retiredDir. A wallet
// folder becomes that folder; a root wallet file moves into it.
func parkWallet(paths []string, retiredDir, base string, isDir bool) (string, error) {
	if err := os.MkdirAll(retiredDir, 0o700); err != nil {
		return "", fmt.Errorf("create %s: %w", retiredDir, err)
	}
	target := filepath.Join(retiredDir, base)
	for i := 1; ; i++ {
		if _, err := os.Lstat(target); errors.Is(err, os.ErrNotExist) {
			break
		} else if err != nil {
			return "", fmt.Errorf("read %s: %w", target, err)
		}
		target = filepath.Join(retiredDir, fmt.Sprintf("%s-%d", base, i))
	}
	if isDir {
		if err := os.Rename(paths[0], target); err != nil {
			return "", fmt.Errorf("move wallet %s: %w", paths[0], err)
		}
		return target, nil
	}
	if err := os.Mkdir(target, 0o700); err != nil {
		return "", fmt.Errorf("create %s: %w", target, err)
	}
	for _, p := range paths {
		if err := os.Rename(p, filepath.Join(target, filepath.Base(p))); err != nil && !errors.Is(err, os.ErrNotExist) {
			return "", fmt.Errorf("move wallet %s: %w", p, err)
		}
	}
	return target, nil
}
