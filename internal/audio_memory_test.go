package internal

import (
	"sync"
	"testing"
)

func resetConfiguredAudio() {
	configuredAudio.once = sync.Once{}
	configuredAudio.mode = ""
}

func TestApplyShowAudioMode(t *testing.T) {
	resetConfiguredAudio()
	t.Cleanup(resetConfiguredAudio)
	dir := t.TempDir()
	config := &Config{StoragePath: dir, SubOrDub: "sub"}

	rememberShowAudioMode(dir, 7, "dub")

	dubbed := &Anime{AnilistId: 7}
	applyShowAudioMode(config, dubbed)
	if config.SubOrDub != "dub" {
		t.Fatalf("remembered show plays %q", config.SubOrDub)
	}

	// The next show in the same run gets the configured audio back, not the
	// last show's.
	applyShowAudioMode(config, &Anime{AnilistId: 8})
	if config.SubOrDub != "sub" {
		t.Fatalf("other show plays %q", config.SubOrDub)
	}

	// -sub for this run wins over the memory.
	config.SubOrDubFlag = true
	applyShowAudioMode(config, dubbed)
	if config.SubOrDub != "sub" {
		t.Fatalf("flag overridden: %q", config.SubOrDub)
	}
}

func TestDecodeCastKeySwitchAudio(t *testing.T) {
	for _, key := range []string{"a", "A"} {
		if command, n := decodeCastKey([]byte(key)); command != castCmdSwitchAudio || n != 1 {
			t.Fatalf("%q decoded as %v/%d", key, command, n)
		}
	}
	stop, _, err := applyCastCommand(castCmdSwitchAudio, nil, new(bool), nil, 10)
	if !stop || err != nil {
		t.Fatalf("switch did not end the stream: %v %v", stop, err)
	}
}
