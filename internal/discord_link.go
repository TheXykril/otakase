package internal

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"os"
	"path/filepath"
	"strings"
	"time"
)

// The app talks to the Otakase Discord bot's public API (DiscordBotURL): it
// links to a member with a code they run in Discord, then sends heartbeats,
// reads the server's news and posts problem reports. Everything here is a
// courtesy: a network failure is logged and otherwise ignored, nothing waits
// on the bot for longer than discordRequestTimeout, and an empty DiscordBotURL
// turns all of it off.

const (
	// DefaultDiscordBotURL is the bot's public API.
	DefaultDiscordBotURL = "https://bot.xyverion.com"

	discordRequestTimeout = 5 * time.Second
	discordLinkFileName   = "discord_link.json"
)

// discordHTTPClient is used for every request to the bot. Its timeout is the
// whole request, so a bot that hangs costs five seconds at most.
var discordHTTPClient = &http.Client{Timeout: discordRequestTimeout}

// errDiscordUnauthorized is a token the bot no longer knows: revoked from
// Discord with /unlink-app or /linked-apps. The token has been forgotten by
// the time a caller sees it.
var errDiscordUnauthorized = errors.New("this app is no longer linked to Discord; link it again")

// discordEnabled reports whether the Discord features are on.
func discordEnabled(config *Config) bool {
	return config != nil && strings.TrimSpace(config.DiscordBotURL) != ""
}

func discordBaseURL(config *Config) string {
	return strings.TrimRight(strings.TrimSpace(config.DiscordBotURL), "/")
}

// discordLink is what is kept of the link, beside the other tokens in the
// storage directory and readable only by the user.
type discordLink struct {
	Token       string    `json:"token,omitempty"`
	DiscordName string    `json:"discord_name,omitempty"`
	LinkedAt    time.Time `json:"linked_at,omitzero"`
	// Revoked marks a link the bot turned down, so the menu can say why the
	// app is no longer linked instead of quietly showing "Link".
	Revoked bool `json:"revoked,omitempty"`
}

func discordLinkPath(config *Config) string {
	storage := ""
	if config != nil {
		storage = os.ExpandEnv(config.StoragePath)
	}
	if strings.TrimSpace(storage) == "" {
		storage = GetStoragePath()
	}
	return filepath.Join(storage, discordLinkFileName)
}

func loadDiscordLink(config *Config) discordLink {
	data, err := os.ReadFile(discordLinkPath(config))
	if err != nil {
		return discordLink{}
	}
	var link discordLink
	if err := json.Unmarshal(data, &link); err != nil {
		Log(fmt.Sprintf("Discord: ignoring an unreadable %s: %v", discordLinkFileName, err))
		return discordLink{}
	}
	link.Token = strings.TrimSpace(link.Token)
	return link
}

func saveDiscordLink(config *Config, link discordLink) error {
	path := discordLinkPath(config)
	if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
		return err
	}
	data, err := json.MarshalIndent(link, "", "  ")
	if err != nil {
		return err
	}
	// Written aside and renamed into place: heartbeats read the file from
	// other goroutines, and a half-written one would read as not linked.
	tmp := path + ".tmp"
	if err := os.WriteFile(tmp, data, 0o600); err != nil {
		return err
	}
	return os.Rename(tmp, path)
}

// forgetDiscordLink drops the token. revoked records that the bot refused
// it rather than the user unlinking.
func forgetDiscordLink(config *Config, revoked bool) {
	if !revoked {
		if err := os.Remove(discordLinkPath(config)); err != nil && !os.IsNotExist(err) {
			Log(fmt.Sprintf("Discord: could not remove the link: %v", err))
		}
		return
	}
	link := loadDiscordLink(config)
	if err := saveDiscordLink(config, discordLink{DiscordName: link.DiscordName, Revoked: true}); err != nil {
		Log(fmt.Sprintf("Discord: could not forget the link: %v", err))
	}
}

// discordLinked reports whether this app holds a token.
func discordLinked(config *Config) bool {
	return discordEnabled(config) && loadDiscordLink(config).Token != ""
}

// discordAPIError is a non-2xx answer from the bot.
type discordAPIError struct {
	Status  int
	Message string
}

func (e *discordAPIError) Error() string {
	if e.Message != "" {
		return fmt.Sprintf("Discord bot: %s (HTTP %d)", e.Message, e.Status)
	}
	return fmt.Sprintf("Discord bot answered HTTP %d", e.Status)
}

// discordDo sends one request to the bot and decodes a JSON answer into out.
// token, when set, is sent as the bearer token, and a 401 for it forgets the
// link and returns errDiscordUnauthorized. 2xx answers other than 200 (the
// link poll's 202) are returned with their status and no error.
func discordDo(ctx context.Context, config *Config, method, path, token, contentType string, body io.Reader, out any) (int, error) {
	return discordDoWith(discordHTTPClient, ctx, config, method, path, token, contentType, body, out)
}

func discordDoWith(client *http.Client, ctx context.Context, config *Config, method, path, token, contentType string, body io.Reader, out any) (int, error) {
	if !discordEnabled(config) {
		return 0, errors.New("Discord features are off (DiscordBotURL is empty)")
	}
	req, err := http.NewRequestWithContext(ctx, method, discordBaseURL(config)+path, body)
	if err != nil {
		return 0, err
	}
	if contentType != "" {
		req.Header.Set("Content-Type", contentType)
	}
	req.Header.Set("Accept", "application/json")
	req.Header.Set("User-Agent", DisplayName+"/"+Version())
	if token != "" {
		req.Header.Set("Authorization", "Bearer "+token)
	}
	resp, err := client.Do(req)
	if err != nil {
		return 0, err
	}
	defer resp.Body.Close()
	data, _ := io.ReadAll(io.LimitReader(resp.Body, 1<<20))

	if resp.StatusCode == http.StatusUnauthorized && token != "" {
		forgetDiscordLink(config, true)
		Log("Discord: the bot no longer knows this app's token; forgot it")
		return resp.StatusCode, errDiscordUnauthorized
	}
	if resp.StatusCode/100 != 2 {
		var apiErr struct {
			Error string `json:"error"`
		}
		_ = json.Unmarshal(data, &apiErr)
		return resp.StatusCode, &discordAPIError{Status: resp.StatusCode, Message: strings.TrimSpace(apiErr.Error)}
	}
	if out != nil && len(bytes.TrimSpace(data)) > 0 {
		if err := json.Unmarshal(data, out); err != nil {
			return resp.StatusCode, fmt.Errorf("Discord bot: unreadable answer: %w", err)
		}
	}
	return resp.StatusCode, nil
}

// discordPostJSON is discordDo with a JSON body.
func discordPostJSON(ctx context.Context, config *Config, path, token string, in, out any) (int, error) {
	data, err := json.Marshal(in)
	if err != nil {
		return 0, err
	}
	return discordDo(ctx, config, http.MethodPost, path, token, "application/json", bytes.NewReader(data), out)
}
