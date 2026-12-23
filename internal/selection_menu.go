package internal

import (
	"crypto/md5"
	"fmt"
	"io"
	"net/http"
	"os"
	"path/filepath"
	"strings"

	"github.com/charmbracelet/lipgloss"
)

// Menu styles are derived from the active palette rather than fixed, so otakase
// matches the desktop theme on Omarchy. ApplyTheme rebuilds them; the values here
// are the builtin palette so the package is usable before it is called.
var (
	filterLabelStyle lipgloss.Style
)

// coverCachePath is where a cover lives once fetched. It is separated from the
// fetching so a caller can ask whether a poster is already on disk without
// reaching for the network -- which the drawing path must never do.
func coverCachePath(imageURL string) (string, error) {
	if strings.TrimSpace(imageURL) == "" {
		return "", fmt.Errorf("image URL is empty")
	}
	cacheDir := os.ExpandEnv("${HOME}/.cache/" + AppName + "/images")
	return filepath.Join(cacheDir, fmt.Sprintf("%x.jpg", md5.Sum([]byte(imageURL)))), nil
}

// downloadToCache returns the local path of a cover, fetching it first if it
// is not on disk yet.
func downloadToCache(coverURL string) (string, error) {
	path, err := coverCachePath(coverURL)
	if err != nil {
		return "", err
	}
	if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
		return "", fmt.Errorf("create cover cache: %w", err)
	}
	// An empty file is what a failed download leaves behind; fetch it again.
	info, statErr := os.Stat(path)
	switch {
	case statErr != nil:
	case info.Size() > 0:
		return path, nil
	default:
		_ = os.Remove(path)
	}
	if err := fetchCover(coverURL, path); err != nil {
		return "", err
	}
	return path, nil
}

// fetchCover downloads a cover to path. On failure the partial file is
// removed, so it is never mistaken for a cached cover.
func fetchCover(coverURL, path string) error {
	response, err := sharedHTTPClient.Get(coverURL)
	if err != nil {
		return err
	}
	defer response.Body.Close()
	if response.StatusCode != http.StatusOK {
		return fmt.Errorf("download cover: HTTP %d", response.StatusCode)
	}

	file, err := os.Create(path)
	if err != nil {
		return err
	}
	_, err = io.Copy(file, response.Body)
	if closeErr := file.Close(); err == nil {
		err = closeErr
	}
	if err != nil {
		_ = os.Remove(path)
	}
	return err
}

// castWindowNonInteractive reports whether this process is a cast window opened
// for a viewer elsewhere, where a menu would have no one to answer it.
func castWindowNonInteractive() bool {
	config := GetGlobalConfig()
	return config != nil && config.CastNonInteractive
}
