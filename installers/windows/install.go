// File operations are shared by the Windows installer and the host tests.
package main

import (
	"archive/zip"
	"bytes"
	"crypto/sha256"
	"encoding/binary"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"regexp"
	"sort"
	"strings"
)

const lovelyHash = "6f707d32ff022f155584340bfb19cd93205cb47234e8bec80ccfc747222dfea2"

func hash(data []byte) string { return fmt.Sprintf("%x", sha256.Sum256(data)) }

func gameAt(dir string) bool {
	if !filepath.IsAbs(dir) {
		return false
	}
	if ok, _ := directory(dir); !ok {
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

func validModPath(name string) bool {
	return strings.HasPrefix(name, "Pilot/") && filepath.IsLocal(name) &&
		!strings.ContainsAny(name, ":\\") && filepath.ToSlash(filepath.Clean(name)) == name &&
		!strings.EqualFold(name, "Pilot/"+receiptFile)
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
		if (name != "winmm.dll" && !validModPath(name)) || !entry.Mode().IsRegular() || files[name] != nil {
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

const receiptFile = ".obelisk-install.json"
const receiptFormat = "obelisk-pilot/windows/1"

// The package supplies the allowed paths. The receipt only records ownership.
type receipt struct {
	Format     string            `json:"format"`
	Files      map[string]string `json:"files"`
	Created    map[string]bool   `json:"created"`
	LoaderGame string            `json:"loader_game,omitempty"`
}

func regularFile(path string) ([]byte, error) {
	info, err := os.Lstat(path)
	if os.IsNotExist(err) {
		return nil, nil
	}
	if err != nil {
		return nil, err
	}
	if !info.Mode().IsRegular() {
		return nil, fmt.Errorf("Expected a regular file at %s", path)
	}
	return os.ReadFile(path)
}

func directory(path string) (bool, error) {
	info, err := os.Lstat(path)
	if os.IsNotExist(err) {
		return false, nil
	}
	if err != nil {
		return false, err
	}
	if !info.IsDir() || info.Mode()&os.ModeSymlink != 0 {
		return false, fmt.Errorf("Expected a directory without links at %s", path)
	}
	return true, nil
}

type installation struct {
	mods        string
	names, dirs []string
	previous    receipt
	raw         []byte
	legacy      bool
}

func (s *installation) path(name string) string {
	return filepath.Join(s.mods, filepath.FromSlash(name))
}

func (s *installation) receiptPath() string {
	return filepath.Join(s.mods, "Pilot", receiptFile)
}

func inspect(root string, files map[string][]byte) (*installation, error) {
	if !filepath.IsAbs(root) {
		return nil, errors.New("Expected an absolute Balatro save path.")
	}
	s := &installation{mods: filepath.Join(root, "Mods")}
	if len(files["Pilot/bootstrap.lua"]) == 0 || len(files["winmm.dll"]) == 0 {
		return nil, errors.New("The installer is incomplete.")
	}
	dirs := map[string]bool{}
	for name := range files {
		if name == "winmm.dll" {
			continue
		}
		if !validModPath(name) {
			return nil, fmt.Errorf("Invalid mod path %q", name)
		}
		s.names = append(s.names, name)
		for parent := filepath.Dir(name); parent != "."; parent = filepath.Dir(parent) {
			dirs[filepath.ToSlash(parent)] = true
		}
	}
	for dir := range dirs {
		s.dirs = append(s.dirs, dir)
	}
	sort.Strings(s.dirs)
	sort.Strings(s.names)
	// Check parents first so a redirected folder cannot lead us outside Pilot.
	for _, dir := range []string{root, s.mods} {
		if _, err := directory(dir); err != nil {
			return nil, err
		}
	}
	for _, dir := range s.dirs {
		if _, err := directory(s.path(dir)); err != nil {
			return nil, err
		}
	}
	raw, err := regularFile(s.receiptPath())
	if err != nil {
		return nil, err
	}
	s.raw = raw
	if raw == nil {
		// The previous standalone EXE had two installer-only licenses. Require
		// every file to match, and never assume it installed the game DLL.
		if files["Pilot/LICENSE-Go.txt"] == nil || files["Pilot/LICENSE-Lovely.md"] == nil {
			return s, nil
		}
		for _, name := range s.names {
			b, err := regularFile(s.path(name))
			if err != nil || b == nil || !bytes.Equal(b, files[name]) {
				return s, nil
			}
		}
		s.legacy = true
		s.previous = s.inventory(files)
		s.previous.Created = dirs
		return s, nil
	}
	invalid := fmt.Errorf("Invalid installer receipt at %s. No files changed.", s.receiptPath())
	if json.Unmarshal(raw, &s.previous) != nil || s.previous.Format != receiptFormat ||
		s.previous.Files["Pilot/bootstrap.lua"] == "" || s.previous.Created == nil ||
		(s.previous.LoaderGame != "") != (s.previous.Files["winmm.dll"] != "") {
		return nil, invalid
	}
	for name, digest := range s.previous.Files {
		b, err := hex.DecodeString(digest)
		if files[name] == nil || err != nil || len(b) != sha256.Size {
			return nil, invalid
		}
	}
	for name := range s.previous.Created {
		if !dirs[name] {
			return nil, invalid
		}
	}
	return s, nil
}

func (s *installation) inventory(files map[string][]byte) receipt {
	r := receipt{Format: receiptFormat, Files: map[string]string{}, Created: map[string]bool{}}
	for _, name := range s.names {
		r.Files[name] = hash(files[name])
	}
	return r
}

// Keep the original bytes in memory only for the duration of a transaction.
// Replacements use a fresh file so a hard link cannot modify a second copy.
type change struct {
	path          string
	before, after []byte
}

func same(a, b []byte) bool {
	return (a == nil) == (b == nil) && bytes.Equal(a, b)
}

func (c change) apply() error {
	current, err := regularFile(c.path)
	if err != nil {
		return err
	}
	if !same(current, c.before) {
		return fmt.Errorf("File changed during setup: %s", c.path)
	}
	if c.after == nil {
		return os.Remove(c.path)
	}
	var f *os.File
	if c.before == nil {
		f, err = os.OpenFile(c.path, os.O_CREATE|os.O_EXCL|os.O_WRONLY, 0644)
	} else {
		f, err = os.CreateTemp(filepath.Dir(c.path), ".pilot-*")
	}
	if err != nil {
		return err
	}
	_, err = f.Write(c.after)
	err = errors.Join(err, f.Close())
	if err == nil {
		data, readErr := regularFile(f.Name())
		if readErr != nil || !same(data, c.after) {
			err = fmt.Errorf("Verification failed for %s", c.path)
		}
	}
	if err == nil && c.before != nil {
		err = os.Rename(f.Name(), c.path)
	}
	if err != nil {
		return errors.Join(err, os.Remove(f.Name()))
	}
	return nil
}

func apply(changes []change) error {
	for i, c := range changes {
		if err := c.apply(); err != nil {
			for j := i - 1; j >= 0; j-- {
				prev := changes[j]
				err = errors.Join(err, change{prev.path, prev.after, prev.before}.apply())
			}
			return err
		}
	}
	return nil
}

func install(root, game string, files map[string][]byte) (string, error) {
	if !gameAt(game) {
		return "", errors.New("Select the folder containing the 64-bit Balatro.exe.")
	}
	s, err := inspect(root, files)
	if err != nil {
		return "", err
	}
	next := s.inventory(files)
	changes := []change{}
	old := filepath.Join(game, "version.dll")
	if _, err := os.Lstat(old); !os.IsNotExist(err) {
		return "", fmt.Errorf("Check the existing loader at %s. Update Lovely separately before installing Pilot.", old)
	}
	dll := filepath.Join(game, "winmm.dll")
	current, err := regularFile(dll)
	if err != nil {
		return "", err
	}
	if current == nil {
		changes = append(changes, change{dll, nil, files["winmm.dll"]})
	} else if !bytes.Equal(current, files["winmm.dll"]) {
		return "", fmt.Errorf("A different loader is already installed at %s. Check its version before installing Pilot.", dll)
	}
	if current == nil || (s.previous.LoaderGame == game && hash(current) == s.previous.Files["winmm.dll"]) {
		next.LoaderGame = game
		next.Files["winmm.dll"] = hash(files["winmm.dll"])
	}

	for _, name := range s.names {
		path := s.path(name)
		data, err := regularFile(path)
		if err != nil {
			return "", err
		}
		if data != nil && hash(data) != s.previous.Files[name] {
			return "", fmt.Errorf("Setup will not overwrite an edited or unmanaged file at %s. Move it outside Mods before trying again.", path)
		}
		if !same(data, files[name]) {
			changes = append(changes, change{path, data, files[name]})
		}
	}
	if err := os.MkdirAll(s.mods, 0755); err != nil {
		return "", err
	}
	var created []string
	complete := false
	defer func() {
		if !complete {
			for i := len(created) - 1; i >= 0; i-- {
				os.Remove(created[i]) // Empty directories created by this attempt only.
			}
		}
	}()
	for _, dir := range s.dirs {
		path := s.path(dir)
		exists, err := directory(path)
		if err != nil {
			return "", err
		}
		if !exists {
			if err := os.Mkdir(path, 0755); err != nil {
				return "", err
			}
			created = append(created, path)
		}
		if !exists || s.previous.Created[dir] {
			next.Created[dir] = true
		}
	}
	raw, err := json.Marshal(next)
	if err != nil {
		return "", err
	}
	if !bytes.Equal(s.raw, raw) {
		changes = append(changes, change{s.receiptPath(), s.raw, raw})
	}
	if err := apply(changes); err != nil {
		return "", err
	}
	complete = true
	return "Obelisk Pilot installed. Launch Balatro through Steam.\n\nPress G for one move, F7 for Auto, or F8 for settings. Run this installer again to update or uninstall.", nil
}

func (s *installation) installed() bool { return s.raw != nil || s.legacy }

func (s *installation) sharedLoader() bool {
	entries, err := os.ReadDir(s.mods)
	if err != nil {
		return true
	}
	for _, entry := range entries {
		// Lovely keeps its own logs and configuration under Mods/lovely.
		if !entry.IsDir() || (!strings.EqualFold(entry.Name(), "Pilot") && !strings.EqualFold(entry.Name(), "lovely")) {
			return true
		}
	}
	return false
}

func uninstall(root, game string, files map[string][]byte) (string, error) {
	s, err := inspect(root, files)
	if err != nil {
		return "", err
	}
	if !s.installed() {
		return "No matching Windows installation was found. No files changed.", nil
	}
	var changes []change
	kept := 0
	for _, name := range s.names {
		expected, owned := s.previous.Files[name]
		if !owned {
			continue
		}
		path := s.path(name)
		data, err := regularFile(path)
		if err != nil {
			return "", err
		}
		if data == nil {
			continue
		}
		if hash(data) != expected {
			kept++
			continue
		}
		changes = append(changes, change{path, data, nil})
	}
	loader := "Lovely was left in place."
	// Never take a deletion path from the receipt. Require an independent
	// game selection, installer ownership, unchanged bytes and no other mods.
	if game != "" && game == s.previous.LoaderGame && gameAt(game) && !s.sharedLoader() {
		dll := filepath.Join(game, "winmm.dll")
		if current, err := regularFile(dll); err == nil && bytes.Equal(current, files["winmm.dll"]) &&
			hash(current) == s.previous.Files["winmm.dll"] {
			changes = append(changes, change{dll, current, nil})
			loader = "Removed the copy of Lovely installed by this setup."
		}
	}
	if s.raw != nil {
		changes = append(changes, change{s.receiptPath(), s.raw, nil})
	}
	if err := apply(changes); err != nil {
		return "", err
	}
	for i := len(s.dirs) - 1; i >= 0; i-- {
		dir := s.dirs[i]
		if s.previous.Created[dir] {
			os.Remove(s.path(dir)) // Only succeeds if empty.
		}
	}
	message := "Obelisk Pilot removed."
	if kept > 0 {
		message = fmt.Sprintf("Removed unchanged Pilot files. Kept %d edited file(s) in %s.", kept, s.path("Pilot"))
	}
	return message + "\n\n" + loader + "\nSaves, settings and results were preserved.", nil
}
