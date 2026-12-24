package main

import (
	"bytes"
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

func TestInstallAndUpgrade(t *testing.T) {
	temp := t.TempDir()
	game := gameFolder(t, temp)
	root := filepath.Join(temp, "Player \u2605 folder", "Balatro")
	ledger := filepath.Join(root, "1", "pilot-results.tsv")
	save := filepath.Join(root, "1", "save.jkr")
	other := filepath.Join(root, "Mods", "AnotherMod", "lovely.toml")
	pilot := filepath.Join(root, "Mods", "Pilot")
	dll := filepath.Join(game, "winmm.dll")
	for _, file := range []string{ledger, save, other} {
		put(t, file, []byte("private"))
	}
	files := map[string][]byte{"Pilot/bootstrap.lua": []byte("BalatroPilot"), "winmm.dll": []byte("DLL")}
	if name := os.Getenv("PILOT_TEST_PACKAGE"); name != "" {
		b, err := os.ReadFile(name)
		if err != nil {
			t.Fatal(err)
		}
		files, err = readPackage(b, hash(b))
		if err != nil {
			t.Fatal(err)
		}
		digest := hash(b)
		b[len(b)/2] ^= 1
		if _, err = readPackage(b, digest); err == nil {
			t.Fatal("accepted damaged package")
		}
	}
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
	put(t, filepath.Join(pilot, "custom.txt"), []byte("backup me"))
	if _, err := install(root, game, files); err != nil {
		t.Fatal(err)
	}
	backups, _ := filepath.Glob(filepath.Join(root, "Pilot-Backups", "*", "Pilot", "custom.txt"))
	if len(backups) != 1 {
		t.Fatal("expected one backup")
	}
	check(t, backups[0], []byte("backup me"))
	moved, err := backup(root, pilot)
	if err != nil || moved == "" {
		t.Fatalf("uninstall failed: %v", err)
	}
	if _, err := os.Stat(pilot); !os.IsNotExist(err) {
		t.Fatal("Pilot still present")
	}
	check(t, dll, files["winmm.dll"])
	for _, file := range []string{ledger, save, other} {
		check(t, file, []byte("private"))
	}
}

func TestRefuseConflicts(t *testing.T) {
	for _, name := range []string{"winmm.dll", "version.dll", "bootstrap.lua"} {
		temp := t.TempDir()
		game := gameFolder(t, temp)
		root := filepath.Join(temp, "Balatro")
		path := filepath.Join(game, name)
		if name == "bootstrap.lua" {
			path = filepath.Join(root, "Mods", "Pilot", name)
		}
		put(t, path, []byte("unknown"))
		if _, err := install(root, game, map[string][]byte{"winmm.dll": []byte("DLL"), "Pilot/bootstrap.lua": []byte("BalatroPilot")}); err == nil {
			t.Fatal("expected refusal")
		}
		check(t, path, []byte("unknown"))
	}
}

func TestRollback(t *testing.T) {
	temp := t.TempDir()
	game := gameFolder(t, temp)
	root := filepath.Join(temp, "Balatro")
	entry := filepath.Join(root, "Mods", "Pilot", "bootstrap.lua")
	put(t, entry, []byte("BalatroPilot original"))
	// A missing staged directory makes the final rename fail after the loader write.
	if _, err := install(root, game, map[string][]byte{"winmm.dll": []byte("DLL")}); err == nil {
		t.Fatal("expected failure")
	}
	check(t, entry, []byte("BalatroPilot original"))
	if _, err := os.Stat(filepath.Join(game, "winmm.dll")); !os.IsNotExist(err) {
		t.Fatal("partial loader")
	}
}

func TestLegacy(t *testing.T) {
	name := os.Getenv("PILOT_TEST_LEGACY")
	if name == "" {
		t.Skip("optional legacy Lovely DLL not supplied")
	}
	data, err := os.ReadFile(name)
	if err != nil {
		t.Fatal(err)
	}
	temp := t.TempDir()
	game := gameFolder(t, temp)
	root := filepath.Join(temp, "Balatro")
	old := filepath.Join(game, "version.dll")
	put(t, old, data)
	if _, err = install(root, game, map[string][]byte{"winmm.dll": []byte("DLL")}); err == nil {
		t.Fatal("expected rollback")
	}
	check(t, old, data)
	if _, err = install(root, game, map[string][]byte{"winmm.dll": []byte("DLL"), "Pilot/bootstrap.lua": []byte("BalatroPilot")}); err != nil {
		t.Fatal(err)
	}
	check(t, old+".Pilot-backup", data)
	if _, err := os.Stat(old); !os.IsNotExist(err) {
		t.Fatal("legacy loader still active")
	}
}
