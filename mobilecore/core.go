// Package mobilecore is the JSON boundary used by the Android spike.
// Only this package is bound with gomobile. Provider and HTTP types stay in Go.
package mobilecore

import (
	"context"
	"encoding/json"
	"errors"
	"io"
	"maps"
	"net/http"
	"strconv"
	"strings"
	"sync"
	"sync/atomic"
	"time"
	"unicode"

	"github.com/thexykril/otakase/internal/cast"
	"github.com/thexykril/otakase/internal/dnsfallback"
	"github.com/thexykril/otakase/internal/providerhost"
	"github.com/thexykril/otakase/internal/providers"
	"github.com/thexykril/otakase/internal/providers/anikoto"
	"github.com/thexykril/otakase/internal/providers/animex"
	"github.com/thexykril/otakase/internal/providers/anizone"
	"github.com/thexykril/otakase/internal/providers/kickassanime"
	"github.com/thexykril/otakase/internal/providers/megavid"
	"github.com/thexykril/otakase/internal/providers/nyaa"
	"github.com/thexykril/otakase/internal/providers/reanime"
	"github.com/thexykril/otakase/internal/torrentstream"
)

// providerNames is the order sources are offered in. The torrent source comes
// last, as in the CLI: it needs peers before the first frame.
var providerNames = []string{"anikoto", "megavid", "animex", "kickassanime", "anizone", "reanime", "nyaa"}

// adultProviderNames carry only 18+ titles. The app asks them for an 18+ show
// when the viewer's AniList allows 18+ content, and never otherwise.
var adultProviderNames = []string{"sukebei"}

const requestTimeout = 90 * time.Second
const maxRequests = 16

var hooksOnce sync.Once
var errSelectionRequired = errors.New("selection required")

// Core owns outstanding requests. Create one per Android engine and Close it
// when the engine is detached. Start/Result/Cancel are safe across threads.
// Never import this package into the desktop CLI or bot: it owns providerhost.
type Core struct {
	mu        sync.Mutex
	next      int64
	closed    bool
	relays    []func()
	tasks     map[int64]*task
	transport http.RoundTripper
	timeout   time.Duration
	// cacheDir holds torrent downloads; empty means the system temp dir.
	cacheDir string
	torrent  *torrentstream.BotStream
	// caster runs the cast_* operations; see cast.go.
	caster caster
	// downloads are the files being saved for watching offline.
	downloads downloadSet
	// presence is the viewer's Discord status on desktop.
	presence presence
}

type task struct {
	ctx     context.Context
	cancel  context.CancelFunc
	result  chan string
	claimed bool
}

type request struct {
	Version   int    `json:"version"`
	Operation string `json:"operation"`
	Provider  string `json:"provider"`
	Query     string `json:"query"`
	ShowID    string `json:"show_id"`
	Episode   int    `json:"episode"`
	Mode      string `json:"mode"`
	// Titles, MalID, AnilistID and Episodes describe the tracker entry a
	// match request looks for.
	Titles    []string `json:"titles"`
	MalID     int      `json:"mal_id"`
	AnilistID int      `json:"anilist_id"`
	Episodes  int      `json:"episodes"`
	// Quality is the resolution a torrent source tries first, e.g. 720.
	// Zero takes the best release.
	Quality int `json:"quality"`
	// Sort and Page pick a page of a source's own catalog.
	Sort string `json:"sort"`
	Page int    `json:"page"`
	// Cast describes a cast_* operation.
	Cast     *castRequest             `json:"cast"`
	Subtitle *subtitleDownloadRequest `json:"subtitle"`
	// Enabled turns the dns_fallback operation's workaround on or off.
	Enabled *bool `json:"enabled,omitempty"`
	// Clear removes the saved reports after crash_report reads them.
	Clear bool `json:"clear,omitempty"`
}

type apiError struct {
	Code      string `json:"code"`
	Message   string `json:"message"`
	Retryable bool   `json:"retryable"`
}

type response struct {
	Version int       `json:"version"`
	Data    any       `json:"data,omitempty"`
	Error   *apiError `json:"error,omitempty"`
}

type show struct {
	ID    string `json:"id"`
	Title string `json:"title"`
	Label string `json:"label"`
}

type subtitle struct {
	URL      string `json:"url"`
	Language string `json:"language"`
	Label    string `json:"label"`
}

type stream struct {
	URL       string            `json:"url"`
	Headers   map[string]string `json:"headers"`
	Referrer  string            `json:"referrer"`
	HLS       bool              `json:"hls"`
	Subtitle  string            `json:"subtitle"`
	Subtitles []subtitle        `json:"subtitles"`
	// Torrent marks a stream that downloads while it plays; its progress
	// is available from the torrent operation.
	Torrent bool `json:"torrent,omitempty"`
	// signed marks a stream whose host wants its query on every address
	// (movies.Stream.SignedQuery); it always plays through a relay.
	signed bool
}

// NewCore sets non-interactive providerhost hooks once. What sources log goes
// to the core log with its addresses cut down (upstream errors sometimes hold
// signed URLs); nothing is printed.
func NewCore() *Core {
	hooksOnce.Do(func() {
		limitMemory()
		useDeviceRoots()
		// Sources and the hosts their videos come from are looked up past
		// a network's DNS block.
		dnsfallback.Install(http.DefaultTransport)
		cast.Panicked = notePanic
		providerhost.HTTPClient = func() *http.Client { return &http.Client{Timeout: requestTimeout} }
		providerhost.Log = func(line string) { logLine("source", "%s", line) }
		cast.Log = castLogLine
		providerhost.Out = func(string) {}
		providerhost.PromptSelect = func([]providerhost.PromptOption) (providerhost.PromptOption, error) {
			return providerhost.PromptOption{}, errSelectionRequired
		}
		providerhost.CurrentSubStyle = func() string { return "soft" }
		providerhost.PersistSubStylePreference = func(string) error { return errSelectionRequired }
	})
	return &Core{tasks: make(map[int64]*task), transport: &dnsfallback.Transport{Base: http.DefaultTransport}, timeout: requestTimeout}
}

// Start schedules a JSON request and returns its cancellation handle. Zero
// means the core is closed or the outstanding-request limit was reached.
// Call Result once for every handle, including after Cancel.
func (c *Core) Start(input string) int64 {
	c.mu.Lock()
	defer c.mu.Unlock()
	if c.closed || len(c.tasks) >= maxRequests {
		return 0
	}
	c.next++
	id := c.next
	timeout := c.timeout
	if isTorrentResolve(input) {
		timeout = max(timeout, torrentRequestTimeout)
	}
	ctx, cancel := context.WithTimeout(context.Background(), timeout)
	t := &task{ctx: ctx, cancel: cancel, result: make(chan string, 1)}
	c.tasks[id] = t
	go answerGuarded(t.result, input, func() string { return c.execute(ctx, input) })
	return id
}

// answerGuarded sends run's answer to result. A source that changed its
// pages can trip the code reading them; that request is answered with an
// error instead of closing the app.
func answerGuarded(result chan<- string, input string, run func() string) {
	defer func() {
		if r := recover(); r != nil {
			notePanic(peekOperation(input), r)
			result <- failure("internal", "Something went wrong. Try again.", true)
		}
	}()
	result <- run()
}

// Result waits for a single request off the Android UI thread. Cancellation
// returns promptly even while a provider is unwinding its fallback loop.
func (c *Core) Result(id int64) string {
	c.mu.Lock()
	t, ok := c.tasks[id]
	if !ok || t.claimed {
		c.mu.Unlock()
		return failure("invalid_handle", "Unknown or already collected request.", false)
	}
	t.claimed = true
	c.mu.Unlock()
	defer func() { t.cancel(); c.mu.Lock(); delete(c.tasks, id); c.mu.Unlock() }()
	select {
	case value := <-t.result:
		if t.ctx.Err() != nil {
			return contextFailure(t.ctx.Err())
		}
		return value
	case <-t.ctx.Done():
		return contextFailure(t.ctx.Err())
	}
}

// Cancel stops the request and its in-flight HTTP requests. Result still
// needs collecting so the handle is released.
func (c *Core) Cancel(id int64) {
	c.mu.Lock()
	defer c.mu.Unlock()
	if t := c.tasks[id]; t != nil {
		t.cancel()
	}
}

// Close cancels all outstanding work. No new request is accepted afterwards.
func (c *Core) Close() {
	c.mu.Lock()
	c.closed = true
	for _, t := range c.tasks {
		t.cancel()
	}
	stops := c.relays
	c.relays = nil
	c.mu.Unlock()
	for _, stop := range stops {
		stop()
	}
	c.caster.closeCast()
	c.downloads.cancelAll()
	c.presence.clear()
}

// StopPlayback releases loopback relays after a player stops or changes source.
func (c *Core) StopPlayback() {
	c.mu.Lock()
	stops := c.relays
	c.relays = nil
	c.mu.Unlock()
	for _, stop := range stops {
		stop()
	}
}

// keepRelays adds relays to the ones in use. A resolve runs while another
// copy plays (the other audio lookup, a download, the next episode), so it
// must not close the relay the player is reading from; StopPlayback, which
// the player calls before it looks for a new copy, releases them all.
func (c *Core) keepRelays(stops []func()) bool {
	if len(stops) == 0 {
		return true
	}
	c.mu.Lock()
	if c.closed {
		c.mu.Unlock()
		for _, stop := range stops {
			stop()
		}
		return false
	}
	c.relays = append(c.relays, stops...)
	c.mu.Unlock()
	return true
}

func (c *Core) replaceRelays(stops []func()) bool {
	c.mu.Lock()
	if c.closed {
		c.mu.Unlock()
		for _, stop := range stops {
			stop()
		}
		return false
	}
	old := c.relays
	c.relays = stops
	c.mu.Unlock()
	for _, stop := range old {
		stop()
	}
	return true
}

func contextFailure(err error) string {
	if errors.Is(err, context.DeadlineExceeded) {
		return failure("timeout", "Provider request timed out.", true)
	}
	return failure("cancelled", "Request cancelled.", false)
}

func failure(code, message string, retryable bool) string {
	return encode(response{Version: 1, Error: &apiError{Code: code, Message: message, Retryable: retryable}})
}

func encode(value response) string {
	b, err := json.Marshal(value)
	if err != nil {
		return `{"version":1,"error":{"code":"internal","message":"Response encoding failed.","retryable":false}}`
	}
	return string(b)
}

func (c *Core) execute(ctx context.Context, input string) string {
	if len(input) > 16<<10 {
		return failure("invalid_request", "Request exceeds 16 KiB.", false)
	}
	if op := peekOperation(input); isExtraOperation(op) {
		return c.executeExtra(ctx, input)
	} else if isExtrasOperation(op) {
		return c.executeExtras(ctx, input)
	}
	var req request
	dec := json.NewDecoder(strings.NewReader(input))
	dec.DisallowUnknownFields()
	if err := dec.Decode(&req); err != nil {
		return failure("invalid_request", "Invalid JSON request.", false)
	}
	if err := dec.Decode(new(any)); err != io.EOF {
		return failure("invalid_request", "Expected one JSON object.", false)
	}
	if req.Version != 1 {
		return failure("invalid_request", "Use version 1.", false)
	}
	if req.Operation == "stop" {
		c.StopPlayback()
		return encode(response{Version: 1, Data: map[string]bool{"stopped": true}})
	}
	if req.Operation == "dns_fallback" {
		if req.Enabled != nil {
			dnsfallback.Default().SetEnabled(*req.Enabled)
		}
		r := dnsfallback.Default()
		return encode(response{Version: 1, Data: map[string]any{"enabled": r.Enabled(), "blocked_hosts": r.BlockedHosts()}})
	}
	if req.Operation == "free_memory" {
		freeMemory()
		return encode(response{Version: 1, Data: map[string]bool{"freed": true}})
	}
	if req.Operation == "crash_report" {
		return encode(response{Version: 1, Data: readCrashReport(req.Clear)})
	}
	if req.Operation == "core_log" {
		return encode(response{Version: 1, Data: map[string]string{"log": readCoreLog()}})
	}
	if req.Operation == "root_certificates" {
		return encode(response{Version: 1, Data: map[string]string{"pem": bundledRootsPEM()}})
	}
	if req.Operation == "subtitle_download" {
		return c.downloadSubtitle(ctx, req.Subtitle)
	}
	if strings.HasPrefix(req.Operation, "cast_") {
		return c.castOperation(ctx, req)
	}
	if req.Operation == "providers" {
		return encode(response{Version: 1, Data: map[string]any{"providers": providerNames, "adult": adultProviderNames}})
	}
	if req.Operation == "torrent" {
		return encode(response{Version: 1, Data: c.torrentProgress()})
	}
	if req.Mode != "sub" && req.Mode != "dub" {
		return failure("invalid_request", "Use mode sub or dub.", false)
	}
	transport := &requestTransport{ctx: ctx, base: c.transport}
	client := &http.Client{Transport: transport, Timeout: requestTimeout}
	searcher, ok := newProvider(req.Provider, client)
	if !ok {
		return failure("unsupported_provider", "Unknown source.", false)
	}
	if req.Operation == "catalog" {
		lister, ok := searcher.(providers.Cataloguer)
		if !ok {
			return failure("unsupported_provider", "This source has no catalog.", false)
		}
		if len(req.Query) > 300 || req.Page < 0 || req.Page > 1000 {
			return failure("invalid_request", "Ask for a page from 1 to 1000.", false)
		}
		entries, err := lister.Catalog(req.Sort, req.Query, max(req.Page, 1))
		if ctx.Err() != nil {
			return contextFailure(ctx.Err())
		}
		if err != nil {
			logLine("source", "%s catalog failed: %v", req.Provider, err)
			return failure("provider_error", "Source request failed ("+describeSourceFailure(ctx, err)+").", true)
		}
		if entries == nil {
			entries = []providers.CatalogEntry{}
		}
		return encode(response{Version: 1, Data: map[string]any{"shows": entries}})
	}
	p, hints := searcher.(providers.HintResolver)
	torrentSource, isTorrent := searcher.(*nyaa.Provider)
	if !hints && !isTorrent {
		return failure("unsupported_provider", "Source cannot resolve streams.", false)
	}
	var data any
	var err error
	switch req.Operation {
	case "search":
		if strings.TrimSpace(req.Query) == "" || len(req.Query) > 300 {
			return failure("invalid_request", "Enter a search query of 1 to 300 bytes.", false)
		}
		var options []providers.SelectionOption
		options, err = searcher.SearchAnime(req.Query, req.Mode)
		shows := make([]show, 0, len(options))
		for _, v := range options {
			shows = append(shows, show{ID: v.Key, Title: v.Title, Label: v.Label})
		}
		data = map[string]any{"shows": shows}
	case "episodes":
		if !validShowID(req.ShowID) {
			return failure("invalid_request", "A show id is required.", false)
		}
		var episodes []string
		episodes, err = searcher.EpisodesList(req.ShowID, req.Mode)
		data = map[string]any{"episodes": episodes}
	case "resolve":
		if !validShowID(req.ShowID) || req.Episode <= 0 || req.Episode > 10000 {
			return failure("invalid_request", "A show id and positive episode are required.", false)
		}
		if isTorrent {
			var streams []stream
			streams, err = c.resolveTorrent(ctx, torrentSource, req)
			if errors.Is(err, errPlaybackClosed) {
				return failure("cancelled", "Playback closed.", false)
			}
			data = map[string]any{"streams": streams}
			break
		}
		var urls []string
		var hints map[string]providers.StreamPlaybackHint
		urls, hints, err = p.GetEpisodeURLForModeWithHints(providers.PlaybackConfig{SubOrDub: req.Mode, SubStyle: "soft"}, req.ShowID, req.Episode, req.Mode)
		streams := make([]stream, 0, len(urls))
		relayStops := []func(){}
		var lastRelayErr error
		for _, u := range urls {
			h := hints[u]
			if h.FlixCloudKey != "" {
				local, stop, relayErr := reanime.StartRelay(u, h.FlixCloudKey, &http.Client{Transport: c.transport, Timeout: 40 * time.Second})
				if relayErr != nil {
					lastRelayErr = relayErr
					continue
				}
				relayStops = append(relayStops, stop)
				u = local
			}
			headers := maps.Clone(h.Headers)
			if headers == nil {
				headers = make(map[string]string)
			}
			if h.Referrer != "" {
				headers["Referer"] = h.Referrer
			}
			subs := make([]subtitle, 0, len(h.Subtitles))
			for _, s := range h.Subtitles {
				subs = append(subs, subtitle{URL: s.URL, Language: s.Language, Label: s.Label})
			}
			st := stream{URL: u, Headers: headers, Referrer: h.Referrer, HLS: h.HLS || strings.Contains(strings.ToLower(u), ".m3u8"), Subtitle: h.Subtitle, Subtitles: subs}
			if stop := c.bypassBlockedHost(ctx, &st); stop != nil {
				relayStops = append(relayStops, stop)
			}
			streams = append(streams, st)
		}
		if len(streams) == 0 && err == nil {
			err = lastRelayErr
		}
		if ctx.Err() != nil || err != nil || len(streams) == 0 {
			for _, stop := range relayStops {
				stop()
			}
		} else if !c.keepRelays(relayStops) {
			return failure("cancelled", "Playback closed.", false)
		}
		if err == nil && len(streams) == 0 {
			return failure("no_stream", "Provider returned no playable streams.", true)
		}
		data = map[string]any{"streams": streams}
	case "match":
		if len(req.Titles) == 0 && req.MalID <= 0 && req.AnilistID <= 0 {
			return failure("invalid_request", "A title or tracker id is required.", false)
		}
		var found show
		found, err = matchShow(searcher, req)
		if err == nil && found.ID == "" {
			return failure("not_found", "This source does not have the show.", false)
		}
		data = map[string]any{"show": found}
	case "available":
		if len(req.Titles) == 0 && req.MalID <= 0 && req.AnilistID <= 0 {
			return failure("invalid_request", "A title or tracker id is required.", false)
		}
		var ok bool
		ok, err = available(searcher, p, isTorrent, req, transport)
		data = map[string]any{"available": ok}
	case "skip":
		if !validShowID(req.ShowID) || req.Episode <= 0 || req.Episode > 10000 {
			return failure("invalid_request", "A show id and positive episode are required.", false)
		}
		ranger, ok := searcher.(providers.SkipRanger)
		if !ok {
			data = map[string]any{"intro": []int{}, "outro": []int{}}
			break
		}
		var intro, outro []int
		intro, outro, err = ranger.SkipRange(req.ShowID, req.Mode, req.Episode)
		if err != nil {
			// Skip times are a convenience; a source without them for this
			// episode is not an error the viewer needs to see.
			logLine("source", "%s skip times failed: %v", req.Provider, err)
			err = nil
			intro, outro = nil, nil
		}
		data = map[string]any{"intro": validRange(intro), "outro": validRange(outro)}
	default:
		return failure("invalid_request", "Unknown operation.", false)
	}
	if ctx.Err() != nil {
		return contextFailure(ctx.Err())
	}
	if err != nil {
		logLine("source", "%s %s failed (show %q, episode %d, %s): %v", req.Provider, req.Operation, req.ShowID, req.Episode, req.Mode, err)
		if errors.Is(err, errSelectionRequired) {
			return failure("selection_required", "Interactive selection is unavailable in the spike.", false)
		}
		if errors.Is(err, providerhost.ErrRateLimited) || transport.rateLimited.Load() {
			return failure("rate_limited", "Provider rate limit reached. Try again later.", true)
		}
		// The reason (timed out, connection reset, a block) shows in
		// Diagnostics under the source, as for movie sources.
		return failure("provider_error", "Source request failed ("+describeSourceFailure(ctx, err)+").", true)
	}
	return encode(response{Version: 1, Data: data})
}

// newProvider builds a fresh source. Sources that take a client get the
// request's own, so cancelling a request stops their HTTP calls; anizone and
// kickassanime use the shared providerhost client and stop at its timeout.
func newProvider(name string, client *http.Client) (providers.Provider, bool) {
	switch name {
	case "anikoto":
		return anikoto.NewWithHTTPClient(client), true
	case "megavid":
		return megavid.NewWithHTTPClient(client), true
	case "animex":
		return animex.NewWithHTTPClient(client), true
	case "reanime":
		return reanime.NewWithHTTPClient(client), true
	case "anizone":
		return &anizone.Provider{}, true
	case "nyaa":
		return nyaa.New(), true
	case "sukebei":
		return nyaa.NewSukebei(), true
	case "kickassanime":
		return &kickassanime.Provider{}, true
	}
	return nil, false
}

func validRange(r []int) []int {
	if len(r) != 2 || r[0] < 0 || r[1] <= r[0] {
		return []int{}
	}
	return r
}

// matchShow finds the source's id for a tracker entry. megavid is keyed by
// MAL id and animex by AniList id, so those need no search. Other sources are
// searched by each title in turn; a result carrying the same MAL id wins
// outright, otherwise the closest title does.
func matchShow(p providers.Provider, req request) (show, error) {
	switch {
	case p.Name() == "megavid" && req.MalID > 0:
		id := strconv.Itoa(req.MalID)
		return show{ID: id, Title: firstTitle(req.Titles, id)}, nil
	case p.Name() == "animex" && req.AnilistID > 0:
		id := strconv.Itoa(req.AnilistID)
		return show{ID: id, Title: firstTitle(req.Titles, id)}, nil
	}
	var best show
	bestScore := 0
	var lastErr error
	tried := 0
	for _, title := range req.Titles {
		title = strings.TrimSpace(title)
		if title == "" || len(title) > 300 {
			continue
		}
		if tried == 3 {
			break
		}
		tried++
		options, err := p.SearchAnime(title, req.Mode)
		if err != nil {
			lastErr = err
			continue
		}
		for _, o := range options {
			score := matchScore(o, req)
			if score > bestScore {
				bestScore = score
				best = show{ID: o.Key, Title: o.Title, Label: o.Label}
			}
		}
		if bestScore >= 100 {
			break
		}
	}
	if bestScore < 50 {
		if lastErr != nil && tried > 0 {
			return show{}, lastErr
		}
		return show{}, nil
	}
	return best, nil
}

func firstTitle(titles []string, fallback string) string {
	for _, t := range titles {
		if strings.TrimSpace(t) != "" {
			return t
		}
	}
	return fallback
}

func matchScore(o providers.SelectionOption, req request) int {
	hit, _ := o.ExtraData.(providers.SearchHit)
	if hp, ok := o.ExtraData.(*providers.SearchHit); ok && hp != nil {
		hit = *hp
	}
	if req.MalID > 0 && hit.MalID == req.MalID {
		return 100
	}
	if req.MalID > 0 && hit.MalID > 0 {
		// The source knows this result is a different show.
		return 0
	}
	name := normalizeTitle(o.Title)
	if name == "" {
		name = normalizeTitle(o.Label)
	}
	score := 0
	for _, t := range req.Titles {
		want := normalizeTitle(t)
		if want == "" || name == "" {
			continue
		}
		s := 0
		switch {
		case name == want:
			s = 90
		case strings.HasPrefix(name, want) || strings.HasPrefix(want, name):
			s = 70 - min(20, abs(len(name)-len(want)))
		case strings.Contains(name, want) || strings.Contains(want, name):
			s = 55 - min(20, abs(len(name)-len(want)))
		}
		score = max(score, s)
	}
	if score > 0 && req.Episodes > 0 && hit.Episodes == req.Episodes {
		score += 5
	}
	return score
}

func normalizeTitle(s string) string {
	var b strings.Builder
	for _, r := range strings.ToLower(s) {
		if unicode.IsLetter(r) || unicode.IsDigit(r) {
			b.WriteRune(r)
		}
	}
	return b.String()
}

func abs(n int) int {
	if n < 0 {
		return -n
	}
	return n
}

func validShowID(id string) bool { return strings.TrimSpace(id) != "" && len(id) <= 300 }

type requestTransport struct {
	ctx         context.Context
	base        http.RoundTripper
	rateLimited atomic.Bool
	// answered counts responses; broken is set when a request could not
	// be made or the site refused or failed it, rather than saying no.
	answered atomic.Int32
	broken   atomic.Bool
}

func (t *requestTransport) RoundTrip(req *http.Request) (*http.Response, error) {
	if err := t.ctx.Err(); err != nil {
		return nil, err
	}
	started := time.Now()
	resp, err := t.base.RoundTrip(req.Clone(t.ctx))
	switch {
	case t.ctx.Err() != nil:
		// The request was dropped, which says nothing about the site.
	case err != nil:
		logLine("http", "%s %s failed after %d ms: %v", req.Method, req.URL, time.Since(started).Milliseconds(), err)
	case resp != nil && resp.StatusCode >= 400:
		logLine("http", "%s %s answered %d after %d ms", req.Method, req.URL, resp.StatusCode, time.Since(started).Milliseconds())
	}
	if resp != nil && resp.StatusCode == http.StatusTooManyRequests {
		t.rateLimited.Store(true)
	}
	switch {
	case err != nil || resp == nil:
		t.broken.Store(true)
	case resp.StatusCode == http.StatusForbidden || resp.StatusCode == http.StatusTooManyRequests || resp.StatusCode >= 500:
		t.broken.Store(true)
	default:
		t.answered.Add(1)
	}
	return resp, err
}

// available says whether a source can play a show: it finds the show and
// asks for its first episode: with one request where the source can say
// so directly, otherwise as playback would. A source whose site
// answered every request but had no show or no first episode says no. A
// failure that might be the network or the site being down is returned as
// an error, so the show is not taken for unplayable; so is any failure of a
// source that does not use the request's own client, as its answers are
// not seen here.
func available(searcher providers.Provider, resolver providers.HintResolver, torrent bool, req request, transport *requestTransport) (bool, error) {
	found, err := matchShow(searcher, req)
	if err != nil {
		return false, err
	}
	if found.ID == "" {
		return false, nil
	}
	if torrent {
		// A torrent episode is only found by asking other viewers, which
		// takes minutes; a release in the feed is enough.
		episodes, err := searcher.EpisodesList(found.ID, req.Mode)
		if err != nil {
			return false, err
		}
		return len(episodes) > 0, nil
	}
	if checker, ok := searcher.(providers.EpisodeChecker); ok {
		err = checker.HasEpisode(found.ID, 1, req.Mode)
		if err == nil {
			return true, nil
		}
	} else {
		var urls []string
		urls, _, err = resolver.GetEpisodeURLForModeWithHints(providers.PlaybackConfig{SubOrDub: req.Mode, SubStyle: "soft"}, found.ID, 1, req.Mode)
		if err == nil {
			return len(urls) > 0, nil
		}
	}
	if transport.answered.Load() > 0 && !transport.broken.Load() {
		return false, nil
	}
	return false, err
}
