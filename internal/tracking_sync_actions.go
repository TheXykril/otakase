package internal

import (
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"time"
)

// One-off actions that copy or merge whole lists between the two trackers,
// plus the first-run AniList import into MyAnimeList.

// remoteSyncPreview is what a tracker sync action is about to do, shown
// before it is allowed to.
type remoteSyncPreview struct {
	Action             string
	AniListEntries     int
	MyAnimeListEntries int
	Writes             int
	Deletes            int
	MissingMALIDs      int
}

// summary is the lines shown before asking whether to go ahead.
func (p remoteSyncPreview) summary() []string {
	lines := []string{fmt.Sprintf("%s: AniList %d, MyAnimeList %d.", p.Action, p.AniListEntries, p.MyAnimeListEntries)}
	effect := fmt.Sprintf("This will write %d entries", p.Writes)
	if p.Deletes > 0 {
		effect += fmt.Sprintf(" and delete %d entries", p.Deletes)
	}
	lines = append(lines, effect+".")
	if p.MissingMALIDs > 0 {
		lines = append(lines, fmt.Sprintf("%d entries need a MyAnimeList ID lookup.", p.MissingMALIDs))
	}
	return lines
}

// trackingBackup is the snapshot of both lists saved before a sync action
// changes either of them.
type trackingBackup struct {
	Action      string    `json:"action"`
	CreatedAt   time.Time `json:"created_at"`
	AniList     AnimeList `json:"anilist"`
	MyAnimeList AnimeList `json:"myanimelist"`
}

// backupNameReplacer turns an action name into something safe in a filename.
var backupNameReplacer = strings.NewReplacer(" ", "-", "+", "-", ":", "", "/", "-")

// writeTrackingBackup saves both lists under tracking-backups in the storage
// dir and returns the file written.
func writeTrackingBackup(config *Config, action string, aniList, myAnimeList AnimeList) (string, error) {
	if config == nil {
		return "", errors.New("missing config")
	}

	backupDir := filepath.Join(os.ExpandEnv(config.StoragePath), "tracking-backups")
	if mkdirErr := os.MkdirAll(backupDir, 0o755); mkdirErr != nil {
		return "", mkdirErr
	}

	taken := time.Now()
	snapshot := trackingBackup{Action: action, CreatedAt: taken, AniList: aniList, MyAnimeList: myAnimeList}
	encoded, encodeErr := json.MarshalIndent(snapshot, "", "  ")
	if encodeErr != nil {
		return "", encodeErr
	}

	slug := backupNameReplacer.Replace(strings.ToLower(action))
	target := filepath.Join(backupDir, fmt.Sprintf("%s-%s.json", taken.Format("20060102-150405"), slug))
	if writeErr := os.WriteFile(target, encoded, 0o644); writeErr != nil {
		return "", writeErr
	}
	return target, nil
}

// fetchAniListAnimeListFromToken reads the whole list of whoever token
// belongs to.
func fetchAniListAnimeListFromToken(token string) (AnimeList, error) {
	viewer, _, viewerErr := GetAnilistUserID(token)
	if viewerErr != nil {
		return AnimeList{}, viewerErr
	}
	raw, fetchErr := GetUserData(token, viewer)
	if fetchErr != nil {
		return AnimeList{}, fetchErr
	}
	return ParseAnimeList(raw), nil
}

// saveAniListTrackedEntry writes an entry's whole list state to AniList.
func saveAniListTrackedEntry(token string, entry Entry) error {
	return SaveAniListAnimeListEntry(token, entry.Media.ID, &entry.Status, &entry.Progress, &entry.Repeat, &entry.Score, &entry.StartedAt, &entry.CompletedAt)
}

// myAnimeListEntryWrites are the writes that put an entry's whole list state
// on MyAnimeList, in order. A completed entry that has been rewatched gets
// its count in a second write after the completion, as finishing a rewatch
// does, and is not marked as being rewatched.
func myAnimeListEntryWrites(entry Entry) []map[string]string {
	state := myAnimeListStatusFields(entry.Status)
	state["is_rewatching"] = strconv.FormatBool(entry.Status == "REPEATING")
	state["num_watched_episodes"] = strconv.Itoa(entry.Progress)
	state["score"] = strconv.Itoa(myAnimeListScore(entry.Score))
	state["start_date"] = formatMyAnimeListDate(entry.StartedAt)
	state["finish_date"] = formatMyAnimeListDate(entry.CompletedAt)
	rewatchCount := strconv.Itoa(entry.Repeat)

	if entry.Repeat > 0 && entry.Status == "COMPLETED" {
		delete(state, "is_rewatching")
		return []map[string]string{state, {"num_times_rewatched": rewatchCount}}
	}
	state["num_times_rewatched"] = rewatchCount
	return []map[string]string{state}
}

// remoteLists is both trackers' lists as they stand, read for a sync action.
type remoteLists struct {
	aniListToken string
	aniList      AnimeList
	myAnimeList  AnimeList
}

// fetchRemoteLists reads both lists fresh from the trackers. myAnimeListUser
// receives the MyAnimeList profile.
func fetchRemoteLists(config *Config, myAnimeListUser *User) (remoteLists, error) {
	var lists remoteLists
	var err error
	if lists.aniListToken, err = storedAniListToken(config); err != nil {
		return remoteLists{}, err
	}
	if lists.aniList, err = fetchAniListAnimeListFromToken(lists.aniListToken); err != nil {
		return remoteLists{}, err
	}
	if lists.myAnimeList, err = FetchLatestMyAnimeList(config, myAnimeListUser); err != nil {
		return remoteLists{}, err
	}
	return lists, nil
}

// trackersCanCrossSync reports whether both trackers are signed in, which
// the sync actions need whatever tracker is now chosen.
func trackersCanCrossSync(config *Config) bool {
	_, aniListErr := storedAniListToken(config)
	if aniListErr != nil {
		return false
	}
	_, malErr := GetMyAnimeListAccessToken(config)
	return malErr == nil
}
