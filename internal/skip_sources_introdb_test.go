package internal

import (
	"testing"
)

// A mapping without a season would send episode 1 of a second cour to episode 1
// of the first, which is worse than no skip times at all.
func TestAShowWithoutASeasonIsNotMapped(t *testing.T) {
	mapping := newTMDBMapping(t.TempDir())
	mapping.mu.Lock()
	mapping.shows = map[int]tmdbShow{
		154587: {ID: 209867, Season: 1},
		21:     {ID: 37854, Season: 0},
	}
	mapping.loaded = true
	mapping.mu.Unlock()

	if _, ok := mapping.Show(154587); !ok {
		t.Error("a fully mapped show was refused")
	}
	if _, ok := mapping.Show(21); ok {
		t.Error("a show with no season was mapped anyway")
	}
}
