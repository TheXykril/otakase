package internal

import "testing"

func TestNormalizeSearchTitle(t *testing.T) {
	for in, want := range map[string]string{
		"  Re:Zero - Starting Life  ": "rezero starting life",
		"JoJo's Bizarre_Adventure":    "jojos bizarre adventure",
		"K-On!!":                      "k on",
		"Steins;Gate (2011)":          "steins;gate 2011",
		`"Oshi no Ko"?`:               "oshi no ko",
		"Dr. Stone":                   "dr stone",
	} {
		if got := normalizeSearchTitle(in); got != want {
			t.Errorf("normalizeSearchTitle(%q) = %q, want %q", in, got, want)
		}
	}
}

func TestAnimeSearchTitleFallsBackThroughTitles(t *testing.T) {
	if got := animeSearchTitle(nil); got != "" {
		t.Fatalf("nil anime: %q", got)
	}
	if got := animeSearchTitle(&Anime{Title: AnimeTitle{English: " Frieren "}}); got != "Frieren" {
		t.Fatalf("got %q", got)
	}
}
