package internal

import (
	"cmp"
	"strconv"
)

// The local history is a headerless CSV file, one row per show and provider:
//
//	anilist id, provider id, episode, position, duration, provider, name
//
// Older versions wrote shorter rows (see parseAnimeRow), and those are still
// read. Rows are only ever written in the full seven-column form.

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
