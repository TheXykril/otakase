package internal

import (
	"errors"
	"testing"
	"time"
)

// Every time here is fixed and in a named zone, so the tests mean the same
// thing on any machine and on any day they run.
var statsTestZone = time.FixedZone("UTC+3", 3*60*60)

// statsAt is a moment on a day in September 2026. The 30th is a Wednesday.
func statsAt(day, hour int) time.Time {
	return time.Date(2026, time.September, day, hour, 0, 0, 0, statsTestZone)
}

func watched(at time.Time, mediaID, episodes int) statsActivity {
	return statsActivity{At: at, MediaID: mediaID, Title: "Show " + string(rune('A'+mediaID)), Episodes: episodes, Duration: 24}
}

func TestStatsActivityEpisodesReadsRangesAndCompletions(t *testing.T) {
	cases := []struct {
		status, progress string
		want             int
	}{
		{"watched episode", "5", 1},
		{"watched episode", "3 - 5", 3},
		{"rewatched episode", "1 - 12", 12},
		{"watched episode", "", 1},
		// A malformed range still stands for something watched.
		{"watched episode", "7 - 3", 1},
		// Finishing a show reports no progress but was the final episode.
		{"completed", "", 1},
		{"plans to watch", "", 0},
		{"dropped", "4", 0},
		{"paused watching", "", 0},
	}
	for _, c := range cases {
		if got := statsActivityEpisodes(c.status, c.progress); got != c.want {
			t.Errorf("%q %q: got %d episodes, want %d", c.status, c.progress, got, c.want)
		}
	}
}

func TestStatsStreaks(t *testing.T) {
	now := statsAt(30, 20)
	activities := []statsActivity{
		// A five-day run earlier in the month.
		watched(statsAt(10, 12), 1, 1),
		watched(statsAt(11, 12), 1, 1),
		watched(statsAt(12, 12), 1, 2),
		watched(statsAt(13, 12), 1, 1),
		watched(statsAt(14, 12), 1, 1),
		// Two on one day count once.
		watched(statsAt(14, 18), 2, 1),
		// A status change is not watching.
		{At: statsAt(15, 12), MediaID: 3},
		// The current run: three days up to today.
		watched(statsAt(28, 12), 2, 1),
		watched(statsAt(29, 12), 2, 1),
		watched(statsAt(30, 12), 2, 1),
	}
	current, longest := statsStreaks(activities, now)
	if current != 3 || longest != 5 {
		t.Errorf("got current %d longest %d, want 3 and 5", current, longest)
	}

	// Nothing yet today does not break a streak that ran through yesterday.
	current, _ = statsStreaks(activities[:len(activities)-1], now)
	if current != 2 {
		t.Errorf("a streak ending yesterday reads %d, want 2", current)
	}

	// A gap of a whole day does.
	current, _ = statsStreaks(activities[:len(activities)-2], now)
	if current != 0 {
		t.Errorf("a streak ending two days ago reads %d, want 0", current)
	}

	if current, longest := statsStreaks(nil, now); current != 0 || longest != 0 {
		t.Errorf("no history gave %d / %d", current, longest)
	}
}

// Days are the viewer's days: an episode at 01:00 local is that day, even
// though it is still the day before in UTC.
func TestStatsStreaksUseTheViewersDay(t *testing.T) {
	now := statsAt(30, 12)
	lateNight := time.Date(2026, 9, 29, 22, 30, 0, 0, time.UTC) // 01:30 on the 30th locally
	current, _ := statsStreaks([]statsActivity{watched(lateNight, 1, 1)}, now)
	if current != 1 {
		t.Errorf("a 01:30 episode should count for today, streak is %d", current)
	}
}

func TestStatsStreaksAcrossAClockChange(t *testing.T) {
	berlin, err := time.LoadLocation("Europe/Berlin")
	if err != nil {
		t.Skip("no zone data")
	}
	// Clocks went back on 25 October 2026, a 25-hour day.
	var activities []statsActivity
	for day := 23; day <= 27; day++ {
		activities = append(activities, watched(time.Date(2026, 10, day, 21, 0, 0, 0, berlin), 1, 1))
	}
	current, longest := statsStreaks(activities, time.Date(2026, 10, 27, 23, 0, 0, 0, berlin))
	if current != 5 || longest != 5 {
		t.Errorf("got %d / %d across the clock change, want 5 / 5", current, longest)
	}
}

func TestStatsMostBinged(t *testing.T) {
	activities := []statsActivity{
		{At: statsAt(20, 1), MediaID: 1, Title: "Frieren", Episodes: 4},
		{At: statsAt(21, 1), MediaID: 2, Title: "Dandadan", Episodes: 3},
		{At: statsAt(22, 1), MediaID: 1, Title: "Frieren", Episodes: 2},
		{At: statsAt(23, 1), MediaID: 3, Title: "Apothecary", Episodes: 6},
	}
	title, episodes := statsMostBinged(activities)
	if title != "Frieren" && title != "Apothecary" {
		t.Fatalf("got %q", title)
	}
	// A tie goes to the show watched most recently.
	if title != "Apothecary" || episodes != 6 {
		t.Errorf("got %q with %d, want Apothecary with 6", title, episodes)
	}

	if title, _ := statsMostBinged(nil); title != "" {
		t.Errorf("no history named %q", title)
	}
}

func TestFormatWatchMinutes(t *testing.T) {
	cases := map[int]string{
		0:              "0m",
		45:             "45m",
		60:             "1h",
		200:            "3h 20m",
		2*24*60 + 4*60: "2d 4h",
		2*24*60 + 4*61: "2d 4h",
		-5:             "0m",
	}
	for minutes, want := range cases {
		if got := formatWatchMinutes(minutes); got != want {
			t.Errorf("%d minutes: got %q, want %q", minutes, got, want)
		}
	}
}

func TestFormatStatsCount(t *testing.T) {
	cases := map[int]string{0: "0", 999: "999", 1000: "1,000", 1234567: "1,234,567", -1500: "-1,500"}
	for value, want := range cases {
		if got := formatStatsCount(value); got != want {
			t.Errorf("%d: got %q, want %q", value, got, want)
		}
	}
}

// A switched tracker must not be answered from the other tracker's cache.
func TestStatsCacheIsPerTracker(t *testing.T) {
	statsCacheMu.Lock()
	saved := statsCache
	statsCache = statsCacheEntry{key: TrackingRemoteAniList, stats: watchStats{Source: "AniList"}, fetchedAt: time.Now()}
	statsCacheMu.Unlock()
	t.Cleanup(func() {
		statsCacheMu.Lock()
		statsCache = saved
		statsCacheMu.Unlock()
	})

	stats, err := fetchWatchStats(&Config{TrackingRemote: TrackingRemoteAniList})
	if err != nil || stats.Source != "AniList" {
		t.Fatalf("a fresh cache was not reused: %+v %v", stats, err)
	}
	// Local tracking never reaches the cache or the network.
	if _, err := fetchWatchStats(&Config{TrackingRemote: TrackingRemoteNone}); !errors.Is(err, errStatsNeedTracker) {
		t.Errorf("local tracking gave %v", err)
	}
}
