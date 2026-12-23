package internal

import (
	"errors"
	"fmt"
	"math"
	"strings"
	"time"

	"github.com/thexykril/otakase/internal/cast"
)

// castPollInterval is how often the device is asked where it is. A second is
// enough to catch a skip window and to notice the episode ending, without
// making a conversation out of it.
//
// A var, not a const: see castStartupGrace below for why.
var castPollInterval = time.Second

// castSubtitleLead is how much of the episode's subtitles a cast waits to
// have read before it starts: enough that the first rebuild comes a while in,
// by when a healthy download has read far more.
const castSubtitleLead = 60.0

// castSubtitleStartWait bounds that wait. A slow swarm should cost the viewer
// subtitles for a while, not the start of the episode.
var castSubtitleStartWait = 30 * time.Second

// castSubtitlePoll is how often the wait checks the reader.
var castSubtitlePoll = 250 * time.Millisecond

// castStopTimeout bounds the one teardown step that talks to the device. The
// interrupt path gives every cleanup exitCleanupBudget between them, so a
// device that has stopped answering must not be allowed to spend all of it.
//
// It was one second, which a TV answering a DLNA Stop routinely needs more
// than: the stop was abandoned unanswered, the process exited, and the TV
// carried on playing -- or, paused, never stopped at all.
const castStopTimeout = 3 * time.Second

// castProgressTimeout bounds a single status check against the device.
//
// The vendored library sets no read or write deadline on its connection: a
// device that stops acknowledging traffic without closing the connection --
// wifi power-save is a common trigger, and this project has seen it cluster
// near the end of an episode -- leaves the write itself blocked on the OS's
// own TCP retransmission timeout, tens of seconds, well past the library's
// own 5s response-wait (which never starts, because the write that would
// lead to it is what is stuck). Without this bound, a dead connection reads
// as a frozen panel for half a minute before "lost contact" ever appears.
const castProgressTimeout = 10 * time.Second

// progressWithin calls session.Progress with an external bound, for the
// reason castProgressTimeout documents. The goroutine below is not
// cancellable -- the vendored call underneath takes no context -- so a
// progress call that is still stuck when within elapses keeps running and
// writes to done on its own time; done is buffered so that write never
// blocks, and nothing here reads it again once this function has returned.
func progressWithin(session castSession, within time.Duration) (cast.Progress, error) {
	type result struct {
		progress cast.Progress
		err      error
	}
	done := make(chan result, 1)
	go func() {
		p, err := session.Progress()
		done <- result{p, err}
	}()
	select {
	case r := <-done:
		return r.progress, r.err
	case <-time.After(within):
		return cast.Progress{}, fmt.Errorf("cast: device did not respond to a status check within %s", within)
	}
}

// castStartTimeout is how long to wait for ffmpeg to write the first segment
// before giving up on the stream.
// 90s rather than 30s. Burning subtitles re-encodes the video, so the first
// segment can take considerably longer to appear than a stream copy does.
const castStartTimeout = 90 * time.Second

// castStartupGrace is how long an idle status is tolerated before the device
// has reported anything but idle. Load is fire-and-forget: a device that
// cannot reach this machine (AP/client isolation, a guest VLAN) never starts,
// and its status looks identical to an episode that just finished. Without a
// grace period the first poll would report a full episode watched in a
// second.
//
// A var, not a const: the final-review test seam needs to shrink this (along
// with castPollInterval and castStallTimeout) to keep watchCast's table tests
// fast. Production code never assigns to it.
// 90s rather than 30s: a TV waking from standby, joining Wi-Fi and buffering a
// first segment regularly needs more than half a minute, and the cost of
// waiting too long is a pause before an error, while the cost of giving up too
// soon is a cast that failed for no reason the viewer can see.
var castStartupGrace = 90 * time.Second

// castStallTimeout is how long a position may sit unchanged, once the device
// has started, before watchCast gives up on it. The vendored library never
// clears a.application when the receiver reports no applications at all, so
// a session left with nothing playing (the viewer stopped the cast, or cast
// something else to the same device) can otherwise be polled forever holding
// ffmpeg, the scratch directory and the HTTP server open. A var for the same
// reason as castPollInterval and castStartupGrace.
var castStallTimeout = 2 * time.Minute

// castEndStallTimeout is how long a position may sit unchanged at the very end
// of a fully delivered episode before watchCast calls it finished. Some
// receivers never report IDLE after the last segment of an HLS stream that was
// loaded as live (no EXT-X-ENDLIST yet): they sit on the final frame reporting
// PLAYING, and without this the viewer watched a frozen panel for the whole of
// castStallTimeout and was then told the cast had failed.
var castEndStallTimeout = 5 * time.Second

// castFetchHintDelay is how long the device may go without asking this machine
// for anything before the panel says a firewall may be blocking it. Short of
// castStartupGrace on purpose: that bound has to allow for a TV waking from
// standby, but a device that has fetched nothing after this long is usually not
// going to, and the viewer can act on the hint while the cast is still waiting.
// A var for the same reason as castPollInterval.
var castFetchHintDelay = 20 * time.Second

// castEndSlack is how close to the end a frozen position must be to count as
// the end rather than a stall: the receiver's last reported position lands a
// fraction of a second either side of the measured duration.
const castEndSlack = 3.0

// castSkipBackOffStep and castSkipBackOffTries shape the retry of a skip whose
// rebuild failed near the end: each try starts the stream this much earlier.
// Small steps replay as little of the ending as possible, and five of them
// reach back past any final segment a provider has served here so far (the
// longest seen is about 10s). A failed try costs about two seconds.
const (
	castSkipBackOffStep  = 2.0
	castSkipBackOffTries = 5
)

// castSkipBackOff retries a failed skip progressively earlier, never at or
// before where playback already is, reporting whether one of them worked.
func castSkipBackOff(session castSession, target, position float64) bool {
	for try := 1; try <= castSkipBackOffTries; try++ {
		earlier := target - castSkipBackOffStep*float64(try)
		if earlier <= position {
			return false
		}
		err := session.SeekToTime(earlier)
		Log(fmt.Sprintf("cast: retrying the skip at %.1f: err=%v", earlier, err))
		if err == nil {
			return true
		}
	}
	return false
}

// castEndLead is how far before the end the episode is called finished. At
// least one poll interval, so the last answer before the receiver goes quiet is
// always inside it.
const castEndLead = 1.0

// castSkipNothingLeft is how close to the end a skip must land for there to be
// nothing after it worth rebuilding a stream for.
const castSkipNothingLeft = 1.0

func init() {
	// This package must not import internal, so package cast's stderr logger
	// (M3: log ffmpeg's stderr on any exit, not only on failure) is wired to
	// the real one here rather than at its own definition.
	cast.Log = func(msg string) { Log(msg) }
}

// Narrow views of the cast session, server and remux, so watchCast -- which is
// where this feature's failure handling lives -- can be tested without a
// device or an ffmpeg. The concrete types (any cast.Player, *cast.Server,
// *cast.Remux) satisfy these as they are; CastEpisode passes them unchanged.
type castSession interface {
	Progress() (cast.Progress, error)
	SeekToTime(seconds float64) error
	Pause() error
	Unpause() error
	SetVolume(level float64) error
	Volume() float64
}

type castServer interface {
	Err() error
	// Fetched reports whether the device ever asked for anything. A cast that
	// fails with this false did not fail at the receiver: nothing reached this
	// machine, which is what a host firewall looks like from here.
	Fetched() bool
	URL(name string) string
}

type castRemux interface {
	Err() error
	Done() <-chan struct{}
}

// castSpansFor turns resolved skip times into spans to seek past, honouring
// the settings that decide whether each is wanted at all.
//
// A zero span is one otakase never resolved, not one that starts at the
// beginning: offering it would seek the device back to the start of the
// episode on the first poll.
func castSpansFor(times SkipTimes, config *Config) []cast.Span {
	spans := []cast.Span{}
	if config == nil {
		return spans
	}
	if config.SkipOp && times.Op.End > times.Op.Start {
		spans = append(spans, cast.Span{Start: float64(times.Op.Start), End: float64(times.Op.End)})
	}
	if config.SkipEd && times.Ed.End > times.Ed.Start {
		spans = append(spans, cast.Span{Start: float64(times.Ed.Start), End: float64(times.Ed.End)})
	}
	if config.SkipRecap && times.Recap.End > times.Recap.Start {
		spans = append(spans, cast.Span{Start: float64(times.Recap.Start), End: float64(times.Recap.End)})
	}
	return spans
}

// shouldPushRemoteProgress reports whether a remote tracker can be written.
//
// A nil check is not enough. main stores a zero-value User globally before any
// sign-in happens, and the spawned cast process returns into RunCastSession
// before EnsureConfiguredTrackersReady would have filled it in -- so
// GetGlobalUser there is non-nil with an empty Token, and an unauthenticated
// mutation goes out, fails, and is only logged while the viewer is told the
// episode was marked.
func shouldPushRemoteProgress(config *Config, user *User) bool {
	return UsesRemoteTracking(config) && user != nil && strings.TrimSpace(user.Token) != ""
}

// ApplyCastSubStyle makes a cast ask for the burned-in subtitle variant.
//
// The Default Media Receiver renders WebVTT only, and no provider here
// supplies WebVTT, so a soft-subbed cast plays with no subtitles at all. In
// memory only: providers read the live preference through
// providerhost.CurrentSubStyle, which reads this field, so nothing needs to be
// written to disk -- and rewriting the viewer's stored preference because they
// cast once would change every later local playback.
//
// explicitlyAskedSoft says the viewer passed -softsub on this same run, which
// is the one case worth answering out loud rather than silently overriding.
func ApplyCastSubStyle(config *Config, explicitlyAskedSoft bool) {
	if config == nil {
		return
	}
	if explicitlyAskedSoft {
		Out("Note: casting cannot show soft subtitles, so the hardsubbed stream is used instead.")
	}
	config.SubStyle = "hard"
}

// ErrCastStopped reports that the viewer ended the cast themselves.
//
// It is not a failure and it is not a finished episode: nothing is wrong, and
// nothing should advance. Without it both look like the nil a finished episode
// returns, and pressing q would start the next episode.
var ErrCastStopped = errors.New("cast: stopped by the viewer")

// chooseCastDevice finds the device to play on, asking only when the answer is
// not already obvious.
//
// castSessionDevice remembers which device the viewer picked this run, so a
// later episode in the same process -- the normal case, since runCastLoop
// calls this again for every episode -- does not re-prompt when nothing in
// the config says which device to use. Session-only: never written to
// config, gone the moment the process exits.
var castSessionDevice string

// castAwaitSubtitles holds the cast until enough of the file's own subtitles
// have been read to start with: castSubtitleLead past from, within
// castSubtitleStartWait -- or, with waitAll (CastWaitForSubtitles), every one
// of them, however long the download takes. It reports false when the reader
// failed, and the cast should go on without it.
func castAwaitSubtitles(reader *cast.SubtitleReader, from float64, waitAll bool, duration float64, status func(string)) bool {
	deadline := time.Now().Add(castSubtitleStartWait)
	shown := ""
	for {
		covered := reader.Covered()
		select {
		case <-reader.Done():
			if err := reader.Err(); err != nil {
				Log(fmt.Sprintf("cast: %v", err))
				return false
			}
			return true
		default:
		}
		if !waitAll && (covered >= from+castSubtitleLead || !time.Now().Before(deadline)) {
			Log(fmt.Sprintf("cast: starting with subtitles read up to %.0fs", covered))
			return true
		}

		// Coarse on purpose: without a panel every new message is a line of
		// its own, or a notification.
		message := "Reading the subtitles…"
		if waitAll {
			message = fmt.Sprintf("Waiting for the download, for the subtitles… %s read", castClock(math.Floor(covered/60)*60))
			if duration > 0 {
				message = fmt.Sprintf("Waiting for the download, for the subtitles… %d%%", int(math.Min(covered/duration, 1)*20)*5)
			}
		}
		if message != shown {
			status(message)
			shown = message
		}
		select {
		case <-reader.Done():
		case <-time.After(castSubtitlePoll):
		}
	}
}
