package main

import (
	"bytes"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"sort"
	"strings"
)

const (
	receiptFile   = ".obelisk-install.json"
	receiptV1     = "obelisk-pilot/windows/1"
	receiptFormat = "obelisk-pilot/windows/2"
	pendingFormat = receiptFormat + "/installing"
	manifest      = "Pilot/lovely.toml"
)

// A pending receipt records both sides of an update using hashes only.
// A completed receipt has no Before entries.
type receipt struct {
	Format     string            `json:"format"`
	Files      map[string]string `json:"files"`
	Created    map[string]bool   `json:"created"`
	LoaderGame string            `json:"loader_game,omitempty"`
	Before     map[string]string `json:"before,omitempty"`
}

func inventory(files map[string][]byte) receipt {
	r := receipt{Format: receiptFormat, Files: map[string]string{}, Created: map[string]bool{}}
	for name, data := range files {
		if name != "winmm.dll" {
			r.Files[name] = hash(data)
		}
	}
	return r
}

func (r receipt) valid() bool {
	switch r.Format {
	case receiptV1, receiptFormat:
		if len(r.Before) != 0 {
			return false
		}
	case pendingFormat:
	default:
		return false
	}
	if r.Files["Pilot/bootstrap.lua"] == "" || r.Files[manifest] == "" || r.Created == nil ||
		(r.LoaderGame != "") != (r.Files["winmm.dll"] != "") || r.Before["winmm.dll"] != "" {
		return false
	}
	for _, records := range []map[string]string{r.Files, r.Before} {
		for name, digest := range records {
			b, err := hex.DecodeString(digest)
			if (name != "winmm.dll" && !validModPath(name)) || err != nil || len(b) != sha256.Size {
				return false
			}
		}
	}
	for dir := range r.Created {
		if !validModPath(dir + "/file") {
			return false
		}
	}
	return true
}

func (r receipt) matches(name, digest string) bool {
	return digest != "" && (r.Files[name] == digest || r.Before[name] == digest)
}

func (r receipt) tracks(name string) bool {
	return r.Files[name] != "" || r.Before[name] != ""
}

type installation struct {
	mods        string
	names, dirs []string
	needed      map[string]bool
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

func parents(name string, dirs map[string]bool) {
	for parent := filepath.Dir(name); parent != "."; parent = filepath.Dir(parent) {
		dirs[filepath.ToSlash(parent)] = true
	}
}

func inspect(root string, files map[string][]byte) (*installation, error) {
	if !filepath.IsAbs(root) {
		return nil, errors.New("Expected an absolute Balatro save path.")
	}
	if len(files["Pilot/bootstrap.lua"]) == 0 || len(files[manifest]) == 0 || len(files["winmm.dll"]) == 0 {
		return nil, errors.New("The installer is incomplete.")
	}
	s := &installation{mods: filepath.Join(root, "Mods"), needed: map[string]bool{}}
	for _, dir := range []string{root, s.mods, s.path("Pilot")} {
		if _, err := directory(dir); err != nil {
			return nil, err
		}
	}
	raw, err := regularFile(s.receiptPath())
	if err != nil {
		return nil, err
	}
	s.raw = raw
	if raw != nil && (json.Unmarshal(raw, &s.previous) != nil || !s.previous.valid()) {
		return nil, fmt.Errorf("Invalid installer receipt at %s. No files changed.", s.receiptPath())
	}

	// Only the package and pinned releases supply filesystem paths. Ignore
	// unknown historical entries instead of trusting a path from a receipt.
	dirs := map[string]bool{}
	for name := range files {
		if name == "winmm.dll" {
			continue
		}
		if !validModPath(name) {
			return nil, fmt.Errorf("Invalid mod path %q", name)
		}
		s.names = append(s.names, name)
		parents(name, s.needed)
	}
	for name := range release100 {
		if files[name] == nil && (raw == nil || s.previous.tracks(name)) {
			s.names = append(s.names, name)
			parents(name, dirs)
		}
	}
	for name := range s.needed {
		dirs[name] = true
	}
	for dir := range dirs {
		s.dirs = append(s.dirs, dir)
	}
	sort.Strings(s.dirs)
	sort.Strings(s.names)
	for _, dir := range s.dirs {
		if _, err := directory(s.path(dir)); err != nil {
			return nil, err
		}
	}
	if raw == nil {
		// The two licenses distinguish Windows installs from the store ZIPs.
		// Never infer ownership of a pre-existing game DLL.
		for _, candidate := range []map[string]string{release100, inventory(files).Files} {
			if s.matchesLegacy(candidate) {
				s.legacy = true
				s.previous = receipt{Format: receiptV1, Files: candidate, Created: map[string]bool{}}
				for name := range candidate {
					parents(name, s.previous.Created)
				}
				break
			}
		}
	}
	return s, nil
}

func (s *installation) matchesLegacy(candidate map[string]string) bool {
	for _, name := range []string{"Pilot/LICENSE-Go.txt", "Pilot/LICENSE-Lovely.md"} {
		if candidate[name] == "" {
			return false
		}
	}
	for name, digest := range candidate {
		b, err := regularFile(s.path(name))
		if err != nil || b == nil || hash(b) != digest {
			return false
		}
	}
	return true
}

func (s *installation) checkManifestDirectory() error {
	dir := s.path("Pilot/lovely")
	if exists, err := directory(dir); err != nil || !exists {
		return err
	}
	entries, err := os.ReadDir(dir)
	if err != nil {
		return err
	}
	for _, entry := range entries {
		if strings.EqualFold(filepath.Ext(entry.Name()), ".toml") {
			return fmt.Errorf("Another Lovely manifest is active in %s. Move it outside Mods before continuing.", dir)
		}
	}
	return nil
}

// Commit the receipt last. If setup stops mid-update, the first record
// lets the next run distinguish old, new and user-edited files.
func (s *installation) withReceipt(changes []change, next receipt, before map[string]string, newLoader bool) ([]change, error) {
	final, err := json.Marshal(next)
	if err != nil {
		return nil, err
	}
	path := s.receiptPath()
	current := s.raw
	if len(changes) > 0 {
		next.Format = pendingFormat
		next.Before = before
		// Never claim a game-wide DLL on the strength of a pending write.
		if newLoader {
			next.LoaderGame = ""
			delete(next.Files, "winmm.dll")
		}
		for _, dir := range s.dirs {
			if s.previous.Created[dir] {
				next.Created[dir] = true
			}
		}
		pending, err := json.Marshal(next)
		if err != nil {
			return nil, err
		}
		if !bytes.Equal(current, pending) {
			changes = append([]change{{path, current, pending}}, changes...)
		}
		current = pending
	}
	if !bytes.Equal(current, final) {
		changes = append(changes, change{path, current, final})
	}
	return changes, nil
}
