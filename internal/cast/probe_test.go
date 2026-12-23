package cast

import (
	"errors"
	"net"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"strings"
	"testing"
	"time"
)

func TestTheProbeAllowsTheDisguisedSegmentsTheRemuxAllows(t *testing.T) {
	args := strings.Join(ProbeArgs("https://example.test/master.m3u8", nil), " ")
	// Providers serve HLS segments named .jpg. ffprobe refuses unrecognised
	// extensions exactly as ffmpeg does, so a probe without these fails on the
	// streams that need a probe most.
	for _, want := range []string{strings.Join(HLSInputArgs(), " ")} {
		if !strings.Contains(args, want) {
			t.Fatalf("probe args %q are missing %q", args, want)
		}
	}
}

func TestTheProbeSendsTheReferrerBeforeTheInput(t *testing.T) {
	args := ProbeArgs("https://example.test/master.m3u8", map[string]string{"Referer": "https://player.test/"})

	headers, input := -1, -1
	for i, arg := range args {
		switch arg {
		case "-headers":
			headers = i
		case "-i":
			input = i
		}
	}
	if headers < 0 {
		t.Fatalf("no -headers in %v", args)
	}
	// -headers is a per-input option: after -i it applies to nothing, and the
	// CDNs that require a referrer answer 403 without it.
	if headers > input {
		t.Fatalf("-headers at %d comes after -i at %d: %v", headers, input, args)
	}
	if got := args[headers+1]; !strings.Contains(got, "Referer: https://player.test/") {
		t.Fatalf("referrer header is %q", got)
	}
}

func TestAStreamWithNoReferrerSendsNoHeaders(t *testing.T) {
	for _, arg := range ProbeArgs("https://example.test/master.m3u8", map[string]string{"Referer": "   "}) {
		if arg == "-headers" {
			t.Fatal("a blank referrer still produced a -headers option")
		}
	}
}

func TestTheProbeReadsTheLengthOfTheEpisode(t *testing.T) {
	// ffprobe's output for a real episode of 24:40.
	seconds, ok := ParseProbedDuration("1480.020778\n")
	if !ok {
		t.Fatal("a plain duration was not read")
	}
	if seconds != 1480.020778 {
		t.Fatalf("read %v seconds", seconds)
	}
}

func TestAStreamOfUnknownLengthReportsNoLength(t *testing.T) {
	// Both shapes ffprobe produces when it cannot work out a length, and the
	// answer for both is to keep whatever length we already had.
	for _, output := range []string{"N/A\n", "", "\n\n", "0.000000\n"} {
		if seconds, ok := ParseProbedDuration(output); ok {
			t.Fatalf("output %q was read as %v seconds", output, seconds)
		}
	}
}

func TestTheProbeUsesTheFFprobeBesideTheResolvedFFmpeg(t *testing.T) {
	if runtime.GOOS == "windows" {
		t.Skip("the executable bit and bare names differ on windows")
	}
	dir := t.TempDir()
	ffmpeg := filepath.Join(dir, "ffmpeg")
	beside := filepath.Join(dir, "ffprobe")
	for _, path := range []string{ffmpeg, beside} {
		if err := os.WriteFile(path, []byte("#!/bin/sh\n"), 0o755); err != nil {
			t.Fatal(err)
		}
	}

	got, err := FFprobePathFor(ffmpeg)
	if err != nil {
		t.Fatal(err)
	}
	// A user running a self-contained ffmpeg build has one on PATH too, and the
	// pair has to stay together: PATH would silently pick the other install.
	if got != beside {
		t.Fatalf("resolved %q, want the ffprobe beside ffmpeg at %q", got, beside)
	}
}

func TestAnFFmpegWithNoFFprobeBesideItFallsBackToPath(t *testing.T) {
	dir := t.TempDir()
	ffmpeg := filepath.Join(dir, "ffmpeg")
	if err := os.WriteFile(ffmpeg, []byte("#!/bin/sh\n"), 0o755); err != nil {
		t.Fatal(err)
	}

	got, err := FFprobePathFor(ffmpeg)
	if err != nil {
		// No ffprobe on this machine at all is a legitimate outcome, and the
		// caller treats it the same as a probe that reported nothing.
		return
	}
	if filepath.Dir(got) == dir {
		t.Fatalf("resolved %q from a directory holding no ffprobe", got)
	}
}

// A stream that never sends a byte -- a torrent nobody seeds -- ends the
// probe at its bound instead of holding the cast forever.
func TestProbeDurationGivesUpOnASilentStream(t *testing.T) {
	ffprobe, err := exec.LookPath("ffprobe")
	if err != nil {
		t.Skip("no ffprobe")
	}
	listener, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	defer listener.Close()
	go func() {
		for {
			conn, err := listener.Accept()
			if err != nil {
				return
			}
			defer conn.Close() // accepted, never answered
		}
	}()

	previous := ProbeTimeout
	ProbeTimeout = 300 * time.Millisecond
	defer func() { ProbeTimeout = previous }()

	start := time.Now()
	_, err = ProbeDuration(ffprobe, "http://"+listener.Addr().String()+"/abc", nil)
	if !errors.Is(err, ErrProbeTimeout) {
		t.Fatalf("got %v, want ErrProbeTimeout", err)
	}
	if elapsed := time.Since(start); elapsed > 5*time.Second {
		t.Errorf("the probe took %s to give up", elapsed)
	}
}
