package internal

import (
	"bytes"
	"io"
	"os"
	"testing"
)

// captureStdout runs fn with os.Stdout redirected and returns what it wrote.
func captureStdout(t *testing.T, fn func()) string {
	t.Helper()

	r, w, err := os.Pipe()
	if err != nil {
		t.Fatalf("pipe: %v", err)
	}
	saved := os.Stdout
	os.Stdout = w

	done := make(chan []byte)
	go func() {
		var out bytes.Buffer
		_, _ = io.Copy(&out, r)
		done <- out.Bytes()
	}()

	func() {
		defer func() { os.Stdout = saved }()
		fn()
	}()
	if err := w.Close(); err != nil {
		t.Fatalf("closing pipe: %v", err)
	}
	out := <-done
	_ = r.Close()
	return string(out)
}

func useProvider(t *testing.T, p Provider) {
	t.Helper()
	saved := CurrentProvider
	CurrentProvider = p
	t.Cleanup(func() { CurrentProvider = saved })
}

func useConfig(t *testing.T, cfg *Config) {
	t.Helper()
	saved := GetGlobalConfig()
	SetGlobalConfig(cfg)
	t.Cleanup(func() { SetGlobalConfig(saved) })
}
