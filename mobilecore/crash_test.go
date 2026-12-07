package mobilecore

import (
	"encoding/json"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

// useCrashDir points the crash log at a fresh folder for one test.
func useCrashDir(t *testing.T) string {
	t.Helper()
	dir := t.TempDir()
	crashLog.Lock()
	old := crashLog.dir
	crashLog.dir = filepath.Join(dir, crashDirName)
	crashLog.Unlock()
	if err := os.MkdirAll(filepath.Join(dir, crashDirName), 0o700); err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() {
		crashLog.Lock()
		crashLog.dir = old
		crashLog.Unlock()
	})
	return filepath.Join(dir, crashDirName)
}

func TestPanickingRequestIsAnsweredAndLogged(t *testing.T) {
	useCrashDir(t)
	result := make(chan string, 1)
	answerGuarded(result, `{"version":1,"operation":"search","query":"secret-address"}`, func() string {
		var m map[string]int
		m["x"] = 1 // nil map write panics
		return ""
	})
	var out response
	if err := json.Unmarshal([]byte(<-result), &out); err != nil {
		t.Fatal(err)
	}
	if out.Error == nil || out.Error.Code != "internal" || !out.Error.Retryable {
		t.Fatalf("answer = %+v", out)
	}
	report := readCrashReport(false)
	if !strings.Contains(report.Recovered, "search: panic: assignment to entry in nil map") {
		t.Fatalf("recovered = %q", report.Recovered)
	}
	if strings.Contains(report.Recovered, "secret-address") {
		t.Fatal("request input leaked into the report")
	}
}

func TestGuardKeepsGoroutineFromClosingTheApp(t *testing.T) {
	useCrashDir(t)
	done := make(chan struct{})
	go func() {
		defer close(done)
		defer guard("cast")
		var p *castSession
		_ = p.req // nil pointer
	}()
	<-done
	if !strings.Contains(readCrashReport(false).Recovered, "cast: panic:") {
		t.Fatal("panic not recorded")
	}
}

func TestRecoveredLogStaysSmall(t *testing.T) {
	useCrashDir(t)
	for range 400 {
		notePanic("search", strings.Repeat("x", 200))
	}
	report := readCrashReport(false)
	if len(report.Recovered) > maxRecovered || !strings.HasSuffix(report.Recovered, "\n") {
		t.Fatalf("recovered log is %d bytes", len(report.Recovered))
	}
	if !strings.Contains(report.Recovered, "search: panic:") {
		t.Fatal("latest entry missing")
	}
}

func TestFatalReportFromLastRunIsKept(t *testing.T) {
	dir := t.TempDir()
	crash := filepath.Join(dir, crashDirName)
	if err := os.MkdirAll(crash, 0o700); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(crash, fatalName), []byte("fatal error: concurrent map writes\n"), 0o600); err != nil {
		t.Fatal(err)
	}
	crashLog.Lock()
	oldDir, oldOut := crashLog.dir, crashLog.out
	crashLog.dir, crashLog.out = "", nil
	crashLog.Unlock()
	t.Cleanup(func() {
		crashLog.Lock()
		if crashLog.out != nil && crashLog.out != oldOut {
			crashLog.out.Close()
		}
		crashLog.dir, crashLog.out = oldDir, oldOut
		crashLog.Unlock()
	})
	watchCrashes(dir)
	report := readCrashReport(false)
	if !strings.Contains(report.Fatal, "concurrent map writes") || report.FatalAt == "" {
		t.Fatalf("report = %+v", report)
	}
	if info, err := os.Stat(filepath.Join(crash, fatalName)); err != nil || info.Size() != 0 {
		t.Fatal("this run's fatal file should start empty")
	}
	c := NewCore()
	defer c.Close()
	var out struct {
		Data crashReport `json:"data"`
	}
	if err := json.Unmarshal([]byte(c.execute(t.Context(), `{"version":1,"operation":"crash_report","clear":true}`)), &out); err != nil {
		t.Fatal(err)
	}
	if !strings.Contains(out.Data.Fatal, "concurrent map writes") {
		t.Fatalf("crash_report = %+v", out.Data)
	}
	if readCrashReport(false).Fatal != "" {
		t.Fatal("clear left the report")
	}
}
