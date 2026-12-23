package mobilecore

import (
	"runtime"
	"runtime/debug"
)

// androidMemoryLimit is how much the core aims to stay under on a phone or
// TV. The collector works harder as it gets close; it is not a hard stop.
const androidMemoryLimit = 192 << 20

func limitMemory() {
	if runtime.GOOS == "android" {
		debug.SetMemoryLimit(androidMemoryLimit)
	}
}

// freeMemory hands memory the core no longer uses back to the device, for
// when Android says it is running low.
func freeMemory() { debug.FreeOSMemory() }
