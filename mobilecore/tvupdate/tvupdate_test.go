package tvupdate

import (
	"archive/zip"
	"bytes"
	"crypto/ed25519"
	"crypto/rand"
	"crypto/sha256"
	"errors"
	"os"
	"path/filepath"
	"testing"
)

// update writes a signed update file and returns its path and public key.
func update(t *testing.T, files map[string]string) (string, ed25519.PublicKey) {
	t.Helper()
	pub, priv, err := ed25519.GenerateKey(rand.Reader)
	if err != nil {
		t.Fatal(err)
	}
	var zipped bytes.Buffer
	zw := zip.NewWriter(&zipped)
	for name, body := range files {
		w, err := zw.Create(name)
		if err != nil {
			t.Fatal(err)
		}
		w.Write([]byte(body))
	}
	zw.Close()
	sum := sha256.Sum256(zipped.Bytes())
	path := filepath.Join(t.TempDir(), "otakase-samsung-tv.zip")
	if err := os.WriteFile(path, append(ed25519.Sign(priv, sum[:]), zipped.Bytes()...), 0o600); err != nil {
		t.Fatal(err)
	}
	return path, pub
}

func good() map[string]string {
	return map[string]string{
		"version":                          "27.2.0\n",
		"shell-id":                         "shell-a\n",
		"libapp.so":                        "aot",
		"libotakasecore.so":                "core",
		"flutter_assets/AssetManifest.bin": "assets",
	}
}

func active(data string) string { return content(filepath.Join(data, "brain"), "active") }

func TestInstallKeepsTheRunningVersion(t *testing.T) {
	file, key := update(t, good())
	data := t.TempDir()
	for _, old := range []string{"27.1.0", "27.0.0", "27.2.0"} {
		os.MkdirAll(filepath.Join(data, "brain", old), 0o700)
	}
	req := Request{File: file, DataDir: data, Version: "27.2.0", Shell: "shell-a", Running: "27.1.0"}
	if err := Install(req, key); err != nil {
		t.Fatal(err)
	}
	if active(data) != "27.2.0" {
		t.Fatalf("active = %q", active(data))
	}
	if got := content(filepath.Join(data, "brain", "27.2.0", "flutter_assets"), "AssetManifest.bin"); got != "assets" {
		t.Fatalf("asset = %q", got)
	}
	if _, err := os.Stat(filepath.Join(data, "brain", "27.1.0")); err != nil {
		t.Fatal("the running version was removed")
	}
	for _, gone := range []string{"27.0.0", "27.2.0.part"} {
		if _, err := os.Stat(filepath.Join(data, "brain", gone)); !os.IsNotExist(err) {
			t.Fatalf("%s was kept", gone)
		}
	}
}

func TestInstallRefusals(t *testing.T) {
	changed := func(name, body string) map[string]string {
		files := good()
		files[name] = body
		return files
	}
	for name, tc := range map[string]struct {
		files   map[string]string
		version string
		want    error
	}{
		"another shell":   {changed("shell-id", "shell-b"), "27.2.0", ErrShell},
		"an old version":  {changed("version", "27.1.0"), "27.2.0", nil},
		"a path outside":  {changed("../escape", "x"), "27.2.0", nil},
		"a bad version":   {good(), "../27.2.0", nil},
		"a failed update": {changed("version", "27.3.0"), "27.3.0", nil},
	} {
		t.Run(name, func(t *testing.T) {
			file, key := update(t, tc.files)
			data := t.TempDir()
			os.MkdirAll(filepath.Join(data, "brain"), 0o700)
			os.WriteFile(filepath.Join(data, "brain", "failed"), []byte("27.3.0"), 0o600)
			err := Install(Request{File: file, DataDir: data, Version: tc.version, Shell: "shell-a"}, key)
			if err == nil || tc.want != nil && !errors.Is(err, tc.want) {
				t.Fatalf("err = %v", err)
			}
			if active(data) != "" {
				t.Fatal("a refused update became active")
			}
			if _, err := os.Stat(filepath.Join(data, "escape")); !os.IsNotExist(err) {
				t.Fatal("wrote outside the update's folder")
			}
		})
	}
}

func TestInstallRefusesAChangedFile(t *testing.T) {
	file, key := update(t, good())
	b, _ := os.ReadFile(file)
	b[len(b)/2] ^= 1
	os.WriteFile(file, b, 0o600)
	data := t.TempDir()
	if err := Install(Request{File: file, DataDir: data, Version: "27.2.0", Shell: "shell-a"}, key); err == nil || active(data) != "" {
		t.Fatalf("err = %v, active = %q", err, active(data))
	}
}
