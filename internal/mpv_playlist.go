package internal

// mpv's own playlist doubles as an episode picker. One row is the real
// stream; every other row is a black lavfi clip with an #EXTINF title. When
// the viewer lands on one of those, the controller resolves that episode and
// swaps it in.

const ()
