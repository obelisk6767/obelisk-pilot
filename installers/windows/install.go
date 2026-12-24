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

func regularFile(path string) ([]byte, error) {
	data, _, err := readWithID(path)
	return data, err
}

// Read the content and identity from the same open file. A replacement can
// have identical bytes without belonging to the same installation.
func readWithID(path string) ([]byte, string, error) {
	info, err := os.Lstat(path)
	if os.IsNotExist(err) {
		return nil, "", nil
	}
	if err != nil {
		return nil, "", err
	}
	if !info.Mode().IsRegular() {
		return nil, "", fmt.Errorf("Expected a regular file at %s", path)
	}
	f, err := os.Open(path)
	if err != nil {
		return nil, "", err
	}
	defer f.Close()
	id, err := fileID(f)
	if err != nil {
		return nil, "", err
	}
	data, err := io.ReadAll(f)
	return data, id, err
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

const noInstallation = "No matching Windows installation was found. No files changed."

// Preflight every file before creating a directory or publishing a receipt.
func (s *installation) planInstall(game string, files map[string][]byte) ([]change, error) {
	if !gameAt(game) {
		return nil, errors.New("Select the folder containing the 64-bit Balatro.exe.")
	}
	if err := s.checkManifestDirectory(); err != nil {
		return nil, err
	}
	old := filepath.Join(game, "version.dll")
	if _, err := os.Lstat(old); !os.IsNotExist(err) {
		return nil, fmt.Errorf("Check the existing loader at %s. Update Lovely separately before installing Pilot.", old)
	}
	next := inventory(files)
	confirmed := map[string]string{}
	var changes, retire []change
	var active []byte
	dll := filepath.Join(game, "winmm.dll")
	current, loaderID, err := readWithID(dll)
	if err != nil {
		return nil, err
	}
	if current == nil {
		changes = append(changes, change{path: dll, after: files["winmm.dll"]})
	} else if !bytes.Equal(current, files["winmm.dll"]) {
		return nil, fmt.Errorf("A different loader is already installed at %s. Check its version before installing Pilot.", dll)
	}
	if current == nil || (s.previous.LoaderGame == game && s.previous.matches("winmm.dll", hash(current), loaderID)) {
		next.LoaderGame = game
		next.Files["winmm.dll"] = hash(files["winmm.dll"])
		if current != nil {
			confirmed["winmm.dll"] = next.Files["winmm.dll"]
		}
	}

	for _, name := range s.names {
		target := files[name]
		if target == nil && !s.previous.tracks(name) {
			continue
		}
		path := s.path(name)
		data, id, err := readWithID(path)
		if err != nil {
			return nil, err
		}
		if data != nil {
			digest := hash(data)
			owned := s.previous.matches(name, digest, id)
			// Only v1 wrote replacements without a recovery record.
			if s.previous.Format == receiptV1 && s.previous.tracks(name) && digest == next.Files[name] {
				owned = true
			}
			if !owned {
				if target == nil { // An edited obsolete file stays in place.
					continue
				}
				return nil, fmt.Errorf("Setup will not overwrite an edited or unmanaged file at %s. Move it outside Mods before trying again.", path)
			}
			confirmed[name] = digest
		}
		switch {
		case name == manifest:
			active = data
		case target == nil && data != nil:
			retire = append(retire, change{path: path, before: data})
		case target != nil && !same(data, target):
			changes = append(changes, change{path: path, before: data, after: target})
		}
	}
	changes = append(changes, retire...)
	// Suspend the verified old patch before changing any dependency. Even
	// an unchanged manifest must stay inactive until the last payload write.
	if len(changes) != 0 || !same(active, files[manifest]) {
		path := s.path(manifest)
		if active != nil {
			changes = append([]change{{path: path, before: active}}, changes...)
		}
		changes = append(changes, change{path: path, after: files[manifest]})
	}
	for dir := range s.needed {
		exists, err := directory(s.path(dir))
		if err != nil {
			return nil, err
		}
		if !exists || s.previous.Created[dir] {
			next.Created[dir] = true
		}
	}
	return s.withReceipt(changes, next, confirmed)
}

func install(root, game string, files map[string][]byte) (string, error) {
	s, err := inspect(root, files)
	if err != nil {
		return "", err
	}
	changes, err := s.planInstall(game, files)
	if err != nil {
		return "", err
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
		if !s.needed[dir] {
			continue
		}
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
	}
	if err := apply(changes); err != nil {
		return "", err
	}
	complete = true
	s.removeEmptyDirs(s.needed)
	return "Obelisk Pilot installed. Launch Balatro through Steam.\n\nPress G for one move, F7 for Auto, or F8 for settings. Run this installer again to update or uninstall.", nil
}

func (s *installation) removeEmptyDirs(keep map[string]bool) {
	for i := len(s.dirs) - 1; i >= 0; i-- {
		dir := s.dirs[i]
		if !keep[dir] && s.previous.Created[dir] {
			os.Remove(s.path(dir)) // Only succeeds if empty.
		}
	}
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

func uninstall(root, game string, files map[string][]byte, removeLoader bool) (string, error) {
	s, err := inspect(root, files)
	if err != nil {
		return "", err
	}
	if !s.installed() {
		return noInstallation, nil
	}
	changes, message, err := s.planRemoval(game, files, removeLoader)
	if err != nil {
		return "", err
	}
	if err := apply(changes); err != nil {
		return "", err
	}
	s.removeEmptyDirs(nil)
	return message, nil
}

func (s *installation) planRemoval(game string, files map[string][]byte, removeLoader bool) ([]change, string, error) {
	if err := s.checkManifestDirectory(); err != nil {
		return nil, "", err
	}
	var changes []change
	kept := 0
	record := receipt{Format: removingFormat, Files: map[string]string{}, IDs: map[string]string{}, Created: s.previous.Created}
	add := func(name, path, id string, data []byte) {
		record.Files[name], record.IDs[name] = s.previous.Files[name], id
		c := change{path: path, before: data, id: id}
		if name == manifest {
			// Disable the patch before removing any of its dependencies.
			changes = append([]change{c}, changes...)
		} else {
			changes = append(changes, c)
		}
	}
	for _, name := range s.names {
		if !s.previous.tracks(name) {
			continue
		}
		path := s.path(name)
		data, id, err := readWithID(path)
		if err != nil {
			return nil, "", err
		}
		if data == nil {
			continue
		}
		if !s.previous.matches(name, hash(data), id) {
			kept++
			continue
		}
		add(name, path, id, data)
	}
	if !record.tracks(manifest) {
		// A manual install may have appeared after setup was interrupted.
		if b, err := regularFile(s.path(manifest)); err != nil {
			return nil, "", err
		} else if b != nil {
			if len(changes) != 0 {
				return nil, "", fmt.Errorf("An edited or unmanaged manifest at %s may use these files. Move it outside Mods before uninstalling.", s.path(manifest))
			}
			removeLoader = false
		}
	}
	loader := "Lovely was left in place."
	// Never take a deletion path from the receipt. Require an independent
	// game selection, installer ownership, unchanged bytes and no other mods.
	if removeLoader && game != "" && game == s.previous.LoaderGame && gameAt(game) && !s.sharedLoader() {
		dll := filepath.Join(game, "winmm.dll")
		if current, id, err := readWithID(dll); err == nil && bytes.Equal(current, files["winmm.dll"]) &&
			s.previous.matches("winmm.dll", hash(current), id) {
			record.LoaderGame = game
			add("winmm.dll", dll, id, current)
			loader = "Removed the copy of Lovely installed by this setup."
		}
	}
	changes, err := s.withRemovalReceipt(changes, record)
	if err != nil {
		return nil, "", err
	}
	message := "Obelisk Pilot removed."
	if s.previous.Format == removingFormat && len(s.previous.Files) == 0 {
		message = "Cleared the old uninstall record. File ownership could not be verified, so all remaining files were kept."
	} else if kept > 0 {
		message = fmt.Sprintf("Removed verified Pilot files. Kept %d edited or replaced file(s) in %s.", kept, s.path("Pilot"))
	}
	return changes, message + "\n\n" + loader + "\nSaves, settings and results were preserved.", nil
}
