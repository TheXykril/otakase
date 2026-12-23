package mobilecore

import (
	"slices"
	"strconv"
	"strings"
	"sync"

	"github.com/thexykril/otakase/internal/providers"
)

// skipTimes is an episode's opening and ending, as [start, end] in seconds.
type skipTimes struct {
	intro, outro []int
}

// skipMemory keeps what sources sent about openings and endings along with
// the streams. Each request builds its source anew, so the one that is asked
// for them later would have to resolve the episode again to know.
type skipMemory struct {
	mu    sync.Mutex
	times map[string]skipTimes
	order []string // keys of times, oldest first
}

const maxSkipMemory = 64

func skipKey(req request) string {
	return strings.Join([]string{req.Provider, req.Mode, strconv.Itoa(req.Episode), req.ShowID}, "/")
}

func (m *skipMemory) get(req request) (skipTimes, bool) {
	m.mu.Lock()
	defer m.mu.Unlock()
	t, ok := m.times[skipKey(req)]
	return t, ok
}

// keep asks the source that has just resolved the episode, which answers
// from what it was sent.
func (m *skipMemory) keep(source providers.Provider, req request) {
	ranger, ok := source.(providers.SkipRanger)
	if !ok {
		return
	}
	intro, outro, err := ranger.SkipRange(req.ShowID, req.Mode, req.Episode)
	if err != nil {
		return
	}
	m.mu.Lock()
	defer m.mu.Unlock()
	if m.times == nil {
		m.times = map[string]skipTimes{}
	}
	key := skipKey(req)
	if _, known := m.times[key]; !known {
		m.order = append(m.order, key)
	}
	m.times[key] = skipTimes{intro, outro}
	if len(m.order) > maxSkipMemory {
		delete(m.times, m.order[0])
		m.order = slices.Delete(m.order, 0, 1)
	}
}
