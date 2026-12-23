package internal

import (
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"

	"github.com/thexykril/otakase/internal/providers"
)

// SubtitleTrack is one external subtitle file a provider offers.
type SubtitleTrack = providers.SubtitleTrack

// showPrefsFileName holds choices remembered per show, keyed by AniList id.
// A file of its own rather than more columns in the history CSV, which other
// tools read and which has no room for optional fields.
const showPrefsFileName = "show_prefs.json"

// ShowPrefs is what otakase remembers about how one show is watched.
type ShowPrefs struct {
	// SubtitleLanguage is the canonical language name ("english",
	// "portuguese") the viewer last picked in the player for this show.
	SubtitleLanguage string `json:"subtitleLanguage,omitempty"`
	// Quality overrides the Quality setting for this show: "best" or a
	// number of lines. Empty follows the setting.
	Quality string `json:"quality,omitempty"`
	// AudioMode is "sub" or "dub", whichever the viewer last switched this
	// show to.
	AudioMode string `json:"audioMode,omitempty"`
}

func showPrefsPath(storagePath string) string {
	return filepath.Join(os.ExpandEnv(storagePath), showPrefsFileName)
}

// loadShowPrefs reads every show's preferences. A missing or unreadable file
// is an empty set: preferences are a convenience, never a reason to fail.
func loadShowPrefs(storagePath string) map[string]ShowPrefs {
	prefs := map[string]ShowPrefs{}
	data, err := os.ReadFile(showPrefsPath(storagePath))
	if err != nil {
		return prefs
	}
	if err := json.Unmarshal(data, &prefs); err != nil {
		Log(fmt.Sprintf("show prefs: ignoring unreadable %s: %v", showPrefsFileName, err))
		return map[string]ShowPrefs{}
	}
	return prefs
}
