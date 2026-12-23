package internal

import (
	"bytes"
	"encoding/json"
	"sync"
)

// AnimeListSync is the list menus draw from while a refresh runs behind them.
// Only the newest list is ever queued on Updates: a menu that was busy has no
// use for the ones it missed.
type AnimeListSync struct {
	mu       sync.RWMutex
	list     AnimeList
	updates  chan AnimeList
	finished chan struct{}
	finish   sync.Once
}

// MarkRefreshDone is safe to call repeatedly; calls after the first do nothing.
func (ls *AnimeListSync) MarkRefreshDone() {
	ls.finish.Do(func() { close(ls.finished) })
}

// RefreshDone is closed when the background refresh ends, successful or not.
func (ls *AnimeListSync) RefreshDone() <-chan struct{} { return ls.finished }

func (ls *AnimeListSync) Current() AnimeList {
	ls.mu.RLock()
	defer ls.mu.RUnlock()
	return ls.list
}

// Replace installs next and reports whether it differs from what was there.
// When it does and notify is set, next is also queued on Updates.
func (ls *AnimeListSync) Replace(next AnimeList, notify bool) bool {
	ls.mu.Lock()
	old := ls.list
	ls.list = next
	ls.mu.Unlock()

	if animeListEqual(old, next) {
		return false
	}
	if notify {
		ls.offer(next)
	}
	return true
}

// offer queues list without blocking. Anything still sitting in the one-slot
// buffer is out of date by now and gets dropped to make room.
func (ls *AnimeListSync) offer(list AnimeList) {
	for {
		select {
		case ls.updates <- list:
			return
		default:
		}
		select {
		case <-ls.updates:
		default:
		}
	}
}

func (ls *AnimeListSync) Updates() <-chan AnimeList { return ls.updates }

// animeListEqual compares two lists in their cached form; that is the test
// for whether a refresh changed anything worth redrawing.
func animeListEqual(x, y AnimeList) bool {
	left, leftErr := json.Marshal(x)
	if leftErr != nil {
		return false
	}
	right, rightErr := json.Marshal(y)
	return rightErr == nil && bytes.Equal(left, right)
}
