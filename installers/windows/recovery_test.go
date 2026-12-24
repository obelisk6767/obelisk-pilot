package main

import (
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"testing"
)

func TestInterruptedRemovalPreservesReplacements(t *testing.T) {
	// Stop after the journal and after every deletion, including the DLL.
	// A new file at the last deleted path has the same bytes as the old one.
	files := fixture()
	for stop := 1; stop <= len(files)+1; stop++ {
		t.Run(fmt.Sprint(stop), func(t *testing.T) {
			d := t.TempDir()
			game, root := gameFolder(t, d), filepath.Join(d, "Balatro")
			s := installed(t, root, game, files)
			plan, _, err := s.planRemoval(game, files, true)
			if err != nil {
				t.Fatal(err)
			}
			if len(plan) != len(files)+2 || plan[0].path != s.receiptPath() || plan[1].path != s.path(manifest) {
				t.Fatal("expected a journal before the first deletion")
			}
			// Keep the original inode allocated even on hosts that recycle IDs.
			last := plan[max(1, stop-1)]
			if err := os.Link(last.path, filepath.Join(d, "original")); err != nil {
				t.Fatal(err)
			}
			if err := apply(plan[:stop]); err != nil {
				t.Fatal(err)
			}
			if stop == 1 {
				if err := os.Remove(last.path); err != nil {
					t.Fatal(err)
				}
			}
			put(t, last.path, last.before)
			if last.path == s.path(manifest) {
				if _, err := uninstall(root, game, files, true); err == nil {
					t.Fatal("removed dependencies of a replacement manifest")
				}
				check(t, s.path("Pilot/bootstrap.lua"), files["Pilot/bootstrap.lua"])
				check(t, last.path, last.before)
				if err := os.Rename(last.path, filepath.Join(d, "manual.toml")); err != nil {
					t.Fatal(err)
				}
			}
			if _, err := uninstall(root, game, files, true); err != nil {
				t.Fatal(err)
			}
			for _, c := range plan[1 : len(plan)-1] {
				if c.path == last.path && c.path != s.path(manifest) {
					check(t, c.path, c.before)
				} else {
					absent(t, c.path)
				}
			}
			absent(t, s.receiptPath())
		})
	}
}

func TestRemovalDoesNotAdoptPortableInstall(t *testing.T) {
	files := packageFiles(t)
	d := t.TempDir()
	game, root := gameFolder(t, d), filepath.Join(d, "Balatro")
	s := installed(t, root, game, files)
	plan, _, err := s.planRemoval(game, files, true)
	if err != nil {
		t.Fatal(err)
	}
	for i, c := range plan[1 : len(plan)-1] {
		if err := os.Link(c.path, filepath.Join(d, fmt.Sprintf("original-%d", i))); err != nil {
			t.Fatal(err)
		}
	}
	if err := apply(plan[:len(plan)-1]); err != nil {
		t.Fatal(err)
	}
	for name, data := range files {
		switch name {
		case "Pilot/LICENSE-Go.txt", "Pilot/LICENSE-Lovely.md":
			continue
		case "winmm.dll":
			put(t, filepath.Join(game, name), data)
		default:
			put(t, s.path(name), data)
		}
	}
	if _, err := install(root, game, files); err == nil {
		t.Fatal("repair adopted a portable installation")
	}
	if _, err := uninstall(root, game, files, true); err != nil {
		t.Fatal(err)
	}
	absent(t, s.receiptPath())
	check(t, filepath.Join(game, "winmm.dll"), files["winmm.dll"])
	for name, data := range files {
		if name != "winmm.dll" && name != "Pilot/LICENSE-Go.txt" && name != "Pilot/LICENSE-Lovely.md" {
			check(t, s.path(name), data)
		}
	}
}

func TestLegacyRemovalCannotProveOwnership(t *testing.T) {
	d := t.TempDir()
	game, root, files := gameFolder(t, d), filepath.Join(d, "Balatro"), fixture()
	s := installed(t, root, game, files)
	r := s.previous
	r.Format = receiptFormat + "/removing"
	raw, err := json.Marshal(r)
	if err != nil {
		t.Fatal(err)
	}
	put(t, s.receiptPath(), raw)
	if _, err := uninstall(root, game, files, true); err != nil {
		t.Fatal(err)
	}
	absent(t, s.receiptPath())
	check(t, s.path(manifest), files[manifest])
	check(t, s.path("Pilot/bootstrap.lua"), files["Pilot/bootstrap.lua"])
	check(t, filepath.Join(game, "winmm.dll"), files["winmm.dll"])
}

func TestRemovalRechecksIdentityAndJournalsRollback(t *testing.T) {
	d := t.TempDir()
	game, root, files := gameFolder(t, d), filepath.Join(d, "Balatro"), fixture()
	s := installed(t, root, game, files)
	plan, _, err := s.planRemoval(game, files, true)
	if err != nil {
		t.Fatal(err)
	}
	dll := filepath.Join(game, "winmm.dll")
	if err := os.Rename(dll, filepath.Join(d, "original.dll")); err != nil {
		t.Fatal(err)
	}
	put(t, dll, files["winmm.dll"])
	if err := apply(plan); err == nil {
		t.Fatal("removed a loader replaced after preflight")
	}
	check(t, s.path(manifest), files[manifest])
	if _, err := uninstall(root, game, files, true); err != nil {
		t.Fatal(err)
	}
	check(t, dll, files["winmm.dll"])
	absent(t, s.path("Pilot"))
}

func TestPendingDoesNotOwnPortableInstall(t *testing.T) {
	files := packageFiles(t)
	for _, format := range []string{pendingFormat, receiptV2 + "/installing"} {
		t.Run(format, func(t *testing.T) {
			d := t.TempDir()
			game, root := gameFolder(t, d), filepath.Join(d, "Balatro")
			s, err := inspect(root, files)
			if err != nil {
				t.Fatal(err)
			}
			plan, err := s.planInstall(game, files)
			if err != nil {
				t.Fatal(err)
			}
			for dir := range s.needed {
				if err := os.MkdirAll(s.path(dir), 0755); err != nil {
					t.Fatal(err)
				}
			}
			if format == pendingFormat {
				if err := apply(plan[:1]); err != nil {
					t.Fatal(err)
				}
			} else {
				// The earlier EXE put every planned hash in its first record.
				old := inventory(files)
				old.Format = format
				raw, err := json.Marshal(old)
				if err != nil {
					t.Fatal(err)
				}
				put(t, s.receiptPath(), raw)
			}
			absent(t, s.path(manifest))
			// A portable install has the same payload without the two EXE licenses.
			manual := map[string][]byte{}
			for name, b := range files {
				switch name {
				case "winmm.dll", "Pilot/LICENSE-Go.txt", "Pilot/LICENSE-Lovely.md":
					continue
				}
				manual[name] = b
				put(t, s.path(name), b)
			}
			if _, err := install(root, game, files); err == nil {
				t.Fatal("repair adopted a manual copy")
			}
			if _, err := uninstall(root, game, files, false); err != nil {
				t.Fatal(err)
			}
			for name, b := range manual {
				check(t, s.path(name), b)
			}
			absent(t, s.receiptPath())
			absent(t, filepath.Join(game, "winmm.dll"))
		})
	}
}

func TestStagedIdentityRequired(t *testing.T) {
	d := t.TempDir()
	game, root, files := gameFolder(t, d), filepath.Join(d, "Balatro"), fixture()
	s, err := inspect(root, files)
	if err != nil {
		t.Fatal(err)
	}
	plan, err := s.planInstall(game, files)
	if err != nil {
		t.Fatal(err)
	}
	for dir := range s.needed {
		if err := os.MkdirAll(s.path(dir), 0755); err != nil {
			t.Fatal(err)
		}
	}
	entry := s.path("Pilot/bootstrap.lua")
	for _, c := range plan {
		if err := c.apply(); err != nil {
			t.Fatal(err)
		}
		if c.path == entry {
			break
		}
	}
	// Keep the original inode alive and replace the destination with a
	// different file containing exactly the same bytes.
	if err := os.Rename(entry, filepath.Join(d, "original")); err != nil {
		t.Fatal(err)
	}
	put(t, entry, files["Pilot/bootstrap.lua"])
	if _, err := install(root, game, files); err == nil {
		t.Fatal("claimed an unrelated replacement")
	}
	if _, err := uninstall(root, game, files, false); err != nil {
		t.Fatal(err)
	}
	check(t, entry, files["Pilot/bootstrap.lua"])
}

func TestRefuseManualUpdateMatchingNextVersion(t *testing.T) {
	for _, format := range []string{receiptV2, receiptFormat} {
		t.Run(format, func(t *testing.T) {
			d := t.TempDir()
			game, root, files := gameFolder(t, d), filepath.Join(d, "Balatro"), fixture()
			s := installed(t, root, game, files)
			r := s.previous
			r.Format = format
			raw, err := json.Marshal(r)
			if err != nil {
				t.Fatal(err)
			}
			put(t, s.receiptPath(), raw)
			files[manifest] = []byte("manual update also present in the next release")
			put(t, s.path(manifest), files[manifest])
			if _, err := install(root, game, files); err == nil {
				t.Fatal("adopted a changed manifest")
			}
			if _, err := uninstall(root, game, files, false); err == nil {
				t.Fatal("deleted a changed manifest")
			}
			check(t, s.path(manifest), files[manifest])
			check(t, s.receiptPath(), raw)
			check(t, s.path("Pilot/bootstrap.lua"), files["Pilot/bootstrap.lua"])
		})
	}
}

func TestUpgradeSuspendsManifest(t *testing.T) {
	d := t.TempDir()
	game, root, files := gameFolder(t, d), filepath.Join(d, "Balatro"), fixture()
	s := installed(t, root, game, files)
	files["Pilot/bootstrap.lua"] = []byte("require('new')")
	files["Pilot/new.lua"] = []byte("return true")
	s, err := inspect(root, files)
	if err != nil {
		t.Fatal(err)
	}
	plan, err := s.planInstall(game, files)
	if err != nil {
		t.Fatal(err)
	}
	for _, c := range plan {
		if c.path == s.path("Pilot/bootstrap.lua") || c.path == s.path("Pilot/new.lua") {
			absent(t, s.path(manifest))
		}
		if err := c.apply(); err != nil {
			t.Fatal(err)
		}
		if c.path == s.path(manifest) && c.after != nil {
			check(t, s.path("Pilot/new.lua"), files["Pilot/new.lua"])
			check(t, s.path("Pilot/bootstrap.lua"), files["Pilot/bootstrap.lua"])
		}
	}
	check(t, s.path(manifest), files[manifest])
}

func TestRollbackFailureKeepsRecoveryRecord(t *testing.T) {
	d := t.TempDir()
	game, root, files := gameFolder(t, d), filepath.Join(d, "Balatro"), fixture()
	s := installed(t, root, game, files)
	files["Pilot/aaa.lua"] = []byte("early")
	files["Pilot/zzz.lua"] = []byte("late")
	s, err := inspect(root, files)
	if err != nil {
		t.Fatal(err)
	}
	plan, err := s.planInstall(game, files)
	if err != nil {
		t.Fatal(err)
	}
	locked, failed := errors.New("locked during rollback"), errors.New("write failed")
	err = execute(plan, func(c change) error {
		if c.path == s.path("Pilot/zzz.lua") && c.after != nil {
			return failed
		}
		if c.path == s.path("Pilot/aaa.lua") && c.after == nil {
			return locked
		}
		return c.apply()
	})
	if !errors.Is(err, locked) || !errors.Is(err, failed) {
		t.Fatalf("missing failure: %v", err)
	}
	absent(t, s.path(manifest))
	pending, err := inspect(root, files)
	if err != nil || pending.previous.Format != pendingFormat || !pending.previous.tracks("Pilot/aaa.lua") {
		t.Fatalf("lost progress: %v", err)
	}
	installed(t, root, game, files)
	check(t, s.path("Pilot/zzz.lua"), files["Pilot/zzz.lua"])
	check(t, s.path(manifest), files[manifest])
}

func TestResumeLegacyUninstall(t *testing.T) {
	files := packageFiles(t)
	if files["Pilot/LICENSE-Go.txt"] == nil {
		files["Pilot/LICENSE-Go.txt"] = []byte("Go")
		files["Pilot/LICENSE-Lovely.md"] = []byte("Lovely")
	}
	for _, action := range []string{"uninstall", "repair"} {
		t.Run(action, func(t *testing.T) {
			d := t.TempDir()
			game, root := gameFolder(t, d), filepath.Join(d, "Balatro")
			for name, data := range files {
				if name == "winmm.dll" {
					put(t, filepath.Join(game, name), data)
				} else {
					put(t, filepath.Join(root, "Mods", name), data)
				}
			}
			s, err := inspect(root, files)
			if err != nil || !s.legacy {
				t.Fatalf("legacy detection failed: %v", err)
			}
			plan, _, err := s.planRemoval(game, files, false)
			if err != nil {
				t.Fatal(err)
			}
			if err := apply(plan[:2]); err != nil {
				t.Fatal(err)
			}
			absent(t, s.path(manifest))
			pending, err := inspect(root, files)
			if err != nil || pending.previous.Format != removingFormat {
				t.Fatalf("missing uninstall record: %v", err)
			}
			if action == "repair" {
				installed(t, root, game, files)
				check(t, s.path(manifest), files[manifest])
			}
			if _, err := uninstall(root, game, files, true); err != nil {
				t.Fatal(err)
			}
			absent(t, s.path("Pilot"))
			check(t, filepath.Join(game, "winmm.dll"), files["winmm.dll"])
		})
	}
}

func TestCaseOnlyRename(t *testing.T) {
	const oldName, newName = "Pilot/game/actions.lua", "Pilot/game/Actions.lua"
	for _, action := range []string{"same-content", "updated-content", "collision"} {
		t.Run(action, func(t *testing.T) {
			d := t.TempDir()
			game, root, files := gameFolder(t, d), filepath.Join(d, "Balatro"), fixture()
			s := installed(t, root, game, files)
			files[newName] = files[oldName]
			if action == "collision" {
				if _, err := install(root, game, files); err == nil {
					t.Fatal("accepted a case collision")
				}
				check(t, s.receiptPath(), s.raw)
				return
			}
			delete(files, oldName)
			if action == "updated-content" {
				files[newName] = []byte("updated")
			}
			next := installed(t, root, game, files)
			check(t, s.path(newName), files[newName])
			if next.previous.tracks(oldName) || !next.previous.tracks(newName) {
				t.Fatal("incorrect ownership after case rename")
			}
			if _, err := uninstall(root, game, files, false); err != nil {
				t.Fatal(err)
			}
			absent(t, s.path("Pilot"))
		})
	}
}

func TestRollbackDuringResumedUninstall(t *testing.T) {
	d := t.TempDir()
	game, root, files := gameFolder(t, d), filepath.Join(d, "Balatro"), fixture()
	installed(t, root, game, files)
	files["Pilot/aaa.lua"] = []byte("new")
	files["Pilot/zzz.lua"] = []byte("last")
	s, err := inspect(root, files)
	if err != nil {
		t.Fatal(err)
	}
	plan, err := s.planInstall(game, files)
	if err != nil {
		t.Fatal(err)
	}
	for _, step := range plan {
		if err := step.apply(); err != nil {
			t.Fatal(err)
		}
		if step.path == s.path("Pilot/aaa.lua") {
			break
		}
	}
	s, err = inspect(root, files)
	if err != nil {
		t.Fatal(err)
	}
	removal, _, err := s.planRemoval(game, files, false)
	if err != nil {
		t.Fatal(err)
	}
	fail := errors.New("locked")
	err = execute(removal, func(c change) error {
		if c.path == s.path("Pilot/bootstrap.lua") {
			return fail
		}
		return c.apply()
	})
	if !errors.Is(err, fail) {
		t.Fatal(err)
	}
	installed(t, root, game, files)
}
