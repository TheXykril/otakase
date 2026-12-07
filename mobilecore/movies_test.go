package mobilecore

import (
	"context"
	"crypto/x509"
	"encoding/json"
	"errors"
	"fmt"
	"net"
	"net/http"
	"net/url"
	"slices"
	"strconv"
	"strings"
	"testing"

	"github.com/thexykril/otakase/internal/dnsfallback"
	"github.com/thexykril/otakase/internal/movies"
)

func movieData(t *testing.T, r response, key string, out any) {
	t.Helper()
	if r.Error != nil {
		t.Fatalf("error: %+v", r.Error)
	}
	raw, _ := json.Marshal(r.Data.(map[string]any)[key])
	if err := json.Unmarshal(raw, out); err != nil {
		t.Fatal(err)
	}
}

func TestMovieProvidersCarryTheirLanguage(t *testing.T) {
	c := NewCore()
	defer c.Close()
	var list []movieSource
	movieData(t, call(t, c, `{"version":1,"operation":"movie_providers"}`), "providers", &list)
	languages := map[string]string{}
	for _, s := range list {
		languages[s.Name] = s.Language
	}
	if languages["vidsrc"] != "en" || languages["8filmai"] != "lt" || languages["filmukas"] != "lt" || languages["dramacool"] != "en" || languages["2embed"] != "en" {
		t.Fatalf("languages = %v", languages)
	}
}

func TestVidsrcMatchUsesIMDbWithoutRequests(t *testing.T) {
	c := NewCore()
	defer c.Close()
	c.transport = roundTripFunc(func(r *http.Request) (*http.Response, error) {
		t.Errorf("unexpected request to %s", r.URL)
		return reply(r, 500, nil), nil
	})
	var m movieTitle
	movieData(t, call(t, c, `{"version":1,"operation":"movie_match","provider":"vidsrc","titles":["Interstellar"],"year":2014,"imdb":"tt0816692"}`), "movie", &m)
	if m.Path != "tt0816692" || m.IMDb != "tt0816692" || m.Provider != "vidsrc" {
		t.Fatalf("movie = %+v", m)
	}
	movieData(t, call(t, c, `{"version":1,"operation":"movie_match","provider":"2embed","titles":["Interstellar"],"year":2014,"imdb":"tt0816692"}`), "movie", &m)
	if m.Path != "tt0816692" || m.Provider != "2embed" {
		t.Fatalf("2embed movie = %+v", m)
	}
	r := call(t, c, `{"version":1,"operation":"movie_match","provider":"vidsrc","titles":["No id"]}`)
	if r.Error == nil || r.Error.Code != "not_found" {
		t.Fatalf("want not_found, got %+v", r)
	}
}

const filmukasListing = `<ul>
<li id="li_1"><a href="/filmai/vonka-2023-11"><img data-src="/img/a.jpg" alt="Vonka"></a></li>
<li id="li_2"><a href="/filmai/vonka-1971-12"><img data-src="/img/b.jpg" alt="Vonka"></a></li>
<li id="li_3"><a href="/filmai/kita-2023-13"><img data-src="/img/c.jpg" alt="Kita"></a></li>
</ul>`

func filmukasCore(t *testing.T) *Core {
	c := NewCore()
	t.Cleanup(c.Close)
	c.transport = roundTripFunc(func(r *http.Request) (*http.Response, error) {
		switch {
		case r.URL.Path == "/visi":
			return reply(r, 200, []byte(filmukasListing)), nil
		case r.URL.Path == "/filmai/vonka-2023-11":
			return reply(r, 200, []byte(`<h1 itemprop="name">Vonka</h1><script>loadScript('/@videojs-v5.js?id=11')</script>`)), nil
		case r.URL.Path == "/@videojs-v5.js":
			return reply(r, 200, []byte(`var videoSrc = 'https://cdn.example/v/11/master.m3u8';`)), nil
		}
		return reply(r, 404, nil), nil
	})
	return c
}

func TestFilmukasMatchPicksTheSameYear(t *testing.T) {
	c := filmukasCore(t)
	var m movieTitle
	movieData(t, call(t, c, `{"version":1,"operation":"movie_match","provider":"filmukas","titles":["Vonka","Wonka"],"year":2023,"imdb":"tt6166392"}`), "movie", &m)
	if m.Path != "/filmai/vonka-2023-11" {
		t.Fatalf("movie = %+v", m)
	}
	r := call(t, c, `{"version":1,"operation":"movie_match","provider":"filmukas","titles":["Vonka"],"year":2023,"series":true,"season":1}`)
	if r.Error == nil || r.Error.Code != "not_found" {
		t.Fatalf("filmukas has no series, got %+v", r)
	}
	r = call(t, c, `{"version":1,"operation":"movie_match","provider":"filmukas","titles":["Vonka"],"year":1990}`)
	if r.Error == nil || r.Error.Code != "not_found" {
		t.Fatalf("another year must not match, got %+v", r)
	}
}

func TestFilmukasResolveGivesTheStreamWithReferrer(t *testing.T) {
	c := filmukasCore(t)
	var s movieStream
	movieData(t, call(t, c, `{"version":1,"operation":"movie_resolve","movie":{"provider":"filmukas","path":"/filmai/vonka-2023-11","title":"Vonka"}}`), "stream", &s)
	if s.URL != "https://cdn.example/v/11/master.m3u8" || !s.HLS || s.Headers["Referer"] != "https://www.filmukas.com/" || s.Server != "Filmukas" || s.AudioLanguage != "lt" {
		t.Fatalf("stream = %+v", s)
	}
	r := call(t, c, `{"version":1,"operation":"movie_resolve","movie":{"provider":"filmukas","path":"/filmai/vonka-2023-11"},"skip":["Filmukas"]}`)
	if r.Error == nil || r.Error.Code != "no_stream" {
		t.Fatalf("skipped server must not play, got %+v", r)
	}
}

func TestMovieRequestsAreChecked(t *testing.T) {
	c := NewCore()
	defer c.Close()
	for _, input := range []string{
		`{"version":1,"operation":"movie_match","provider":"vidsrc"}`,
		`{"version":1,"operation":"movie_resolve"}`,
		`{"version":1,"operation":"movie_resolve","movie":{"provider":"vidsrc","path":"tt1","series":true}}`,
		`{"version":1,"operation":"movie_match","provider":"vidsrc","imdb":"tt1","bogus":1}`,
		`{"version":1,"operation":"movie_nothing"}`,
	} {
		if r := call(t, c, input); r.Error == nil || r.Error.Code != "invalid_request" {
			t.Errorf("%s: want invalid_request, got %+v", input, r)
		}
	}
	r := call(t, c, `{"version":1,"operation":"movie_match","provider":"nowhere","titles":["x"]}`)
	if r.Error == nil {
		t.Fatal("unknown source must fail")
	}
}

func TestMovieScore(t *testing.T) {
	req := movieRequest{Titles: []string{"Tarp žvaigždžių", "Interstellar"}, Year: 2014}
	same := movieScore(movies.Movie{Title: "Tarp žvaigždžių", Year: "2014"}, req)
	original := movieScore(movies.Movie{Title: "Kita", Original: "Interstellar", Year: "2015"}, req)
	remake := movieScore(movies.Movie{Title: "Interstellar", Year: "1990"}, req)
	other := movieScore(movies.Movie{Title: "Gravity", Year: "2014"}, req)
	if same != 100 || original < 50 || remake >= 50 || other != 0 {
		t.Fatalf("scores same=%d original=%d remake=%d other=%d", same, original, remake, other)
	}
	if seasonOfPath("/serialai/tamsa-2-sezonas-online/") != 2 || seasonOfPath("/serialai/x-online/") != 1 {
		t.Fatal("season path")
	}
	if !strings.HasPrefix(movieSources[0].Name, "vidsrc") {
		t.Fatal("vidsrc should come first")
	}
}

func filmaiArticle(path, title, year string) string {
	return `<article><a href="` + path + `"><img alt="` + title + ` online"></a><span class="year">` + year + `</span></article>`
}

// 8Filmai lists some films under another name, like "Transporter 4" for
// The Transporter Refueled; the first word finds it and the IMDb id on its
// page proves it.
func TestFilmaiMatchFindsARenamedFilmByItsIMDbID(t *testing.T) {
	var searches []string
	c := NewCore()
	t.Cleanup(c.Close)
	c.transport = roundTripFunc(func(r *http.Request) (*http.Response, error) {
		page := func(title, year, imdb string) []byte {
			return []byte(`<h1>` + title + `</h1><span class="date">` + year + `</span><script>var imid='` + imdb + `';var data='a1|||s|';</script>`)
		}
		switch {
		case r.URL.Path == "/" && r.URL.Query().Get("s") != "":
			q := r.URL.Query().Get("s")
			searches = append(searches, q)
			if q != "Transporter" {
				return reply(r, 200, []byte(`<html></html>`)), nil
			}
			return reply(r, 200, []byte(
				filmaiArticle("/filmas/transporteris-online/", "Transporteris", "2002")+
					filmaiArticle("/filmas/transporteris-3-online/", "Transporteris 3", "2015")+
					filmaiArticle("/filmas/transporteris-4-online/", "Transporteris 4", "2015")+
					filmaiArticle("/serialai/transporteris-1-sezonas-online/", "Transporteris", "2015"),
			)), nil
		case r.URL.Path == "/":
			return reply(r, 200, nil), nil
		case r.URL.Path == "/filmas/transporteris-3-online/":
			// Same year, another film: its id does not match.
			return reply(r, 200, page("Transporteris 3", "2015", "tt1111111")), nil
		case r.URL.Path == "/filmas/transporteris-4-online/":
			return reply(r, 200, page("Transporteris 4", "2015", "tt2400463")), nil
		case r.URL.Path == "/filmas/transporteris-online/":
			t.Errorf("a film from another year was opened")
		}
		return reply(r, 404, nil), nil
	})
	var m movieTitle
	movieData(t, call(t, c, `{"version":1,"operation":"movie_match","provider":"8filmai","titles":["Kurjeris. Naujas užsakymas","The Transporter Refueled"],"year":2015,"imdb":"tt2400463"}`), "movie", &m)
	if m.Path != "/filmas/transporteris-4-online/" || m.IMDb != "tt2400463" {
		t.Fatalf("movie = %+v (searched %q)", m, searches)
	}
	if !slices.Contains(searches, "Transporter") {
		t.Fatalf("searched %q", searches)
	}
	// Without an IMDb id to prove it, a loose match is never taken.
	r := call(t, c, `{"version":1,"operation":"movie_match","provider":"8filmai","titles":["The Transporter Refueled"],"year":2015}`)
	if r.Error == nil || r.Error.Code != "not_found" {
		t.Fatalf("want not_found, got %+v", r)
	}
}

func TestLooseQuery(t *testing.T) {
	for title, want := range map[string]string{
		"The Transporter Refueled":   "Transporter",
		"Kurjeris. Naujas užsakymas": "Kurjeris",
		"Interstellar":               "",
		"It Follows":                 "",
		"Mission: Impossible":        "Mission",
	} {
		if got := looseQuery(title); got != want {
			t.Errorf("looseQuery(%q) = %q, want %q", title, got, want)
		}
	}
}

// A source that cannot be reached says why in a few words.
func TestSourceProblem(t *testing.T) {
	for _, c := range []struct {
		err  error
		want string
	}{
		{x509.UnknownAuthorityError{}, "certificate not trusted by this device"},
		{x509.CertificateInvalidError{Reason: x509.Expired}, "certificate date wrong, check the device clock"},
		{&net.DNSError{Err: "no such host", Name: "x"}, "address not found"},
		{fmt.Errorf("get: %w", context.DeadlineExceeded), "timed out"},
		{errors.New("https://x/?s=a answered 503"), "site answered 503"},
		{errors.New("read tcp: connection reset by peer"), "connection reset"},
		{errors.New("no pass_md5 on the page"), "site changed or unreachable"},
	} {
		if got := sourceProblem(c.err); got != c.want {
			t.Errorf("%v: %q, want %q", c.err, got, c.want)
		}
	}
}

func dramacoolItem(slug, name string) string {
	return `<li><a href="https://wxx.dramacool.com.tr/drama-detail/` + slug + `/" class="img" title="x"><img data-original="/p.jpg"><h3 class="title">` + name + `</h3></a></li>`
}

func dramacoolDetail(slug, name string, episodes int) string {
	page := `<div class="info"><h1>` + name + `</h1><p><span>Episodes:</span> ` + strconv.Itoa(episodes) + `</p></div>`
	for n := 1; n <= episodes; n++ {
		page += `<a href="https://wxx.dramacool.com.tr/` + slug + `-episode-` + strconv.Itoa(n) + `/">ep</a>`
	}
	return page
}

func dramacoolCore(t *testing.T) *Core {
	c := NewCore()
	t.Cleanup(c.Close)
	c.transport = roundTripFunc(func(r *http.Request) (*http.Response, error) {
		switch r.URL.Path {
		case "/":
			return reply(r, 200, []byte(dramacoolItem("hospital-playlist-2", "Hospital Playlist 2 (2021)")+
				dramacoolItem("hospital-playlist", "Hospital Playlist (2021)")+
				dramacoolItem("hospital-playlist-movie", "Hospital Playlist (2021)"))), nil
		case "/drama-detail/hospital-playlist-movie/":
			return reply(r, 200, []byte(dramacoolDetail("hospital-playlist-movie", "Hospital Playlist (2021)", 1))), nil
		case "/drama-detail/hospital-playlist/":
			return reply(r, 200, []byte(dramacoolDetail("hospital-playlist", "Hospital Playlist (2021)", 12))), nil
		case "/drama-detail/hospital-playlist-2/":
			return reply(r, 200, []byte(dramacoolDetail("hospital-playlist-2", "Hospital Playlist 2 (2021)", 12))), nil
		case "/hospital-playlist-2-episode-3/":
			return reply(r, 200, []byte(`<li data-video="https://player.example/kisskh/77">Standard Server</li>`)), nil
		case "/kisskh/77/source":
			if r.Header.Get("Referer") != "https://player.example/kisskh/77" {
				return reply(r, 403, nil), nil
			}
			return reply(r, 200, []byte(`{"status":"ok","source":"https://player.example/vid/x/ep3.m3u8","tracks":[]}`)), nil
		}
		return reply(r, 404, nil), nil
	})
	return c
}

func TestDramacoolMatchPicksSeasonPageAndKind(t *testing.T) {
	c := dramacoolCore(t)
	var m movieTitle
	movieData(t, call(t, c, `{"version":1,"operation":"movie_match","provider":"dramacool","titles":["Hospital Playlist"],"year":2020,"series":true,"season":2}`), "movie", &m)
	if m.Path != "/drama-detail/hospital-playlist-2/" || !m.Series {
		t.Fatalf("season 2 = %+v", m)
	}
	movieData(t, call(t, c, `{"version":1,"operation":"movie_match","provider":"dramacool","titles":["Hospital Playlist"],"year":2020,"series":true,"season":1}`), "movie", &m)
	if m.Path != "/drama-detail/hospital-playlist/" {
		t.Fatalf("season 1 = %+v", m)
	}
	// The site's years are when it added a title, so 2020 still matches.
	var film movieTitle
	movieData(t, call(t, c, `{"version":1,"operation":"movie_match","provider":"dramacool","titles":["Hospital Playlist"],"year":2020}`), "movie", &film)
	if film.Path != "/drama-detail/hospital-playlist-movie/" || film.Series {
		t.Fatalf("film = %+v", film)
	}
}

func TestDramacoolResolvePlaysTheEpisode(t *testing.T) {
	c := dramacoolCore(t)
	var s movieStream
	movieData(t, call(t, c, `{"version":1,"operation":"movie_resolve","movie":{"provider":"dramacool","path":"/drama-detail/hospital-playlist-2/","title":"Hospital Playlist 2","series":true},"season":2,"episode":3}`), "stream", &s)
	if s.URL != "https://player.example/vid/x/ep3.m3u8" || !s.HLS || s.Headers["Referer"] != "https://player.example/kisskh/77" || s.Server != "Dramacool" {
		t.Fatalf("stream = %+v", s)
	}
}

// A certificate problem says when this network's DNS sends the host
// somewhere public DNS does not, as a provider's block page does, and never
// names the host.
func TestDescribeSourceFailure(t *testing.T) {
	r := dnsfallback.New()
	r.Public = func(context.Context, string) ([]net.IP, error) {
		return []net.IP{net.ParseIP("104.21.85.110")}, nil
	}
	r.Local = func(_ context.Context, host string) ([]net.IP, error) {
		if host == "blocked-site.net" {
			return []net.IP{net.ParseIP("10.0.0.1")}, nil
		}
		return []net.IP{net.ParseIP("104.21.85.110")}, nil
	}
	defer dnsfallback.SetDefault(dnsfallback.SetDefault(r))

	certErr := func(host string) error {
		return &url.Error{Op: "Get", URL: "https://" + host + "/embed", Err: x509.HostnameError{}}
	}
	for _, c := range []struct {
		err  error
		want string
	}{
		{certErr("blocked-site.net"), "certificate for another name, this network may block the site"},
		{certErr("open.example"), "certificate for another name"},
		{certErr("176.97.124.32"), "certificate for another name"},
		{errors.New("no pass_md5 on the page"), "site changed or unreachable"},
	} {
		if got := describeSourceFailure(context.Background(), c.err); got != c.want {
			t.Errorf("%v: %q, want %q", c.err, got, c.want)
		}
	}
}

func TestMovieAvailableAsksTwoEmbedOnce(t *testing.T) {
	const withServers = "<script>\n  var Q = {\"type\":\"movie\",\"t\":\"tok.sig\",\"ssr\":{\"servers\":[{\"ref\":\"r1\",\"name\":\"Server VNY\"}]}};\n</script>"
	input := `{"version":1,"operation":"movie_available","provider":"2embed","titles":["Interstellar"],"imdb":"tt0816692"}`
	for name, tc := range map[string]struct {
		status int
		body   string
		want   bool
	}{
		"servers":    {200, withServers, true},
		"no servers": {200, "<html>nothing here</html>", false},
		"not found":  {404, "", false},
	} {
		t.Run(name, func(t *testing.T) {
			c := NewCore()
			defer c.Close()
			requests := 0
			c.transport = roundTripFunc(func(r *http.Request) (*http.Response, error) {
				requests++
				if r.URL.Path != "/embed/movie/tt0816692" {
					t.Errorf("unexpected request to %s", r.URL)
				}
				return reply(r, tc.status, []byte(tc.body)), nil
			})
			var got bool
			movieData(t, call(t, c, input), "available", &got)
			if got != tc.want || requests != 1 {
				t.Fatalf("available = %v after %d requests, want %v after 1", got, requests, tc.want)
			}
		})
	}
	t.Run("site down is unknown", func(t *testing.T) {
		c := NewCore()
		defer c.Close()
		c.transport = roundTripFunc(func(r *http.Request) (*http.Response, error) { return reply(r, 502, nil), nil })
		if r := call(t, c, input); r.Error == nil {
			t.Fatalf("site down answered %+v", r.Data)
		}
	})
	t.Run("vidsrc cannot be checked", func(t *testing.T) {
		c := NewCore()
		defer c.Close()
		r := call(t, c, `{"version":1,"operation":"movie_available","provider":"vidsrc","imdb":"tt0816692"}`)
		if r.Error == nil || r.Error.Code != "unsupported_provider" {
			t.Fatalf("vidsrc: %+v", r)
		}
	})
}

// A server whose video host reports its own name must still be skipped by
// the name it was listed under, or a failing copy comes back every time the
// player asks for another one.
func TestPickMovieStreamSkipsByListedServer(t *testing.T) {
	sources := []movies.Source{
		{Server: "server 3", Resolve: func() (movies.Stream, error) {
			return movies.Stream{URL: "https://a.example/v.mp4", Server: "Streamtape"}, nil
		}},
		{Server: "server 2", Resolve: func() (movies.Stream, error) {
			return movies.Stream{URL: "https://b.example/v.mp4", Server: "Doodstream"}, nil
		}},
	}
	first, err := pickMovieStream(sources, nil)
	if err != nil || first.Server != "server 3" {
		t.Fatalf("first = %+v, %v; want server 3", first, err)
	}
	second, err := pickMovieStream(sources, []string{first.Server})
	if err != nil || second.Server != "server 2" || second.URL != "https://b.example/v.mp4" {
		t.Fatalf("second = %+v, %v; want server 2", second, err)
	}
	if _, err := pickMovieStream(sources, []string{first.Server, second.Server}); !errors.Is(err, errNoMovieStream) {
		t.Fatalf("all skipped: err = %v, want no stream", err)
	}
}

// Some video hosts refuse a player's own name, and a host that wants its
// token on every address plays through the relay that adds it.
func TestPickMovieStreamNamesBrowserAndMarksSignedHost(t *testing.T) {
	sources := []movies.Source{
		{Server: "server 1", Resolve: func() (movies.Stream, error) {
			return movies.Stream{URL: "https://a.example/pl/x?token=t", HLS: true, Referrer: "https://p.example/", SignedQuery: true}, nil
		}},
	}
	s, err := pickMovieStream(sources, nil)
	if err != nil || s.Headers["User-Agent"] != movies.BrowserUserAgent || s.Headers["Referer"] != "https://p.example/" || !s.signed {
		t.Fatalf("got %+v, %v", s, err)
	}
	c := NewCore()
	t.Cleanup(c.Close)
	stop := c.bypassBlockedHost(t.Context(), &s.stream)
	if stop == nil {
		t.Fatal("signed stream not relayed")
	}
	defer stop()
	if !strings.HasPrefix(s.URL, "http://127.0.0.1:") || len(s.Headers) != 0 {
		t.Fatalf("relayed stream %+v", s.stream)
	}
}
