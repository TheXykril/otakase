package internal

import (
	"os"
	"path/filepath"
	"slices"
	"strings"
	"testing"
)

// Sources are always picked automatically: the old settings that chose,
// turned off or hand-searched them are dropped from the file and ignored.
func TestLoadConfigRetiresTheSourceSettings(t *testing.T) {
	path := filepath.Join(t.TempDir(), "otakase.conf")
	old := "Provider=anikoto\nDisabledProviders=[\"nyaa\"]\nManualProviderSearch=true\nMovieProvider=vidsrc\nAddMissingOptions=true\n"
	if err := os.WriteFile(path, []byte(old), 0644); err != nil {
		t.Fatalf("seeding the config: %v", err)
	}

	loaded, err := LoadConfig(path)
	if err != nil {
		t.Fatalf("LoadConfig: %v", err)
	}
	if loaded.Provider != "stacked" || loaded.DisabledProviders != "[]" || loaded.ManualProviderSearch || loaded.MovieProvider != "all" {
		t.Fatalf("got Provider=%q DisabledProviders=%q ManualProviderSearch=%v MovieProvider=%q, want automatic",
			loaded.Provider, loaded.DisabledProviders, loaded.ManualProviderSearch, loaded.MovieProvider)
	}

	saved, err := os.ReadFile(path)
	if err != nil {
		t.Fatalf("reading the config back: %v", err)
	}
	for _, key := range []string{"Provider=", "DisabledProviders=", "ManualProviderSearch=", "MovieProvider="} {
		if strings.Contains(string(saved), key) {
			t.Fatalf("%s left in the file:\n%s", key, saved)
		}
	}
}

func TestProviderNamesForAnimeAppendsTheStoredProvider(t *testing.T) {
	withAllProvidersEnabledForTest(t)

	cfg := &Config{Provider: `["anizone","kickassanime"]`}
	got := providerNamesForAnime(cfg, &Anime{ProviderName: "nyaa", ProviderId: "x"})
	if want := []string{"anizone", "kickassanime", "nyaa"}; !slices.Equal(got, want) {
		t.Fatalf("got %v, want %v", got, want)
	}
	got = providerNamesForAnime(cfg, &Anime{ProviderName: "kickassanime", ProviderId: "x"})
	if want := []string{"anizone", "kickassanime"}; !slices.Equal(got, want) {
		t.Fatalf("a stored provider already in the stack was added again: %v", got)
	}
}

func TestParseProviderQualifiedID(t *testing.T) {
	for _, tc := range []struct {
		id, name, raw string
		ok            bool
	}{
		{id: "kickassanime::frieren::s2", name: "kickassanime", raw: "frieren::s2", ok: true},
		{id: "frieren", raw: "frieren"},
		{id: "nonsense::21", raw: "nonsense::21"},
		{id: "kickassanime::", raw: "kickassanime::"},
	} {
		name, raw, ok := ParseProviderQualifiedID(tc.id)
		if name != tc.name || raw != tc.raw || ok != tc.ok {
			t.Errorf("%q: got (%q, %q, %v)", tc.id, name, raw, ok)
		}
	}
}
