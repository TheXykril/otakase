package internal

import (
	"testing"
	"time"
)

func newDiscordTestConfig(t *testing.T, url string) *Config {
	t.Helper()
	return &Config{StoragePath: t.TempDir(), DiscordBotURL: url}
}

func TestDiscordRequestsTimeOut(t *testing.T) {
	if discordHTTPClient.Timeout <= 0 || discordHTTPClient.Timeout > 5*time.Second {
		t.Fatalf("discord timeout = %v, want at most 5s", discordHTTPClient.Timeout)
	}
}
