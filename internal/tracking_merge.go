package internal

import (
	"fmt"
	"slices"
)

// Reconciling the AniList and MyAnimeList lists when both are tracked.

// statusWeight ranks statuses by how far along they are, for entryFreshnessScore.
var statusWeight = map[string]int{
	"REPEATING": 60,
	"CURRENT":   50,
	"COMPLETED": 40,
	"PAUSED":    30,
	"PLANNING":  20,
	"DROPPED":   10,
}

// entryFreshnessScore settles which of two entries for one show is newer when
// their update times tie or are missing: the one further along wins. Progress
// dominates, then status, then score, rewatches and having a cover.
func entryFreshnessScore(entry Entry) int {
	total := 100*entry.Progress + statusWeight[entry.Status]
	total += int(10 * max(entry.Score, 0))
	total += max(entry.Repeat, 0)
	if entry.CoverImage != "" {
		total += 1
	}
	return total
}

// fillZero sets *field to fallback when it holds the zero value.
func fillZero[T comparable](field *T, fallback T) {
	var zero T
	if *field == zero {
		*field = fallback
	}
}

// mergeEntryMetadata fills what preferred is missing from fallback. The list
// state itself (status, progress, score, dates) always stays preferred's.
func mergeEntryMetadata(preferred, fallback Entry) Entry {
	own, other := &preferred.Media, fallback.Media

	fillZero(&preferred.ListID, fallback.ListID)
	fillZero(&own.ID, other.ID)
	fillZero(&own.MalID, other.MalID)
	fillZero(&own.Duration, other.Duration)
	fillZero(&own.Episodes, other.Episodes)
	fillZero(&own.Title.English, other.Title.English)
	fillZero(&own.Title.Romaji, other.Title.Romaji)
	fillZero(&own.Title.Japanese, other.Title.Japanese)
	fillZero(&own.Status, other.Status)
	// Only AniList knows the broadcast schedule. Right after a progress push
	// to MyAnimeList, its entry is the newer one and wins the merge; dropping
	// the schedule then would make the show look unscheduled everywhere -- no
	// airing countdown, and "caught up" indistinguishable from "episode not
	// found".
	fillZero(&own.NextAiringEpisode, other.NextAiringEpisode)
	fillZero(&own.Format, other.Format)
	// Adult is about the show, not the entry: one tracker saying so is enough.
	own.IsAdult = own.IsAdult || other.IsAdult
	fillZero(&preferred.CoverImage, fallback.CoverImage)
	if preferred.Repeat == 0 {
		preferred.Repeat = max(fallback.Repeat, 0)
	}
	return preferred
}

// incomingIsNewer decides which of two entries for one show wins a merge. An
// entry with an update time beats one without; otherwise the later time wins,
// and a tie goes to the entry further along.
func incomingIsNewer(existing, incoming Entry) bool {
	before, after := existing.UpdatedAt, incoming.UpdatedAt
	if before.IsZero() || after.IsZero() {
		if before.IsZero() != after.IsZero() {
			return before.IsZero()
		}
	} else if !before.Equal(after) {
		return after.After(before)
	}
	return entryFreshnessScore(incoming) > entryFreshnessScore(existing)
}

// mergeAnimeEntries keeps the newer entry's list state, topped up with the
// other's metadata.
func mergeAnimeEntries(existing, incoming Entry) Entry {
	newer, older := existing, incoming
	if incomingIsNewer(existing, incoming) {
		newer, older = incoming, existing
	}
	return mergeEntryMetadata(newer, older)
}

// sortedMediaIDs is the union of the indexes' keys in ascending order, so a
// plan built from maps comes out the same every time.
func sortedMediaIDs(indexes ...map[int]Entry) []int {
	var ids []int
	for _, index := range indexes {
		for id := range index {
			ids = append(ids, id)
		}
	}
	slices.Sort(ids)
	return slices.Compact(ids)
}

func animeListFromEntryMap(byID map[int]Entry) AnimeList {
	var out AnimeList
	for _, id := range sortedMediaIDs(byID) {
		out.add(byID[id])
	}
	return out
}

// entriesEquivalentForSync reports whether writing desired over current would
// change anything a tracker stores. Metadata one side lacks is not a
// difference, and that includes a rewatch count MyAnimeList has not reported.
func entriesEquivalentForSync(current, desired Entry) bool {
	have := mergeEntryMetadata(current, desired)
	want := mergeEntryMetadata(desired, have)

	type syncedState struct {
		mediaID, malID, progress, repeat int
		score                            float64
		status                           string
		started, completed               FuzzyDate
	}
	stateOf := func(e Entry) syncedState {
		return syncedState{e.Media.ID, e.Media.MalID, e.Progress, e.Repeat, e.Score, e.Status, e.StartedAt, e.CompletedAt}
	}
	return stateOf(have) == stateOf(want)
}

// dualRemoteSyncPlan is the reconciled list and the writes that bring each
// tracker up to it.
type dualRemoteSyncPlan struct {
	Merged             AnimeList
	AniListUpdates     []Entry
	MyAnimeListUpdates []Entry
}

// saveMergedListCaches stores the reconciled list as both trackers' cache, so
// the next launch starts from it. A failure only costs that head start.
func saveMergedListCaches(config *Config, aniListUser, myAnimeListUser *User, list AnimeList, logPrefix string) {
	caches := []struct {
		tracker string
		save    func() error
	}{
		{"AniList", func() error { return saveAniListAnimeListCache(config.StoragePath, aniListUser.Id, list) }},
		{"MyAnimeList", func() error { return saveMyAnimeListCache(config.StoragePath, myAnimeListUser.Id, list) }},
	}
	for _, cache := range caches {
		if saveErr := cache.save(); saveErr != nil {
			Log(fmt.Sprintf("%s: failed to save %s cache: %v", logPrefix, cache.tracker, saveErr))
		}
	}
}

// bothTrackerTokens reads the saved AniList token and a current MyAnimeList
// one. stage, when set, is called before the MyAnimeList sign-in check.
func bothTrackerTokens(config *Config, stage func()) (aniListToken, myAnimeListToken string, err error) {
	if aniListToken, err = storedAniListToken(config); err != nil {
		return "", "", err
	}
	if stage != nil {
		stage()
	}
	if myAnimeListToken, err = GetMyAnimeListAccessToken(config); err != nil {
		return "", "", err
	}
	return aniListToken, myAnimeListToken, nil
}

// refreshOrInitialize refreshes a tracker's list, and loads it from scratch
// when the refresh fails.
func refreshOrInitialize(config *Config, user *User, refresh, initialize func(*Config, *User) error) error {
	if refreshErr := refresh(config, user); refreshErr != nil {
		return initialize(config, user)
	}
	return nil
}
