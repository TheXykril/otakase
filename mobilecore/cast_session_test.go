package mobilecore

import (
	"context"
	"errors"
	"io"
	"net/http"
	"net/http/httptest"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/thexykril/otakase/internal/cast"
)

// fakeDevice records what it is told and reports a position.
type fakeDevice struct {
	mu       sync.Mutex
	played   []cast.Media
	seeks    []float64
	position float64
	idle     bool
	down     bool
	paused   bool
	stops    int
}

func (f *fakeDevice) PlayMedia(m cast.Media) error {
	f.mu.Lock()
	defer f.mu.Unlock()
	f.played = append(f.played, m)
	return nil
}
func (f *fakeDevice) Progress() (cast.Progress, error) {
	f.mu.Lock()
	defer f.mu.Unlock()
	if f.down {
		return cast.Progress{}, errors.New("no answer")
	}
	return cast.Progress{Position: f.position, Idle: f.idle, Paused: f.paused}, nil
}
func (f *fakeDevice) SeekToTime(s float64) error {
	f.mu.Lock()
	defer f.mu.Unlock()
	f.seeks = append(f.seeks, s)
	return nil
}
func (f *fakeDevice) Pause() error            { return f.setPaused(true) }
func (f *fakeDevice) Unpause() error          { return f.setPaused(false) }
func (f *fakeDevice) SetVolume(float64) error { return nil }
func (f *fakeDevice) Volume() float64         { return 0.5 }
func (f *fakeDevice) setPaused(paused bool) error {
	f.mu.Lock()
	defer f.mu.Unlock()
	f.paused = paused
	return nil
}
func (f *fakeDevice) Stop() error {
	f.mu.Lock()
	defer f.mu.Unlock()
	f.stops++
	return nil
}
func (f *fakeDevice) set(change func()) {
	f.mu.Lock()
	defer f.mu.Unlock()
	change()
}
func (f *fakeDevice) last() (cast.Media, int) {
	f.mu.Lock()
	defer f.mu.Unlock()
	if len(f.played) == 0 {
		return cast.Media{}, 0
	}
	return f.played[len(f.played)-1], len(f.played)
}

func fakeSession(t *testing.T, c *Core, kind cast.Kind, device *fakeDevice) *castSession {
	t.Helper()
	ctx, cancel := context.WithCancel(context.Background())
	s := &castSession{core: c, device: cast.Device{Name: "Test TV", UUID: "t", Kind: kind}, ctx: ctx, cancel: cancel, volume: -1, player: device}
	c.caster.session = s
	t.Cleanup(c.caster.closeCast)
	return s
}

func waitFor(t *testing.T, what string, ok func() bool) {
	t.Helper()
	deadline := time.Now().Add(60 * time.Second)
	for !ok() {
		if time.Now().After(deadline) {
			t.Fatal("timed out waiting for " + what)
		}
		time.Sleep(20 * time.Millisecond)
	}
}

func status(t *testing.T, c *Core) map[string]any {
	return run(t, c, `{"version":1,"operation":"cast_status"}`)["data"].(map[string]any)
}

func startOn(t *testing.T, c *Core, s *castSession, body string) {
	t.Helper()
	id := castDeviceID(s.device)
	c.caster.devices = map[string]cast.Device{id: s.device}
	if out := run(t, c, `{"version":1,"operation":"cast_start","cast":{"device":"`+id+`",`+body+`}}`); errorCode(out) != "" {
		t.Fatalf("start: %v", out)
	}
}

func TestCastDLNAJoinsPlaylistAndResumes(t *testing.T) {
	if cast.LocalSubnet() == "" {
		t.Skip("no LAN address in this environment")
	}
	t.Setenv("PATH", "")
	upstream := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		switch r.URL.Path {
		case "/index.m3u8":
			io.WriteString(w, "#EXTM3U\n#EXTINF:10,\na.ts\n#EXTINF:10,\nb.ts\n#EXT-X-ENDLIST\n")
		default:
			w.Write(make([]byte, 188))
		}
	}))
	defer upstream.Close()
	c := NewCore()
	defer c.Close()
	device := &fakeDevice{}
	s := fakeSession(t, c, cast.KindDLNA, device)
	startOn(t, c, s, `"url":"`+upstream.URL+`/index.m3u8","hls":true,"start":12,"title":"Ep 3"`)
	waitFor(t, "the device to be told", func() bool { _, n := device.last(); return n == 1 })
	media, _ := device.last()
	if !strings.Contains(media.URL, "/stream.ts?from=10.000") || media.ContentType != "video/mp2t" || media.Title != "Ep 3" {
		t.Fatalf("played %+v", media)
	}
	device.mu.Lock()
	device.position = 3
	device.mu.Unlock()
	waitFor(t, "duration and position", func() bool {
		st := status(t, c)
		return st["position"] == 13.0 && st["duration"] == 20.0 && st["state"] == "playing"
	})
	if note, ok := status(t, c)["note"]; ok {
		t.Fatalf("unexpected note %v", note)
	}
	resp, err := http.Get(media.URL)
	if err != nil {
		t.Fatal(err)
	}
	body, _ := io.ReadAll(resp.Body)
	resp.Body.Close()
	if len(body) != 188 {
		t.Fatalf("joined stream from 10s is %d bytes", len(body))
	}
	// A seek rebuilds the joined stream from the target.
	run(t, c, `{"version":1,"operation":"cast_control","cast":{"action":"seek","value":1}}`)
	waitFor(t, "the rebuilt stream", func() bool { _, n := device.last(); return n == 2 })
	if media, _ := device.last(); strings.Contains(media.URL, "from=") {
		t.Fatalf("seek to 1s played %s", media.URL)
	}
}

func TestCastKodiSeeksAfterStart(t *testing.T) {
	if cast.LocalSubnet() == "" {
		t.Skip("no LAN address in this environment")
	}
	c := NewCore()
	defer c.Close()
	device := &fakeDevice{}
	s := fakeSession(t, c, cast.KindKodi, device)
	startOn(t, c, s, `"url":"https://cdn.example/ep.mp4","start":300`)
	waitFor(t, "the device to be told", func() bool { _, n := device.last(); return n == 1 })
	if media, _ := device.last(); !strings.HasSuffix(media.URL, "/video.mp4") || media.Start != 0 {
		t.Fatalf("played %+v", media)
	}
	device.mu.Lock()
	device.position = 1
	device.mu.Unlock()
	waitFor(t, "the resume seek", func() bool {
		status(t, c)
		device.mu.Lock()
		defer device.mu.Unlock()
		return len(device.seeks) == 1 && device.seeks[0] == 300
	})
	device.mu.Lock()
	device.idle = true
	device.mu.Unlock()
	waitFor(t, "the end", func() bool { return status(t, c)["state"] == "ended" })
}

func TestCastSeekWhilePausedPlaysOn(t *testing.T) {
	if cast.LocalSubnet() == "" {
		t.Skip("no LAN address in this environment")
	}
	c := NewCore()
	defer c.Close()
	device := &fakeDevice{position: 10}
	s := fakeSession(t, c, cast.KindKodi, device)
	startOn(t, c, s, `"url":"https://cdn.example/ep.mp4"`)
	waitFor(t, "it to play", func() bool { return status(t, c)["state"] == "playing" })
	run(t, c, `{"version":1,"operation":"cast_control","cast":{"action":"pause"}}`)
	if got := status(t, c); got["state"] != "paused" || !device.paused {
		t.Fatalf("after the pause: %v", got)
	}
	run(t, c, `{"version":1,"operation":"cast_control","cast":{"action":"seek","value":60}}`)
	waitFor(t, "it to play on", func() bool { return status(t, c)["state"] == "playing" })
	device.mu.Lock()
	defer device.mu.Unlock()
	if device.paused || len(device.seeks) != 1 || device.seeks[0] != 60 {
		t.Fatalf("the device is paused: %v, seeks %v", device.paused, device.seeks)
	}
}

// A stream with every dub in it, cast in the one picked: with ffmpeg and
// without, nothing but that dub's sound is asked for.
func TestCastPlaysTheAudioPicked(t *testing.T) {
	ffmpeg, err := exec.LookPath("ffmpeg")
	if err != nil {
		t.Skip("ffmpeg is not installed")
	}
	if cast.LocalSubnet() == "" {
		t.Skip("no LAN address in this environment")
	}
	src := t.TempDir()
	for name, input := range map[string][]string{
		"v":  {"-f", "lavfi", "-i", "testsrc=size=320x240:rate=25:duration=8", "-c:v", "libx264", "-preset", "ultrafast"},
		"ja": {"-f", "lavfi", "-i", "sine=duration=8", "-c:a", "aac"},
		"en": {"-f", "lavfi", "-i", "sine=duration=8", "-c:a", "aac"},
	} {
		args := append([]string{"-hide_banner", "-loglevel", "error"}, input...)
		args = append(args, "-f", "hls", "-hls_playlist_type", "vod", "-hls_segment_filename", filepath.Join(src, name+"%d.ts"), filepath.Join(src, name+".m3u8"))
		if out, err := exec.Command(ffmpeg, args...).CombinedOutput(); err != nil {
			t.Skipf("ffmpeg cannot make a test stream: %v %s", err, out)
		}
	}
	os.WriteFile(filepath.Join(src, "subs.srt"), []byte("1\n00:00:00,500 --> 00:00:10,000\nHello\n"), 0o600)
	os.WriteFile(filepath.Join(src, "master.m3u8"), []byte(`#EXTM3U
#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="a",NAME="Japanese",LANGUAGE="ja",DEFAULT=YES,URI="ja.m3u8"
#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="a",NAME="English",LANGUAGE="en",URI="en.m3u8"
#EXT-X-STREAM-INF:BANDWIDTH=100000,AUDIO="a"
v.m3u8
`), 0o600)

	for _, subtitle := range []string{"", "/subs.srt"} {
		var mu sync.Mutex
		asked := map[string]bool{}
		files := http.FileServer(http.Dir(src))
		upstream := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			mu.Lock()
			asked[r.URL.Path] = r.Header.Get("Origin") == "https://player.test"
			mu.Unlock()
			files.ServeHTTP(w, r)
		}))
		c := NewCore()
		device := &fakeDevice{}
		s := fakeSession(t, c, cast.KindChromecast, device)
		body := `"url":"` + upstream.URL + `/master.m3u8","hls":true,"duration":8,"audio":"en","headers":{"Origin":"https://player.test"}`
		if subtitle != "" {
			body += `,"subtitle":"` + upstream.URL + subtitle + `"`
		}
		startOn(t, c, s, body)
		waitFor(t, "the device to be told", func() bool {
			if st := status(t, c); st["state"] == "error" {
				t.Fatalf("cast failed: %v", st)
			}
			_, n := device.last()
			return n == 1
		})
		media, _ := device.last()
		out, err := exec.Command(ffmpeg, "-hide_banner", "-allowed_extensions", "ALL", "-i", media.URL, "-f", "null", "-").CombinedOutput()
		if err != nil || !strings.Contains(string(out), "Audio: aac") {
			t.Errorf("the cast stream does not play with sound: %v\n%s", err, out)
		}
		mu.Lock()
		if !asked["/en0.ts"] || asked["/ja.m3u8"] {
			t.Errorf("with subtitles %q the source was asked for %v", subtitle, asked)
		}
		mu.Unlock()
		c.Close()
		upstream.Close()
	}
}

func TestCastBurnsSubtitlesWithFFmpeg(t *testing.T) {
	ffmpeg, err := exec.LookPath("ffmpeg")
	if err != nil {
		t.Skip("ffmpeg is not installed")
	}
	if cast.LocalSubnet() == "" {
		t.Skip("no LAN address in this environment")
	}
	src := t.TempDir()
	gen := exec.Command(ffmpeg, "-hide_banner", "-loglevel", "error", "-f", "lavfi", "-i", "testsrc=size=320x240:rate=25:duration=12", "-f", "lavfi", "-i", "sine=duration=12",
		"-c:v", "libx264", "-preset", "ultrafast", "-c:a", "aac", "-f", "hls", "-hls_time", "4", "-hls_playlist_type", "vod", filepath.Join(src, "index.m3u8"))
	if out, err := gen.CombinedOutput(); err != nil {
		t.Skipf("ffmpeg cannot make a test stream: %v %s", err, out)
	}
	os.WriteFile(filepath.Join(src, "subs.srt"), []byte("1\n00:00:00,500 --> 00:00:10,000\nHello\n"), 0o600)
	upstream := httptest.NewServer(http.FileServer(http.Dir(src)))
	defer upstream.Close()

	c := NewCore()
	defer c.Close()
	device := &fakeDevice{}
	s := fakeSession(t, c, cast.KindChromecast, device)
	startOn(t, c, s, `"url":"`+upstream.URL+`/index.m3u8","hls":true,"subtitle":"`+upstream.URL+`/subs.srt"`)
	waitFor(t, "the device to be told", func() bool {
		if st := status(t, c); st["state"] == "error" {
			t.Fatalf("cast failed: %v", st)
		}
		_, n := device.last()
		return n == 1
	})
	media, _ := device.last()
	if !strings.HasSuffix(media.URL, "/1/"+cast.PlaylistName) || media.ContentType != cast.HLSContentType {
		t.Fatalf("played %+v", media)
	}
	resp, err := http.Get(media.URL)
	if err != nil {
		t.Fatal(err)
	}
	body, _ := io.ReadAll(resp.Body)
	resp.Body.Close()
	if !strings.Contains(string(body), "seg00000.ts") {
		t.Fatalf("playlist %s", body)
	}
	waitFor(t, "the length", func() bool { return status(t, c)["duration"].(float64) > 11 })
	// A seek rebuilds the stream from the target, and the position counts
	// from there.
	run(t, c, `{"version":1,"operation":"cast_control","cast":{"action":"seek","value":6}}`)
	waitFor(t, "the rebuilt stream", func() bool { _, n := device.last(); return n == 2 })
	if media, _ := device.last(); !strings.HasSuffix(media.URL, "/2/"+cast.PlaylistName) {
		t.Fatalf("seek played %s", media.URL)
	}
	device.mu.Lock()
	device.position = 2
	device.mu.Unlock()
	waitFor(t, "the offset position", func() bool { return status(t, c)["position"] == 8.0 })
}

func TestCastDeviceSilentForAWhilePlaysOn(t *testing.T) {
	c := NewCore()
	defer c.Close()
	device := &fakeDevice{position: 10}
	s := fakeSession(t, c, cast.KindDLNA, device)
	s.mu.Lock()
	s.state, s.seen, s.lastOK = "playing", true, time.Now().Add(-time.Minute)
	s.mu.Unlock()
	device.mu.Lock()
	device.down = true
	device.mu.Unlock()
	if got := status(t, c); got["state"] != "error" || got["error"] == nil {
		t.Fatalf("silent device: %v", got)
	}
	device.mu.Lock()
	device.down, device.position = false, 12
	device.mu.Unlock()
	got := status(t, c)
	if got["state"] != "playing" || got["error"] != nil || got["position"] != 12.0 {
		t.Fatalf("device back: %v", got)
	}
}

// restAfter lowers the waits around a pause for one test, and hands the device
// back to a cast that connects to it again.
func restAfter(t *testing.T, device *fakeDevice, rest time.Duration) {
	t.Helper()
	oldRest, oldSettles, oldConnect := castRestAfter, castPauseSettles, castConnect
	castRestAfter, castPauseSettles = rest, 0
	castConnect = func(cast.Device) (cast.Player, error) { return device, nil }
	t.Cleanup(func() { castRestAfter, castPauseSettles, castConnect = oldRest, oldSettles, oldConnect })
}

// A paused picture is taken off the TV after a while, and playing on or
// skipping puts the episode back where it was asked to be.
func TestCastPausedPictureLeavesTheTV(t *testing.T) {
	if cast.LocalSubnet() == "" {
		t.Skip("no LAN address in this environment")
	}
	for _, tc := range []struct {
		name, control string
		gaveUp        bool
		want          float64
	}{
		{"play", `"action":"play"`, false, 754},
		{"seek", `"action":"seek","value":900`, false, 900},
		{"the TV gave up first", `"action":"play"`, true, 754},
	} {
		t.Run(tc.name, func(t *testing.T) {
			device := &fakeDevice{position: 754}
			rest := 50 * time.Millisecond
			if tc.gaveUp {
				rest = time.Hour
			}
			restAfter(t, device, rest)
			c := NewCore()
			defer c.Close()
			s := fakeSession(t, c, cast.KindChromecast, device)
			startOn(t, c, s, `"url":"https://cdn.example/ep.mp4","duration":1420,"title":"Ep 5"`)
			waitFor(t, "it to play", func() bool { return status(t, c)["state"] == "playing" })
			run(t, c, `{"version":1,"operation":"cast_control","cast":{"action":"pause"}}`)
			device.set(func() { device.idle = tc.gaveUp })
			waitFor(t, "the TV to rest", func() bool {
				status(t, c)
				device.mu.Lock()
				defer device.mu.Unlock()
				return device.stops == 1
			})
			got := status(t, c)
			if got["state"] != "paused" || got["position"] != 754.0 || got["note"] != castRestNote {
				t.Fatalf("resting: %v", got)
			}
			if out := run(t, c, `{"version":1,"operation":"cast_control","cast":{"action":"volume","value":0.3}}`); errorCode(out) != "" {
				t.Fatalf("volume while resting: %v", out)
			}
			device.set(func() { device.idle, device.paused = false, false })
			run(t, c, `{"version":1,"operation":"cast_control","cast":{`+tc.control+`}}`)
			waitFor(t, "it to play on", func() bool { return status(t, c)["state"] == "playing" })
			media, n := device.last()
			if n != 2 || media.Start != tc.want || media.Title != "Ep 5" {
				t.Fatalf("load %d played %+v", n, media)
			}
			if got := status(t, c); got["note"] != nil || got["duration"] != 1420.0 {
				t.Fatalf("playing on: %v", got)
			}
		})
	}
}

// The TV's own remote pauses and plays as well, and an episode played on that
// way is neither taken off the TV nor kept from ending.
func TestCastFollowsTheTVsOwnRemote(t *testing.T) {
	device := &fakeDevice{position: 10}
	restAfter(t, device, time.Hour)
	c := NewCore()
	defer c.Close()
	s := fakeSession(t, c, cast.KindDLNA, device)
	s.mu.Lock()
	s.state, s.seen, s.lastOK = "playing", true, time.Now()
	s.mu.Unlock()
	device.set(func() { device.paused = true })
	if got := status(t, c); got["state"] != "paused" || got["paused"] != true {
		t.Fatalf("paused on the TV: %v", got)
	}
	device.set(func() { device.paused = false })
	if got := status(t, c); got["state"] != "paused" {
		t.Fatalf("taken for playing before it moved: %v", got)
	}
	device.set(func() { device.position = 11 })
	if got := status(t, c); got["state"] != "playing" || got["paused"] != false {
		t.Fatalf("played on: %v", got)
	}
	device.set(func() { device.idle = true })
	if got := status(t, c); got["state"] != "ended" {
		t.Fatalf("at the end: %v", got)
	}
}
