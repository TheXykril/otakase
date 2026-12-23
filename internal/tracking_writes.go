package internal

import (
	"errors"
)

// Routing list changes to whichever trackers are configured.

// trackerWrite is one change as each tracker takes it. MyAnimeList is written
// by its own ID, which malID supplies; it is only looked up when MyAnimeList
// is about to be written.
type trackerWrite struct {
	aniList     func() error
	malID       func() (int, error)
	myAnimeList func(malID int) error
}

func (w trackerWrite) toMyAnimeList() error {
	id, lookupErr := w.malID()
	if lookupErr != nil {
		return lookupErr
	}
	return w.myAnimeList(id)
}

// writeTrackers applies a change to whichever trackers config writes to for
// anime. With both, AniList goes first and MyAnimeList is still written when
// AniList fails; the AniList error is the one returned.
func writeTrackers(config *Config, anime *Anime, write trackerWrite) error {
	route := ratingRouteFor(config, anime)
	if route == ratingRouteNone {
		return nil
	}

	var aniListErr, malErr error
	if route != ratingRouteMyAnimeList {
		aniListErr = write.aniList()
	}
	if route != ratingRouteAniList {
		malErr = write.toMyAnimeList()
	}
	if aniListErr != nil {
		return aniListErr
	}
	return malErr
}

// ErrRatingDeclined means the viewer chose not to rate, as opposed to the
// rating failing.
//
// The two used to look the same: RateAnime returned nil when the score prompt
// was cancelled, every caller took that as success, and announced a rating
// that was never saved. Escaping the prompt in a terminal did it, and a cast
// window did it every time.
var ErrRatingDeclined = errors.New("rating declined")

// ratingRoute is where a score -- or any other tracker write -- goes.
//
// Kept apart from the writing so it can be tested without a network, like
// advanceDecision and anilistRewatchCompletion. The routing is what broke: a
// single-tracker config took a branch that ignored the score it was given and
// opened the prompt again, and no test saw it because every test of it was
// configured onto another branch.
type ratingRoute int

const (
	ratingRouteNone ratingRoute = iota
	ratingRouteDual
	ratingRouteAniList
	ratingRouteMyAnimeList
)

func ratingRouteFor(config *Config, anime *Anime) ratingRoute {
	if !ShouldWriteRemoteTracking(config, anime) {
		return ratingRouteNone
	}
	toAniList, toMAL := UsesAniListTracking(config), UsesMyAnimeListTracking(config)
	switch {
	case toAniList && toMAL:
		return ratingRouteDual
	case toAniList:
		return ratingRouteAniList
	case toMAL:
		return ratingRouteMyAnimeList
	}
	return ratingRouteNone
}
