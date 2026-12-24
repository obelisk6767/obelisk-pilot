package main

import (
	"bytes"
	"errors"
	"fmt"
	"os"
	"path/filepath"
)

// Original bytes live in memory only until setup finishes.
type change struct {
	path          string
	before, after []byte
	id            string // Required when removing an owned file.
	log           *journal
	checkpoint    bool // Verified progress from a previous attempt survives a retry.
}

func same(a, b []byte) bool {
	return (a == nil) == (b == nil) && bytes.Equal(a, b)
}

func (c change) check() error {
	current, id, err := readWithID(c.path)
	if err != nil {
		return err
	}
	if !same(current, c.before) || (c.id != "" && c.id != id) {
		return fmt.Errorf("File changed during setup: %s", c.path)
	}
	return nil
}

func (c change) apply() error {
	// Staging a file advances the on-disk record between plan steps.
	if c.log != nil && c.path == c.log.path {
		c.before = c.log.raw
	}
	if c.after == nil {
		if err := c.check(); err != nil {
			return err
		}
		return os.Remove(c.path)
	}
	f, err := os.CreateTemp(filepath.Dir(c.path), ".pilot-*.tmp")
	if err != nil {
		return err
	}
	defer os.Remove(f.Name())
	_, err = f.Write(c.after)
	if err == nil {
		err = f.Sync()
	}
	if err == nil && c.log != nil && c.path != c.log.path {
		err = c.log.stage(c.path, f, c.after)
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
		err = publishNew(f.Name(), c.path)
	} else {
		err = os.Rename(f.Name(), c.path)
	}
	if err == nil && c.log != nil && c.path == c.log.path {
		c.log.raw = c.after
	}
	return err
}

func apply(changes []change) error {
	return execute(changes, change.apply)
}

func execute(changes []change, write func(change) error) error {
	for i, c := range changes {
		if err := write(c); err != nil {
			for j := i - 1; j >= 0; j-- {
				prev := changes[j]
				if prev.checkpoint {
					break
				}
				undo := change{path: prev.path, before: prev.after, after: prev.before}
				if prev.id != "" {
					undo.log = prev.log
				}
				if prev.log != nil && prev.path == prev.log.path {
					undo.before = prev.log.raw
				}
				if rollbackErr := write(undo); rollbackErr != nil {
					// Never restore the old manifest or discard the recovery
					// record while a later file is still at its new version.
					return errors.Join(err, fmt.Errorf("Rollback stopped. Run setup again to recover. %w", rollbackErr))
				}
			}
			return err
		}
	}
	return nil
}
