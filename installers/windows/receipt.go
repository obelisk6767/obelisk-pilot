package main

import (
	"bytes"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"maps"
	"os"
	"path/filepath"
	"sort"
	"strings"
)

const (
	receiptFile    = ".obelisk-install.json"
	receiptV1      = "obelisk-pilot/windows/1"
	receiptV2      = "obelisk-pilot/windows/2"
	receiptFormat  = "obelisk-pilot/windows/3"
	removingFormat = "obelisk-pilot/windows/4/removing"
	pendingFormat  = receiptFormat + "/installing"
	manifest       = "Pilot/lovely.toml"
)

// Files records confirmed ownership. Staged entries are evidence only if
// the file at the destination still has the staged file's identity.
type publication struct {
	ID   string `json:"id"`
	Hash string `json:"hash"`
}

type receipt struct {
	Format     string                 `json:"format"`
	Files      map[string]string      `json:"files"`
	Created    map[string]bool        `json:"created"`
	LoaderGame string                 `json:"loader_game,omitempty"`
	Before     map[string]string      `json:"before,omitempty"` // Old v2 in-progress records only.
	Staged     map[string]publication `json:"staged,omitempty"`
	IDs        map[string]string      `json:"ids,omitempty"` // Only files verified for this removal.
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

func validDigest(value string) bool {
	b, err := hex.DecodeString(value)
	return err == nil && len(b) == sha256.Size
}

func (r receipt) valid() bool {
	switch r.Format {
	case receiptV1, receiptV2, receiptFormat, receiptV2 + "/installing", receiptFormat + "/removing":
		if r.Files["Pilot/bootstrap.lua"] == "" || r.Files[manifest] == "" {
			return false
		}
	case pendingFormat, removingFormat:
	default:
		return false
	}
	if r.Files == nil || r.Created == nil || (r.LoaderGame != "") != (r.Files["winmm.dll"] != "") ||
		r.Before["winmm.dll"] != "" || (len(r.Before) != 0 && r.Format != receiptV2+"/installing") {
		return false
	}
	if r.Format == removingFormat {
		if len(r.IDs) != len(r.Files) {
			return false
		}
		for name := range r.Files {
			if r.IDs[name] == "" {
				return false
			}
		}
	} else if len(r.IDs) != 0 {
		return false
	}
	for _, records := range []map[string]string{r.Files, r.Before} {
		for name, digest := range records {
			if (name != "winmm.dll" && !validModPath(name)) || !validDigest(digest) {
				return false
			}
		}
	}
	for name, proof := range r.Staged {
		if r.Format != pendingFormat || !validModPath(name) || proof.ID == "" || !validDigest(proof.Hash) {
			return false
		}
	}
	for dir := range r.Created {
		if !validModPath(dir + "/file") {
			return false
		}
	}
	return true
}

func (r receipt) matches(name, digest, id string) bool {
	return digest != "" && r.Files[name] == digest && (r.Format != removingFormat || r.IDs[name] == id)
}

func (r receipt) tracks(name string) bool {
	return r.Files[name] != ""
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

	if s.previous.Format == receiptV2+"/installing" {
		// v2 recorded every planned target as owned, even before writing
		// the first file. Only the old hashes prove prior ownership.
		confirmed := map[string]string{}
		for name, digest := range s.previous.Before {
			confirmed[name] = digest
		}
		if s.previous.LoaderGame != "" {
			confirmed["winmm.dll"] = s.previous.Files["winmm.dll"]
		}
		s.previous.Files, s.previous.Before, s.previous.Format = confirmed, nil, pendingFormat
	}
	if s.previous.Format == receiptFormat+"/removing" {
		// Early legacy removals recorded only hashes, so no surviving file
		// can be distinguished from an independent replacement.
		s.previous = receipt{Format: removingFormat, Files: map[string]string{}, Created: map[string]bool{}}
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
		if files[name] == nil && (raw == nil || s.previous.tracks(name) || s.previous.Staged[name].ID != "") {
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
				s.previous = receipt{Format: receiptV1, Files: maps.Clone(candidate), Created: map[string]bool{}}
				for name := range candidate {
					parents(name, s.previous.Created)
				}
				break
			}
		}
	}
	if err := s.recoverPublications(); err != nil {
		return nil, err
	}
	if err := s.resolveAliases(files); err != nil {
		return nil, err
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

// Persist identity before publication. A crash on either side of the rename
// leaves evidence that can be checked without trusting a planned hash.
type journal struct {
	path   string
	raw    []byte
	record receipt
}

func (j *journal) stage(path string, f *os.File, data []byte) error {
	name := "winmm.dll"
	if j.record.LoaderGame == "" || path != filepath.Join(j.record.LoaderGame, name) {
		rel, err := filepath.Rel(filepath.Dir(filepath.Dir(j.path)), path)
		if err != nil || !validModPath(filepath.ToSlash(rel)) {
			return fmt.Errorf("Invalid staged mod path %q", path)
		}
		name = filepath.ToSlash(rel)
	}
	id, err := fileID(f)
	if err != nil {
		return err
	}
	if j.record.Format == removingFormat {
		// Rollback recreates a deleted file with a fresh identity.
		if j.record.Files[name] != hash(data) {
			return fmt.Errorf("Unexpected rollback content for %s", path)
		}
		j.record.IDs[name] = id
	} else {
		j.record.Staged[name] = publication{ID: id, Hash: hash(data)}
	}
	raw, err := json.Marshal(j.record)
	if err != nil {
		return err
	}
	if err := (change{path: j.path, before: j.raw, after: raw}).apply(); err != nil {
		return err
	}
	j.raw = raw
	return nil
}

// Only inspect names from the package and release inventory. The normal
// content check still runs before an owned file can be changed or removed.
func (s *installation) recoverPublications() error {
	for _, name := range s.names {
		proof, ok := s.previous.Staged[name]
		if !ok {
			continue
		}
		path := s.path(name)
		info, err := os.Lstat(path)
		if os.IsNotExist(err) {
			continue
		}
		if err != nil {
			return err
		}
		if !info.Mode().IsRegular() {
			return fmt.Errorf("Expected a regular file at %s", path)
		}
		f, err := os.Open(path)
		if err != nil {
			return err
		}
		id, err := fileID(f)
		f.Close()
		if err != nil {
			return err
		}
		if id == proof.ID {
			s.previous.Files[name] = proof.Hash
		}
	}
	s.previous.Staged = nil
	return nil
}

func (s *installation) withReceipt(changes []change, next receipt, confirmed map[string]string) ([]change, error) {
	final, err := json.Marshal(next)
	if err != nil {
		return nil, err
	}
	path := s.receiptPath()
	if len(changes) == 0 {
		if bytes.Equal(s.raw, final) {
			return nil, nil
		}
		return []change{{path: path, before: s.raw, after: final}}, nil
	}
	record := receipt{Format: pendingFormat, Files: confirmed, Created: maps.Clone(next.Created), Staged: map[string]publication{}}
	if record.tracks("winmm.dll") {
		record.LoaderGame = next.LoaderGame
	}
	for _, dir := range s.dirs {
		if s.previous.Created[dir] {
			record.Created[dir] = true
		}
	}
	pending, err := json.Marshal(record)
	if err != nil {
		return nil, err
	}
	j := &journal{path: path, raw: s.raw, record: record}
	plan := []change{{path: path, before: s.raw, after: pending, log: j, checkpoint: s.recovering()}}
	for _, c := range changes {
		// A game-wide loader is claimed only by the final receipt.
		if c.after != nil && c.path != filepath.Join(next.LoaderGame, "winmm.dll") {
			c.log = j
		}
		plan = append(plan, c)
	}
	return append(plan, change{path: path, before: pending, after: final, log: j}), nil
}

func (s *installation) sameEntry(old, name string) bool {
	if old == name || !strings.EqualFold(old, name) {
		return false
	}
	a, err := os.Lstat(s.path(old))
	if err != nil {
		return false
	}
	b, err := os.Lstat(s.path(name))
	return err == nil && os.SameFile(a, b)
}

// A case-only rename can resolve to a single file on Windows. Keep the
// package spelling for lookups and never also retire that destination.
func (s *installation) resolveAliases(files map[string][]byte) error {
	targets := map[string]string{}
	for name := range files {
		key := strings.ToLower(name)
		if targets[key] != "" {
			return fmt.Errorf("Package paths differ only by case: %s and %s", targets[key], name)
		}
		targets[key] = name
	}
	skip := map[string]bool{}
	for old, digest := range s.previous.Files {
		name := targets[strings.ToLower(old)]
		if !s.sameEntry(old, name) {
			continue
		}
		if s.previous.tracks(name) {
			return fmt.Errorf("Duplicate installer paths for %s", name)
		}
		s.previous.Files[name] = digest
		delete(s.previous.Files, old)
		if s.previous.IDs != nil {
			s.previous.IDs[name] = s.previous.IDs[old]
			delete(s.previous.IDs, old)
		}
		skip[old] = true
	}
	if len(skip) > 0 {
		names := s.names[:0]
		for _, name := range s.names {
			if !skip[name] {
				names = append(names, name)
			}
		}
		s.names = names
	}
	for old := range s.previous.Created {
		for dir := range s.needed {
			if s.sameEntry(old, dir) {
				s.previous.Created[dir] = s.previous.Created[old]
				delete(s.previous.Created, old)
			}
		}
	}
	return nil
}

func (s *installation) recovering() bool {
	return s.previous.Format == pendingFormat || s.previous.Format == removingFormat
}

// Publish identities before the first deletion. Leave the journal until the
// last one succeeds, even when the original installation had no receipt.
func (s *installation) withRemovalReceipt(changes []change, record receipt) ([]change, error) {
	path := s.receiptPath()
	if len(changes) == 0 {
		return []change{{path: path, before: s.raw}}, nil
	}
	raw, err := json.Marshal(record)
	if err != nil {
		return nil, err
	}
	j := &journal{path: path, raw: s.raw, record: record}
	// Even a successful rollback must retain the identity checks. The
	// failure could have been caused by a replacement with identical bytes.
	plan := []change{{path: path, before: s.raw, after: raw, log: j, checkpoint: true}}
	for _, c := range changes {
		c.log = j
		plan = append(plan, c)
	}
	return append(plan, change{path: path, before: raw}), nil
}
