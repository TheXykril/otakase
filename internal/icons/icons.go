// Package icons draws the small line icons in front of menu rows.
//
// The icons are Nerd Font glyphs: one colour, the size of a letter, so they
// sit in a row like text instead of the coloured pictures an emoji is. They
// live in the private-use area, which means a font has to supply them. Most
// desktops that would use them already have a Nerd Font (Omarchy ships one);
// for the rest otakase carries a tiny font with only these glyphs and installs
// it where fontconfig finds it (see font.go). Where neither can be relied on,
// the icons stay off and every label reads as plain text.
package icons

import (
	"sync"
	"sync/atomic"
	"time"
)

// Icon is one glyph, named by what it means rather than what it shows.
type Icon rune

// gap separates an icon from its label. The glyphs are one cell wide, and a
// single space after them reads as cramped next to a letter.
const gap = "  "

var (
	enabled atomic.Bool
	// ready is closed once Resolve has decided; until then Enabled waits on it
	// briefly, so the first menu does not draw without icons only because the
	// font check was still running.
	ready     = make(chan struct{})
	readyOnce sync.Once
)

// readyWait bounds how long a label waits for the font check. It is normally
// done long before the first menu; a slow fontconfig only costs this much once.
const readyWait = 300 * time.Millisecond

// Enabled reports whether labels get icons.
func Enabled() bool {
	select {
	case <-ready:
	case <-time.After(readyWait):
		// Undecided: draw plain. Settle it so later labels do not wait again.
		readyOnce.Do(func() { close(ready) })
	}
	return enabled.Load()
}

// String is the glyph followed by its gap, or nothing with icons off.
func (i Icon) String() string {
	if i == 0 || !Enabled() {
		return ""
	}
	return string(rune(i)) + gap
}
