package internal

import (
	"cmp"
	"strconv"

	"github.com/thexykril/otakase/internal/providers"
)

// AnimeTitle is a show's name in the languages trackers give it in. The json
// names are the ones the watch history has always been written with.
type AnimeTitle struct {
	Romaji   string `json:"title_romanji"`
	English  string `json:"title"`
	Japanese string `json:"title_japanese"`
}

// Anime is a show, where it is found and what is known about it.
type Anime struct {
	Title AnimeTitle
	// TotalEpisodes is 0 while it is not known, which for a show still
	// airing can be for good.
	TotalEpisodes int
	AnilistId     int

	// ProviderId and ProviderName are where the episodes come from: the
	// show's id on that provider and the provider's name.
	ProviderId   string
	ProviderName string

	// IsAdult is the tracker's 18+ flag. With AdultContent on, such a show
	// is looked for only on adult providers, which are the only ones that
	// carry it.
	IsAdult bool
}

// SubtitleTrack is one external subtitle file a provider offers.
type SubtitleTrack = providers.SubtitleTrack

// StreamPlaybackHint is what a player needs besides the URL to play a resolved
// stream.
type StreamPlaybackHint struct {
	Referrer string
	Subtitle string
	// Headers are extra HTTP headers the stream's CDN requires; see the
	// providers package for why a referrer alone is sometimes not enough.
	Headers      map[string]string
	FlixCloudKey string
	// Subtitles is every subtitle track the provider offered; Subtitle is the
	// one its own default picked.
	Subtitles []SubtitleTrack
	// HLSBitrate is the bandwidth of the variant Quality chose, when the link
	// had to stay the master; zero when nothing was chosen.
	HLSBitrate int
	// HLS marks a playlist whose address does not end in .m3u8; see
	// providers.StreamPlaybackHint.
	HLS bool
}

// Media is a show as AniList describes it, as far as a title needs it.
type Media struct {
	ID    int
	Title AnimeTitle
}

// GetAnimeName is the title to display for show: the configured language when it
// has one, then whichever title it does have, then its AniList id.
func GetAnimeName(show Anime) string {
	titles := show.Title
	if titles.English != "" && useEnglishAnimeNames(GetGlobalConfig()) {
		return titles.English
	}
	if known := cmp.Or(titles.Romaji, titles.English); known != "" {
		return known
	}
	if show.AnilistId == 0 {
		return ""
	}
	return strconv.Itoa(show.AnilistId)
}
