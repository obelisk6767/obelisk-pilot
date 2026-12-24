package main

import (
	"encoding/json"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func read(t *testing.T, path string) []byte {
	t.Helper()
	b, err := os.ReadFile(path)
	if err != nil {
		t.Fatal(err)
	}
	return b
}

func installed(t *testing.T, root, game string, files map[string][]byte) *installation {
	t.Helper()
	if _, err := install(root, game, files); err != nil {
		t.Fatal(err)
	}
	s, err := inspect(root, files)
	if err != nil || s.previous.Format != receiptFormat || s.previous.Before != nil {
		t.Fatalf("expected a completed receipt: %v", err)
	}
	return s
}

func TestRemovalDialogs(t *testing.T) {
	const cancel = 2
	for _, tc := range []struct {
		name                            string
		replies                         []uintptr
		pick, removePilot, removeLovely bool
	}{
		{"cancel-mode", []uintptr{cancel}, false, false, false},
		{"cancel-repair-picker", []uintptr{yes}, true, false, false},
		{"decline-removal", []uintptr{no, no}, false, false, false},
		{"cancel-loader", []uintptr{no, yes, cancel}, false, false, false},
		{"cancel-removal-picker", []uintptr{no, yes, yes}, true, false, false},
		{"keep-loader", []uintptr{no, yes, no}, false, true, false},
		{"explicit-removal", []uintptr{no, yes, yes}, true, true, true},
	} {
		t.Run(tc.name, func(t *testing.T) {
			d := t.TempDir()
			game, root, files := gameFolder(t, d), filepath.Join(d, "Balatro"), fixture()
			s := installed(t, root, game, files)
			n, picked := 0, false
			ask := func(prompt string, flags uintptr) uintptr {
				if n >= len(tc.replies) || flags != []uintptr{chooseAction, confirm, askLoader}[n] {
					t.Fatalf("unexpected prompt %q", prompt)
				}
				if n == 2 && (flags&0x300 != 0x100 || !strings.Contains(prompt, "Other Windows accounts")) {
					t.Fatal("loader prompt must warn about sharing and default to No")
				}
				n++
				return tc.replies[n-1]
			}
			picker := func() (string, error) {
				picked = true
				if tc.removeLovely {
					return game, nil
				}
				return "", nil
			}
			if _, err := setup(root, files, false, ask, picker); err != nil {
				t.Fatal(err)
			}
			if n != len(tc.replies) || picked != tc.pick {
				t.Fatal("unexpected dialog sequence")
			}
			if tc.removePilot {
				absent(t, s.path("Pilot"))
			} else {
				check(t, s.receiptPath(), s.raw)
				for name, b := range files {
					if name != "winmm.dll" {
						check(t, s.path(name), b)
					}
				}
			}
			if tc.removeLovely {
				absent(t, filepath.Join(game, "winmm.dll"))
			} else {
				check(t, filepath.Join(game, "winmm.dll"), files["winmm.dll"])
			}
		})
	}
}

func TestSharedGame(t *testing.T) {
	d := t.TempDir()
	game, files := gameFolder(t, d), fixture()
	root := filepath.Join(d, "Alice", "Balatro")
	first := installed(t, root, game, files)
	second := installed(t, filepath.Join(d, "Bob", "Balatro"), game, files)
	if second.previous.LoaderGame != "" {
		t.Fatal("second profile claimed the shared loader")
	}
	// --uninstall skips the mode prompt. Accept removal and keep Lovely.
	_, err := setup(root, files, true, func(_ string, flags uintptr) uintptr {
		if flags == confirm {
			return yes
		}
		return no
	}, func() (string, error) {
		t.Fatal("removing Pilot alone should not need a game picker")
		return "", nil
	})
	if err != nil {
		t.Fatal(err)
	}
	absent(t, first.path("Pilot"))
	check(t, second.path(manifest), files[manifest])
	check(t, filepath.Join(game, "winmm.dll"), files["winmm.dll"])
}

func TestProtectActiveManifest(t *testing.T) {
	for _, name := range []string{manifest, "Pilot/lovely/obelisk-pilot.toml"} {
		t.Run(name, func(t *testing.T) {
			d := t.TempDir()
			root, game, files := filepath.Join(d, "Balatro"), gameFolder(t, d), fixture()
			s := installed(t, root, game, files)
			edited := []byte("sources = [\"bootstrap.lua\"]\n# user change")
			put(t, s.path(name), edited)
			if _, err := uninstall(root, game, files, true); err == nil || !strings.Contains(err.Error(), "outside Mods") {
				t.Fatalf("expected a manifest conflict: %v", err)
			}
			check(t, s.path(name), edited)
			check(t, s.receiptPath(), s.raw)
			check(t, s.path("Pilot/bootstrap.lua"), files["Pilot/bootstrap.lua"])
			check(t, filepath.Join(game, "winmm.dll"), files["winmm.dll"])
			if err := os.Rename(s.path(name), filepath.Join(d, "saved.toml")); err != nil {
				t.Fatal(err)
			}
			if _, err := uninstall(root, game, files, false); err != nil {
				t.Fatal(err)
			}
			absent(t, s.path("Pilot/bootstrap.lua"))
		})
	}
}

func asV1(t *testing.T, s *installation) {
	t.Helper()
	r := s.previous
	r.Format = receiptV1
	b, err := json.Marshal(r)
	if err != nil {
		t.Fatal(err)
	}
	put(t, s.receiptPath(), b)
}

func TestVersionChange(t *testing.T) {
	const oldName, newName = "Pilot/game/actions.lua", "Pilot/actions.lua"
	for _, tc := range []string{"upgrade", "uninstall", "edited", "interrupted-v1"} {
		t.Run(tc, func(t *testing.T) {
			d := t.TempDir()
			root, game, files := filepath.Join(d, "Balatro"), gameFolder(t, d), fixture()
			s := installed(t, root, game, files)
			asV1(t, s)
			files[newName] = files[oldName]
			delete(files, oldName)
			files["Pilot/bootstrap.lua"] = []byte("updated entry")
			if tc == "edited" {
				put(t, s.path(oldName), []byte("edited"))
			}
			if tc == "interrupted-v1" {
				// The previous installer had already replaced this file.
				put(t, s.path("Pilot/bootstrap.lua"), files["Pilot/bootstrap.lua"])
			}
			if tc != "uninstall" {
				next := installed(t, root, game, files)
				check(t, s.path(newName), files[newName])
				if next.previous.tracks(oldName) {
					t.Fatal("retired path still owned")
				}
			}
			if _, err := uninstall(root, game, files, false); err != nil {
				t.Fatal(err)
			}
			if tc == "edited" {
				check(t, s.path(oldName), []byte("edited"))
			} else {
				absent(t, s.path("Pilot"))
			}
			absent(t, filepath.Join(root, "Pilot-Backups"))
		})
	}
}

func TestReceiptCannotAuthorizeUnknownFile(t *testing.T) {
	d := t.TempDir()
	root, game, files := filepath.Join(d, "Balatro"), gameFolder(t, d), fixture()
	s := installed(t, root, game, files)
	const unknown = "Pilot/personal/notes.txt"
	content := []byte("private")
	put(t, s.path(unknown), content)
	s.previous.Files[unknown] = hash(content)
	s.previous.Created["Pilot/personal"] = true
	asV1(t, s)
	updated := installed(t, root, game, files)
	if updated.previous.tracks(unknown) || updated.previous.Created["Pilot/personal"] {
		t.Fatal("trusted an arbitrary path from an older receipt")
	}
	if _, err := uninstall(root, game, files, false); err != nil {
		t.Fatal(err)
	}
	check(t, s.path(unknown), content)
}

func TestResumeInterruptedSetup(t *testing.T) {
	for _, start := range []string{"fresh", "upgrade"} {
		t.Run(start, func(t *testing.T) {
			// Stop after every published change, including the pending
			// receipt itself. Do not run the normal error rollback.
			for stop := 1; ; stop++ {
				d := t.TempDir()
				root, game, files := filepath.Join(d, "Balatro"), gameFolder(t, d), fixture()
				if start == "upgrade" {
					installed(t, root, game, files)
					delete(files, "Pilot/game/actions.lua")
					files["Pilot/new.lua"] = []byte("new")
					files["Pilot/bootstrap.lua"] = []byte("updated")
					files[manifest] = []byte("new manifest")
				}
				s, err := inspect(root, files)
				if err != nil {
					t.Fatal(err)
				}
				changes, err := s.planInstall(game, files)
				if err != nil {
					t.Fatal(err)
				}
				if len(changes) < 5 {
					t.Fatal("expected a multi-file transaction")
				}
				for dir := range s.needed {
					if err := os.MkdirAll(s.path(dir), 0755); err != nil {
						t.Fatal(err)
					}
				}
				if err := apply(changes[:stop]); err != nil {
					t.Fatal(err)
				}
				pending, err := inspect(root, files)
				if err != nil || pending.previous.Format != pendingFormat {
					t.Fatalf("step %d: missing progress record: %v", stop, err)
				}
				if start == "fresh" && pending.previous.LoaderGame != "" {
					t.Fatal("pending receipt claimed a newly planned DLL")
				}
				repaired := installed(t, root, game, files)
				for name, data := range files {
					if name == "winmm.dll" {
						check(t, filepath.Join(game, name), data)
					} else {
						check(t, s.path(name), data)
					}
				}
				if start == "upgrade" {
					absent(t, s.path("Pilot/game"))
				}
				if redo, err := repaired.planInstall(game, files); err != nil || len(redo) != 0 {
					t.Fatalf("step %d: second repair would rewrite files: %v", stop, err)
				}
				absent(t, filepath.Join(root, "Pilot-Backups"))
				if stop == len(changes)-1 {
					break
				}
			}
		})
	}
}

func TestRecoveryPreservesEdits(t *testing.T) {
	d := t.TempDir()
	root, game, files := filepath.Join(d, "Balatro"), gameFolder(t, d), fixture()
	s := installed(t, root, game, files)
	files["Pilot/bootstrap.lua"] = []byte("v2")
	files[manifest] = []byte("v2 manifest")
	changes, err := s.planInstall(game, files)
	if err != nil {
		t.Fatal(err)
	}
	if err := apply(changes[:2]); err != nil {
		t.Fatal(err)
	}
	put(t, s.path("Pilot/bootstrap.lua"), []byte("mine"))
	raw := read(t, s.receiptPath())
	if _, err := install(root, game, files); err == nil {
		t.Fatal("recovery overwrote an edit")
	}
	check(t, s.receiptPath(), raw)
	if _, err := uninstall(root, game, files, false); err != nil {
		t.Fatal(err)
	}
	check(t, s.path("Pilot/bootstrap.lua"), []byte("mine"))
	absent(t, s.path(manifest))
	absent(t, s.receiptPath())
}
