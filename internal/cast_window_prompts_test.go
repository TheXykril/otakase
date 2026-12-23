package internal

import (
	"testing"
)

// withCastWindowNonInteractive marks this process as the terminal a rofi cast was
// handed off to, and puts the global config back afterwards.
//
// The flag is read from the global because that is what a spawned session sets:
// RunCastSession mutates the config main handed it, and main registered that same
// pointer as the global before the handoff.
func withCastWindowNonInteractive(t *testing.T) {
	t.Helper()
	previous := GetGlobalConfig()
	SetGlobalConfig(&Config{CastNonInteractive: true})
	t.Cleanup(func() { SetGlobalConfig(previous) })
}

// promptCancelable builds its own Bubble Tea program rather than going through
// dynamicSelectInternal, so it needs refusing in its own right. It answers
// cancelled, which every caller already reads as "back out".
func TestTextPromptIsCancelledInACastWindow(t *testing.T) {
	withCastWindowNonInteractive(t)

	value, cancelled, err := promptCancelable(&Config{}, "Season", "Episode number?", "a number")
	if err != nil {
		t.Fatalf("promptCancelable: %v", err)
	}
	if !cancelled {
		t.Error("a text prompt in a cast window was not cancelled")
	}
	if value != "" {
		t.Errorf("value = %q, want empty on a cancelled prompt", value)
	}
}
