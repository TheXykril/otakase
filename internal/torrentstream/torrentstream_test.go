package torrentstream

import (
	"bytes"
	"context"
	"io"
	"net"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"github.com/anacrolix/torrent"
	"github.com/anacrolix/torrent/bencode"
	"github.com/anacrolix/torrent/metainfo"
)

func TestStorageRefusesOversizedTorrents(t *testing.T) {
	tooMany := make([]metainfo.FileInfo, maxTorrentFiles+1)
	for i := range tooMany {
		tooMany[i].Length = 1
	}
	for name, info := range map[string]*metainfo.Info{
		"one big file":     {Length: maxTorrentBytes + 1},
		"empty":            {Length: 0},
		"too many files":   {Files: tooMany},
		"files add up":     {Files: []metainfo.FileInfo{{Length: maxTorrentBytes}, {Length: 1}}},
		"negative length":  {Files: []metainfo.FileInfo{{Length: -1}, {Length: 5}}},
		"negative at once": {Length: -1},
	} {
		rejected := make(chan error, 1)
		s := boundedStorage{rejected: rejected}
		if _, err := s.OpenTorrent(context.Background(), info, metainfo.Hash{}); err == nil {
			t.Fatalf("%s: accepted", name)
		}
		select {
		case <-rejected:
		default:
			t.Fatalf("%s: caller was not told", name)
		}
	}
	if err := checkSize(&metainfo.Info{Files: []metainfo.FileInfo{{Length: maxTorrentBytes - 1}, {Length: 1}}}); err != nil {
		t.Fatalf("a torrent at the limit: %v", err)
	}
}

func TestStreamFromLocalSwarm(t *testing.T) {
	seedDir := t.TempDir()
	payload := bytes.Repeat([]byte("local episode fixture"), 4096)
	source := filepath.Join(seedDir, "episode.mkv")
	if err := os.WriteFile(source, payload, 0600); err != nil {
		t.Fatal(err)
	}
	info := metainfo.Info{PieceLength: 16 << 10}
	if err := info.BuildFromFilePath(source); err != nil {
		t.Fatal(err)
	}
	raw, err := bencode.Marshal(info)
	if err != nil {
		t.Fatal(err)
	}
	mi := &metainfo.MetaInfo{InfoBytes: raw}
	cfg := torrent.NewDefaultClientConfig()
	cfg.DataDir = seedDir
	cfg.ListenPort = 0
	cfg.NoDHT = true
	cfg.NoDefaultPortForwarding = true
	cfg.DisableTrackers = true
	cfg.Seed = true
	cfg.ListenHost = func(string) string { return "127.0.0.1" }
	cfg.DisableIPv6 = true
	seed, err := torrent.NewClient(cfg)
	if err != nil {
		t.Fatal(err)
	}
	defer seed.Close()
	tr, err := seed.AddTorrent(mi)
	if err != nil {
		t.Fatal(err)
	}
	tr.VerifyDataContext(t.Context())
	port := seed.ListenAddrs()[0].(*net.TCPAddr).Port
	peer := []byte{127, 0, 0, 1, byte(port >> 8), byte(port)}
	tracker := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		bencode.NewEncoder(w).Encode(map[string]any{"interval": 1, "peers": string(peer)})
	}))
	defer tracker.Close()
	old := publicTrackers
	publicTrackers = []string{tracker.URL}
	defer func() { publicTrackers = old }()
	noDHT = true
	defer func() { noDHT = false }()
	ctx, cancel := context.WithTimeout(context.Background(), 20*time.Second)
	defer cancel()
	dir := t.TempDir()
	stream, err := Open(ctx, mi.HashInfoBytes().HexString(), dir)
	if err != nil {
		t.Fatal(err)
	}
	// A range from the middle answers before the rest has to be fetched.
	req, _ := http.NewRequestWithContext(ctx, http.MethodGet, stream.URL, nil)
	req.Header.Set("Range", "bytes=40000-40099")
	res, err := http.DefaultClient.Do(req)
	if err != nil {
		t.Fatal(err)
	}
	part, _ := io.ReadAll(res.Body)
	res.Body.Close()
	if res.StatusCode != http.StatusPartialContent || !bytes.Equal(part, payload[40000:40100]) {
		t.Fatalf("range answer %d differs", res.StatusCode)
	}
	if res, err = http.Get(stream.URL + ".other"); err == nil {
		res.Body.Close()
		if res.StatusCode != http.StatusNotFound {
			t.Fatalf("unknown path answered %d", res.StatusCode)
		}
	}
	res, err = http.Get(stream.URL)
	if err != nil {
		t.Fatal(err)
	}
	got, err := io.ReadAll(res.Body)
	res.Body.Close()
	if err != nil || !bytes.Equal(got, payload) {
		t.Fatalf("download differs: %v", err)
	}
	if done, length, _ := stream.Progress(); done != length || stream.Ahead() != length {
		t.Fatalf("progress %d, ahead %d of %d", done, stream.Ahead(), length)
	}
	stored, err := os.ReadDir(filepath.Join(dir, "pieces"))
	if err != nil {
		t.Fatal(err)
	}
	for _, file := range stored {
		if strings.Contains(file.Name(), "episode") {
			t.Fatalf("stored under the torrent's own name: %s", file.Name())
		}
	}
	stream.Close()
	if _, err = os.Stat(filepath.Join(dir, "pieces")); !os.IsNotExist(err) {
		t.Fatal("torrent cache retained")
	}
}

func TestStoredName(t *testing.T) {
	info := &metainfo.Info{Name: "[Group] Show"}
	a := storedName(info, &metainfo.FileInfo{Path: []string{"Show - 01.mkv"}})
	b := storedName(info, &metainfo.FileInfo{Path: []string{"Show - 02.mkv"}})
	evil := storedName(info, &metainfo.FileInfo{Path: []string{"..", "x,movie=a:si=0"}})
	if a == b || !strings.HasSuffix(a, ".mkv") {
		t.Fatalf("names %q %q", a, b)
	}
	if strings.Count(evil, ".") != 1 || strings.ContainsAny(evil, "/,:=") {
		t.Fatalf("unsafe name %q", evil)
	}
}

func TestVideoExt(t *testing.T) {
	for in, want := range map[string]string{
		"Show - 01.mkv":         ".mkv",
		"Show - 01.MP4":         ".mp4",
		"a.x,movie=/etc/passwd": ".mkv",
		"a.mkv:si=0":            ".mkv",
		"no extension":          ".mkv",
		"[Group] Show 01.webm":  ".webm",
		"Show.01.avi'":          ".mkv",
	} {
		if got := videoExt(in); got != want {
			t.Errorf("videoExt(%q) = %q, want %q", in, got, want)
		}
	}
}
