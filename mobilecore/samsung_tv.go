package mobilecore

import (
	"runtime"

	"github.com/thexykril/otakase/internal/localserve"
)

// samsungTV is set by NewTVCore before the core starts and never changes.
var samsungTV bool

// NewTVCore is NewCore for a Samsung (Tizen) TV. Go sees plain Linux there,
// yet the TV is as short of memory and new roots as an Android one, and its
// own player sends no Referer and knows neither our DNS nor our roots. So
// every stream plays through a relay on the TV itself, which answers on the
// TV's network address too, for a TV that keeps its player from 127.0.0.1.
func NewTVCore() *Core {
	samsungTV = true
	localserve.EveryAddress = true
	return NewCore()
}

// smallDevice is a phone or a TV, as opposed to a computer.
func smallDevice() bool { return runtime.GOOS == "android" || samsungTV }
