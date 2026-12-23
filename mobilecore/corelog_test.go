package mobilecore

import (
	"context"
	"encoding/json"
	"errors"
	"net/http"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func TestHideAddresses(t *testing.T) {
	for in, want := range map[string]string{
		`Get "https://cdn.example.to/hls/a8f3c2b19d/master.m3u8?token=abc&e=1": EOF`: `Get "https://cdn.example.to/hls/*/master.m3u8?*": EOF`,
		"https://user:pass@example.to/watch/12, then":                                "https://example.to/watch/12, then",
		"https://example.to/%zz":                                                     "[address]",
		"https://example.to/seg-1234567.ts":                                          "https://example.to/*.ts",
		"no address here":                                                            "no address here",
	} {
		if got := hideAddresses(in); got != want {
			t.Errorf("hideAddresses(%q) = %q, want %q", in, got, want)
		}
	}
}

func TestCoreLogKeepsTheNewestLines(t *testing.T) {
	dir := useCrashDir(t)
	for i := 0; i < 700; i++ {
		logLine("test", "line %d %s", i, strings.Repeat("x", 300))
	}
	logLine("test", "the end\nof it")
	text := readCoreLog()
	if len(text) > 2*maxCoreLog+2*maxCoreLogLine {
		t.Fatalf("log grew to %d bytes", len(text))
	}
	if !strings.HasSuffix(text, " test: the end of it\n") {
		t.Fatalf("log ends with %q", text[len(text)-80:])
	}
	if _, err := os.Stat(filepath.Join(dir, coreLogPreviousName)); err != nil {
		t.Fatal(err)
	}
}

type failingTransport struct{ status int }

func (f failingTransport) RoundTrip(r *http.Request) (*http.Response, error) {
	if f.status == 0 {
		return nil, errors.New("connection reset by peer")
	}
	return &http.Response{StatusCode: f.status, Body: http.NoBody, Request: r}, nil
}

func TestFailedSourceRequestsAreLogged(t *testing.T) {
	useCrashDir(t)
	send := func(ctx context.Context, status int) {
		req, err := http.NewRequest("GET", "https://example.to/api/show?key=secret", nil)
		if err != nil {
			t.Fatal(err)
		}
		_, _ = (&requestTransport{ctx: ctx, base: failingTransport{status}}).RoundTrip(req)
	}
	send(context.Background(), 403)
	send(context.Background(), 0)
	send(context.Background(), 200)
	text := readCoreLog()
	for _, want := range []string{"GET https://example.to/api/show?* answered 403", "connection reset by peer"} {
		if !strings.Contains(text, want) {
			t.Errorf("log %q does not say %q", text, want)
		}
	}
	if strings.Contains(text, "secret") || strings.Count(text, "\n") != 2 {
		t.Errorf("log = %q", text)
	}
}

func TestCoreLogOperation(t *testing.T) {
	useCrashDir(t)
	logLine("test", "hello")
	c := NewCore()
	defer c.Close()
	var out struct {
		Data struct {
			Log string `json:"log"`
		} `json:"data"`
	}
	if err := json.Unmarshal([]byte(c.Result(c.Start(`{"version":1,"operation":"core_log"}`))), &out); err != nil {
		t.Fatal(err)
	}
	if !strings.Contains(out.Data.Log, "test: hello") {
		t.Fatalf("log = %q", out.Data.Log)
	}
}
