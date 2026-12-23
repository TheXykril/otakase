package internal

import (
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"strings"
	"time"
)

// AnilistToken is a stored OAuth token.
type AnilistToken struct {
	AccessToken string    `json:"access_token"`
	ExpiresAt   time.Time `json:"expires_at"`
}

func isTokenValid(token *AnilistToken) bool {
	return token != nil && token.AccessToken != "" && time.Now().Before(token.ExpiresAt)
}

// GetTokenFromFile returns the access token stored at path. The file is JSON;
// a file holding just the token as text is read too.
func GetTokenFromFile(path string) (string, error) {
	data, err := os.ReadFile(path)
	if err != nil {
		return "", fmt.Errorf("reading the token: %w", err)
	}
	var token AnilistToken
	if json.Unmarshal(data, &token) == nil {
		if !isTokenValid(&token) {
			return "", errors.New("token has expired")
		}
		return token.AccessToken, nil
	}
	if plain := strings.TrimSpace(string(data)); plain != "" {
		return plain, nil
	}
	return "", errors.New("empty token file")
}

// anilistTokenPath is where the AniList sign-in is saved.
func anilistTokenPath(cfg *Config) string {
	storage := os.ExpandEnv(cfg.StoragePath)
	return filepath.Join(storage, "anilist_token.json")
}
