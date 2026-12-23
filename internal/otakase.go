package internal

import (
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"runtime"
	"time"
)

// LogFileName is the debug log inside the storage directory.
//
// It carries the program's name rather than being a bare debug.log, because it
// leaves that directory constantly: it is the first thing a bug report asks
// for, and a file called debug.log in someone's downloads folder says nothing
// about what produced it.
const LogFileName = "otakase-debug.log"

// ClearLogFile empties the log at path, creating it and its folder when
// they are missing. Every launch starts a fresh log.
func ClearLogFile(path string) error {
	// Drop any cached append handle first: it still points at the pre-truncation
	// file description, and writing through it would restore the old length.
	if err := CloseLogFile(); err != nil {
		return fmt.Errorf("failed to close log file: %w", err)
	}

	if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
		return fmt.Errorf("creating the log folder: %w", err)
	}
	if err := os.WriteFile(path, nil, 0o666); err != nil {
		return fmt.Errorf("emptying the log: %w", err)
	}
	return nil
}

// Log appends data to the debug log as JSON, stamped with the time and the
// file and line it was logged from.
func Log(data any) error {
	encoded, marshalErr := json.Marshal(data)
	if marshalErr != nil {
		return marshalErr
	}
	// Skip 1 is the caller of Log, which is the line worth knowing.
	_, file, line, found := runtime.Caller(1)
	if !found {
		return errors.New("unable to get caller information")
	}
	stamp := time.Now().Format("2006/01/02 15:04:05")
	return writeLogLine(fmt.Sprintf("[LOG] %s %s:%d: %s\n", stamp, file, line, encoded))
}

// Out prints a message for whoever runs the program.
func Out(data any) {
	fmt.Println(data)
}
