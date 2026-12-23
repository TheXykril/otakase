package internal

import (
	"math"
	"sync"
	"testing"
	"time"

	"github.com/thexykril/otakase/internal/cast"
)

// Casting reuses the resolved skip times, but only the ones the user asked
// for: SkipOp and SkipEd are separate settings and a cast must honour both.
func TestCastSpansFollowTheSkipSettings(t *testing.T) {
	times := SkipTimes{Op: Skip{Start: 90, End: 180}, Ed: Skip{Start: 1300, End: 1390}}

	both := castSpansFor(times, &Config{SkipOp: true, SkipEd: true})
	if len(both) != 2 {
		t.Fatalf("with both enabled, got %d spans: %+v", len(both), both)
	}

	opOnly := castSpansFor(times, &Config{SkipOp: true})
	if len(opOnly) != 1 || opOnly[0].Start != 90 {
		t.Errorf("with only SkipOp, got %+v", opOnly)
	}

	if spans := castSpansFor(times, &Config{}); len(spans) != 0 {
		t.Errorf("with neither enabled, got %+v", spans)
	}
}

// A span otakase never resolved is zero, and zero means "not known". Offering
// it would seek the device to the start of the episode.
func TestCastSpansDropUnresolvedTimes(t *testing.T) {
	times := SkipTimes{Op: Skip{Start: 0, End: 0}, Ed: Skip{Start: 1300, End: 1390}}

	spans := castSpansFor(times, &Config{SkipOp: true, SkipEd: true})
	if len(spans) != 1 || spans[0] != (cast.Span{Start: 1300, End: 1390}) {
		t.Errorf("an unresolved opening was offered as a skip: %+v", spans)
	}
}

// --- watchCast: fakes and table tests ---
//
// watchCast is where every bug found on this branch has lived, and until now
// it had no coverage at all -- it talks to a real device and a real ffmpeg
// process, neither of which exists in a test. The castSession/castServer/
// castRemux interfaces (internal/cast_playback.go) narrow what it actually
// needs down to something a fake can satisfy.

// fakeStep is one poll's worth of scripted device status.
type fakeStep struct {
	progress cast.Progress
	err      error
}

// fakeSession scripts a sequence of Progress() results, one per call,
// repeating the last one if watchCast polls past the end of the script. A
// hook runs after each call's result is decided but before it is returned, so
// a test can flip the remux or server fake at an exact poll -- deterministic
// without a fake clock.
type fakeSession struct {
	mu    sync.Mutex
	steps []fakeStep
	calls int
	seeks []float64
	// seekErr is what every SeekToTime returns, for a rebuild that fails;
	// seekErrs fails only the listed targets.
	seekErr  error
	seekErrs map[float64]error
	paused   bool
	volume   float64
	onCall   func(call int)
}

func (s *fakeSession) Pause() error {
	s.mu.Lock()
	defer s.mu.Unlock()
	s.paused = true
	return nil
}

func (s *fakeSession) Unpause() error {
	s.mu.Lock()
	defer s.mu.Unlock()
	s.paused = false
	return nil
}

func (s *fakeSession) SetVolume(level float64) error {
	s.mu.Lock()
	defer s.mu.Unlock()
	if level < 0 {
		level = 0
	}
	if level > 1 {
		level = 1
	}
	s.volume = level
	return nil
}

func (s *fakeSession) Volume() float64 {
	s.mu.Lock()
	defer s.mu.Unlock()
	return s.volume
}

func (s *fakeSession) Progress() (cast.Progress, error) {
	s.mu.Lock()
	call := s.calls
	if call >= len(s.steps) {
		call = len(s.steps) - 1
	}
	s.calls++
	step := s.steps[call]
	s.mu.Unlock()

	if s.onCall != nil {
		s.onCall(call)
	}
	return step.progress, step.err
}

func (s *fakeSession) SeekToTime(seconds float64) error {
	s.mu.Lock()
	defer s.mu.Unlock()
	s.seeks = append(s.seeks, seconds)
	if err, ok := s.seekErrs[seconds]; ok {
		return err
	}
	return s.seekErr
}

// slowProgressSession is a castSession whose Progress call sleeps for a
// caller-controlled duration -- it exists only to test progressWithin's
// bound, not the wider watchCast loop, which is why it does not join
// fakeSession's scripted-steps machinery.
type slowProgressSession struct {
	delay time.Duration
}

func (s *slowProgressSession) Progress() (cast.Progress, error) {
	time.Sleep(s.delay)
	return cast.Progress{Position: 42}, nil
}
func (s *slowProgressSession) SeekToTime(seconds float64) error { return nil }
func (s *slowProgressSession) Pause() error                     { return nil }
func (s *slowProgressSession) Unpause() error                   { return nil }
func (s *slowProgressSession) SetVolume(level float64) error    { return nil }
func (s *slowProgressSession) Volume() float64                  { return 0 }

// A device that stops acknowledging traffic without closing the connection
// must not be allowed to hold the poll loop hostage for however long the OS
// takes to notice -- see castProgressTimeout's doc comment for why the
// vendored library cannot be trusted to bound this on its own.
func TestProgressWithinGivesUpWhenTheDeviceNeverAnswers(t *testing.T) {
	session := &slowProgressSession{delay: 200 * time.Millisecond}

	start := time.Now()
	_, err := progressWithin(session, 20*time.Millisecond)
	elapsed := time.Since(start)

	if err == nil {
		t.Fatal("expected a timeout error")
	}
	if elapsed >= 200*time.Millisecond {
		t.Fatalf("progressWithin waited for the slow call (%s) instead of giving up at its own bound", elapsed)
	}
}

func TestProgressWithinReturnsAFastResult(t *testing.T) {
	session := &fakeSession{steps: []fakeStep{{progress: cast.Progress{Position: 7}}}}

	progress, err := progressWithin(session, time.Second)
	if err != nil {
		t.Fatalf("unexpected error: %v", err)
	}
	if progress.Position != 7 {
		t.Fatalf("got position %v, want 7", progress.Position)
	}
}

func testCastAnime() *Anime {
	return &Anime{
		AnilistId:    424242,
		ProviderId:   "test-provider-id",
		ProviderName: "test-provider",
		Title:        AnimeTitle{English: "Test Show"},
		Ep:           Episode{Number: 5},
	}
}

func testCastConfig(t *testing.T) *Config {
	t.Helper()
	return &Config{
		StoragePath:              t.TempDir(),
		PercentageToMarkComplete: 85,
	}
}

// The edge of the burned subtitles, and whether more have been read than a
// rebuild is worth.
func TestCastSubtitlesBehind(t *testing.T) {
	for _, tc := range []struct {
		name       string
		edge, read float64
		position   float64
		want       bool
	}{
		{"far from the edge", 300, 900, 100, false},
		{"near the edge with plenty more read", 300, 900, 280, true},
		{"near the edge with too little more", 300, 350, 280, false},
		{"everything read", 300, math.Inf(1), 280, true},
		{"already holding everything", math.Inf(1), math.Inf(1), 280, false},
		{"past the edge, read only just past playback", 300, 400, 350, false},
		{"past the edge, read well past playback", 300, 500, 350, true},
	} {
		t.Run(tc.name, func(t *testing.T) {
			source := &castStreamSource{liveSubs: fakeSubtitleSource(tc.read), coveredUntil: tc.edge}
			if got := source.subtitlesBehind(tc.position); got != tc.want {
				t.Errorf("subtitlesBehind(%v) = %v, want %v", tc.position, got, tc.want)
			}
		})
	}
}

// fakeSubtitleSource is a subtitle read that has got this far, from 0.
type fakeSubtitleSource float64

func (f fakeSubtitleSource) Covered() float64                 { return float64(f) }
func (f fakeSubtitleSource) From() float64                    { return 0 }
func (f fakeSubtitleSource) Snapshot(string) (float64, error) { return float64(f), nil }
func (f fakeSubtitleSource) FontsDir() string                 { return "" }
func (f fakeSubtitleSource) Stop()                            {}

// fakeSubtitleRead is a read that began somewhere and has got somewhere.
type fakeSubtitleRead struct {
	from, covered float64
	stopped       bool
}

func (f *fakeSubtitleRead) Covered() float64                 { return f.covered }
func (f *fakeSubtitleRead) From() float64                    { return f.from }
func (f *fakeSubtitleRead) Snapshot(string) (float64, error) { return f.covered, nil }
func (f *fakeSubtitleRead) FontsDir() string                 { return "" }
func (f *fakeSubtitleRead) Stop()                            { f.stopped = true }

// A seek the read cannot serve starts it over at the target: back before it
// began, or so far ahead that catching up would take minutes. One it can
// serve keeps it.
func TestCastSubtitlesAreReadAgainForASeekTheReadCannotServe(t *testing.T) {
	for _, tc := range []struct {
		name   string
		target float64
		again  bool
	}{
		{"inside what was read", 400, false},
		{"just ahead of what was read", 700, false},
		{"back before the read began", 100, true},
		{"far ahead of what was read", 1200, true},
	} {
		t.Run(tc.name, func(t *testing.T) {
			current := &fakeSubtitleRead{from: 300, covered: 600}
			var startedAt float64 = -1
			source := &castStreamSource{liveSubs: current, readSubsFrom: func(from float64) (castSubtitleSource, error) {
				startedAt = from
				return &fakeSubtitleRead{from: from, covered: from}, nil
			}}
			source.rereadSubtitles(tc.target)
			if again := startedAt >= 0; again != tc.again {
				t.Fatalf("read again = %v, want %v", again, tc.again)
			}
			if tc.again && (startedAt != tc.target || !current.stopped || source.liveSubs.From() != tc.target) {
				t.Errorf("read again from %v (stopped old: %v, now from %v), want from %v", startedAt, current.stopped, source.liveSubs.From(), tc.target)
			}
		})
	}
}
