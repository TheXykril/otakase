package internal

import (
	"testing"
)

// MovieSite is gone; a config that has it loses it instead of being warned
// about it on every run.
func TestRetiredMovieSiteIsDropped(t *testing.T) {
	onDisk := map[string]string{"MovieSite": "https://8filmai.eu", "Player": "mpv"}
	if !upgradeStoredValues(onDisk) {
		t.Error("nothing changed")
	}
	if _, ok := onDisk["MovieSite"]; ok || onDisk["Player"] != "mpv" {
		t.Errorf("config = %v", onDisk)
	}
	if len(UnknownConfigKeys(onDisk)) != 0 {
		t.Errorf("unknown keys left: %v", UnknownConfigKeys(onDisk))
	}
}
