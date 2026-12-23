package internal

import (
	"testing"
)

// Enter has to exist as a command at all. The panel's other keys are playback
// controls -- pause, seek, volume, stop -- and a viewer being asked to rate
// something needs a key that means yes and is not one of those.
func TestEnterDecodesAsSelect(t *testing.T) {
	for _, tc := range []struct {
		name string
		in   []byte
		want castCommand
	}{
		{"carriage return, which is what Enter sends in raw mode", []byte{'\r'}, castCmdSelect},
		{"newline", []byte{'\n'}, castCmdSelect},
	} {
		t.Run(tc.name, func(t *testing.T) {
			got, used := decodeCastKey(tc.in)
			if got != tc.want || used != 1 {
				t.Errorf("decodeCastKey(%q) = %v, %d; want %v, 1", tc.in, got, used, tc.want)
			}
		})
	}
}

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
