package internal

import (
	"testing"
)

func TestGetAnimeNameWithoutGlobalConfig(t *testing.T) {
	previous := GetGlobalConfig()
	SetGlobalConfig(nil)
	t.Cleanup(func() { SetGlobalConfig(previous) })

	if name := GetAnimeName(Anime{Title: AnimeTitle{English: "English Title", Romaji: "Romaji Title"}}); name != "English Title" {
		t.Fatalf("no config should mean English, got %q", name)
	}
	if name := GetAnimeName(Anime{Title: AnimeTitle{Romaji: "Romaji Title"}}); name != "Romaji Title" {
		t.Fatalf("a missing English title should fall back to romaji, got %q", name)
	}
	if name := GetAnimeName(Anime{AnilistId: 42}); name != "42" {
		t.Fatalf("an untitled show should be named by its id, got %q", name)
	}
	if name := GetAnimeName(Anime{}); name != "" {
		t.Fatalf("nothing to name a show by should give an empty name, got %q", name)
	}
}
