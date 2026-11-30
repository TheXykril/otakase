package mobilecore

import (
	"fmt"
	"os"
	"path/filepath"
	"runtime/debug"
	"strings"
	"sync"
	"time"
)

// crashDirName is the folder under the cache dir that keeps crash reports,
// so Diagnostics can show what went wrong after the app closed.
const crashDirName = "otakase-crash"

const (
	// fatalName holds what the Go runtime prints when it stops the app.
	// It is opened empty at every start; a report a run left behind is
	// moved to fatalPreviousName first.
	fatalName         = "fatal.txt"
	fatalPreviousName = "fatal-previous.txt"
	// recoveredName collects panics the core caught and answered as an
	// error instead of closing the app.
	recoveredName = "recovered.txt"
	// maxRecovered keeps the recovered log small; older entries go first.
	maxRecovered = 32 << 10
	// maxReport is the most of one report handed to the app.
	maxReport = 32 << 10
)

var crashLog struct {
	sync.Mutex
	dir string
	out *os.File
}

// watchCrashes starts writing fatal Go errors to a file under dir. Safe to
// call again: the first directory that works is kept for the process.
func watchCrashes(dir string) {
	crashLog.Lock()
	defer crashLog.Unlock()
	if crashLog.out != nil {
		return
	}
	d := filepath.Join(dir, crashDirName)
	if os.MkdirAll(d, 0o700) != nil {
		return
	}
	current := filepath.Join(d, fatalName)
	if info, err := os.Stat(current); err == nil && info.Size() > 0 {
		_ = os.Rename(current, filepath.Join(d, fatalPreviousName))
	}
	f, err := os.OpenFile(current, os.O_CREATE|os.O_WRONLY|os.O_TRUNC, 0o600)
	if err != nil {
		return
	}
	if debug.SetCrashOutput(f, debug.CrashOptions{}) != nil {
		f.Close()
		return
	}
	crashLog.dir, crashLog.out = d, f
}

// notePanic records a panic the core recovered from. where names the work
// that failed (an operation name, never its input, which can hold signed
// addresses).
func notePanic(where string, value any) {
	entry := fmt.Sprintf("%s  %s: panic: %v\n%s\n", time.Now().UTC().Format(time.RFC3339), where, value, debug.Stack())
	crashLog.Lock()
	defer crashLog.Unlock()
	if crashLog.dir == "" {
		return
	}
	path := filepath.Join(crashLog.dir, recoveredName)
	old, _ := os.ReadFile(path)
	text := string(old) + entry
	if len(text) > maxRecovered {
		text = text[len(text)-maxRecovered:]
		if i := strings.Index(text, "\n\n"); i >= 0 {
			text = text[i+2:]
		}
	}
	_ = os.WriteFile(path, []byte(text), 0o600)
}

// guard keeps a background goroutine's panic from closing the app. Use as
// `defer guard("what")` at the top of the goroutine.
func guard(where string) {
	if r := recover(); r != nil {
		notePanic(where, r)
	}
}

type crashReport struct {
	// Fatal is what stopped the app last time it closed on an error, with
	// the time the report was written.
	Fatal   string `json:"fatal,omitempty"`
	FatalAt string `json:"fatal_at,omitempty"`
	// Recovered lists errors the core caught without closing the app.
	Recovered string `json:"recovered,omitempty"`
}

// readCrashReport returns the saved reports. clear removes them afterwards.
func readCrashReport(clear bool) crashReport {
	crashLog.Lock()
	defer crashLog.Unlock()
	var report crashReport
	if crashLog.dir == "" {
		return report
	}
	previous := filepath.Join(crashLog.dir, fatalPreviousName)
	if b, err := os.ReadFile(previous); err == nil && len(b) > 0 {
		report.Fatal = firstPart(string(b))
		if info, err := os.Stat(previous); err == nil {
			report.FatalAt = info.ModTime().UTC().Format(time.RFC3339)
		}
	}
	recovered := filepath.Join(crashLog.dir, recoveredName)
	if b, err := os.ReadFile(recovered); err == nil {
		report.Recovered = string(b)
	}
	if clear {
		_ = os.Remove(previous)
		_ = os.Remove(recovered)
	}
	return report
}

// firstPart keeps the start of a long report, where the error and the stack of
// the goroutine that failed are.
func firstPart(text string) string {
	if len(text) <= maxReport {
		return text
	}
	return text[:maxReport] + "\n[cut]"
}
