package main

import (
	_ "embed"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"strings"
	"syscall"
	"unicode/utf16"
	"unsafe"
)

//go:embed payload.zip
var payload []byte
var digest string                // Pinned at build time by tools/build.py.
var setupTitle = "Obelisk Pilot" // The release builder includes the manifest version.

func wide(s string) *uint16 {
	p, _ := syscall.UTF16PtrFromString(s)
	return p
}

func systemDLL(name string) *syscall.LazyDLL {
	return syscall.NewLazyDLL(filepath.Join(os.Getenv("SystemRoot"), "System32", name))
}

func message(text string, flags uintptr) uintptr {
	result, _, _ := systemDLL("user32.dll").NewProc("MessageBoxW").Call(0,
		uintptr(unsafe.Pointer(wide(text))), uintptr(unsafe.Pointer(wide(setupTitle))), flags)
	return result
}

func registry(root syscall.Handle, key, name string, flags uint32) string {
	var h syscall.Handle
	if syscall.RegOpenKeyEx(root, wide(key), 0, syscall.KEY_QUERY_VALUE|flags, &h) != nil {
		return ""
	}
	defer syscall.RegCloseKey(h)
	var data [32768]uint16
	n := uint32(unsafe.Sizeof(data))
	var typ uint32
	err := syscall.RegQueryValueEx(h, wide(name), nil, &typ, (*byte)(unsafe.Pointer(&data[0])), &n)
	if err != nil || typ != syscall.REG_SZ {
		return ""
	}
	return filepath.FromSlash(syscall.UTF16ToString(data[:]))
}

func running() (bool, error) {
	h, err := syscall.CreateToolhelp32Snapshot(syscall.TH32CS_SNAPPROCESS, 0)
	if err != nil {
		return false, err
	}
	defer syscall.CloseHandle(h)
	var p syscall.ProcessEntry32
	p.Size = uint32(unsafe.Sizeof(p))
	for err = syscall.Process32First(h, &p); err == nil; err = syscall.Process32Next(h, &p) {
		if strings.EqualFold(syscall.UTF16ToString(p.ExeFile[:]), "Balatro.exe") {
			return true, nil
		}
	}
	if err != syscall.ERROR_NO_MORE_FILES {
		return false, err
	}
	return false, nil
}

// Native Balatro.exe picker for nonstandard libraries. OPENFILENAMEW on x64.
type openFileName struct {
	size                           uint32
	owner, instance                uintptr
	filter, custom                 *uint16
	maxCustom, index               uint32
	file                           *uint16
	maxFile                        uint32
	fileTitle                      *uint16
	maxTitle                       uint32
	initial, title                 *uint16
	flags                          uint32
	offset, extension              uint16
	defaultExt                     *uint16
	data, hook, template, reserved uintptr
	reserved2, flagsEx             uint32
}

func chooseGame() (string, error) {
	var filename [32768]uint16
	filter := utf16.Encode([]rune("Balatro (Balatro.exe)\x00Balatro.exe\x00\x00"))
	dialog := openFileName{
		file: &filename[0], maxFile: uint32(len(filename)), filter: &filter[0], index: 1,
		title: wide(setupTitle + " - Select Balatro.exe in your game folder"),
		flags: 0x80000 | 0x1000 | 0x800 | 8,
	}
	dialog.size = uint32(unsafe.Sizeof(dialog))
	lib := systemDLL("comdlg32.dll")
	ok, _, _ := lib.NewProc("GetOpenFileNameW").Call(uintptr(unsafe.Pointer(&dialog)))
	if ok == 0 {
		code, _, _ := lib.NewProc("CommDlgExtendedError").Call()
		if code != 0 {
			return "", fmt.Errorf("Could not open the game picker (Windows code %d).", code)
		}
		return "", nil
	}
	file := syscall.UTF16ToString(filename[:])
	if !strings.EqualFold(filepath.Base(file), "Balatro.exe") {
		return "", errors.New("Please select Balatro.exe.")
	}
	return filepath.Dir(file), nil
}

func findGame() (string, error) {
	var direct []string
	roots := []string{registry(syscall.HKEY_CURRENT_USER, "Software\\Valve\\Steam", "SteamPath", 0)}
	for _, view := range []uint32{syscall.KEY_WOW64_32KEY, syscall.KEY_WOW64_64KEY} {
		direct = append(direct, registry(syscall.HKEY_LOCAL_MACHINE,
			"Software\\Microsoft\\Windows\\CurrentVersion\\Uninstall\\Steam App 2379780", "InstallLocation", view))
		roots = append(roots, registry(syscall.HKEY_LOCAL_MACHINE, "Software\\Valve\\Steam", "InstallPath", view))
	}
	for _, key := range []string{"ProgramFiles(x86)", "ProgramFiles"} {
		if dir := os.Getenv(key); dir != "" {
			roots = append(roots, filepath.Join(dir, "Steam"))
		}
	}
	if game := discover(direct, roots); game != "" {
		return game, nil
	}
	return chooseGame()
}

func run() (string, error) {
	base, err := os.UserConfigDir()
	if err != nil {
		return "", err
	}
	if !filepath.IsAbs(base) {
		return "", errors.New("Could not locate AppData.")
	}
	root := filepath.Join(base, "Balatro")
	busy, err := running()
	if err != nil {
		return "", err
	}
	if busy {
		return "", errors.New("Close Balatro and run this installer again.")
	}
	remove := len(os.Args) == 2 && os.Args[1] == "--uninstall"
	if len(os.Args) != 1 && !remove {
		return "", errors.New("Run Obelisk Pilot Setup without arguments to install, or with --uninstall to remove Pilot.")
	}
	files, err := readPackage(payload, digest)
	if err != nil {
		return "", err
	}
	s, err := inspect(root, files)
	if err != nil {
		return "", err
	}
	if s.installed() && !remove {
		prompt := "Obelisk Pilot is already installed."
		if s.legacy {
			prompt = "These files match an older Windows installer. Choose Cancel if you installed Pilot another way."
		}
		switch message(prompt+"\n\nYes — Update or repair without a backup.\nNo — Uninstall.\nCancel — Leave everything unchanged.", 0x23) {
		case 6: // Yes
		case 7: // No
			remove = true
		default:
			return "", nil
		}
	}
	if remove {
		if !s.installed() {
			return "No matching Windows installation was found. No files changed.", nil
		}
		prompt := "Remove unchanged Obelisk Pilot files?\n\nEdited files, other mods, saves, settings and results will stay in place."
		ownsLoader := s.previous.LoaderGame != "" && !s.sharedLoader()
		if ownsLoader {
			prompt += "\n\nSetup will also remove its own unchanged Lovely loader if it can verify the game folder."
		} else if s.legacy {
			prompt += "\n\nOnly continue if you used the previous Windows installer. Lovely will stay in place."
		}
		if message(prompt, 0x124) != 6 { // Yes/No, default to No.
			return "", nil
		}
		var game string
		if ownsLoader {
			game, err = findGame()
			if err != nil {
				return "", err
			}
		}
		return uninstall(root, game, files)
	}
	game, err := findGame()
	if err != nil || game == "" {
		return "", err
	}
	return install(root, game, files)
}

func main() {
	result, err := run()
	if err != nil {
		message("Obelisk Pilot setup could not finish.\n\n"+err.Error(), 0x10)
		os.Exit(1)
	}
	if result != "" {
		message(result, 0x40)
	}
}
