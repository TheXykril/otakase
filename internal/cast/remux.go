package cast

import (
	"fmt"
	"os"
	"os/exec"
	"strconv"
	"strings"
	"sync"
)

// PlaylistName is the playlist ffmpeg writes and the device is pointed at.
const PlaylistName = "playlist.m3u8"

// Log receives ffmpeg's stderr once it exits, whenever there is any -- even on
// a clean exit, since ffmpeg can leave the stream broken while still reporting
// success ("AAC bitstream not in ADTS format and extradata missing", 260 lines
// of it, exit status 0). It discards until the app core sets it.
var Log = func(string) {}

// segmentNames is the pattern ffmpeg names the pieces of the stream with.
const segmentNames = "seg%05d.ts"

// BuildRemuxArgs copies the stream from its start, encoding nothing.
//
// Only from its start: a cast episode is moved by rebuilding the stream at the
// target, and copying cannot start both tracks there in sync. A copied track
// can only start on a whole packet -- video on a keyframe -- and a host that
// serves audio and video as separate HLS playlists cuts each on its own
// boundaries. Measured on anizone, a copy restarted at 476.8s began its audio
// at 471.2s and its video at 475.0s: timestamps still consistent, but a
// receiver that plays each track from its first sample runs the sound 3.8s
// behind the picture. Every restart goes through BuildBurnArgs, which trims
// both tracks at the target.
func BuildRemuxArgs(streamURL string, headers map[string]string) []string {
	args := []string{"-hide_banner", "-loglevel", "error", "-stats_period", "1"}

	// Providers routinely disguise HLS segments as images (…/seg-1-f1-v1-a1.jpg)
	// to slip past filters. ffmpeg's HLS demuxer rejects any segment extension
	// it does not recognise, so without this a perfectly good stream fails with
	// "not in allowed_segment_extensions".
	args = append(args, InputArgs(streamURL)...)

	// -headers is a per-input option: it applies only to the next -i.
	args = append(args, inputHeaderArgs(headers)...)
	args = append(args, "-i", streamURL)

	// No -bsf:a aac_adtstoasc here: that filter strips ADTS
	// headers for an MP4 container, and these segments are MPEG-TS, which needs
	// AAC *in* ADTS. With it, ffmpeg logs "AAC bitstream not in ADTS format and
	// extradata missing" for every frame, still exits 0, and the device plays
	// undecodable audio while otakase reports a healthy cast.
	args = append(args, "-c", "copy")

	// Rewrite the declared H.264 level, without touching a single frame.
	// Encoders routinely over-declare: a 1080p24 stream that fits inside
	// Level 4.0 arrives claiming Level 5.0, and a Chromecast refuses anything
	// above the 4.1 its decoder is specified for -- it fetches one segment and
	// drops the media session. This edits the level field in the SPS only, so
	// it is still -c copy and still costs no CPU.
	args = append(args, "-bsf:v", "h264_metadata=level=4.1")

	// An event playlist appends and never drops a segment, so the device can
	// seek back through everything written so far. VOD would need the whole
	// duration known before the first segment; live would offer no seek bar.
	args = append(args,
		"-f", "hls",
		"-hls_time", "4",
		"-hls_playlist_type", "event",
		"-hls_flags", "independent_segments",
		"-hls_segment_filename", segmentNames,
	)

	args = append(args, "-nostdin", "-y", PlaylistName)
	return args
}

// Remux is a running ffmpeg writing the stream into a directory.
type Remux struct {
	cmd    *exec.Cmd
	mu     sync.Mutex
	err    error
	done   chan struct{}
	stderr strings.Builder
}

// StartFFmpeg runs a prepared ffmpeg command in outDir and watches it the same
// way, whether it is copying the stream or burning subtitles into it.
//
// The command names its files without a directory. ffmpeg gives : ' % and \ a
// meaning of their own inside filters and file patterns, and the path to a
// temporary folder can hold any of them: C:\Users\O'Brien.
func StartFFmpeg(ffmpegPath string, args []string, outDir string) (*Remux, error) {
	if err := os.MkdirAll(outDir, 0o755); err != nil {
		return nil, fmt.Errorf("cast: could not create the stream directory: %w", err)
	}

	remux := &Remux{done: make(chan struct{})}
	remux.cmd = quiet(exec.Command(ffmpegPath, args...))
	remux.cmd.Dir = outDir
	remux.cmd.Stderr = &remux.stderr

	if err := remux.cmd.Start(); err != nil {
		return nil, fmt.Errorf("cast: could not start ffmpeg: %w", err)
	}

	go func() {
		defer close(remux.done)
		err := remux.cmd.Wait()
		stderr := strings.TrimSpace(remux.stderr.String())
		// Logged on a clean exit too: see Log.
		if stderr != "" {
			Log(fmt.Sprintf("cast: ffmpeg stderr: %s", stderr))
		}
		remux.mu.Lock()
		defer remux.mu.Unlock()
		// A killed process is how Stop ends this, not a failure worth reporting.
		if err != nil && remux.cmd.ProcessState != nil && !remux.cmd.ProcessState.Exited() {
			return
		}
		if err != nil {
			remux.err = fmt.Errorf("cast: ffmpeg failed: %s", stderr)
		}
	}()

	return remux, nil
}

// Stop ends the remux. It is safe to call more than once.
func (r *Remux) Stop() {
	if r.cmd.Process != nil {
		_ = r.cmd.Process.Kill()
	}
	<-r.done
}

// Err reports why the remux ended, or nil while it is still running or if it
// finished the stream.
func (r *Remux) Err() error {
	r.mu.Lock()
	defer r.mu.Unlock()
	return r.err
}

// Done is closed when ffmpeg has exited, whatever the reason. A caller
// waiting for the stream to start uses it to give up the moment there is
// nothing left to wait for.
func (r *Remux) Done() <-chan struct{} {
	return r.done
}

// seekArgs is the input-side seek.
//
// Before -i and not after it: after -i ffmpeg decodes the whole episode up to
// the target before writing anything, which on a twenty-four minute episode is
// a wait the viewer reads as a broken seek.
func seekArgs(startAt float64) []string {
	if startAt <= 0 {
		return nil
	}
	return []string{"-ss", strconv.FormatFloat(startAt, 'f', 3, 64)}
}
