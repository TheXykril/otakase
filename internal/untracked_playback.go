package internal

import (
	"encoding/json"
	"fmt"
	"strings"
	"time"
	"unicode"
)

// resetUntrackedPlayer clears what the previous episode left on the player
// and points it at socket.
func resetUntrackedPlayer(show *Anime, socket string) {
	show.Ep.Player.SocketPath = socket
	show.Ep.Player.PlaybackTime = 0
	show.Ep.Started, show.Ep.IsCompleted = false, false
	show.Ep.Duration, show.Ep.SkipTimes = 0, SkipTimes{}
}

// awaitExternalPlayer waits for the user to say an episode handed to an
// external Android player is over, since there is no IPC to watch. It reports
// false when stdin closes first.
func awaitExternalPlayer(show *Anime) bool {
	Out(fmt.Sprintf("\nOpened external player for Episode %d.", show.Ep.Number))
	Out("Press Enter when you have finished watching...")
	if !AwaitEnter() {
		Log("stdin ended while waiting for the external player; stopping")
		return false
	}
	show.Ep.Number++
	show.Ep.Started = false
	return true
}

// readUntrackedDuration asks mpv for the episode's length once it has started
// playing. The monitor needs it to tell a finished episode from one quit early.
func readUntrackedDuration(anime *Anime) {
	for !anime.Ep.Started {
		time.Sleep(time.Second)
	}
	if anime.Ep.Duration != 0 {
		return
	}
	value, err := MPVSendCommand(anime.Ep.Player.SocketPath, []interface{}{"get_property", "duration"})
	switch {
	case err != nil:
		Log("Error getting video duration: " + err.Error())
	case value == nil:
	default:
		seconds, ok := value.(float64)
		if !ok {
			Log("Error: duration is not a float64")
			return
		}
		anime.Ep.Duration = int(seconds + 0.5)
		Log(fmt.Sprintf("Video duration: %d seconds", anime.Ep.Duration))
	}
}

// untrackedLossOutcome is what monitorUntrackedPlayback does after mpv stops
// answering.
type untrackedLossOutcome int

const (
	lossCarryOn     untrackedLossOutcome = iota // poll again after the usual second
	lossPollSoon                                // poll again almost at once
	lossEpisodeOver                             // the episode counts as watched
)

// onUntrackedPosition takes one position report from mpv: it marks playback
// started, applies any skip that is due and remembers the speed for the next
// episode.
func onUntrackedPosition(userConfig *Config, show *Anime, value interface{}) {
	if !show.Ep.Started {
		show.Ep.Started = true
		onUntrackedPlaybackStart(userConfig, show)
	}

	seconds, isFloat := value.(float64)
	if !isFloat {
		Log("Error: timePos is not a float64")
		return
	}
	show.Ep.Player.PlaybackTime = int(seconds + 0.5)

	socket := show.Ep.Player.SocketPath
	if target, due := SkipSeekTarget(show.Ep.SkipTimes, show.Ep.Player.PlaybackTime, userConfig); due {
		SeekMPV(socket, target)
	}
	if speed, speedErr := GetMPVPlaybackSpeed(socket); speedErr == nil {
		show.Ep.Player.Speed = speed
	}
}

// onUntrackedPlaybackStart runs once, at the first position mpv reports.
func onUntrackedPlaybackStart(userConfig *Config, anime *Anime) {
	socket := anime.Ep.Player.SocketPath
	if userConfig.SaveMpvSpeed && anime.Ep.Player.Speed > 0 {
		if _, err := MPVSendCommand(socket, []interface{}{"set_property", "speed", anime.Ep.Player.Speed}); err != nil {
			Log("Error setting playback speed: " + err.Error())
		}
	}
	// Equal start and end means the skip lookup found nothing for that part.
	skips := anime.Ep.SkipTimes
	if skips.Op.Start != skips.Op.End || skips.Ed.Start != skips.Ed.End {
		if err := SendSkipTimesToMPV(anime); err != nil {
			Log("Error sending skip times to MPV: " + err.Error())
		}
	}
}

// prefetchNextUntrackedEpisode resolves the following episode while this one
// plays, so the next round of the loop starts sooner. Only the preferred
// SubOrDub is tried: nobody can be asked about audio from a goroutine.
func prefetchNextUntrackedEpisode(userConfig *Config, anime *Anime) {
	if userConfig == nil || anime == nil {
		return
	}
	upcoming := anime.Ep.Number + 1
	scratch := *anime
	found, resolveErr := ResolveEpisodeURL(*userConfig, &scratch, upcoming)
	if resolveErr != nil {
		Log(fmt.Sprintf("Error getting next untracked episode link for ep %d: %v", upcoming, resolveErr))
		return
	}
	anime.Ep.NextEpisode = NextEpisode{
		Number:       upcoming,
		Links:        found.Links,
		ProviderName: found.ProviderName,
		ProviderId:   found.ProviderID,
		Mode:         found.Mode,
		LinkHints:    found.LinkHints,
	}
}

// ensureUntrackedIDs fills in the MAL and AniList ids of an untracked show from
// its title, where they are missing. Once per show: an episode later the title
// is the same.
func ensureUntrackedIDs(anime *Anime) {
	if anime == nil || (anime.MalId != 0 && anime.AnilistId != 0) {
		return
	}
	malID, anilistID := lookupUntrackedIDs(GetAnimeName(*anime))
	if anime.MalId == 0 {
		anime.MalId = malID
	}
	if anime.AnilistId == 0 {
		anime.AnilistId = anilistID
	}
}

// lookupUntrackedIDs finds the MAL and AniList ids of an untracked show by its
// title, or zeros.
//
// Only an exact title match is taken. A near miss is usually another season or
// a sequel, and its skip times would jump to the wrong place in this episode --
// worse than not skipping at all.
func lookupUntrackedIDs(title string) (malID, anilistID int) {
	want := untrackedTitleKey(title)
	if want == "" {
		return 0, 0
	}

	requestBody, err := json.Marshal(map[string]interface{}{
		"query": `query ($search: String) {
			Page(page: 1, perPage: 10) {
				media(search: $search, type: ANIME) {
					id
					idMal
					title { romaji english }
				}
			}
		}`,
		"variables": map[string]string{"search": title},
	})
	if err != nil {
		return 0, 0
	}
	body, err := doAniListSearchRequest(untrackedAniListEndpoint, requestBody, "")
	if err != nil {
		Log(fmt.Sprintf("untracked: could not look up %q on AniList: %v", title, err))
		return 0, 0
	}

	var response struct {
		Data struct {
			Page struct {
				Media []struct {
					ID    int `json:"id"`
					IDMal int `json:"idMal"`
					Title struct {
						Romaji  string `json:"romaji"`
						English string `json:"english"`
					} `json:"title"`
				} `json:"media"`
			} `json:"Page"`
		} `json:"data"`
	}
	if err := json.Unmarshal(body, &response); err != nil {
		Log(fmt.Sprintf("untracked: could not read AniList's answer for %q: %v", title, err))
		return 0, 0
	}
	for _, media := range response.Data.Page.Media {
		if media.ID == 0 && media.IDMal == 0 {
			continue
		}
		if untrackedTitleKey(media.Title.Romaji) == want || untrackedTitleKey(media.Title.English) == want {
			Log(fmt.Sprintf("untracked: %q is AniList %d, MAL %d", title, media.ID, media.IDMal))
			return media.IDMal, media.ID
		}
	}
	Log(fmt.Sprintf("untracked: no exact AniList match for %q, playing without skip times", title))
	return 0, 0
}

// untrackedAniListEndpoint is a variable so tests can answer for AniList.
var untrackedAniListEndpoint = "https://graphql.anilist.co"

// untrackedTitleKey reduces a title to its lowercase letters and digits, so
// punctuation that differs between a provider and AniList -- a curly
// apostrophe, a colon, a dash -- does not stop an exact match.
func untrackedTitleKey(title string) string {
	var key strings.Builder
	for _, r := range strings.ToLower(title) {
		if unicode.IsLetter(r) || unicode.IsDigit(r) {
			key.WriteRune(r)
		}
	}
	return key.String()
}
