package mobilecore

import (
	"bytes"
	"context"
	"crypto/aes"
	"crypto/cipher"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"os/exec"
	"path/filepath"
	"slices"
	"strings"
	"sync"
	"sync/atomic"
	"testing"
	"time"
)

func waitDownload(t *testing.T, c *Core, id int64) downloadStatus {
	t.Helper()
	deadline := time.Now().Add(10 * time.Second)
	for time.Now().Before(deadline) {
		var list []downloadStatus
		movieData(t, call(t, c, fmt.Sprintf(`{"version":1,"operation":"download_status","id":%d}`, id)), "downloads", &list)
		if len(list) != 1 {
			t.Fatalf("status list = %+v", list)
		}
		if list[0].State != downloadRunning {
			return list[0]
		}
		time.Sleep(20 * time.Millisecond)
	}
	t.Fatal("download did not finish")
	return downloadStatus{}
}

func startDownload(t *testing.T, c *Core, fields map[string]any) int64 {
	t.Helper()
	fields["version"] = 1
	fields["operation"] = "download_start"
	raw, _ := json.Marshal(fields)
	var id int64
	movieData(t, call(t, c, string(raw)), "id", &id)
	return id
}

func TestDownloadFileResumesAPart(t *testing.T) {
	body := bytes.Repeat([]byte("0123456789"), 5000)
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Header.Get("Referer") != "https://site.example/" {
			w.WriteHeader(http.StatusForbidden)
			return
		}
		http.ServeContent(w, r, "film.mp4", time.Time{}, bytes.NewReader(body))
	}))
	defer server.Close()
	dir := t.TempDir()
	base := filepath.Join(dir, "Film")
	if err := os.WriteFile(base+".mp4.part", body[:1234], 0o644); err != nil {
		t.Fatal(err)
	}
	c := NewCore()
	defer c.Close()
	id := startDownload(t, c, map[string]any{"url": server.URL + "/v/film.mp4", "path": base, "headers": map[string]string{"Referer": "https://site.example/"}})
	s := waitDownload(t, c, id)
	if s.State != downloadDone || s.Path != base+".mp4" || s.Bytes != int64(len(body)) || s.Total != int64(len(body)) {
		t.Fatalf("status = %+v", s)
	}
	got, _ := os.ReadFile(base + ".mp4")
	if !bytes.Equal(got, body) {
		t.Fatal("file differs")
	}
	if _, err := os.Stat(base + ".mp4.part"); !os.IsNotExist(err) {
		t.Fatal("part file left behind")
	}
	movieData(t, call(t, c, fmt.Sprintf(`{"version":1,"operation":"download_forget","id":%d}`, id)), "ok", new(bool))
	var list []downloadStatus
	movieData(t, call(t, c, `{"version":1,"operation":"download_status"}`), "downloads", &list)
	if len(list) != 0 {
		t.Fatalf("forgotten download still listed: %+v", list)
	}
}

// A retry looks for a copy again and may find another one. What an earlier
// try left is only added to when it is the start of the same file.
func TestDownloadChecksThePart(t *testing.T) {
	film := make([]byte, 3*resumeOverlap)
	for i := range film {
		film[i] = byte(i * 7 / 5)
	}
	other := bytes.Repeat([]byte("another copy "), len(film)/13)
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		http.ServeContent(w, r, "film.mp4", time.Time{}, bytes.NewReader(film))
	}))
	defer server.Close()
	for name, part := range map[string][]byte{
		"same file":         film[:2*resumeOverlap],
		"complete":          film,
		"another copy":      other[:2*resumeOverlap],
		"a longer copy":     append(bytes.Clone(film), other...),
		"a bit too long":    append(bytes.Clone(film), other[:100]...),
		"zeros after crash": append(bytes.Clone(film[:1000]), make([]byte, 1000)...),
	} {
		t.Run(name, func(t *testing.T) {
			base := filepath.Join(t.TempDir(), "Film")
			if err := os.WriteFile(base+".mp4.part", part, 0o644); err != nil {
				t.Fatal(err)
			}
			c := NewCore()
			defer c.Close()
			s := waitDownload(t, c, startDownload(t, c, map[string]any{"url": server.URL + "/film.mp4", "path": base}))
			if s.State != downloadDone || s.Bytes != int64(len(film)) || s.Total != int64(len(film)) {
				t.Fatalf("status = %+v", s)
			}
			if got, _ := os.ReadFile(base + ".mp4"); !bytes.Equal(got, film) {
				t.Fatal("the saved file is not the film")
			}
		})
	}
}

// Starting to play something stops the relays of the last playback. One that
// a download reads from is the download's until it ends.
func TestDownloadKeepsItsRelay(t *testing.T) {
	more := make(chan struct{})
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Length", "10")
		fmt.Fprint(w, "first")
		w.(http.Flusher).Flush()
		<-more
		fmt.Fprint(w, "after")
	}))
	defer server.Close()
	c := NewCore()
	defer c.Close()
	stopped := make(chan struct{})
	link := server.URL + "/film.mp4"
	c.keepRelays(playbackRelay{link, func() { close(stopped) }})
	id := startDownload(t, c, map[string]any{"url": link, "path": filepath.Join(t.TempDir(), "Film")})
	c.StopPlayback()
	select {
	case <-stopped:
		t.Fatal("playback stopped the download's relay")
	default:
	}
	close(more)
	if s := waitDownload(t, c, id); s.State != downloadDone {
		t.Fatalf("status = %+v", s)
	}
	select {
	case <-stopped:
	case <-time.After(5 * time.Second):
		t.Fatal("the relay outlived the download")
	}
}

func encrypt(t *testing.T, plain, key, iv []byte) []byte {
	pad := aes.BlockSize - len(plain)%aes.BlockSize
	plain = append(append([]byte{}, plain...), bytes.Repeat([]byte{byte(pad)}, pad)...)
	block, err := aes.NewCipher(key)
	if err != nil {
		t.Fatal(err)
	}
	out := make([]byte, len(plain))
	cipher.NewCBCEncrypter(block, iv).CryptBlocks(out, plain)
	return out
}

func TestDownloadPlaylistPicksQualityAndDecrypts(t *testing.T) {
	old := findFFmpeg
	findFFmpeg = func() string { return "" }
	defer func() { findFFmpeg = old }()
	key := []byte("0123456789abcdef")
	seqIV := make([]byte, 16)
	seqIV[15] = 7
	segments := map[string][]byte{
		"/720/a.ts": encrypt(t, []byte("first-segment"), key, seqIV),
		"/720/b.ts": []byte("second-plain"),
	}
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		switch r.URL.Path {
		case "/master.m3u8":
			fmt.Fprint(w, "#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=900000,RESOLUTION=1920x1080\n1080/index.m3u8\n#EXT-X-STREAM-INF:BANDWIDTH=500000,RESOLUTION=1280x720\n720/index.m3u8\n#EXT-X-STREAM-INF:BANDWIDTH=200000,RESOLUTION=640x360\n360/index.m3u8\n")
		case "/720/index.m3u8":
			fmt.Fprint(w, "#EXTM3U\n#EXT-X-MEDIA-SEQUENCE:7\n#EXT-X-KEY:METHOD=AES-128,URI=\"/key\"\n#EXTINF:4,\na.ts\n#EXT-X-KEY:METHOD=NONE\n#EXTINF:4,\nb.ts\n#EXT-X-ENDLIST\n")
		case "/key":
			w.Write(key)
		default:
			if data, ok := segments[r.URL.Path]; ok {
				w.Write(data)
				return
			}
			http.NotFound(w, r)
		}
	}))
	defer server.Close()
	c := NewCore()
	defer c.Close()
	base := filepath.Join(t.TempDir(), "Show S1E1")
	id := startDownload(t, c, map[string]any{"url": server.URL + "/master.m3u8", "path": base, "hls": true, "quality": 720})
	s := waitDownload(t, c, id)
	if s.State != downloadDone || s.Path != base+".ts" || s.Parts != 2 || s.PartsTotal != 2 {
		t.Fatalf("status = %+v", s)
	}
	got, _ := os.ReadFile(base + ".ts")
	if string(got) != "first-segmentsecond-plain" {
		t.Fatalf("joined = %q", got)
	}
}

func TestDownloadPlaylistGoesOn(t *testing.T) {
	old := findFFmpeg
	findFFmpeg = func() string { return "" }
	defer func() { findFFmpeg = old }()
	for name, tc := range map[string]struct {
		kept string
		asks []string
	}{
		"from the segment it had": {"onetwo+cut off", []string{"/b.ts", "/c.ts"}},
		"over with another copy":  {"ONETWO", []string{"/b.ts", "/a.ts", "/b.ts", "/c.ts"}},
	} {
		t.Run(name, func(t *testing.T) {
			var mu sync.Mutex
			var asks []string
			server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
				if r.URL.Path == "/index.m3u8" {
					fmt.Fprint(w, "#EXTM3U\n#EXTINF:4,\na.ts\n#EXTINF:4,\nb.ts\n#EXTINF:4,\nc.ts\n#EXT-X-ENDLIST\n")
					return
				}
				mu.Lock()
				asks = append(asks, r.URL.Path)
				mu.Unlock()
				fmt.Fprint(w, map[string]string{"/a.ts": "one", "/b.ts": "two", "/c.ts": "three"}[r.URL.Path])
			}))
			defer server.Close()
			base := filepath.Join(t.TempDir(), "Show")
			part := base + ".ts.part"
			if err := os.WriteFile(part, []byte(tc.kept), 0o644); err != nil {
				t.Fatal(err)
			}
			playlistMark{Segments: 3, Done: 2, Last: 3, Size: 6}.save(part)
			c := NewCore()
			defer c.Close()
			s := waitDownload(t, c, startDownload(t, c, map[string]any{"url": server.URL + "/index.m3u8", "path": base, "hls": true}))
			if s.State != downloadDone || s.Parts != 3 || s.Bytes != 11 {
				t.Fatalf("status = %+v", s)
			}
			if got, _ := os.ReadFile(base + ".ts"); string(got) != "onetwothree" {
				t.Fatalf("joined = %q", got)
			}
			if !slices.Equal(asks, tc.asks) {
				t.Fatalf("asked for %q", asks)
			}
			if left, _ := filepath.Glob(base + ".ts.*"); len(left) > 0 {
				t.Fatalf("left behind %q", left)
			}
		})
	}
}

func TestDownloadSpace(t *testing.T) {
	c := NewCore()
	defer c.Close()
	ask := func(path string) response {
		raw, _ := json.Marshal(map[string]any{"version": 1, "operation": "download_space", "path": path})
		return call(t, c, string(raw))
	}
	var free int64
	movieData(t, ask(filepath.Join(t.TempDir(), "not", "there")), "free", &free)
	if free <= 0 {
		t.Fatalf("free = %d", free)
	}
	if got := ask("Videos"); got.Error == nil || got.Error.Code != "storage" {
		t.Fatalf("answer = %+v", got)
	}
}

func TestDownloadPlaylistWithSeparateAudioNeedsFFmpeg(t *testing.T) {
	old := findFFmpeg
	findFFmpeg = func() string { return "" }
	defer func() { findFFmpeg = old }()
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		fmt.Fprint(w, "#EXTM3U\n#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID=\"aud\",NAME=\"English\",URI=\"audio.m3u8\"\n#EXT-X-STREAM-INF:BANDWIDTH=1,RESOLUTION=1280x720,AUDIO=\"aud\"\nvideo.m3u8\n")
	}))
	defer server.Close()
	c := NewCore()
	defer c.Close()
	id := startDownload(t, c, map[string]any{"url": server.URL + "/m.m3u8", "path": filepath.Join(t.TempDir(), "x"), "hls": true})
	s := waitDownload(t, c, id)
	if s.State != downloadFailed || !strings.Contains(s.Error, "ffmpeg") {
		t.Fatalf("status = %+v", s)
	}
}

func TestDownloadCancelStopsIt(t *testing.T) {
	release := make(chan struct{})
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Length", "100000")
		w.Write([]byte("start"))
		w.(http.Flusher).Flush()
		select {
		case <-release:
		case <-r.Context().Done():
		}
	}))
	defer server.Close()
	defer close(release)
	c := NewCore()
	defer c.Close()
	id := startDownload(t, c, map[string]any{"url": server.URL + "/f.mkv", "path": filepath.Join(t.TempDir(), "f")})
	call(t, c, fmt.Sprintf(`{"version":1,"operation":"download_cancel","id":%d}`, id))
	if s := waitDownload(t, c, id); s.State != downloadCancelled {
		t.Fatalf("status = %+v", s)
	}
}

func TestDownloadStartIsChecked(t *testing.T) {
	c := NewCore()
	defer c.Close()
	for _, input := range []string{
		`{"version":1,"operation":"download_start","url":"file:///etc/passwd","path":"/tmp/x"}`,
		`{"version":1,"operation":"download_start","url":"https://a.example/x.mp4","path":"relative"}`,
		`{"version":1,"operation":"download_start","url":"https://a.example/x.mp4"}`,
	} {
		if r := call(t, c, input); r.Error == nil || r.Error.Code != "invalid_request" {
			t.Errorf("%s: got %+v", input, r)
		}
	}
}

func TestPickVariant(t *testing.T) {
	v := []hlsVariant{{uri: "a", height: 1080}, {uri: "b", height: 720}, {uri: "c", height: 360}}
	for quality, want := range map[int]string{0: "a", 1080: "a", 720: "b", 480: "c", 240: "c"} {
		if got := pickVariant(v, quality).uri; got != want {
			t.Errorf("quality %d: got %s, want %s", quality, got, want)
		}
	}
}

func TestDownloadPlaylistWithFFmpeg(t *testing.T) {
	ffmpeg := desktopFFmpeg()
	if ffmpeg == "" {
		t.Skip("no ffmpeg on this machine")
	}
	dir := t.TempDir()
	for _, height := range []string{"90", "180", "360"} {
		gen := exec.Command(ffmpeg, "-loglevel", "error", "-f", "lavfi", "-i", "testsrc=size=160x"+height+":rate=10", "-f", "lavfi", "-i", "sine", "-t", "2", "-c:v", "mpeg2video", "-c:a", "mp2", "-f", "hls", "-hls_time", "1", filepath.Join(dir, height+".m3u8"))
		if out, err := gen.CombinedOutput(); err != nil {
			t.Skipf("ffmpeg cannot make a test playlist: %v %s", err, out)
		}
	}
	const master = "#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=1,RESOLUTION=160x90\n90.m3u8\n#EXT-X-STREAM-INF:BANDWIDTH=2,RESOLUTION=160x180\n180.m3u8\n#EXT-X-STREAM-INF:BANDWIDTH=3,RESOLUTION=160x360\n360.m3u8\n"
	if err := os.WriteFile(filepath.Join(dir, "master.m3u8"), []byte(master), 0o644); err != nil {
		t.Fatal(err)
	}
	server := httptest.NewServer(http.FileServer(http.Dir(dir)))
	defer server.Close()
	for _, tt := range []struct {
		playlist string
		quality  int
		want     string
	}{{"90", 0, "160x90"}, {"master", 0, "160x360"}, {"master", 200, "160x180"}} {
		c := NewCore()
		defer c.Close()
		base := filepath.Join(t.TempDir(), "clip")
		id := startDownload(t, c, map[string]any{"url": server.URL + "/" + tt.playlist + ".m3u8", "path": base, "hls": true, "quality": tt.quality})
		s := waitDownload(t, c, id)
		if s.State != downloadDone || s.Path != base+".mkv" {
			t.Fatalf("status = %+v", s)
		}
		// Asked for no output, ffmpeg lists the streams and fails.
		streams, _ := exec.Command(ffmpeg, "-hide_banner", "-i", base+".mkv").CombinedOutput()
		if strings.Count(string(streams), "Video:") != 1 || !strings.Contains(string(streams), tt.want) || strings.Count(string(streams), "Audio:") != 1 {
			t.Errorf("%s at %d is not %s with sound:\n%s", tt.playlist, tt.quality, tt.want, streams)
		}
	}
}

func TestDownloadRetriesABusySource(t *testing.T) {
	waits := []time.Duration{}
	defer func(old func(context.Context, time.Duration) error) { downloadWait = old }(downloadWait)
	downloadWait = func(_ context.Context, d time.Duration) error {
		waits = append(waits, d)
		return nil
	}
	body := bytes.Repeat([]byte("abc"), 1000)
	var calls atomic.Int32
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if calls.Add(1) <= 2 {
			w.Header().Set("Retry-After", "3")
			w.WriteHeader(http.StatusTooManyRequests)
			return
		}
		w.Write(body)
	}))
	defer server.Close()
	c := NewCore()
	defer c.Close()
	base := filepath.Join(t.TempDir(), "Film")
	id := startDownload(t, c, map[string]any{"url": server.URL + "/film.mp4", "path": base})
	s := waitDownload(t, c, id)
	if s.State != downloadDone {
		t.Fatalf("status = %+v", s)
	}
	if got, _ := os.ReadFile(base + ".mp4"); !bytes.Equal(got, body) {
		t.Fatalf("file has %d bytes", len(got))
	}
	if len(waits) != 2 || waits[0] != 3*time.Second {
		t.Fatalf("waits = %v", waits)
	}
}

func TestDownloadGivesUpOnABusySourceWithPlainWords(t *testing.T) {
	defer func(old func(context.Context, time.Duration) error) { downloadWait = old }(downloadWait)
	downloadWait = func(context.Context, time.Duration) error { return nil }
	var calls atomic.Int32
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		calls.Add(1)
		w.WriteHeader(http.StatusTooManyRequests)
	}))
	defer server.Close()
	c := NewCore()
	defer c.Close()
	id := startDownload(t, c, map[string]any{"url": server.URL + "/film.mp4", "path": filepath.Join(t.TempDir(), "Film")})
	s := waitDownload(t, c, id)
	if s.State != downloadFailed || strings.Contains(s.Error, "429") || !strings.Contains(s.Error, "busy") {
		t.Fatalf("status = %+v", s)
	}
	if calls.Load() != downloadAttempts {
		t.Fatalf("asked %d times", calls.Load())
	}
}

func TestDownloadDoesNotRetryARefusal(t *testing.T) {
	var calls atomic.Int32
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		calls.Add(1)
		w.WriteHeader(http.StatusNotFound)
	}))
	defer server.Close()
	c := NewCore()
	defer c.Close()
	id := startDownload(t, c, map[string]any{"url": server.URL + "/film.mp4", "path": filepath.Join(t.TempDir(), "Film")})
	s := waitDownload(t, c, id)
	if s.State != downloadFailed || strings.Contains(s.Error, "404") || calls.Load() != 1 {
		t.Fatalf("status = %+v after %d calls", s, calls.Load())
	}
}

func TestRetryDelay(t *testing.T) {
	cases := []struct {
		attempt int
		after   string
		want    time.Duration
	}{
		{0, "", 2 * time.Second},
		{3, "", 16 * time.Second},
		{9, "", 60 * time.Second},
		{0, "7", 7 * time.Second},
		{0, "3600", 60 * time.Second},
		{1, "soon", 4 * time.Second},
	}
	for _, c := range cases {
		if got := retryDelay(c.attempt, c.after); got != c.want {
			t.Errorf("retryDelay(%d, %q) = %v, want %v", c.attempt, c.after, got, c.want)
		}
	}
}

func TestFFmpegRefusal(t *testing.T) {
	if e, ok := ffmpegRefusal("[https @ 0x1] HTTP error 429 Too Many Requests\nfoo: Server returned 4XX Client Error"); !ok || e.status != 429 {
		t.Fatalf("got %v %v", e, ok)
	}
	if _, ok := ffmpegRefusal("Invalid data found when processing input"); ok {
		t.Fatal("not a refusal")
	}
}
