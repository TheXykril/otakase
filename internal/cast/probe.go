package cast

import (
	"context"
	"errors"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"strconv"
	"strings"
	"time"
)

// The device cannot say how long an episode is while it plays: the remux
// writes no EXT-X-ENDLIST until it finishes, so the receiver treats the
// playlist as live and reports a length of -1. The source playlist knows, and
// ffprobe reads it without fetching the episode.

// ProbeTimeout bounds ProbeDuration. A torrent needs peers before its first
// byte, and a slow swarm can take a minute to find them.
var ProbeTimeout = 90 * time.Second

// ErrProbeTimeout is a probe that got nothing from the stream in time.
var ErrProbeTimeout = errors.New("cast: timed out reading the stream")

// ProbeDuration asks ffprobe how many seconds a stream runs.
//
// It is bounded by ProbeTimeout: a torrent with nobody to download from never
// sends a byte, and ffprobe waits for one forever.
func ProbeDuration(ffprobePath, streamURL string, headers map[string]string) (float64, error) {
	ctx, cancel := context.WithTimeout(context.Background(), ProbeTimeout)
	defer cancel()
	out, err := quiet(exec.CommandContext(ctx, ffprobePath, ProbeArgs(streamURL, headers)...)).Output()
	if ctx.Err() != nil {
		return 0, fmt.Errorf("cast: the stream sent nothing to read in %s: %w", ProbeTimeout, ErrProbeTimeout)
	}
	if err != nil {
		return 0, fmt.Errorf("cast: could not probe the stream: %w", err)
	}
	seconds, ok := ParseProbedDuration(string(out))
	if !ok {
		return 0, errors.New("cast: ffprobe found no length for the stream")
	}
	return seconds, nil
}

// ProbeArgs assembles the ffprobe command that reads a stream's length.
func ProbeArgs(streamURL string, headers map[string]string) []string {
	args := []string{"-hide_banner", "-v", "error"}

	// The same allowances the remux needs: providers disguise HLS segments as
	// images, and ffprobe rejects unrecognised extensions exactly as ffmpeg
	// does. Without these a probe fails on the streams most in need of it.
	args = append(args, InputArgs(streamURL)...)

	// Per-input option, so it has to precede -i, the same as in BuildRemuxArgs.
	args = append(args, inputHeaderArgs(headers)...)

	return append(args, "-show_entries", "format=duration", "-of", "csv=p=0", "-i", streamURL)
}

// ParseProbedDuration reads the seconds out of ffprobe's output. ffprobe
// prints "N/A" for a stream whose length it cannot work out, and nothing for
// one it could not open.
func ParseProbedDuration(output string) (float64, bool) {
	for _, line := range strings.Split(output, "\n") {
		line = strings.TrimSpace(line)
		if line == "" || strings.EqualFold(line, "N/A") {
			continue
		}
		seconds, err := strconv.ParseFloat(line, 64)
		if err != nil || seconds <= 0 {
			continue
		}
		return seconds, true
	}
	return 0, false
}

// FFprobePathFor finds the ffprobe that belongs with a given ffmpeg.
//
// The two ship together, so the ffprobe beside the resolved ffmpeg is the one
// that matches it -- which matters for a user running a build from a directory
// that is not on PATH. PATH is the fallback, not the first choice.
func FFprobePathFor(ffmpegPath string) (string, error) {
	if dir := filepath.Dir(ffmpegPath); dir != "" && dir != "." {
		name := "ffprobe"
		if ext := filepath.Ext(ffmpegPath); ext != "" {
			name += ext
		}
		beside := filepath.Join(dir, name)
		if info, err := os.Stat(beside); err == nil && !info.IsDir() {
			return beside, nil
		}
	}
	return exec.LookPath("ffprobe")
}
