package main

import (
	"bytes"
	"encoding/json"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func put(t *testing.T, path string, data []byte) {
	t.Helper()
	if err := os.MkdirAll(filepath.Dir(path), 0755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(path, data, 0644); err != nil {
		t.Fatal(err)
	}
}

func check(t *testing.T, path string, expected []byte) {
	t.Helper()
	got, err := os.ReadFile(path)
	if err != nil || !bytes.Equal(got, expected) {
		t.Fatalf("%s: %v or unexpected content", path, err)
	}
}

func gameFolder(t *testing.T, library string) string {
	t.Helper()
	dir := filepath.Join(library, "steamapps", "common", "Balatro")
	b := make([]byte, 70)
	copy(b, "MZ")
	b[60] = 64
	copy(b[64:], "PE\x00\x00\x64\x86")
	put(t, filepath.Join(dir, "Balatro.exe"), b)
	return dir
}

func TestSteam(t *testing.T) {
	temp := t.TempDir()
	steam := filepath.Join(temp, "Steam")
	library := filepath.Join(temp, "Steam Library \u2605")
	path := gameFolder(t, library)
	if discover([]string{path}, nil) != path || discover(nil, []string{library}) != path {
		t.Fatal("direct discovery failed")
	}
	if discover([]string{temp}, []string{steam}) != "" {
		t.Fatal("spurious detection")
	}
	for _, key := range []string{"path", "1"} {
		vdf := "\"libraryfolders\"\r\n{\r\n\t\"" + key + "\"\t\"" + strings.ReplaceAll(library, "\\", "\\\\") + "\"\r\n}"
		put(t, filepath.Join(steam, "steamapps", "libraryfolders.vdf"), []byte(vdf))
		if got := discover(nil, []string{steam}); got != path {
			t.Fatalf("library detection failed: %s", got)
		}
	}
	put(t, filepath.Join(path, "Balatro.exe"), []byte("unrelated file"))
	if gameAt(path) {
		t.Fatal("accepted invalid executable")
	}
}

func absent(t *testing.T, path string) {
	t.Helper()
	if _, err := os.Lstat(path); !os.IsNotExist(err) {
		t.Fatalf("%s should be absent: %v", path, err)
	}
}

func fixture() map[string][]byte {
	return map[string][]byte{
		"Pilot/bootstrap.lua":    []byte("BalatroPilot"),
		"Pilot/lovely.toml":      []byte("manifest"),
		"Pilot/game/actions.lua": []byte("actions"),
		"winmm.dll":              []byte("DLL"),
	}
}

func packageFiles(t *testing.T) map[string][]byte {
	t.Helper()
	name := os.Getenv("PILOT_TEST_PACKAGE")
	if name == "" {
		return fixture()
	}
	b, err := os.ReadFile(name)
	if err != nil {
		t.Fatal(err)
	}
	digest := hash(b)
	files, err := readPackage(b, digest)
	if err != nil {
		t.Fatal(err)
	}
	b[len(b)/2] ^= 1
	if _, err = readPackage(b, digest); err == nil {
		t.Fatal("accepted damaged package")
	}
	return files
}

func TestInstallReinstallAndUninstall(t *testing.T) {
	temp := t.TempDir()
	game := gameFolder(t, temp)
	root := filepath.Join(temp, "Player \u2605 folder", "Balatro")
	pilot := filepath.Join(root, "Mods", "Pilot")
	dll := filepath.Join(game, "winmm.dll")
	files := packageFiles(t)
	for _, file := range []string{"1/pilot-results.tsv", "1/save.jkr", "pilot-settings.txt", "Mods/lovely/log/test.log"} {
		put(t, filepath.Join(root, file), []byte("private"))
	}
	for i := 0; i < 2; i++ {
		if _, err := install(root, game, files); err != nil {
			t.Fatal(err)
		}
		for name, data := range files {
			if name == "winmm.dll" {
				check(t, dll, data)
			} else {
				check(t, filepath.Join(root, "Mods", name), data)
			}
		}
		absent(t, filepath.Join(root, "Pilot-Backups"))
		absent(t, filepath.Join(game, "version.dll.Pilot-backup"))
	}
	for i := 0; i < 2; i++ {
		if _, err := uninstall(root, game, files, true); err != nil {
			t.Fatal(err)
		}
		absent(t, pilot)
		absent(t, dll)
		absent(t, filepath.Join(root, "Pilot-Backups"))
	}
	for _, file := range []string{"1/pilot-results.tsv", "1/save.jkr", "pilot-settings.txt", "Mods/lovely/log/test.log"} {
		check(t, filepath.Join(root, file), []byte("private"))
	}
	if !gameAt(game) {
		t.Fatal("game changed")
	}
}

func TestUpgradePreservesUserFiles(t *testing.T) {
	temp := t.TempDir()
	game := gameFolder(t, temp)
	root := filepath.Join(temp, "Balatro")
	pilot := filepath.Join(root, "Mods", "Pilot")
	files := fixture()
	custom := filepath.Join(pilot, "game", "custom.lua")
	put(t, custom, []byte("mine"))
	if _, err := install(root, game, files); err != nil {
		t.Fatal(err)
	}
	entry := filepath.Join(pilot, "bootstrap.lua")
	extra := filepath.Join(pilot, "notes.txt")
	put(t, extra, []byte("keep"))
	files["Pilot/bootstrap.lua"] = []byte("BalatroPilot update")
	if err := os.Remove(filepath.Join(pilot, "lovely.toml")); err != nil {
		t.Fatal(err)
	}
	if _, err := install(root, game, files); err != nil {
		t.Fatal(err)
	}
	check(t, entry, files["Pilot/bootstrap.lua"])
	check(t, filepath.Join(pilot, "lovely.toml"), files["Pilot/lovely.toml"])
	check(t, extra, []byte("keep"))
	put(t, entry, []byte("edited"))
	if _, err := install(root, game, files); err == nil {
		t.Fatal("overwrote a modified file")
	}
	if _, err := uninstall(root, game, files, true); err != nil {
		t.Fatal(err)
	}
	check(t, entry, []byte("edited"))
	check(t, extra, []byte("keep"))
	check(t, custom, []byte("mine"))
	absent(t, filepath.Join(pilot, "game", "actions.lua"))
	absent(t, filepath.Join(pilot, "lovely.toml"))
	absent(t, filepath.Join(pilot, receiptFile))
	absent(t, filepath.Join(root, "Pilot-Backups"))
}

func TestPreserveLovely(t *testing.T) {
	for _, scenario := range []string{"pre-existing", "other-mod", "changed", "updated-before-repair", "different-game", "unavailable-game"} {
		t.Run(scenario, func(t *testing.T) {
			temp := t.TempDir()
			game := gameFolder(t, temp)
			root := filepath.Join(temp, "Balatro")
			files := fixture()
			dll := filepath.Join(game, "winmm.dll")
			expected := files["winmm.dll"]
			if scenario == "pre-existing" {
				put(t, dll, expected)
			}
			for i := 0; i < 2; i++ {
				if _, err := install(root, game, files); err != nil {
					t.Fatal(err)
				}
			}
			other := filepath.Join(root, "Mods", "AnotherMod", "lovely.toml")
			switch scenario {
			case "other-mod":
				put(t, other, []byte("other"))
			case "changed", "updated-before-repair":
				expected = []byte("updated externally")
				put(t, dll, expected)
				if scenario == "updated-before-repair" {
					files["winmm.dll"] = expected
					if _, err := install(root, game, files); err != nil {
						t.Fatal(err)
					}
				}
			case "different-game":
				game = gameFolder(t, filepath.Join(temp, "other"))
				put(t, filepath.Join(game, "winmm.dll"), expected)
			case "unavailable-game":
				game = ""
			}
			if _, err := uninstall(root, game, files, true); err != nil {
				t.Fatal(err)
			}
			check(t, dll, expected)
			absent(t, filepath.Join(root, "Mods", "Pilot"))
			if scenario == "other-mod" {
				check(t, other, []byte("other"))
			}
			if scenario == "different-game" {
				check(t, filepath.Join(game, "winmm.dll"), expected)
			}
		})
	}
}

func TestPreviousWindowsInstaller(t *testing.T) {
	files := packageFiles(t)
	if files["Pilot/LICENSE-Go.txt"] == nil {
		files["Pilot/LICENSE-Go.txt"] = []byte("Go")
		files["Pilot/LICENSE-Lovely.md"] = []byte("Lovely")
	}
	temp := t.TempDir()
	game := gameFolder(t, temp)
	root := filepath.Join(temp, "Balatro")
	pilot := filepath.Join(root, "Mods", "Pilot")
	dll := filepath.Join(game, "winmm.dll")
	for name, data := range files {
		if name != "winmm.dll" {
			put(t, filepath.Join(root, "Mods", name), data)
		}
	}
	put(t, dll, files["winmm.dll"])
	other := filepath.Join(pilot, "custom.txt")
	put(t, other, []byte("keep"))
	s, err := inspect(root, files)
	if err != nil || !s.legacy {
		t.Fatalf("unrecognized previous Windows installation: %v", err)
	}
	if _, err := install(root, game, files); err != nil {
		t.Fatal(err)
	}
	if _, err := uninstall(root, game, files, true); err != nil {
		t.Fatal(err)
	}
	check(t, other, []byte("keep"))
	check(t, dll, files["winmm.dll"])
	absent(t, filepath.Join(pilot, "bootstrap.lua"))
	absent(t, filepath.Join(root, "Pilot-Backups"))
}

func TestRefuseConflicts(t *testing.T) {
	for _, name := range []string{"winmm.dll", "version.dll", "Pilot/bootstrap.lua", "Pilot/" + receiptFile} {
		t.Run(name, func(t *testing.T) {
			temp := t.TempDir()
			game := gameFolder(t, temp)
			root := filepath.Join(temp, "Balatro")
			path := filepath.Join(game, name)
			if strings.HasPrefix(name, "Pilot/") {
				path = filepath.Join(root, "Mods", name)
			}
			data := []byte("BalatroPilot is not proof of ownership")
			if legacy := os.Getenv("PILOT_TEST_LEGACY"); name == "version.dll" && legacy != "" {
				var err error
				if data, err = os.ReadFile(legacy); err != nil {
					t.Fatal(err)
				}
			}
			put(t, path, data)
			if _, err := install(root, game, fixture()); err == nil {
				t.Fatal("expected refusal")
			}
			_, err := uninstall(root, game, fixture(), false)
			if (err != nil) != (name == "Pilot/"+receiptFile) {
				t.Fatalf("unexpected uninstall result: %v", err)
			}
			check(t, path, data)
			absent(t, filepath.Join(game, "version.dll.Pilot-backup"))
			absent(t, filepath.Join(root, "Pilot-Backups"))
			if name != "winmm.dll" {
				absent(t, filepath.Join(game, "winmm.dll"))
			}
		})
	}
}

func TestManualInstall(t *testing.T) {
	temp := t.TempDir()
	game := gameFolder(t, temp)
	root := filepath.Join(temp, "Balatro")
	files := fixture()
	for name, data := range files {
		if name != "winmm.dll" {
			put(t, filepath.Join(root, "Mods", name), data)
		}
	}
	files["Pilot/LICENSE-Go.txt"] = []byte("Go")
	files["Pilot/LICENSE-Lovely.md"] = []byte("Lovely")
	if _, err := install(root, game, files); err == nil {
		t.Fatal("claimed a manual installation")
	}
	if _, err := uninstall(root, game, files, true); err != nil {
		t.Fatal(err)
	}
	for _, name := range []string{"Pilot/bootstrap.lua", "Pilot/lovely.toml", "Pilot/game/actions.lua"} {
		check(t, filepath.Join(root, "Mods", name), files[name])
	}
	absent(t, filepath.Join(root, "Mods", "Pilot", receiptFile))
	absent(t, filepath.Join(game, "winmm.dll"))
}

func TestKeepExistingDirectoriesAndBackups(t *testing.T) {
	temp := t.TempDir()
	game := gameFolder(t, temp)
	root := filepath.Join(temp, "Balatro")
	dir := filepath.Join(root, "Mods", "Pilot", "game")
	if err := os.MkdirAll(dir, 0755); err != nil {
		t.Fatal(err)
	}
	backup := filepath.Join(root, "Pilot-Backups", "old", "Pilot", "bootstrap.lua")
	oldDLL := filepath.Join(game, "version.dll.Pilot-backup")
	put(t, backup, []byte("old"))
	put(t, oldDLL, []byte("old"))
	for i := 0; i < 2; i++ {
		if _, err := install(root, game, fixture()); err != nil {
			t.Fatal(err)
		}
	}
	if _, err := uninstall(root, game, fixture(), false); err != nil {
		t.Fatal(err)
	}
	if entries, err := os.ReadDir(dir); err != nil || len(entries) != 0 {
		t.Fatalf("expected the original empty directory: %v", err)
	}
	check(t, backup, []byte("old"))
	check(t, oldDLL, []byte("old"))
}

func TestRejectUnsafePaths(t *testing.T) {
	for _, scenario := range []string{"receipt", "linked-directory", "linked-file"} {
		t.Run(scenario, func(t *testing.T) {
			temp := t.TempDir()
			game := gameFolder(t, temp)
			root := filepath.Join(temp, "Balatro")
			files := fixture()
			if _, err := install(root, game, files); err != nil {
				t.Fatal(err)
			}
			pilot := filepath.Join(root, "Mods", "Pilot")
			path := filepath.Join(pilot, "game", "actions.lua")
			target := filepath.Join(root, "1", "save.jkr")
			if scenario == "receipt" {
				put(t, target, []byte("private"))
				s, err := inspect(root, files)
				if err != nil {
					t.Fatal(err)
				}
				s.previous.Files["Pilot/../../1/save.jkr"] = hash([]byte("private"))
				data, err := json.Marshal(s.previous)
				if err != nil {
					t.Fatal(err)
				}
				put(t, s.receiptPath(), data)
			} else {
				target = filepath.Join(root, "other", "actions.lua")
				put(t, target, []byte("private"))
				link, dest := path, target
				if scenario == "linked-directory" {
					link, dest = filepath.Dir(link), filepath.Dir(dest)
				}
				if err := os.Rename(link, link+".original"); err != nil {
					t.Fatal(err)
				}
				if err := os.Symlink(dest, link); err != nil {
					t.Skipf("symlinks unavailable: %v", err)
				}
			}
			if _, err := install(root, game, files); err == nil {
				t.Fatal("accepted an unsafe path on repair")
			}
			if _, err := uninstall(root, game, files, true); err == nil {
				t.Fatal("accepted an unsafe path on uninstall")
			}
			check(t, target, []byte("private"))
			check(t, filepath.Join(pilot, "bootstrap.lua"), files["Pilot/bootstrap.lua"])
			check(t, filepath.Join(game, "winmm.dll"), files["winmm.dll"])
		})
	}
}

func TestRollback(t *testing.T) {
	dir := t.TempDir()
	existing, created, conflict := filepath.Join(dir, "existing"), filepath.Join(dir, "created"), filepath.Join(dir, "conflict")
	put(t, existing, []byte("old"))
	put(t, conflict, []byte("other"))
	err := apply([]change{
		{path: existing, before: []byte("old"), after: []byte("new")},
		{path: created, after: []byte("new")},
		{path: conflict, after: []byte("new")},
	})
	if err == nil {
		t.Fatal("expected a conflict")
	}
	check(t, existing, []byte("old"))
	check(t, conflict, []byte("other"))
	absent(t, created)
}
