package cast

// Panicked hears of a panic in background work, such as reading the odd
// answer of some device on the network. The app sets it to record the
// panic and carry on without that device; left nil, the panic goes on.
var Panicked func(where string, value any)

// carryOn ends background work that panicked without closing the app. Use as
// `defer carryOn("what")` at the top of the goroutine.
func carryOn(where string) {
	if Panicked == nil {
		return
	}
	if r := recover(); r != nil {
		Panicked(where, r)
	}
}
