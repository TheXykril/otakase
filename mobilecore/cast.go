package mobilecore

import (
	"context"
	"errors"
	"fmt"
	"net/http"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"sync"
	"time"

	"github.com/thexykril/otakase/internal/cast"
)

// castRequest is the "cast" object of a cast_* operation.
type castRequest struct {
	// Timeout is how long cast_devices listens, in seconds.
	Timeout float64 `json:"timeout"`
	// Device is the id cast_devices gave the device to play on.
	Device  string            `json:"device"`
	URL     string            `json:"url"`
	Headers map[string]string `json:"headers"`
	HLS     bool              `json:"hls"`
	// Subtitle is the address of an external subtitle file, fetched with
	// Headers. Empty for none.
	Subtitle string `json:"subtitle"`
	// Audio is the language to hear, such as "en" or "ja", for a stream that
	// carries several. Empty leaves it to the stream.
	Audio string  `json:"audio"`
	Start float64 `json:"start"`
	// Duration is the episode's length when the app knows it.
	Duration float64 `json:"duration"`
	Title    string  `json:"title"`
	// Action and Value drive cast_control: pause, play, seek (Value is the
	// position in seconds), volume (Value is 0..1) or stop.
	Action string  `json:"action"`
	Value  float64 `json:"value"`
	// Interface names the Wi-Fi interface cast_devices searches on, for
	// Android, which hides the interface list from apps.
	Interface *castInterface `json:"interface"`
}

type castInterface struct {
	Name  string `json:"name"`
	Index int    `json:"index"`
}

type castDevice struct {
	ID      string `json:"id"`
	Name    string `json:"name"`
	Kind    string `json:"kind"`
	Address string `json:"address"`
}

// The ways a cast stream reaches the device.
const (
	// castRelay passes the provider's own playlist or file through.
	castRelay = "relay"
	// castProgressive joins the playlist's segments into one transport
	// stream, for a DLNA renderer.
	castProgressive = "progressive"
	// castFFmpeg rebuilds the stream with ffmpeg, burning the subtitles in.
	castFFmpeg = "ffmpeg"
)

// castStatusGone is how long a device may fail to answer before the cast
// counts as lost.
const castStatusGone = 20 * time.Second

// castNoFetchGrace is how long a device that took the load may go without
// asking this machine for the stream before it counts as blocked.
var castNoFetchGrace = 15 * time.Second

// castIdleGrace is how long after a load a device going back to idle is
// still read as it settling, not as it giving up on the stream.
var castIdleGrace = 20 * time.Second

// castRestAfter is how long a paused picture may stand on a TV before the cast
// lets go of it, so that it does not burn in.
var castRestAfter = 5 * time.Minute

// castPauseSettles is how long after a pause or play order the device may
// still describe the state before it.
var castPauseSettles = 3 * time.Second

// castConnect opens the connection to a device; tests replace it.
var castConnect = cast.Connect

// castRestNote tells the viewer why the TV no longer shows the paused picture.
const castRestNote = "The TV is resting, so the paused picture does not burn in. Press play to go on."

// castBlockedMessage is the error for a device that never reached this
// machine.
const castBlockedMessage = "The device could not reach this computer. A firewall is probably blocking it."

// caster owns the devices found and the one cast running.
type caster struct {
	mu      sync.Mutex
	devices map[string]cast.Device
	session *castSession
}

var castHooksOnce sync.Once

// castLog keeps the last lines the cast package logged, for cast_log.
var castLog struct {
	sync.Mutex
	lines []string
}

func castLogLine(line string) {
	// One line per video piece asked for would push everything else out.
	if !strings.Contains(line, " requested ") {
		logLine("cast", "%s", strings.TrimPrefix(line, "cast: "))
	}
	castLog.Lock()
	defer castLog.Unlock()
	castLog.lines = append(castLog.lines, time.Now().Format("15:04:05 ")+line)
	if len(castLog.lines) > 200 {
		castLog.lines = castLog.lines[len(castLog.lines)-200:]
	}
}

// castSession is one device playing, episode after episode.
type castSession struct {
	core   *Core
	device cast.Device
	ctx    context.Context
	cancel context.CancelFunc

	// op serialises talking to the device and rebuilding the stream.
	op sync.Mutex

	mu       sync.Mutex
	player   cast.Player
	relay    *cast.Relay
	server   *cast.Server
	remux    *cast.Remux
	dir      string
	gen      int
	load     int
	req      castRequest
	mode     string
	offset   float64
	duration float64
	pending  float64
	state    string
	paused   bool
	// pausedAt is when paused last changed. resting is set once the TV no
	// longer shows the paused picture; play loads the episode again.
	pausedAt time.Time
	resting  bool
	seen     bool
	position float64
	volume   float64
	note     string
	err      string
	link     string
	lastOK   time.Time
	subsVTT  string
	// playedAt is when the device was handed the current stream; fetchCheck
	// says whether a device that never fetched it is still to be looked for.
	playedAt   time.Time
	fetchCheck bool
	// direct is set once the stream went to the device straight from the
	// source because it could not reach this machine.
	direct bool
	// blocked is set when the device could not reach this machine;
	// canAllow when this computer has a firewall the app can open.
	blocked, canAllow bool
	// lost is set when the device stopped answering for a while; it is
	// still asked, and clears the error once it answers again.
	lost bool
}

func (c *Core) castOperation(ctx context.Context, req request) string {
	castHooksOnce.Do(func() {
		cast.SetApprovalNotice(func(device string) {
			c.caster.note("Allow this device on " + device + " to start the cast.")
		})
		cast.SetBrowserCommands(c.caster.browserCommand)
	})
	in := castRequest{}
	if req.Cast != nil {
		in = *req.Cast
	}
	var data any
	var err error
	switch req.Operation {
	case "cast_devices":
		data, err = c.caster.discover(ctx, in)
	case "cast_start":
		data, err = c.caster.start(c, in)
	case "cast_status":
		data = c.caster.status()
	case "cast_control":
		data, err = c.caster.control(in)
	case "cast_firewall":
		// Whether this computer has a firewall the app can open, asked
		// before anything was blocked (the phone remote page offers it).
		data = map[string]any{"can_allow": cast.Firewall() != ""}
	case "cast_allow":
		err = cast.AllowThroughFirewall(ctx)
		data = map[string]any{"ok": err == nil}
	case "cast_log":
		castLog.Lock()
		data = map[string]any{"lines": append([]string{}, castLog.lines...)}
		castLog.Unlock()
	default:
		return failure("invalid_request", "Unknown operation.", false)
	}
	if err != nil {
		var refusal castRefusal
		if errors.As(err, &refusal) {
			return failure("invalid_request", refusal.Error(), false)
		}
		return failure("cast_error", castMessage(err), true)
	}
	return encode(response{Version: 1, Data: data})
}

type castRefusal string

func (r castRefusal) Error() string { return string(r) }

// castMessage is an error a viewer can read: the cast package's own wording,
// without the package prefix.
func castMessage(err error) string {
	text := strings.TrimPrefix(err.Error(), "cast: ")
	if text == "" {
		return "Casting failed."
	}
	return strings.ToUpper(text[:1]) + text[1:]
}

func castDeviceID(d cast.Device) string {
	if d.UUID != "" {
		return string(d.Kind) + ":" + d.UUID
	}
	return fmt.Sprintf("%s:%s:%d", d.Kind, d.Addr, d.Port)
}

func (k *caster) discover(ctx context.Context, in castRequest) (any, error) {
	if in.Interface != nil {
		cast.SetDiscoveryInterface(in.Interface.Name, in.Interface.Index)
	}
	timeout := time.Duration(in.Timeout * float64(time.Second))
	if timeout <= 0 || timeout > 15*time.Second {
		timeout = cast.DefaultDiscoveryTimeout
	}
	found, err := cast.Discover(ctx, timeout)
	if err != nil {
		cast.Log("cast: discovery failed: " + err.Error())
	}
	found = append(found, cast.BrowserDevice())
	k.mu.Lock()
	defer k.mu.Unlock()
	if k.devices == nil {
		k.devices = map[string]cast.Device{}
	}
	out := make([]castDevice, 0, len(found))
	for _, d := range found {
		id := castDeviceID(d)
		k.devices[id] = d
		kind := d.Kind
		if kind == "" {
			kind = cast.KindChromecast
		}
		address := ""
		if d.Addr != nil && kind != cast.KindBrowser {
			address = fmt.Sprintf("%s:%d", d.Addr, d.Port)
		}
		out = append(out, castDevice{ID: id, Name: d.Name, Kind: kind.Label(), Address: address})
	}
	return map[string]any{"devices": out}, nil
}

func (k *caster) note(text string) {
	k.mu.Lock()
	s := k.session
	k.mu.Unlock()
	if s != nil {
		s.mu.Lock()
		s.note = text
		s.mu.Unlock()
	}
}

// start casts a stream. On the device already casting it loads the next
// episode; on another device it ends the old cast first. It returns at once:
// cast_status follows the load.
func (k *caster) start(c *Core, in castRequest) (any, error) {
	if in.URL == "" || len(in.URL) > 8<<10 {
		return nil, castRefusal("A stream address is required.")
	}
	in, err := localCastAddresses(in)
	if err != nil {
		return nil, err
	}
	if !strings.HasPrefix(in.URL, "http://") && !strings.HasPrefix(in.URL, "https://") {
		return nil, castRefusal("Only web streams can be cast.")
	}
	if in.Subtitle != "" && !strings.HasPrefix(in.Subtitle, "http://") && !strings.HasPrefix(in.Subtitle, "https://") {
		return nil, castRefusal("Subtitles must be a web address.")
	}
	k.mu.Lock()
	device, ok := k.devices[in.Device]
	old := k.session
	if !ok {
		k.mu.Unlock()
		return nil, castRefusal("Unknown device. Search for devices again.")
	}
	var s *castSession
	if old != nil && castDeviceID(old.device) == in.Device {
		s = old
	} else {
		ctx, cancel := context.WithCancel(context.Background())
		s = &castSession{core: c, device: device, ctx: ctx, cancel: cancel, volume: -1}
		k.session = s
	}
	k.mu.Unlock()
	if old != nil && old != s {
		old.close()
	}
	s.open(in)
	return map[string]any{"device": device.Name}, nil
}

// open starts in on the device and returns at once.
func (s *castSession) open(in castRequest) {
	s.mu.Lock()
	s.load++
	load := s.load
	s.req = in
	s.state, s.err, s.note = "connecting", "", ""
	s.seen, s.resting, s.position = false, false, in.Start
	s.setPausedLocked(false)
	s.fetchCheck, s.direct, s.blocked = false, false, false
	s.lost = false
	s.duration = in.Duration
	s.lastOK = time.Now()
	s.mu.Unlock()
	go func() {
		defer s.guardLoad(load)
		s.begin(s.core, load)
	}()
}

// setPausedLocked notes a pause or its end. Called with mu held.
func (s *castSession) setPausedLocked(paused bool) {
	s.paused, s.pausedAt = paused, time.Now()
}

// guardLoad is guard for the work of one load: it also ends the load with an
// error, so the app does not wait for it.
func (s *castSession) guardLoad(load int) {
	if r := recover(); r != nil {
		notePanic("cast", r)
		s.fail(load, errors.New("something went wrong, try again"))
	}
}

func (s *castSession) stale(load int) bool {
	s.mu.Lock()
	defer s.mu.Unlock()
	return s.load != load || s.ctx.Err() != nil
}

func (s *castSession) fail(load int, err error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	if s.load != load {
		return
	}
	cast.Log("cast: " + err.Error())
	s.state, s.err = "error", castMessage(err)
}

// begin connects if needed and starts the episode.
func (s *castSession) begin(c *Core, load int) {
	s.op.Lock()
	defer s.op.Unlock()
	if s.stale(load) {
		return
	}
	s.mu.Lock()
	player := s.player
	req := s.req
	s.mu.Unlock()
	if player == nil {
		p, err := castConnect(s.device)
		if err != nil {
			s.fail(load, err)
			return
		}
		s.mu.Lock()
		s.player = p
		if bp, ok := p.(*cast.BrowserPlayer); ok {
			s.link = bp.Link()
		}
		s.mu.Unlock()
	}
	s.setState(load, "loading")
	if err := s.play(c, load, req, req.Start); err != nil {
		if s.stale(load) {
			return
		}
		s.fail(load, err)
	}
}

func (s *castSession) setState(load int, state string) {
	s.mu.Lock()
	defer s.mu.Unlock()
	if s.load == load {
		s.state = state
	}
}

// pickMode chooses how the stream reaches the device.
func pickMode(kind cast.Kind, req castRequest, ffmpeg string) string {
	if kind == cast.KindBrowser || kind == cast.KindKodi {
		// Both take subtitles beside the stream and play playlists.
		return castRelay
	}
	if ffmpeg != "" && (req.Subtitle != "" || kind == cast.KindDLNA && req.HLS || kind == cast.KindChromecast && !req.HLS && cast.VideoTypeFor(req.URL) != "video/mp4") {
		return castFFmpeg
	}
	if kind == cast.KindDLNA && req.HLS {
		return castProgressive
	}
	return castRelay
}

// play starts req on the device at start seconds.
func (s *castSession) play(c *Core, load int, req castRequest, start float64) error {
	kind := s.device.Kind
	if kind == "" {
		kind = cast.KindChromecast
	}
	ffmpeg := findFFmpeg()
	mode := pickMode(kind, req, ffmpeg)
	note := ""
	if req.Subtitle != "" && mode != castFFmpeg && kind != cast.KindBrowser && kind != cast.KindKodi {
		note = "Subtitles need ffmpeg on this computer to cast here, so this plays without them."
	}
	s.stopRemux()
	switch mode {
	case castFFmpeg:
		return s.playFFmpeg(c, load, req, start, ffmpeg)
	default:
		relay, err := s.ensureRelay(c)
		if err != nil {
			return err
		}
		stream := relay.Serve(req.URL, req.Headers, req.Audio)
		media := cast.Media{Title: req.Title, Start: start}
		subtitles := ""
		if req.Subtitle != "" && (kind == cast.KindBrowser || kind == cast.KindKodi) {
			if vtt, err := fetchSubtitlesVTT(s.ctx, c, req); err == nil {
				subtitles = relay.SetSubtitles(vtt)
			} else {
				cast.Log("cast: subtitles failed: " + err.Error())
				note = "The subtitles could not be loaded, so this plays without them."
			}
		}
		media.Subtitles = subtitles
		offset, pending := 0.0, -1.0
		switch {
		case mode == castProgressive:
			from, err := relay.ProgressiveStart(s.ctx, start)
			if err != nil {
				return err
			}
			media.URL = stream.Progressive
			if from > 0 {
				media.URL += "?from=" + strconv.FormatFloat(from, 'f', 3, 64)
			}
			media.ContentType = "video/mp2t"
			media.Start = 0
			offset = from
		case req.HLS:
			media.URL = stream.Playlist
			media.ContentType = cast.HLSContentType
		default:
			media.URL = stream.File
			media.ContentType = cast.VideoTypeFor(req.URL)
		}
		if mode != castProgressive && start > 0 && (kind == cast.KindDLNA || kind == cast.KindKodi) {
			// These start at the top and are moved once they play.
			pending, media.Start = start, 0
		}
		if req.HLS && req.Duration <= 0 {
			go func() {
				defer guard("cast")
				ctx, cancel := context.WithTimeout(s.ctx, 20*time.Second)
				defer cancel()
				if d := relay.Duration(ctx); d > 0 {
					s.mu.Lock()
					if s.load == load && s.duration <= 0 {
						s.duration = d
					}
					s.mu.Unlock()
				}
			}()
		}
		if s.stale(load) {
			return nil
		}
		if err := s.player.PlayMedia(media); err != nil {
			return err
		}
		s.mu.Lock()
		if s.load == load {
			s.mode, s.offset, s.pending, s.note = mode, offset, pending, note
			s.subsVTT = subtitles
			s.lastOK = time.Now()
			s.playedAt = time.Now()
			s.fetchCheck = !relay.Fetched()
		}
		s.mu.Unlock()
		return nil
	}
}

func (s *castSession) ensureRelay(c *Core) (*cast.Relay, error) {
	s.mu.Lock()
	relay := s.relay
	s.mu.Unlock()
	if relay != nil {
		return relay, nil
	}
	// No overall timeout: a whole file is read for as long as it plays.
	client := &http.Client{Transport: c.transport}
	// The fixed port is the one a firewall rule can allow; another app
	// holding it still leaves a cast that works wherever nothing blocks it.
	relay, err := cast.NewRelay(client, cast.DefaultStreamPort)
	if err != nil {
		cast.Log("cast: stream port busy, using a random one: " + err.Error())
		relay, err = cast.NewRelay(client, 0)
	}
	if err != nil {
		return nil, err
	}
	s.mu.Lock()
	s.relay = relay
	s.mu.Unlock()
	return relay, nil
}

// playFFmpeg rebuilds the stream from start with ffmpeg, subtitles burned in,
// and serves it from a scratch folder.
func (s *castSession) playFFmpeg(c *Core, load int, req castRequest, start float64, ffmpeg string) error {
	s.mu.Lock()
	if s.dir == "" {
		dir, err := os.MkdirTemp("", "otakase-cast-")
		if err != nil {
			s.mu.Unlock()
			return err
		}
		s.dir = dir
	}
	s.gen++
	dir, gen := s.dir, s.gen
	s.mu.Unlock()
	out := filepath.Join(dir, strconv.Itoa(gen))
	if err := os.MkdirAll(out, 0o700); err != nil {
		return err
	}
	source, headers := req.URL, req.Headers
	if req.HLS && req.Audio != "" {
		// ffmpeg takes the sound marked as default. The relay leaves it only
		// the one to hear.
		relay, err := s.ensureRelay(c)
		if err != nil {
			return err
		}
		source, headers = relay.Serve(req.URL, req.Headers, req.Audio).Playlist, nil
	}
	subtitles := ""
	note := ""
	if req.Subtitle != "" {
		name, err := fetchSubtitleFile(s.ctx, c, req, out)
		if err != nil {
			cast.Log("cast: subtitles failed: " + err.Error())
			note = "The subtitles could not be loaded, so this plays without them."
		} else {
			subtitles = name
		}
	}
	var args []string
	if subtitles == "" && start <= 0 {
		args = cast.BuildRemuxArgs(source, headers)
	} else {
		enc := cast.ChooseEncoder(ffmpeg, cast.DefaultRenderNode, func(e cast.Encoder) error {
			return cast.ProbeEncoder(ffmpeg, e)
		}, func(p string) bool { _, err := os.Stat(p); return err == nil })
		args = cast.BuildBurnArgs(source, subtitles, enc, start, headers)
	}
	remux, err := cast.StartFFmpeg(ffmpeg, args, out)
	if err != nil {
		return err
	}
	s.mu.Lock()
	s.remux = remux
	s.mu.Unlock()
	if err := awaitPlaylist(s.ctx, remux, out); err != nil {
		return err
	}
	s.mu.Lock()
	if s.server == nil {
		server, err := cast.NewServerOnPort(dir, cast.DefaultRebuildPort)
		if err != nil {
			cast.Log("cast: rebuild port busy, using a random one: " + err.Error())
			server, err = cast.NewServer(dir)
		}
		if err != nil {
			s.mu.Unlock()
			return err
		}
		s.server = server
	}
	server := s.server
	s.mu.Unlock()
	if s.stale(load) {
		return nil
	}
	if req.Duration <= 0 {
		go func() {
			defer guard("cast")
			s.probeDuration(load, ffmpeg, req)
		}()
	}
	if err := s.player.PlayMedia(cast.Media{URL: playURL(s.device, server.URL(strconv.Itoa(gen)+"/"+cast.PlaylistName)), ContentType: contentTypeFor(s.device), Title: req.Title}); err != nil {
		return err
	}
	s.mu.Lock()
	if s.load == load {
		s.mode, s.offset, s.pending, s.note = castFFmpeg, start, -1, note
		s.lastOK = time.Now()
		s.playedAt = time.Now()
		s.fetchCheck = !server.Fetched()
	}
	s.mu.Unlock()
	return nil
}

// playURL is the address a device plays an ffmpeg stream from: a DLNA
// renderer takes the joined transport stream served beside the playlist.
func playURL(d cast.Device, playlist string) string {
	if d.Kind == cast.KindDLNA {
		return strings.TrimSuffix(playlist, cast.PlaylistName) + cast.ProgressiveName
	}
	return playlist
}

func contentTypeFor(d cast.Device) string {
	if d.Kind == cast.KindDLNA {
		return "video/mp2t"
	}
	return cast.HLSContentType
}

func awaitPlaylist(ctx context.Context, remux *cast.Remux, dir string) error {
	deadline := time.Now().Add(90 * time.Second)
	playlist := filepath.Join(dir, cast.PlaylistName)
	for time.Now().Before(deadline) {
		if segments, _ := cast.ReadPlaylist(playlist); len(segments) > 0 {
			return nil
		}
		select {
		case <-ctx.Done():
			return ctx.Err()
		case <-remux.Done():
			if err := remux.Err(); err != nil {
				return err
			}
			if segments, _ := cast.ReadPlaylist(playlist); len(segments) > 0 {
				return nil
			}
			return errors.New("ffmpeg ended before the stream started")
		case <-time.After(200 * time.Millisecond):
		}
	}
	return errors.New("the stream did not start within 90 seconds")
}

func (s *castSession) probeDuration(load int, ffmpeg string, req castRequest) {
	ffprobe, err := cast.FFprobePathFor(ffmpeg)
	if err != nil {
		return
	}
	seconds, err := cast.ProbeDuration(ffprobe, req.URL, req.Headers)
	if err != nil {
		return
	}
	s.mu.Lock()
	defer s.mu.Unlock()
	if s.load == load && s.duration <= 0 {
		s.duration = seconds
	}
}

func (s *castSession) stopRemux() {
	s.mu.Lock()
	remux := s.remux
	s.remux = nil
	s.mu.Unlock()
	if remux != nil {
		remux.Stop()
	}
}

// close ends the cast and lets the device go.
func (s *castSession) close() {
	s.cancel()
	s.op.Lock()
	defer s.op.Unlock()
	s.stopRemux()
	s.mu.Lock()
	player, relay, server, dir := s.player, s.relay, s.server, s.dir
	s.player, s.relay, s.server, s.dir = nil, nil, nil, ""
	s.state = "stopped"
	s.mu.Unlock()
	if player != nil {
		_ = player.Stop()
	}
	if relay != nil {
		_ = relay.Close()
	}
	if server != nil {
		_ = server.Close()
	}
	if dir != "" {
		os.RemoveAll(dir)
	}
}

func (k *caster) current() *castSession {
	k.mu.Lock()
	defer k.mu.Unlock()
	return k.session
}

// status asks the device where it is. While the device is being connected
// to or the stream rebuilt, it answers from what is known.
func (k *caster) status() any {
	s := k.current()
	if s == nil {
		return map[string]any{"active": false}
	}
	if s.op.TryLock() {
		s.poll()
		s.op.Unlock()
	}
	s.mu.Lock()
	defer s.mu.Unlock()
	out := map[string]any{
		"active":   s.state != "stopped",
		"device":   s.device.Name,
		"kind":     s.device.Kind.Label(),
		"state":    s.state,
		"position": s.position,
		"duration": s.duration,
		"paused":   s.paused,
		"load":     s.load,
		"mode":     s.mode,
	}
	if s.device.Kind == "" {
		out["kind"] = cast.KindChromecast.Label()
	}
	if s.volume >= 0 {
		out["volume"] = s.volume
	}
	if s.note != "" {
		out["note"] = s.note
	}
	if s.err != "" {
		out["error"] = s.err
	}
	if s.blocked {
		out["blocked"] = true
		if s.canAllow {
			out["can_allow"] = true
		}
	}
	if s.link != "" {
		out["link"] = s.link
		out["viewers"] = cast.BrowserViewers()
	}
	return out
}

// poll reads the device once. Called with op held.
func (s *castSession) poll() {
	s.mu.Lock()
	player, state, load, lost := s.player, s.state, s.load, s.lost
	s.mu.Unlock()
	if player == nil || state == "error" && !lost || state == "stopped" || state == "connecting" || state == "ended" {
		return
	}
	p, err := player.Progress()
	s.mu.Lock()
	defer s.mu.Unlock()
	if s.load != load {
		return
	}
	if err != nil {
		if time.Since(s.lastOK) > castStatusGone {
			s.state, s.err, s.lost = "error", castMessage(err), true
		}
		return
	}
	s.lastOK = time.Now()
	if s.lost {
		// A TV that only stopped answering for a while plays on.
		s.lost, s.err = false, ""
		s.state = "playing"
	}
	s.volume = player.Volume()
	if p.Settling {
		return
	}
	if !s.seen && s.fetchCheck {
		if s.fetchedLocked() {
			s.fetchCheck = false
		} else if time.Since(s.playedAt) > castNoFetchGrace {
			s.fetchCheck = false
			s.unreachableLocked(load)
			return
		}
	}
	if s.seen && !p.Buffering && time.Since(s.pausedAt) > castPauseSettles {
		// Paused or played on with the TV's own remote. A device that never
		// says it is paused is only taken for playing once it moves.
		if p.Paused && !s.paused {
			s.setPausedLocked(true)
		} else if !p.Paused && s.paused && s.offset+p.Position-s.position > 0.5 {
			s.setPausedLocked(false)
		}
	}
	// A TV that gives up a paused picture by itself rests just the same.
	if s.seen && s.paused && s.burnsIn() && (p.Idle || time.Since(s.pausedAt) > castRestAfter) {
		go func() {
			defer guard("cast")
			s.rest(load)
		}()
		return
	}
	if p.Idle {
		if s.seen {
			s.state = "ended"
		} else if s.gaveUpLocked() {
			s.state = "error"
			if s.blocked {
				s.err = castBlockedMessage
			} else {
				s.err = "The device could not play this stream. Try another copy."
			}
		}
		return
	}
	if p.Position > 0 || p.Buffering {
		s.seen = true
	}
	if p.Duration > 0 && (s.mode == castRelay || s.duration <= 0) && p.Duration > s.duration {
		s.duration = p.Duration
	}
	if p.Position > 0 {
		s.position = s.offset + p.Position
	}
	switch {
	case !s.seen:
		s.state = "loading"
	case p.Buffering:
		s.state = "buffering"
	case s.paused:
		s.state = "paused"
	default:
		s.state = "playing"
	}
	if s.pending >= 0 && s.seen && !p.Buffering {
		target := s.pending
		s.pending = -1
		go func() {
			defer guard("cast")
			if err := player.SeekToTime(target); err != nil {
				cast.Log("cast: could not move to the resume point: " + err.Error())
			}
		}()
	}
}

// burnsIn reports whether a paused picture stands on the device for as long as
// this app holds it. Kodi dims itself, and the browser page covers its own.
func (s *castSession) burnsIn() bool {
	kind := s.device.Kind
	return kind == "" || kind == cast.KindChromecast || kind == cast.KindDLNA
}

// rest takes a paused picture off the TV, which goes back to its own screens.
// The episode's place is kept for when the viewer plays on.
func (s *castSession) rest(load int) {
	s.op.Lock()
	defer s.op.Unlock()
	s.mu.Lock()
	player := s.player
	if s.load != load || !s.paused || player == nil {
		s.mu.Unlock()
		return
	}
	s.player, s.resting = nil, true
	s.state, s.note = "paused", castRestNote
	s.mu.Unlock()
	cast.Log("cast: " + s.device.Name + " rests from the paused picture")
	s.stopRemux()
	if err := player.Stop(); err != nil {
		cast.Log("cast: could not let the device rest: " + err.Error())
	}
}

// fetchedLocked reports whether the device has asked this machine for the
// current stream. Called with mu held.
func (s *castSession) fetchedLocked() bool {
	switch {
	case s.mode == castFFmpeg && s.server != nil:
		return s.server.Fetched()
	case s.relay != nil:
		return s.relay.Fetched()
	}
	return true
}

// gaveUpLocked reports whether a device back at idle without ever playing
// has given up on the stream rather than still opening it. Only a
// Chromecast says idle for that alone. Called with mu held.
func (s *castSession) gaveUpLocked() bool {
	kind := s.device.Kind
	return (kind == "" || kind == cast.KindChromecast) && !s.fetchCheck &&
		!s.playedAt.IsZero() && time.Since(s.playedAt) > castIdleGrace
}

// directOK reports whether req can go to the device straight from its
// source: nothing on the way needs headers the device cannot send, or
// subtitles this machine would serve.
func directOK(kind cast.Kind, mode string, req castRequest) bool {
	if kind == cast.KindBrowser || mode != castRelay || req.Subtitle != "" {
		return false
	}
	for name := range req.Headers {
		if !strings.EqualFold(name, "User-Agent") {
			return false
		}
	}
	return true
}

// unreachableLocked handles a device that took the load and never fetched
// the stream: most often a firewall on this machine. It hands the device the
// source itself when nothing needs this machine in between, and otherwise
// reports the cast blocked. Called with mu held.
func (s *castSession) unreachableLocked(load int) {
	s.blocked = true
	s.canAllow = cast.Firewall() != ""
	cast.Log("cast: " + s.device.Name + " never fetched the stream from this computer")
	kind := s.device.Kind
	if kind == "" {
		kind = cast.KindChromecast
	}
	if s.direct || !directOK(kind, s.mode, s.req) {
		s.state, s.err = "error", castBlockedMessage
		return
	}
	s.direct = true
	s.playedAt = time.Now()
	req, player, start := s.req, s.player, s.position
	go func() {
		defer guard("cast")
		s.op.Lock()
		defer s.op.Unlock()
		if s.stale(load) {
			return
		}
		media := cast.Media{URL: req.URL, Title: req.Title, Start: start}
		if req.HLS {
			media.ContentType = cast.HLSContentType
		} else {
			media.ContentType = cast.VideoTypeFor(req.URL)
		}
		if kind == cast.KindDLNA || kind == cast.KindKodi {
			media.Start = 0
		}
		cast.Log("cast: sending the stream straight from its source")
		if err := player.PlayMedia(media); err != nil {
			s.fail(load, err)
			return
		}
		s.mu.Lock()
		if s.load == load {
			s.offset = 0
			if kind == cast.KindDLNA || kind == cast.KindKodi {
				s.pending = start
			}
			s.playedAt = time.Now()
			s.lastOK = time.Now()
		}
		s.mu.Unlock()
	}()
}

func (k *caster) control(in castRequest) (any, error) {
	s := k.current()
	if s == nil {
		return nil, castRefusal("Nothing is being cast.")
	}
	switch in.Action {
	case "stop":
		k.mu.Lock()
		if k.session == s {
			k.session = nil
		}
		k.mu.Unlock()
		s.close()
		return map[string]any{"stopped": true}, nil
	case "pause", "play", "volume", "seek":
	default:
		return nil, castRefusal("Unknown cast action.")
	}
	s.mu.Lock()
	player, resting, wake := s.player, s.resting, s.req
	wake.Start, wake.Duration = s.position, s.duration
	s.mu.Unlock()
	if resting {
		switch in.Action {
		case "seek":
			wake.Start = max(in.Value, 0)
			s.open(wake)
		case "play":
			s.open(wake)
		}
		return map[string]any{"ok": true}, nil
	}
	if player == nil {
		return nil, castRefusal("The device is still connecting.")
	}
	var err error
	switch in.Action {
	case "pause":
		err = player.Pause()
		if err == nil {
			s.mu.Lock()
			s.setPausedLocked(true)
			s.state = "paused"
			s.mu.Unlock()
		}
	case "play":
		err = player.Unpause()
		if err == nil {
			s.mu.Lock()
			s.setPausedLocked(false)
			s.mu.Unlock()
		}
	case "volume":
		err = player.SetVolume(min(max(in.Value, 0), 1))
		if err == nil {
			s.mu.Lock()
			s.volume = min(max(in.Value, 0), 1)
			s.mu.Unlock()
		}
	case "seek":
		go func() {
			defer guard("cast")
			s.seek(max(in.Value, 0))
		}()
	}
	if err != nil {
		return nil, err
	}
	return map[string]any{"ok": true}, nil
}

// seek moves the device. A stream that was rebuilt or joined is rebuilt from
// the target; a playlist passed through is seeked by the device itself.
func (s *castSession) seek(target float64) {
	s.op.Lock()
	defer s.op.Unlock()
	s.mu.Lock()
	mode, req, player, paused := s.mode, s.req, s.player, s.paused
	if s.duration > 0 {
		target = min(target, s.duration-1)
	}
	s.position = target
	s.mu.Unlock()
	if player == nil {
		return
	}
	if mode == castRelay {
		if err := player.SeekToTime(target); err != nil {
			cast.Log("cast: seek failed: " + err.Error())
			return
		}
		if paused {
			// Some devices play on after a seek and some stay paused. A stream
			// rebuilt at the target plays, so they all do.
			if err := player.Unpause(); err != nil {
				cast.Log("cast: could not play on after the seek: " + err.Error())
				return
			}
			s.mu.Lock()
			s.setPausedLocked(false)
			s.mu.Unlock()
		}
		return
	}
	s.mu.Lock()
	s.load++
	load := s.load
	s.seen, s.state = false, "loading"
	s.setPausedLocked(false)
	s.mu.Unlock()
	if err := s.play(s.core, load, req, target); err != nil && !s.stale(load) {
		s.fail(load, err)
	}
}

// browserCommand answers a press on the browser page.
func (k *caster) browserCommand(command string) {
	s := k.current()
	if s == nil {
		return
	}
	s.mu.Lock()
	paused, position, volume := s.paused, s.position, s.volume
	s.mu.Unlock()
	if volume < 0 {
		volume = 1
	}
	var in castRequest
	switch command {
	case "toggle":
		in.Action = "pause"
		if paused {
			in.Action = "play"
		}
	case "back":
		in.Action, in.Value = "seek", position-10
	case "forward":
		in.Action, in.Value = "seek", position+30
	case "volup":
		in.Action, in.Value = "volume", volume+0.1
	case "voldown":
		in.Action, in.Value = "volume", volume-0.1
	case "stop":
		in.Action = "stop"
	default:
		return
	}
	_, _ = k.control(in)
}

// closeCast ends any cast, for Core.Close.
func (k *caster) closeCast() {
	k.mu.Lock()
	s := k.session
	k.session = nil
	k.mu.Unlock()
	if s != nil {
		s.close()
	}
}

func fetchSubtitles(ctx context.Context, c *Core, req castRequest) ([]byte, error) {
	body, err := readSubtitle(ctx, &http.Client{Transport: subtitleTransport(c)}, req.Subtitle, req.Headers)
	return cast.RepairWebVTT(body), err
}

func fetchSubtitlesVTT(ctx context.Context, c *Core, req castRequest) ([]byte, error) {
	body, err := fetchSubtitles(ctx, c, req)
	if err != nil {
		return nil, err
	}
	return subtitlesToVTT(body)
}

// fetchSubtitleFile saves the subtitles in dir for ffmpeg and returns the
// file's name, which says their format.
func fetchSubtitleFile(ctx context.Context, c *Core, req castRequest, dir string) (string, error) {
	body, err := fetchSubtitles(ctx, c, req)
	if err != nil {
		return "", err
	}
	name := "subtitles" + subtitleExtension(body)
	return name, os.WriteFile(filepath.Join(dir, name), body, 0o600)
}
