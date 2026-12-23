package internal

import (
	"errors"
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

func TestExitErrorWorthShowing(t *testing.T) {
	refused := errors.New("command failed after 3 attempts: dial unix /tmp/mpv.sock: connect: connection refused")
	cases := []struct {
		name   string
		err    error
		socket string
		want   bool
	}{
		{name: "no error", want: false},
		{name: "error without a player", err: errors.New("no links"), want: true},
		{name: "player already gone", err: refused, socket: "/tmp/mpv.sock", want: false},
		{name: "another player's socket", err: refused, socket: "/tmp/other.sock", want: true},
		{name: "player failed otherwise", err: errors.New("broken pipe"), socket: "/tmp/mpv.sock", want: true},
	}
	for _, tc := range cases {
		if got := exitErrorWorthShowing(tc.err, tc.socket); got != tc.want {
			t.Errorf("%s: got %v, want %v", tc.name, got, tc.want)
		}
	}
}
