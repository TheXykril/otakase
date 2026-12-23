package internal

import (
	"strings"
	"testing"
)

type movieProgressCall struct {
	position float64
	duration int
	watched  bool
}

func testMovieCastAnime(calls *[]movieProgressCall) *Anime {
	anime := &Anime{Title: AnimeTitle{English: "Interstellar (2014)"}, TotalEpisodes: 1, Untracked: true}
	anime.Ep.Number = 1
	anime.Ep.Links = []string{"https://example.test/movie.m3u8"}
	anime.Movie = &MoviePlayback{Start: 120, Progress: func(position float64, duration int, watched bool) {
		*calls = append(*calls, movieProgressCall{position, duration, watched})
	}}
	return anime
}

// A movie's panel has the anime's keys less the audio switch, and no episode
// number: the title already says which episode it is.
func TestCastPanelForAMovie(t *testing.T) {
	var calls []movieProgressCall
	episode, keys := castPanelLabels(testMovieCastAnime(&calls))
	if episode != 0 || strings.Contains(keys, "audio") || !strings.Contains(keys, "q stop") {
		t.Errorf("episode = %d, keys = %q", episode, keys)
	}
	state := testPanelState()
	state.Episode, state.Keys = episode, keys
	rendered := strings.Join(castPanelLines(state, 60), "\n")
	if strings.Contains(rendered, "Ep ") || strings.Contains(rendered, "audio") {
		t.Errorf("movie panel:\n%s", rendered)
	}
	if episode, keys := castPanelLabels(testCastAnime()); episode == 0 || keys != castPanelPlaybackKeys {
		t.Errorf("anime: episode = %d, keys = %q", episode, keys)
	}
}

// MovieSite is gone; a config that has it loses it instead of being warned
// about it on every run.
func TestRetiredMovieSiteIsDropped(t *testing.T) {
	onDisk := map[string]string{"MovieSite": "https://8filmai.eu", "Player": "mpv"}
	if !upgradeStoredValues(onDisk) {
		t.Error("nothing changed")
	}
	if _, ok := onDisk["MovieSite"]; ok || onDisk["Player"] != "mpv" {
		t.Errorf("config = %v", onDisk)
	}
	if len(UnknownConfigKeys(onDisk)) != 0 {
		t.Errorf("unknown keys left: %v", UnknownConfigKeys(onDisk))
	}
}
