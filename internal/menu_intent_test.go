package internal

import (
	"testing"
)

func TestMenuIntentQuitAndBackRecognised(t *testing.T) {
	quit := []SelectionOption{{Key: "-1"}, {Label: "Quit"}}
	back := []SelectionOption{{Key: "-2"}, {Label: "Back to menu"}}
	for _, o := range quit {
		if !SelectionMeansQuit(o) {
			t.Errorf("%+v not read as quit", o)
		}
	}
	for _, o := range back {
		if !SelectionMeansBack(o) {
			t.Errorf("%+v not read as back", o)
		}
	}
	if got := NormalizeSelectionKey(SelectionOption{Label: "quit"}); got.Key != "-1" {
		t.Errorf("lowercase quit normalised to %+v", got)
	}
}
