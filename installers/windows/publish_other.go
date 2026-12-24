//go:build !windows

package main

import (
	"fmt"
	"os"
	"syscall"
)

// Host tests need the same no-replace semantics as MoveFileW.
func publishNew(source, target string) error {
	return os.Link(source, target)
}

// A same-directory rename preserves the device and inode of a staged file.
func fileID(f *os.File) (string, error) {
	info, err := f.Stat()
	if err != nil {
		return "", err
	}
	stat := info.Sys().(*syscall.Stat_t)
	return fmt.Sprintf("%x-%x", stat.Dev, stat.Ino), nil
}
