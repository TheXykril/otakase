package internal

import (
	"time"
)

// Launched from a keybind rather than a terminal, otakase gives no sign it is
// running until its first menu appears. Refreshing a tracker token and pulling
// a large list can take several seconds, during which the only honest reading
// of a silent desktop is "did that even start?" -- so people press the key
// again, and now two copies are racing.
//
// A notification fills that gap, but only when there is a gap worth filling: a
// launch that reaches the menu quickly should stay silent rather than flash a
// message nobody had time to read. The elapsed seconds tick so a slow start
// still looks alive rather than hung.

const (
	// startupQuietPeriod is how long a launch may take before it owes the user
	// an explanation. Below this the menu is effectively immediate.
	startupQuietPeriod = 1200 * time.Millisecond
	// startupTickInterval refreshes the notification so it neither expires
	// mid-wait nor sits there looking frozen.
	startupTickInterval = 3 * time.Second
)
