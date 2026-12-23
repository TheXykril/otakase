package internal

import (
	"sync"
)

// castRawMode records whether the terminal is in raw mode, so Out can pick the
// line ending that works there. A package-level flag rather than a parameter
// because Out is called from everywhere and only the cast path changes this.
var castRawMode struct {
	mu     sync.Mutex
	active bool
}

func castRawModeActive() bool {
	castRawMode.mu.Lock()
	defer castRawMode.mu.Unlock()
	return castRawMode.active
}

// castScreen tracks whether the panel has taken the terminal over, so Out can
// send a notification instead of printing into a frame it would corrupt.
var castScreen struct {
	mu    sync.Mutex
	owned bool
}

// castPanelOwnsScreen reports whether the cast panel is the only thing on the
// terminal.
func castPanelOwnsScreen() bool {
	castScreen.mu.Lock()
	defer castScreen.mu.Unlock()
	return castScreen.owned
}
