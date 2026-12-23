// Package torrentstream plays a torrent's episode while it downloads.
//
// The player reads the episode from a loopback address like any web source:
// reads block until the pieces they need arrive, and those pieces jump the
// queue, so playback starts after the first few megabytes instead of after
// the whole file. Nothing is kept: closing the stream deletes the download.
package torrentstream

import (
	"context"
	"crypto/sha1"
	"encoding/hex"
	"fmt"
	"io"
	"log/slog"
	"net"
	"net/http"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"time"

	"github.com/anacrolix/torrent"
	"github.com/anacrolix/torrent/metainfo"
	"github.com/anacrolix/torrent/storage"
	"golang.org/x/time/rate"
)

// publicTrackers are announced to in addition to DHT. A torrent known only by
// its infohash has no trackers of its own, and DHT alone is slow to start and
// sometimes finds nobody.
var publicTrackers = []string{
	"udp://open.stealth.si:80/announce",
	"udp://tracker.opentrackr.org:1337/announce",
	"udp://exodus.desync.com:6969/announce",
	"udp://tracker.torrent.eu.org:451/announce",
	"http://nyaa.tracker.wf:7777/announce",
}

// noDHT keeps the client off the public DHT; tests set it so they stay on
// loopback.
var noDHT = false

const (
	// maxTorrentBytes and maxTorrentFiles bound what one episode may put on
	// the device.
	maxTorrentBytes int64 = 4 << 30
	maxTorrentFiles       = 256

	// edgeBytes is how much of the episode's head and tail is fetched first.
	// Players read the container header and Matroska's seek index, which
	// sits at the end, before the first frame.
	edgeBytes = 4 << 20
)

// boundedStorage refuses a torrent over the size and file limits before
// anything is written, and says so on rejected.
type boundedStorage struct {
	storage.ClientImpl
	rejected chan error
}

func (s boundedStorage) OpenTorrent(ctx context.Context, info *metainfo.Info, hash metainfo.Hash) (storage.TorrentImpl, error) {
	if err := checkSize(info); err != nil {
		select {
		case s.rejected <- err:
		default:
		}
		return storage.TorrentImpl{}, err
	}
	return s.ClientImpl.OpenTorrent(ctx, info, hash)
}

func checkSize(info *metainfo.Info) error {
	if len(info.Files) > maxTorrentFiles {
		return fmt.Errorf("torrent has more than %d files", maxTorrentFiles)
	}
	total := info.Length
	for _, file := range info.Files {
		if file.Length < 0 || file.Length > maxTorrentBytes-total {
			return fmt.Errorf("torrent is larger than %d GiB", maxTorrentBytes>>30)
		}
		total += file.Length
	}
	if total <= 0 || total > maxTorrentBytes {
		return fmt.Errorf("torrent is empty or larger than %d GiB", maxTorrentBytes>>30)
	}
	return nil
}

// Stream is one episode being played while it downloads.
type Stream struct {
	// URL is the loopback address the player reads the episode from.
	URL string

	client *torrent.Client
	disk   storage.ClientImplCloser
	file   *torrent.File
	server *http.Server
	cache  string
}

// Open joins the torrent and serves its episode. The download lives in dir
// until Close. ctx bounds the wait for the torrent's file list, which never
// comes from a swarm with nobody reachable.
func Open(ctx context.Context, infoHash, dir string) (_ *Stream, err error) {
	s := &Stream{cache: filepath.Join(dir, "pieces")}
	defer func() {
		if err != nil {
			s.Close()
		}
	}()
	s.disk = storage.NewFileOpts(storage.NewFileClientOpts{
		ClientBaseDir: s.cache,
		FilePathMaker: func(opts storage.FilePathMakerOpts) string { return storedName(opts.Info, opts.File) },
	})
	rejected := make(chan error, 1)
	cfg := torrent.NewDefaultClientConfig()
	cfg.DataDir = s.cache
	cfg.ListenPort = 0
	cfg.NoDefaultPortForwarding = true
	cfg.NoDHT = noDHT
	cfg.DefaultStorage = boundedStorage{ClientImpl: s.disk, rejected: rejected}
	cfg.NoUpload, cfg.Seed = true, false
	cfg.EstablishedConnsPerTorrent = 16
	cfg.HalfOpenConnsPerTorrent, cfg.TotalHalfOpenConns = 4, 4
	cfg.DownloadRateLimiter = rate.NewLimiter(8<<20, 1<<20)
	// The client complains about ordinary things: a cancelled read, a peer
	// that left.
	cfg.Slogger = slog.New(slog.NewTextHandler(io.Discard, nil))
	s.client, err = torrent.NewClient(cfg)
	if err != nil {
		// Some systems have no IPv6 at all; listen on IPv4 only there.
		cfg.DisableIPv6 = true
		s.client, err = torrent.NewClient(cfg)
	}
	if err != nil {
		return nil, err
	}
	magnet := "magnet:?xt=urn:btih:" + infoHash
	for _, tracker := range publicTrackers {
		magnet += "&tr=" + tracker
	}
	t, err := s.client.AddMagnet(magnet)
	if err != nil {
		return nil, err
	}
	select {
	case <-ctx.Done():
		return nil, ctx.Err()
	case err = <-rejected:
		return nil, err
	case <-t.GotInfo():
	}
	s.file = largestVideo(t.Files())
	if s.file == nil {
		return nil, fmt.Errorf("torrent contains no video")
	}
	s.download(t)
	listener, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		return nil, err
	}
	s.URL = fmt.Sprintf("http://127.0.0.1:%d%s", listener.Addr().(*net.TCPAddr).Port, s.path())
	s.server = &http.Server{Handler: http.HandlerFunc(s.serve), ReadHeaderTimeout: 5 * time.Second}
	go s.server.Serve(listener)
	return s, nil
}

// download fetches the whole episode in the background, its head and tail
// first.
func (s *Stream) download(t *torrent.Torrent) {
	s.file.SetPriority(torrent.PiecePriorityNormal)
	pieceLength := t.Info().PieceLength
	if pieceLength <= 0 {
		return
	}
	begin, end := s.file.BeginPieceIndex(), s.file.EndPieceIndex()
	edge := int((edgeBytes + pieceLength - 1) / pieceLength)
	for i := begin; i < end; i++ {
		if i < begin+edge || i >= end-edge {
			t.Piece(i).SetPriority(torrent.PiecePriorityHigh)
		}
	}
}

// path is where the episode is served, with an extension some players choose
// by.
func (s *Stream) path() string { return "/source" + videoExt(s.file.Path()) }

func (s *Stream) serve(w http.ResponseWriter, r *http.Request) {
	if r.URL.Path != s.path() {
		http.NotFound(w, r)
		return
	}
	reader := s.file.NewReader()
	defer reader.Close()
	reader.SetContext(r.Context())
	// Responsive: a seek re-prioritises the pieces at the new position
	// rather than waiting for the sequential download to get there.
	reader.SetReadahead(8 << 20)
	reader.SetResponsive()
	w.Header().Set("Content-Type", "application/octet-stream")
	http.ServeContent(w, r, "", time.Time{}, reader)
}

// Progress reports the downloaded and total bytes and the connected peers.
func (s *Stream) Progress() (completed, length int64, peers int) {
	return s.file.BytesCompleted(), s.file.Length(), s.file.Torrent().Stats().ActivePeers
}

// Ahead reports how many bytes from the start of the episode are already
// downloaded without a gap: what playback can rely on.
func (s *Stream) Ahead() int64 {
	// Piece states can trail the completed byte count for a moment.
	if s.file.BytesCompleted() >= s.file.Length() {
		return s.file.Length()
	}
	t := s.file.Torrent()
	pieceLength := t.Info().PieceLength
	if pieceLength <= 0 {
		return 0
	}
	begin, end := s.file.BeginPieceIndex(), s.file.EndPieceIndex()
	i := begin
	for i < end && t.PieceState(i).Complete {
		i++
	}
	if i == end {
		return s.file.Length()
	}
	ahead := int64(i)*pieceLength - s.file.Offset()
	return max(0, min(ahead, s.file.Length()))
}

// Close stops the download and deletes it.
func (s *Stream) Close() {
	if s.server != nil {
		s.server.Close()
	}
	if s.client != nil {
		s.client.Close()
	}
	if s.disk != nil {
		s.disk.Close()
	}
	os.RemoveAll(s.cache)
}

// videoExtensions are the containers worth playing; a torrent usually also
// carries samples, subtitles and NFO files.
var videoExtensions = []string{".mkv", ".mp4", ".avi", ".webm", ".mov", ".m4v", ".ts", ".wmv", ".flv", ".ogm"}

// largestVideo is the episode among a torrent's files. Any smaller video is a
// sample or an extra.
func largestVideo(files []*torrent.File) *torrent.File {
	var largest *torrent.File
	for _, f := range files {
		if slices.Contains(videoExtensions, strings.ToLower(filepath.Ext(f.DisplayPath()))) &&
			(largest == nil || f.Length() > largest.Length()) {
			largest = f
		}
	}
	return largest
}

// storedName is the file a torrent's file is kept in: a fixed name derived
// from its path, so nothing the torrent names reaches the file system.
func storedName(info *metainfo.Info, file *metainfo.FileInfo) string {
	name := info.BestName()
	if file != nil && len(file.BestPath()) > 0 {
		name += "/" + strings.Join(file.BestPath(), "/")
	}
	sum := sha1.Sum([]byte(name))
	return hex.EncodeToString(sum[:10]) + videoExt(name)
}

// videoExt is name's extension when it is a video's. The torrent names the
// file, so anything else becomes .mkv; players go by the content.
func videoExt(name string) string {
	if ext := strings.ToLower(filepath.Ext(name)); slices.Contains(videoExtensions, ext) {
		return ext
	}
	return ".mkv"
}
