package main

import (
	"bytes"
	"errors"
	"fmt"
	"os"
	"path/filepath"
)

// Keep the original bytes in memory only for the duration of a transaction.
// Replacements use a fresh file so a hard link cannot modify a second copy.
type change struct {
	path          string
	before, after []byte
}

func same(a, b []byte) bool {
	return (a == nil) == (b == nil) && bytes.Equal(a, b)
}

func (c change) check() error {
	current, err := regularFile(c.path)
	if err != nil {
		return err
	}
	if !same(current, c.before) {
		return fmt.Errorf("File changed during setup: %s", c.path)
	}
	return nil
}

func (c change) apply() error {
	if c.after == nil {
		if err := c.check(); err != nil {
			return err
		}
		return os.Remove(c.path)
	}
	// Never expose partial bytes, including on the first install.
	f, err := os.CreateTemp(filepath.Dir(c.path), ".pilot-*.tmp")
	if err != nil {
		return err
	}
	defer os.Remove(f.Name())
	_, err = f.Write(c.after)
	if err == nil {
		err = f.Sync()
	}
	if err = errors.Join(err, f.Close()); err != nil {
		return err
	}
	if data, err := regularFile(f.Name()); err != nil || !same(data, c.after) {
		return fmt.Errorf("Verification failed for %s", c.path)
	}
	if err := c.check(); err != nil {
		return err
	}
	if c.before == nil {
		return publishNew(f.Name(), c.path)
	}
	return os.Rename(f.Name(), c.path)
}

func apply(changes []change) error {
	for i, c := range changes {
		if err := c.apply(); err != nil {
			for j := i - 1; j >= 0; j-- {
				prev := changes[j]
				err = errors.Join(err, change{prev.path, prev.after, prev.before}.apply())
			}
			return err
		}
	}
	return nil
}
