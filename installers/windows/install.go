// File operations are shared by the Windows installer and the host tests.
package main

import (
	"archive/zip"
	"bytes"
	"crypto/sha256"
	"encoding/binary"
	"errors"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"regexp"
	"strings"
	"time"
)

const lovelyHash = "6f707d32ff022f155584340bfb19cd93205cb47234e8bec80ccfc747222dfea2"
const lovely09 = "ccfed59e4d245b7802c684fc86708e0a937f584d6e07d1ecc11e8eae22f9fc1a"
const lovely08 = "a9a39c8c61d5cdcb9ea67e7ee5916d7f60dfe40b31474381cbdf0102f698fbb4"

func hash(data []byte) string { return fmt.Sprintf("%x", sha256.Sum256(data)) }

func gameAt(dir string) bool {
	if !filepath.IsAbs(dir) {
		return false
	}
	f, err := os.Open(filepath.Join(dir, "Balatro.exe"))
	if err != nil {
		return false
	}
	defer f.Close()
	var dos [64]byte
	var header [6]byte
	if _, err = io.ReadFull(f, dos[:]); err != nil || string(dos[:2]) != "MZ" {
		return false
	}
	_, err = f.ReadAt(header[:], int64(binary.LittleEndian.Uint32(dos[60:])))
	return err == nil && string(header[:4]) == "PE\x00\x00" && binary.LittleEndian.Uint16(header[4:]) == 0x8664
}

// Steam has used both numbered strings and nested library objects.
var libraryLine = regexp.MustCompile("(?mi)^\\s*\"(?:path|[0-9]+)\"\\s+\"([^\"]+)\"")

func discover(direct, roots []string) string {
	for _, dir := range direct {
		if gameAt(dir) {
			return filepath.Clean(dir)
		}
	}
	for _, root := range roots {
		if !filepath.IsAbs(root) {
			continue
		}
		libraries := []string{root}
		for _, folder := range []string{"steamapps", "config"} {
			data, err := os.ReadFile(filepath.Join(root, folder, "libraryfolders.vdf"))
			if err != nil {
				continue
			}
			for _, m := range libraryLine.FindAllSubmatch(data, -1) {
				lib := strings.ReplaceAll(string(m[1]), "\\\\", "\\")
				if filepath.IsAbs(lib) {
					libraries = append(libraries, lib)
				}
			}
		}
		for _, lib := range libraries {
			dir := filepath.Join(lib, "steamapps", "common", "Balatro")
			if gameAt(dir) {
				return dir
			}
		}
	}
	return ""
}

func readPackage(data []byte, expected string) (map[string][]byte, error) {
	if hash(data) != expected {
		return nil, errors.New("The installer is damaged. Get a fresh copy.")
	}
	z, err := zip.NewReader(bytes.NewReader(data), int64(len(data)))
	if err != nil {
		return nil, err
	}
	files := map[string][]byte{}
	for _, entry := range z.File {
		name := entry.Name
		if (name != "winmm.dll" && !strings.HasPrefix(name, "Pilot/")) || !filepath.IsLocal(name) ||
			strings.ContainsAny(name, ":\\") || filepath.ToSlash(filepath.Clean(name)) != name ||
			!entry.Mode().IsRegular() || files[name] != nil {
			return nil, fmt.Errorf("Invalid package entry %q", name)
		}
		f, err := entry.Open()
		if err != nil {
			return nil, err
		}
		b, err := io.ReadAll(f)
		f.Close()
		if err != nil {
			return nil, err
		}
		files[name] = b
	}
	if hash(files["winmm.dll"]) != lovelyHash || len(files["Pilot/lovely.toml"]) == 0 || len(files["Pilot/bootstrap.lua"]) == 0 {
		return nil, errors.New("The installer is incomplete.")
	}
	return files, nil
}

func fileHash(path string) (string, error) {
	info, err := os.Lstat(path)
	if os.IsNotExist(err) {
		return "", nil
	}
	if err != nil {
		return "", err
	}
	if !info.Mode().IsRegular() {
		return "", fmt.Errorf("Expected a regular file at %s", path)
	}
	b, err := os.ReadFile(path)
	if err != nil {
		return "", err
	}
	return hash(b), nil
}

func writeNew(name string, data []byte) error {
	f, err := os.OpenFile(name, os.O_WRONLY|os.O_CREATE|os.O_EXCL, 0644)
	if err != nil {
		return err
	}
	_, err = f.Write(data)
	err = errors.Join(err, f.Close())
	if err == nil {
		h, e := fileHash(name)
		if e != nil {
			err = e
		} else if h != hash(data) {
			err = fmt.Errorf("Verification failed for %s", name)
		}
	}
	if err != nil {
		return errors.Join(err, os.Remove(name))
	}
	return nil
}

func backup(root, pilot string) (string, error) {
	info, err := os.Lstat(pilot)
	if os.IsNotExist(err) {
		return "", nil
	}
	if err != nil {
		return "", err
	}
	entry, e := os.ReadFile(filepath.Join(pilot, "bootstrap.lua"))
	if !info.IsDir() || info.Mode()&os.ModeSymlink != 0 || e != nil || !bytes.Contains(entry, []byte("BalatroPilot")) {
		return "", fmt.Errorf("An unrecognized folder is using %s. Move it outside Mods first.", pilot)
	}
	base := filepath.Join(root, "Pilot-Backups")
	if err := os.MkdirAll(base, 0755); err != nil {
		return "", err
	}
	dir, err := os.MkdirTemp(base, time.Now().Format("20060102-150405-"))
	if err != nil {
		return "", err
	}
	dest := filepath.Join(dir, "Pilot")
	if err = os.Rename(pilot, dest); err != nil {
		return "", err
	}
	return dest, nil
}

// Reuse an identical Lovely loader. Only migrate legacy DLLs with a known release hash.
func install(root, game string, files map[string][]byte) (message string, err error) {
	if !gameAt(game) {
		return "", errors.New("Select the folder containing the 64-bit Balatro.exe.")
	}
	dll := filepath.Join(game, "winmm.dll")
	old := filepath.Join(game, "version.dll")
	oldBackup := old + ".Pilot-backup"
	current, err := fileHash(dll)
	if err != nil {
		return "", err
	}
	if current != "" && current != hash(files["winmm.dll"]) {
		return "", fmt.Errorf("A different loader is already installed at %s. Check its version before installing Pilot.", dll)
	}
	legacy, err := fileHash(old)
	if err != nil {
		return "", err
	}
	if legacy != "" {
		if legacy != lovely08 && legacy != lovely09 {
			return "", fmt.Errorf("Unrecognized file at %s. Check the current loader before installing Pilot.", old)
		}
		if _, e := os.Lstat(oldBackup); !os.IsNotExist(e) {
			return "", fmt.Errorf("Check the previous backup at %s", oldBackup)
		}
	}
	mods := filepath.Join(root, "Mods")
	if err = os.MkdirAll(mods, 0755); err != nil {
		return "", err
	}
	staging, err := os.MkdirTemp(root, "Pilot-stage-")
	if err != nil {
		return "", err
	}
	defer os.RemoveAll(staging)
	for name, b := range files {
		if name == "winmm.dll" {
			continue
		}
		dest := filepath.Join(staging, filepath.FromSlash(name))
		if err = os.MkdirAll(filepath.Dir(dest), 0755); err != nil {
			return "", err
		}
		if err = writeNew(dest, b); err != nil {
			return "", err
		}
	}
	pilot := filepath.Join(mods, "Pilot")
	saved, err := backup(root, pilot)
	if err != nil {
		return "", err
	}
	if saved != "" {
		defer func() {
			if err != nil {
				err = errors.Join(err, os.Rename(saved, pilot))
			}
		}()
		message += "\n\nPrevious Pilot saved in\n" + saved
	}
	if legacy != "" {
		if err = os.Rename(old, oldBackup); err != nil {
			return "", err
		}
		defer func() {
			if err != nil {
				err = errors.Join(err, os.Rename(oldBackup, old))
			}
		}()
		message += "\n\nPrevious Lovely saved as\n" + oldBackup
	}
	if current == "" {
		if err = writeNew(dll, files["winmm.dll"]); err != nil {
			return "", err
		}
		defer func() {
			if err != nil {
				err = errors.Join(err, os.Remove(dll))
			}
		}()
	}
	if err = os.Rename(filepath.Join(staging, "Pilot"), pilot); err != nil {
		return "", err
	}
	return "Obelisk Pilot installed. Start Balatro from Steam.\n\nStart a run in Hint mode. Press G for one move, F7 for Auto, or F8 for settings.\n\n" + game + "\n" + pilot + message, nil
}
