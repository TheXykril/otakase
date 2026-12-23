package internal

import (
	"testing"
	"time"
)

func TestPlaybackStartTimeoutFromConfig(t *testing.T) {
	if got := MpvPlaybackStartTimeoutDuration(nil); got != MpvStartWaitSeconds*time.Second {
		t.Errorf("nil config: %s", got)
	}
	for raw, want := range map[string]time.Duration{
		"45": 45 * time.Second,
		"0":  MpvStartWaitSeconds * time.Second,
	} {
		cfg := PopulateConfig(map[string]string{"MpvPlaybackStartTimeout": raw})
		if got := MpvPlaybackStartTimeoutDuration(&cfg); got != want {
			t.Errorf("MpvPlaybackStartTimeout=%s: got %s, want %s", raw, got, want)
		}
	}
}
