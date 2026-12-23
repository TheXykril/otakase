package internal

import (
	"testing"
)

// The hint has to survive the provider bridge, or the headers never reach MPV.
func TestApplyStreamPlaybackHintsCarriesHeaders(t *testing.T) {
	anime := &Anime{}
	link := "https://cdn.test/master.m3u8"
	applyStreamPlaybackHints(anime, []string{link}, map[string]StreamPlaybackHint{
		link: {
			Referrer: "https://site.test/",
			Subtitle: "https://cdn.test/en.vtt",
			Headers:  map[string]string{"Origin": "https://player.test"},
		},
	})

	if anime.Ep.StreamReferrer != "https://site.test/" {
		t.Errorf("referrer: got %q", anime.Ep.StreamReferrer)
	}
	if anime.Ep.SubtitleURL != "https://cdn.test/en.vtt" {
		t.Errorf("subtitle: got %q", anime.Ep.SubtitleURL)
	}
	if anime.Ep.StreamHeaders["Origin"] != "https://player.test" {
		t.Errorf("headers: got %v", anime.Ep.StreamHeaders)
	}
}

// A link with no hint must clear stale headers, or the next episode inherits
// the previous provider's Origin and fails in a way that looks like the CDN.
func TestApplyStreamPlaybackHintsClearsStaleHeaders(t *testing.T) {
	anime := &Anime{}
	anime.Ep.StreamHeaders = map[string]string{"Origin": "https://old.test"}
	applyStreamPlaybackHints(anime, []string{"https://cdn.test/a.m3u8"}, nil)
	if anime.Ep.StreamHeaders != nil {
		t.Fatalf("expected headers to be cleared, got %v", anime.Ep.StreamHeaders)
	}
}
