package mobilecore

import (
	"cmp"
	"context"
	"crypto/tls"
	"crypto/x509"
	"encoding/json"
	"errors"
	"io"
	"net"
	"net/http"
	"net/url"
	"os"
	"regexp"
	"slices"
	"strconv"
	"strings"
	"sync"
	"time"
	"unicode"

	"github.com/thexykril/otakase/internal/dnsfallback"
	"github.com/thexykril/otakase/internal/movies"
	"github.com/thexykril/otakase/internal/providers"
)

// Movie and series sources. The app finds a title on Trakt and asks the
// sources for it here, the way it asks anime sources for an AniList entry:
// match finds the title on one source, resolve turns it into a stream.

// movieSource describes one source to the app. Language is the language its
// films are dubbed or subtitled in, as an ISO 639-1 code.
type movieSource struct {
	Name     string `json:"name"`
	Label    string `json:"label"`
	Language string `json:"language"`
	Series   bool   `json:"series"`
}

var movieSources = []movieSource{
	{Name: movies.VidsrcName, Label: "vidsrc", Language: "en", Series: true},
	// 2embed is keyed by IMDb id like vidsrc, and tried next.
	{Name: movies.TwoEmbedName, Label: "2Embed", Language: "en", Series: true},
	{Name: movies.FilmaiName, Label: "8Filmai", Language: "lt", Series: true},
	{Name: movies.FilmukasName, Label: "Filmukas", Language: "lt"},
	// Asian dramas and films with English subtitles, after vidsrc so it is
	// tried when vidsrc has no stream for a title.
	{Name: movies.DramacoolName, Label: "Dramacool", Language: "en", Series: true},
}

// movieTitle is a film or series on one source, as the app keeps it.
type movieTitle struct {
	Provider string `json:"provider"`
	Path     string `json:"path"`
	Title    string `json:"title"`
	Original string `json:"original,omitempty"`
	Year     string `json:"year,omitempty"`
	Poster   string `json:"poster,omitempty"`
	IMDb     string `json:"imdb,omitempty"`
	Series   bool   `json:"series,omitempty"`
}

func (m movieTitle) movie() movies.Movie {
	return movies.Movie{Provider: m.Provider, Path: m.Path, Title: m.Title, Original: m.Original, Year: m.Year, Poster: m.Poster, IMDb: m.IMDb, Series: m.Series}
}

func titleOf(m movies.Movie) movieTitle {
	return movieTitle{Provider: m.Provider, Path: m.Path, Title: m.Title, Original: m.Original, Year: m.Year, Poster: m.Poster, IMDb: m.IMDb, Series: m.Series}
}

type movieRequest struct {
	Version   int    `json:"version"`
	Operation string `json:"operation"`
	Provider  string `json:"provider"`
	// Titles, Year, IMDb and Series describe the Trakt entry match looks
	// for; Season picks the season page on sources with one per season.
	Titles []string `json:"titles"`
	Year   int      `json:"year"`
	IMDb   string   `json:"imdb"`
	Series bool     `json:"series"`
	Season int      `json:"season"`
	// Movie, Season and Episode name what resolve plays.
	Movie   *movieTitle `json:"movie"`
	Episode int         `json:"episode"`
	// Subtitles is the subtitle language name, such as "lithuanian".
	Subtitles string `json:"subtitles"`
	// Skip lists servers that already failed to play.
	Skip []string `json:"skip"`
	// Probe asks resolve to load the start of the video too, for
	// Diagnostics, and to leave out the relay playback would use.
	Probe bool `json:"probe"`
	// Download fields; see downloads.go.
	ID      int64             `json:"id"`
	URL     string            `json:"url"`
	Headers map[string]string `json:"headers"`
	HLS     bool              `json:"hls"`
	Path    string            `json:"path"`
	Quality int               `json:"quality"`
}

type movieStream struct {
	stream
	Server        string `json:"server"`
	AudioLanguage string `json:"audio_language,omitempty"`
}

// filmaiAddress is 8Filmai's last known address. The site moves; its domain
// redirects to wherever it is, and asking costs a request.
var filmaiAddress struct {
	sync.Mutex
	value string
}

var tempDirOnce sync.Once

// isExtraOperation reports whether an operation is served here rather than
// by the anime request handler.
func isExtraOperation(op string) bool {
	return strings.HasPrefix(op, "movie_") || strings.HasPrefix(op, "download_")
}

func peekOperation(input string) string {
	var peek struct {
		Operation string `json:"operation"`
	}
	if json.Unmarshal([]byte(input), &peek) != nil {
		return ""
	}
	return peek.Operation
}

func decodeMovieRequest(input string) (movieRequest, string) {
	var req movieRequest
	dec := json.NewDecoder(strings.NewReader(input))
	dec.DisallowUnknownFields()
	if err := dec.Decode(&req); err != nil {
		return req, failure("invalid_request", "Invalid JSON request.", false)
	}
	if err := dec.Decode(new(any)); err != io.EOF {
		return req, failure("invalid_request", "Expected one JSON object.", false)
	}
	if req.Version != 1 {
		return req, failure("invalid_request", "Use version 1.", false)
	}
	return req, ""
}

func (c *Core) executeExtra(ctx context.Context, input string) string {
	req, bad := decodeMovieRequest(input)
	if bad != "" {
		return bad
	}
	if strings.HasPrefix(req.Operation, "download_") {
		return c.executeDownload(req)
	}
	c.useCacheForSubtitles()
	transport := &requestTransport{ctx: ctx, base: c.transport}
	client := &http.Client{Transport: transport, Timeout: requestTimeout}
	var data any
	var err error
	switch req.Operation {
	case "movie_providers":
		return encode(response{Version: 1, Data: map[string]any{"providers": movieSources}})
	case "movie_match":
		if len(req.Titles) == 0 && !strings.HasPrefix(req.IMDb, "tt") {
			return failure("invalid_request", "A title or IMDb id is required.", false)
		}
		var found movieTitle
		found, err = matchMovie(client, req)
		if err == nil && found.Path == "" {
			return failure("not_found", "This source does not have the title.", false)
		}
		data = map[string]any{"movie": found}
	case "movie_available":
		var ok bool
		ok, err = movieAvailable(client, req, transport)
		if errors.Is(err, errCannotCheck) {
			return failure("unsupported_provider", "This source can only be checked by playing.", false)
		}
		data = map[string]any{"available": ok}
	case "movie_resolve":
		if req.Movie == nil || req.Movie.Path == "" || len(req.Movie.Path) > 300 {
			return failure("invalid_request", "A movie is required.", false)
		}
		if req.Movie.Series && (req.Season <= 0 || req.Episode <= 0 || req.Episode > 10000) {
			return failure("invalid_request", "A season and episode are required.", false)
		}
		var found movieStream
		found, err = resolveMovie(client, req)
		if errors.Is(err, errNoMovieStream) {
			logLine("source", "%s: no server played %s (season %d, episode %d)", req.Provider, req.Movie.Path, req.Season, req.Episode)
			return failure("no_stream", "No server played this title.", true)
		}
		if err == nil && req.Probe {
			err = probeStream(client, found.stream)
		} else if err == nil {
			if stop := c.bypassBlockedHost(ctx, &found.stream); stop != nil && !c.keepRelays([]func(){stop}) {
				return failure("cancelled", "Playback closed.", false)
			}
		}
		data = map[string]any{"stream": found}
	default:
		return failure("invalid_request", "Unknown operation.", false)
	}
	if ctx.Err() != nil {
		return contextFailure(ctx.Err())
	}
	if err != nil {
		logLine("source", "%s %s failed: %v", req.Provider, req.Operation, err)
		if transport.rateLimited.Load() {
			return failure("rate_limited", "Source rate limit reached. Try again later.", true)
		}
		return failure("provider_error", "Source request failed ("+describeSourceFailure(ctx, err)+").", true)
	}
	return encode(response{Version: 1, Data: data})
}

var errCannotCheck = errors.New("source cannot be checked")

// movieAvailable says whether a source has a title. 2embed is asked for its
// embed page, one request; vidsrc can only be checked by playing, so it is
// not checked here; the sources that search answer whether they found the
// title. As for anime, a failure that may be the network is an error, not a
// no.
func movieAvailable(client *http.Client, req movieRequest, transport *requestTransport) (bool, error) {
	switch req.Provider {
	case movies.VidsrcName:
		return false, errCannotCheck
	case movies.TwoEmbedName:
		e := movies.NewTwoEmbed()
		e.Client = client
		ok, err := e.Has(req.IMDb, req.Series, req.Season)
		if err != nil && transport.answered.Load() > 0 && !transport.broken.Load() {
			return false, nil
		}
		return ok, err
	}
	if len(req.Titles) == 0 {
		return false, nil
	}
	found, err := matchMovie(client, req)
	if err != nil {
		return false, err
	}
	return found.Path != "", nil
}

// sourceProblem says in a few words why a source could not be reached, so a
// device that fails where another plays (an old certificate store, a wrong
// clock, a blocked address) shows why without its logs.
func sourceProblem(err error) string {
	var dns *net.DNSError
	var hostname x509.HostnameError
	var invalid x509.CertificateInvalidError
	var unknownAuthority x509.UnknownAuthorityError
	var certificate *tls.CertificateVerificationError
	var netErr net.Error
	switch {
	case errors.Is(err, context.DeadlineExceeded), errors.As(err, &netErr) && netErr.Timeout():
		return "timed out"
	case errors.As(err, &dns):
		return "address not found"
	case errors.As(err, &hostname):
		return "certificate for another name"
	case errors.As(err, &invalid) && invalid.Reason == x509.Expired:
		return "certificate date wrong, check the device clock"
	case errors.As(err, &unknownAuthority):
		return "certificate not trusted by this device"
	case errors.As(err, &certificate):
		return "certificate not accepted"
	case strings.Contains(err.Error(), "connection refused"):
		return "connection refused"
	case strings.Contains(err.Error(), "connection reset"):
		return "connection reset"
	}
	if status := httpStatusPattern.FindStringSubmatch(err.Error()); status != nil {
		return "site answered " + status[1]
	}
	return "site changed or unreachable"
}

var httpStatusPattern = regexp.MustCompile(`answered (\d{3})\b`)

// blockedNote ends a source problem this network's DNS seems to cause.
const blockedNote = ", this network may block the site"

// describeSourceFailure is sourceProblem plus, for an address or certificate
// problem, a note when this network's DNS sends the host somewhere public DNS
// does not: an internet provider blocking the site answers with its own
// server, whose certificate never fits. Sources stay unnamed, so the host
// itself is never shown.
func describeSourceFailure(ctx context.Context, err error) string {
	problem := sourceProblem(err)
	if !strings.HasPrefix(problem, "certificate") && problem != "address not found" {
		return problem
	}
	var request *url.Error
	if !errors.As(err, &request) {
		return problem
	}
	address, parseErr := url.Parse(request.URL)
	if parseErr != nil || address.Hostname() == "" {
		return problem
	}
	host := address.Hostname()
	if net.ParseIP(host) == nil && networkRedirects(ctx, host) {
		problem += blockedNote
	}
	return problem
}

// networkRedirects reports whether this device's DNS gives host addresses
// that public DNS does not give at all, or none where public DNS has some.
// Tests replace it.
var networkRedirects = func(ctx context.Context, host string) bool {
	ctx, cancel := context.WithTimeout(ctx, 6*time.Second)
	defer cancel()
	return dnsfallback.Default().Redirected(ctx, host)
}

// useCacheForSubtitles points the system temp dir at the app's cache once.
// vidsrc saves the subtitles it fetches there, and Android has no writable
// temp dir of its own.
func (c *Core) useCacheForSubtitles() {
	c.mu.Lock()
	dir := c.cacheDir
	c.mu.Unlock()
	if dir == "" || os.Getenv("TMPDIR") != "" {
		return
	}
	tempDirOnce.Do(func() { os.Setenv("TMPDIR", dir) })
}

// movieProvider builds a source whose requests go through client, so a
// cancelled request stops them.
func movieProvider(name string, client *http.Client, subtitles string) (movies.Provider, bool) {
	switch name {
	case movies.VidsrcName:
		v := movies.NewVidsrc()
		v.Client = client
		language := subtitleLanguage(subtitles)
		v.Subtitles = func(movies.Movie) movies.SubtitleLanguage { return language }
		return v, true
	case movies.FilmukasName:
		f := movies.NewFilmukas()
		f.Client = client
		return f, true
	case movies.TwoEmbedName:
		e := movies.NewTwoEmbed()
		e.Client = client
		language := subtitleLanguage(subtitles)
		e.Subtitles = func(movies.Movie) movies.SubtitleLanguage { return language }
		return e, true
	case movies.DramacoolName:
		d := movies.NewDramacool()
		d.Client = client
		wanted := []string{"English"}
		if name := providers.CanonicalLanguage(subtitles); name != "" && name != "english" {
			wanted = []string{name, "English"}
		}
		d.Subtitles = func() []string { return wanted }
		return d, true
	case movies.FilmaiName:
		filmaiAddress.Lock()
		remembered := filmaiAddress.value
		filmaiAddress.Unlock()
		site := movies.NewSite(movies.DefaultSiteURL, remembered, func(address string) {
			filmaiAddress.Lock()
			filmaiAddress.value = address
			filmaiAddress.Unlock()
		})
		site.Client.Transport = client.Transport
		p, err := movies.NewProvider(movies.FilmaiName, site)
		return p, err == nil
	}
	return nil, false
}

// subtitleLanguage is the OpenSubtitles language for a subtitle setting
// such as "lithuanian", English when it names none OpenSubtitles knows.
func subtitleLanguage(setting string) movies.SubtitleLanguage {
	if name := providers.CanonicalLanguage(setting); name != "" {
		if code := providers.ThreeLetterCode(name); code != "" {
			return movies.SubtitleLanguage{Code: code, Name: strings.ToUpper(name[:1]) + name[1:]}
		}
	}
	return movies.English
}

var seasonPath = regexp.MustCompile(`-(\d+)-sezonas`)

// matchMovie finds a Trakt title on one source. vidsrc is keyed by IMDb id,
// so it needs no search. The others are searched by each title in turn
// (the Lithuanian one first, as the app sends them); a result with the same
// title and year wins. 8Filmai pages carry the IMDb id, which settles a
// match when Trakt knows it.
func matchMovie(client *http.Client, req movieRequest) (movieTitle, error) {
	source := slices.IndexFunc(movieSources, func(s movieSource) bool { return s.Name == req.Provider })
	if source < 0 {
		return movieTitle{}, errUnknownSource
	}
	if req.Series && !movieSources[source].Series {
		return movieTitle{}, nil
	}
	if req.Provider == movies.VidsrcName || req.Provider == movies.TwoEmbedName {
		if !strings.HasPrefix(req.IMDb, "tt") {
			return movieTitle{}, nil
		}
		return movieTitle{Provider: req.Provider, Path: req.IMDb, IMDb: req.IMDb, Title: firstTitle(req.Titles, req.IMDb), Year: yearText(req.Year), Series: req.Series}, nil
	}
	if req.Provider == movies.DramacoolName {
		return matchDrama(client, req)
	}
	p, _ := movieProvider(req.Provider, client, "")
	type candidate struct {
		movie movies.Movie
		score int
	}
	var found []candidate
	seen := map[string]bool{}
	var lastErr error
	tried := 0
	for _, title := range req.Titles {
		title = strings.TrimSpace(title)
		if title == "" || len(title) > 300 || tried == 3 {
			continue
		}
		tried++
		results, err := p.Search(title)
		if err != nil {
			lastErr = err
			continue
		}
		for _, m := range results {
			if seen[m.Path] || m.Series != req.Series && req.Provider != movies.FilmaiName {
				continue
			}
			if req.Series {
				if !strings.HasPrefix(m.Path, "/serialai/") || seasonOfPath(m.Path) != max(req.Season, 1) {
					continue
				}
			} else if strings.HasPrefix(m.Path, "/serialai/") {
				continue
			}
			seen[m.Path] = true
			if score := movieScore(m, req); score >= 50 {
				found = append(found, candidate{m, score})
			}
		}
		if slices.ContainsFunc(found, func(c candidate) bool { return c.score >= 100 }) {
			break
		}
	}
	if len(found) == 0 {
		if m, ok := looseFilmaiMatch(p, req); ok {
			return m, nil
		}
		if lastErr != nil {
			return movieTitle{}, lastErr
		}
		return movieTitle{}, nil
	}
	slices.SortStableFunc(found, func(a, b candidate) int { return b.score - a.score })
	if req.Provider != movies.FilmaiName || !strings.HasPrefix(req.IMDb, "tt") {
		return titleOf(found[0].movie), nil
	}
	// The page names its IMDb id; check the best few, so a namesake from the
	// same year is not played instead.
	for i, c := range found {
		if i == 3 {
			break
		}
		opened, _, err := p.Open(c.movie)
		if err != nil {
			lastErr = err
			continue
		}
		if opened.IMDb == "" || opened.IMDb == req.IMDb {
			opened.Series = req.Series
			opened.Path = cmp.Or(opened.Path, c.movie.Path)
			return titleOf(opened), nil
		}
	}
	return movieTitle{}, lastErr
}

// looseFilmaiMatch finds a film 8Filmai lists under another name, like
// "Transporter 4" for The Transporter Refueled: it searches the first word of
// each title and opens the films from about the same year, taking one only
// when its page names the same IMDb id. Without that id nothing is taken.
func looseFilmaiMatch(p movies.Provider, req movieRequest) (movieTitle, bool) {
	if req.Provider != movies.FilmaiName || req.Series || !strings.HasPrefix(req.IMDb, "tt") {
		return movieTitle{}, false
	}
	// Results of the exact searches are looked at again: a low score there
	// may be a film under another name.
	searched, seen := map[string]bool{}, map[string]bool{}
	opened := 0
	for _, title := range req.Titles {
		if len(searched) == 3 || opened == 6 {
			break
		}
		query := looseQuery(title)
		if query == "" || searched[query] {
			continue
		}
		searched[query] = true
		results, err := p.Search(query)
		if err != nil {
			continue
		}
		for _, m := range results {
			if opened == 6 {
				break
			}
			if seen[m.Path] || m.Series || strings.HasPrefix(m.Path, "/serialai/") {
				continue
			}
			seen[m.Path] = true
			if year, err := strconv.Atoi(strings.TrimSpace(m.Year)); req.Year > 0 && err == nil && abs(year-req.Year) > 1 {
				continue
			}
			opened++
			page, _, err := p.Open(m)
			if err != nil || page.IMDb != req.IMDb {
				continue
			}
			page.Path = cmp.Or(page.Path, m.Path)
			return titleOf(page), true
		}
	}
	return movieTitle{}, false
}

// looseQuery is the first real word of a title ("The Transporter Refueled"
// gives "Transporter"), or "" when the title is that one word already.
func looseQuery(title string) string {
	words := strings.FieldsFunc(title, func(r rune) bool {
		return !unicode.IsLetter(r) && !unicode.IsDigit(r) && r != '\''
	})
	for len(words) > 1 && slices.Contains([]string{"the", "a", "an"}, strings.ToLower(words[0])) {
		words = words[1:]
	}
	if len(words) < 2 || len([]rune(words[0])) < 3 {
		return ""
	}
	return words[0]
}

var errUnknownSource = errors.New("unknown source")
var errNoMovieStream = errors.New("no movie stream")

func seasonOfPath(path string) int {
	if m := seasonPath.FindStringSubmatch(path); m != nil {
		n, _ := strconv.Atoi(m[1])
		return n
	}
	return 1
}

func yearText(year int) string {
	if year <= 0 {
		return ""
	}
	return strconv.Itoa(year)
}

// movieScore rates a search result against the wanted titles and year: 100
// is the same title from the same year, a year apart is a remake or a
// namesake and loses most of its score.
func movieScore(m movies.Movie, req movieRequest) int {
	names := []string{normalizeTitle(m.Title), normalizeTitle(m.Original)}
	score := 0
	for _, t := range req.Titles {
		want := normalizeTitle(t)
		if want == "" {
			continue
		}
		for _, name := range names {
			if name == "" {
				continue
			}
			s := 0
			switch {
			case name == want:
				s = 90
			case strings.HasPrefix(name, want) || strings.HasPrefix(want, name):
				s = 70 - min(20, abs(len(name)-len(want)))
			}
			score = max(score, s)
		}
	}
	if score == 0 || req.Year <= 0 || req.Series {
		return score
	}
	year, err := strconv.Atoi(strings.TrimSpace(m.Year))
	switch {
	case err != nil:
		return score - 15
	case year == req.Year:
		return score + 10
	case abs(year-req.Year) == 1:
		// Release dates differ by country.
		return score
	}
	return score - 60
}

// resolveMovie tries the title's servers in order until one gives a stream.
func resolveMovie(client *http.Client, req movieRequest) (movieStream, error) {
	p, ok := movieProvider(req.Movie.Provider, client, req.Subtitles)
	if !ok {
		return movieStream{}, errUnknownSource
	}
	movie := req.Movie.movie()
	var sources []movies.Source
	var err error
	if movie.Series {
		series, ok := p.(movies.SeriesProvider)
		if !ok {
			return movieStream{}, errNoMovieStream
		}
		sources, err = series.OpenEpisode(movie, movies.Episode{Season: req.Season, Number: req.Episode})
	} else {
		_, sources, err = p.Open(movie)
	}
	if err != nil {
		return movieStream{}, err
	}
	return pickMovieStream(sources, req.Skip)
}

// pickMovieStream resolves the first server not in skip. The server it
// reports is the name skip is matched against: a server whose video host
// names itself (8Filmai's "server 3" playing from Streamtape) would
// otherwise never be skipped, and the player would open the same failing
// copy forever.
func pickMovieStream(sources []movies.Source, skip []string) (movieStream, error) {
	var lastErr error
	for _, source := range sources {
		if slices.Contains(skip, source.Server) {
			continue
		}
		s, err := resolveSource(source)
		if err != nil {
			lastErr = err
			continue
		}
		// Some video hosts refuse a player's own name; the player sends
		// these headers on every request.
		headers := map[string]string{"User-Agent": movies.BrowserUserAgent}
		if s.Referrer != "" {
			headers["Referer"] = s.Referrer
		}
		subs := make([]subtitle, 0, len(s.Subtitles))
		for _, sub := range s.Subtitles {
			subs = append(subs, subtitle{URL: sub.URL, Language: sub.Language, Label: sub.Label})
		}
		return movieStream{
			stream: stream{URL: s.URL, Headers: headers, Referrer: s.Referrer, HLS: s.HLS || strings.Contains(strings.ToLower(s.URL), ".m3u8"), Subtitles: subs, signed: s.SignedQuery},
			Server: cmp.Or(source.Server, s.Server), AudioLanguage: s.AudioLanguage,
		}, nil
	}
	if lastErr != nil {
		return movieStream{}, errors.Join(errNoMovieStream, lastErr)
	}
	return movieStream{}, errNoMovieStream
}

// resolveSource runs one server's resolve. Video host extractors make their
// own requests, so a slow host is given up on rather than holding the rest.
func resolveSource(source movies.Source) (movies.Stream, error) {
	type answer struct {
		stream movies.Stream
		err    error
	}
	done := make(chan answer, 1)
	go func() {
		defer func() {
			if r := recover(); r != nil {
				notePanic("movie_resolve", r)
				done <- answer{err: errors.New("server failed")}
			}
		}()
		s, err := source.Resolve()
		done <- answer{s, err}
	}()
	select {
	case a := <-done:
		if a.err == nil && a.stream.URL == "" {
			a.err = errNoMovieStream
		}
		return a.stream, a.err
	case <-time.After(45 * time.Second):
		return movies.Stream{}, errors.New("server timed out")
	}
}

// matchDrama finds a Trakt title on Dramacool. The site has a page per
// season, named like "Hospital Playlist 2", and does not say in its
// results whether a title is a film or a series: the best matches are opened
// until one has the right kind, a film having one episode.
func matchDrama(client *http.Client, req movieRequest) (movieTitle, error) {
	p, _ := movieProvider(movies.DramacoolName, client, "")
	d := p.(*movies.Dramacool)
	season := 1
	if req.Series {
		season = max(req.Season, 1)
	}
	type candidate struct {
		movie movies.Movie
		score int
	}
	var found []candidate
	seen := map[string]bool{}
	var lastErr error
	tried := 0
	for _, title := range req.Titles {
		title = strings.TrimSpace(title)
		if title == "" || len(title) > 300 || tried == 3 {
			continue
		}
		tried++
		results, err := d.Search(title)
		if err != nil {
			lastErr = err
			continue
		}
		for _, m := range results {
			if seen[m.Path] {
				continue
			}
			seen[m.Path] = true
			name, n := movies.DramacoolSeason(m.Title)
			if n != season {
				continue
			}
			// The site dates most titles by when it added them, so the
			// year only breaks a tie between titles of the same name.
			scored := m
			scored.Title = name
			anyYear := req
			anyYear.Year = 0
			score := movieScore(scored, anyYear)
			if req.Year > 0 && m.Year == strconv.Itoa(req.Year) {
				score += 10
			}
			if score >= 50 {
				found = append(found, candidate{m, score})
			}
		}
		if slices.ContainsFunc(found, func(c candidate) bool { return c.score >= 100 }) {
			break
		}
	}
	slices.SortStableFunc(found, func(a, b candidate) int { return b.score - a.score })
	for i, c := range found {
		if i == 3 {
			break
		}
		count, err := d.EpisodeCount(c.movie.Path)
		if err != nil {
			lastErr = err
			continue
		}
		// A film split in two parts is listed with two episodes.
		if req.Series != (count > 2) && !(req.Series && count > 0 && c.score >= 90) {
			continue
		}
		c.movie.Series = req.Series
		return titleOf(c.movie), nil
	}
	return movieTitle{}, lastErr
}
