package internal

import (
	"encoding/json"
	"testing"
)

func TestEncodeGraphQLBody(t *testing.T) {
	body, err := encodeGraphQL("q", nil)
	if err != nil {
		t.Fatal(err)
	}
	var decoded map[string]json.RawMessage
	if err := json.Unmarshal(body, &decoded); err != nil {
		t.Fatal(err)
	}
	if string(decoded["query"]) != `"q"` || string(decoded["variables"]) != "null" {
		t.Errorf("body = %s", body)
	}
}

func TestMediaDisplayTitleFallbacks(t *testing.T) {
	cfg := &Config{}
	for want, media := range map[string]Media{
		"Romaji":        {ID: 1, Title: AnimeTitle{Romaji: "Romaji", English: "English"}},
		"Native":        {ID: 1, Title: AnimeTitle{Japanese: "Native"}},
		"7":             {ID: 7},
		"Unknown Anime": {},
	} {
		if got := mediaDisplayTitle(media, cfg); got != want {
			t.Errorf("mediaDisplayTitle(%+v) = %q, want %q", media, got, want)
		}
	}
}
