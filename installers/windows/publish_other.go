//go:build !windows

package main

import "os"

// Host tests need the same no-replace semantics as MoveFileW.
func publishNew(source, target string) error {
	return os.Link(source, target)
}
