package internal

import "sync"

// AniList lets an entry be hidden from other users; MyAnimeList cannot hide a
// single entry, only a whole list. Dual tracking used to copy every AniList
// entry across, so a show kept private on AniList turned up for anyone viewing
// the MyAnimeList list. A private entry is now never written to MyAnimeList.
//
// The set is keyed by MyAnimeList id because that is all the MyAnimeList
// writers are handed. It is rebuilt whenever both lists are reconciled.
var aniListPrivate struct {
	mu     sync.RWMutex
	malIDs map[int]struct{}
}

// isAniListPrivateMyAnimeListID reports whether the show with this
// MyAnimeList id is private on AniList.
func isAniListPrivateMyAnimeListID(malID int) bool {
	aniListPrivate.mu.RLock()
	defer aniListPrivate.mu.RUnlock()
	_, ok := aniListPrivate.malIDs[malID]
	return ok
}
