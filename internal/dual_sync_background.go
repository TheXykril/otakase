package internal

import (
	"sync"
	"time"
)

// sleepBetweenRemoteWrites paces the background writes. Both trackers are rate
// limited, and MyAnimeList answers a throttled write with a redirect that never
// completes, so pacing is what keeps a large catch-up from stalling outright.
// Overridable so tests do not spend real seconds.
var sleepBetweenRemoteWrites = func() { time.Sleep(remoteTrackerWriteDelay) }

// Reconciling two trackers costs one paced write per entry they disagree on,
// and that was happening before the first menu could appear. On a real library
// the disagreement is not small and does not shrink: 78 entries the user has on
// AniList but not on MyAnimeList were re-sent on every launch, roughly half a
// minute of waiting to push a planning list nobody was about to watch.
//
// The merge itself is local and instant. Only the writes are slow, and nothing
// on screen depends on them having finished -- the merged list is already what
// otakase will show. So the writes run behind the menu instead of in front of it.
//
// Ordering is safe in practice: these are catch-up writes for entries that
// differed at launch, and anything the user does this session is written later
// by definition, so a background write cannot overwrite a fresher value.

// dualSyncWrites is the work a reconciliation found, separated from the merged
// list it produced so the two can happen at different times.
type dualSyncWrites struct {
	aniListToken string
	aniList      []Entry
	myAnimeList  []Entry
}

func (w dualSyncWrites) count() int {
	return len(w.aniList) + len(w.myAnimeList)
}

var (
	dualSyncMu      sync.Mutex
	dualSyncRunning bool
)
