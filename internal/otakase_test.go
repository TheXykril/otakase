package internal

import (
	"os"
	"path/filepath"
	"testing"
)

func TestClearLogFileStartsAnEmptyLog(t *testing.T) {
	logPath := filepath.Join(t.TempDir(), "not-yet", "otakase-debug.log")

	if err := ClearLogFile(logPath); err != nil {
		t.Fatalf("a missing folder should be created: %v", err)
	}
	if err := os.WriteFile(logPath, []byte("the last run"), 0o644); err != nil {
		t.Fatal(err)
	}
	if err := ClearLogFile(logPath); err != nil {
		t.Fatalf("an existing log should be emptied: %v", err)
	}
	info, err := os.Stat(logPath)
	if err != nil {
		t.Fatalf("the log should exist: %v", err)
	}
	if info.Size() != 0 {
		t.Fatalf("the log kept %d bytes", info.Size())
	}
}
