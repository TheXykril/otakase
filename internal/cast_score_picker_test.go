package internal

import (
	"testing"
)

// Where a score goes, for each configuration.
//
// The defect this pins: the AniList and MyAnimeList arms of RateAnimeWithScore
// used to call RateAniListAnime and rateMyAnimeListAnime, which take no score
// and prompt for one. So the score a cast viewer picked with the arrows was
// discarded, the prompt was auto-cancelled by CastNonInteractive, nil came back,
// and the panel reported a rating that was never written.
//
// Asserted on the route rather than on the write because this package has no
// HTTP seam to intercept the write with: a test that called through would need
// the network. The route is the part that was wrong.
func TestRatingRouteFollowsTheConfiguredTracker(t *testing.T) {
	anime := &Anime{AnilistId: 1}
	for _, c := range []struct {
		tracking string
		want     ratingRoute
	}{
		{"anilist", ratingRouteAniList},
		{"myanimelist", ratingRouteMyAnimeList},
		{"anilist+myanimelist", ratingRouteDual},
		{"none", ratingRouteNone},
	} {
		if got := ratingRouteFor(&Config{TrackingRemote: c.tracking}, anime); got != c.want {
			t.Errorf("route for %q = %d, want %d", c.tracking, got, c.want)
		}
	}
}
