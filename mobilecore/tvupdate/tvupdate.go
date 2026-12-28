// Package tvupdate unpacks app updates on Samsung (Tizen) TVs.
//
// A Tizen app cannot install packages, but it can choose which Dart code
// and Go core to run (see app/tizen/Brain.cs). The app downloads a release's
// otakase-samsung-tv.zip like any other update. Install checks that we made
// it, unpacks it to <data>/brain/<version>/ and points <data>/brain/active
// at it. The TV shell switches on the next start.
//
// The file is a zip with an ed25519 signature of its SHA-256 in front: 64
// bytes, which zip readers skip. scripts/build-tpk.sh makes it. The TV checks
// no signature of its own on code an app brings, so this one is all there is.
package tvupdate

import (
	"archive/zip"
	"crypto/ed25519"
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"regexp"
	"strings"
)

// PublicKey checks an update. The private half is the TV_UPDATE_KEY_PEM
// release secret.
var PublicKey = mustKey("cd18e67b30220447ce738a5cd8542cbfb58fb1e61c0b98adc0b5717c68c0c85c")

const (
	maxUnpacked = 600 << 20
	maxFiles    = 5000
)

// ErrShell is an update made for another shell: the package itself has to
// be installed again.
var ErrShell = errors.New("this version has to be installed from a computer or phone again")

var versionPattern = regexp.MustCompile(`^\d+\.\d+\.\d+(-dev\.\d+)?$`)

// Request comes from the app as JSON.
type Request struct {
	File    string `json:"file"`
	DataDir string `json:"data_dir"`
	Version string `json:"version"`
	// Shell is the installed package's shell id.
	Shell string `json:"shell"`
	// Running is the version folder in use now, kept on disk.
	Running string `json:"running"`
}

func mustKey(h string) ed25519.PublicKey {
	b, err := hex.DecodeString(h)
	if err != nil || len(b) != ed25519.PublicKeySize {
		panic("tvupdate: bad public key")
	}
	return b
}

// Install unpacks an update and makes it the one to start next. It never
// touches the running version, so a failure leaves the app as it was.
func Install(req Request, key ed25519.PublicKey) error {
	if req.File == "" || req.DataDir == "" || req.Shell == "" {
		return errors.New("file, data_dir and shell are required")
	}
	if !versionPattern.MatchString(req.Version) {
		return errors.New("update version is invalid")
	}
	if err := verify(req.File, key); err != nil {
		return err
	}
	root := filepath.Join(req.DataDir, "brain")
	if b, err := os.ReadFile(filepath.Join(root, "failed")); err == nil && strings.TrimSpace(string(b)) == req.Version {
		return errors.New("this version did not start on this TV before")
	}
	if err := os.MkdirAll(root, 0o700); err != nil {
		return err
	}
	part := filepath.Join(root, req.Version+".part")
	os.RemoveAll(part)
	defer os.RemoveAll(part)
	if err := unzip(req.File, part); err != nil {
		return err
	}
	// The version is signed with the rest, so an old update cannot be passed
	// off as a new one.
	if content(part, "version") != req.Version {
		return errors.New("update is of another version")
	}
	if content(part, "shell-id") != req.Shell {
		return ErrShell
	}
	if req.Version != req.Running {
		dir := filepath.Join(root, req.Version)
		os.RemoveAll(dir)
		if err := os.Rename(part, dir); err != nil {
			return err
		}
	}
	if err := writeFile(filepath.Join(root, "active"), req.Version); err != nil {
		return err
	}
	prune(root, req.Version, req.Running)
	return nil
}

// verify checks the signature in front of the zip.
func verify(file string, key ed25519.PublicKey) error {
	f, err := os.Open(file)
	if err != nil {
		return err
	}
	defer f.Close()
	signature := make([]byte, ed25519.SignatureSize)
	if _, err := io.ReadFull(f, signature); err != nil {
		return errors.New("update file is too short")
	}
	hash := sha256.New()
	if _, err := io.Copy(hash, f); err != nil {
		return err
	}
	if !ed25519.Verify(key, hash.Sum(nil), signature) {
		return errors.New("update signature is invalid")
	}
	return nil
}

func content(dir, name string) string {
	b, err := os.ReadFile(filepath.Join(dir, name))
	if err != nil {
		return ""
	}
	return strings.TrimSpace(string(b))
}

func unzip(source, dest string) error {
	z, err := zip.OpenReader(source)
	if err != nil {
		return err
	}
	defer z.Close()
	if len(z.File) > maxFiles {
		return errors.New("update has too many files")
	}
	var total uint64
	for _, f := range z.File {
		name := filepath.FromSlash(f.Name)
		if !filepath.IsLocal(name) {
			return fmt.Errorf("update has an unsafe path %q", f.Name)
		}
		target := filepath.Join(dest, name)
		if f.FileInfo().IsDir() {
			if err := os.MkdirAll(target, 0o700); err != nil {
				return err
			}
			continue
		}
		if !f.Mode().IsRegular() {
			return fmt.Errorf("update has a special file %q", f.Name)
		}
		total += f.UncompressedSize64
		if total > maxUnpacked {
			return errors.New("update unpacks too large")
		}
		if err := os.MkdirAll(filepath.Dir(target), 0o700); err != nil {
			return err
		}
		if err := extract(f, target); err != nil {
			return err
		}
	}
	return nil
}

func extract(f *zip.File, target string) error {
	in, err := f.Open()
	if err != nil {
		return err
	}
	defer in.Close()
	out, err := os.OpenFile(target, os.O_CREATE|os.O_EXCL|os.O_WRONLY, 0o700)
	if err != nil {
		return err
	}
	if _, err := io.Copy(out, in); err != nil {
		out.Close()
		return err
	}
	return out.Close()
}

// prune removes every version folder but keep and running.
func prune(root, keep, running string) {
	entries, err := os.ReadDir(root)
	if err != nil {
		return
	}
	for _, e := range entries {
		if e.IsDir() && e.Name() != keep && e.Name() != running {
			os.RemoveAll(filepath.Join(root, e.Name()))
		}
	}
}

func writeFile(path, value string) error {
	tmp := path + ".tmp"
	if err := os.WriteFile(tmp, []byte(value), 0o600); err != nil {
		return err
	}
	return os.Rename(tmp, path)
}
