package internal

import (
	"github.com/thexykril/otakase/internal/cast"
)

func init() {
	// This package must not import internal, so package cast's stderr logger
	// (M3: log ffmpeg's stderr on any exit, not only on failure) is wired to
	// the real one here rather than at its own definition.
	cast.Log = func(msg string) { Log(msg) }
}
