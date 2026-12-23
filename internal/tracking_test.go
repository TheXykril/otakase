package internal

import (
	"testing"
)

func TestNormalizeRemoteTrackerAliases(t *testing.T) {
	t.Parallel()

	aliases := map[string][]string{
		TrackingRemoteNone:        {"", "none", "off", "local"},
		TrackingRemoteAniList:     {"anilist", "ani-list"},
		TrackingRemoteMyAnimeList: {"mal", "myanimelist", "my-anime-list", "my_anime_list"},
		TrackingRemoteBoth:        {"both", "anilist,myanimelist"},
		"":                        {"not-a-provider"},
	}
	for want, spellings := range aliases {
		for _, spelling := range spellings {
			if got := canonicalTrackerName(spelling); got != want {
				t.Errorf("canonicalTrackerName(%q) = %q, want %q", spelling, got, want)
			}
		}
	}
}

func TestNormalizeTrackingConfig(t *testing.T) {
	t.Parallel()

	t.Run("local history stays on without a remote", func(t *testing.T) {
		cfg := &Config{TrackingRemote: "none", TrackingConfigured: true}
		normalizeTrackingConfig(cfg)
		if !cfg.TrackingLocal {
			t.Error("local history left off")
		}
		if cfg.TrackingRemote != TrackingRemoteNone {
			t.Errorf("remote became %q", cfg.TrackingRemote)
		}
	})

	t.Run("unknown remote goes back through setup", func(t *testing.T) {
		cfg := &Config{TrackingLocal: true, TrackingRemote: "totally-invalid", TrackingConfigured: true}
		normalizeTrackingConfig(cfg)
		if cfg.TrackingConfigured {
			t.Error("still marked configured")
		}
		if cfg.TrackingRemote != TrackingRemoteAniList {
			t.Errorf("remote = %q, want the AniList default", cfg.TrackingRemote)
		}
		if !cfg.TrackingLocal {
			t.Error("local history switched off")
		}
	})
}
