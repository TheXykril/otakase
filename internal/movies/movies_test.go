package movies

import (
	"compress/gzip"
	"net/http"
	"net/http/httptest"
	"path/filepath"
	"strings"
	"testing"
	"time"
)

// Cut from the site's own home page.
const listingHTML = `<div class="items">
<article id="post-featured-18344" class="item movies"><div class="poster br2" style="padding-top: 138%;"><img data-lazyloaded="1" src="data:image/gif;base64,R0lGOD" class="br3 h100" data-src="https://image.tmdb.org/t/p/w185/rFhKkXhk7ClU03jQ5rHIApJDwev.jpg" alt="Karo Mašina online"><a href="https://176.97.124.32/filmas/karo-masina-online/" data-wpel-link="internal"><div class="pname br2b">Karo Mašina</div><div class="see"></div></a></div></article>
<article id="post-1" class="item tvshows"><a href="https://176.97.124.32/serialai/kaulai-11-sezonas-online/"><div class="pname">Kaulai</div></a></article>
<article id="post-2" class="item movies"><a href="https://176.97.124.32/filmas/karo-masina-online/"><div class="pname">Karo Mašina</div></a></article>
<article><div class="image"><a href="https://176.97.124.32/filmas/alkis-online-3/"><img src="https://image.tmdb.org/t/p/w92/x.jpg" alt="Alkis online"></a></div><div class="details"><div class="title"><a href="https://176.97.124.32/filmas/alkis-online-3/">Alkis</a></div><span class="year">2026</span></div></article>
</div>`

// Cut from the site's page for the movie Alkis.
const pageHTML = `<link rel="canonical" href="https://176.97.124.32/filmas/alkis-online-3/">
<div class="sheader"><div class="poster psize"> <img data-lazyloaded="1" src="./x.jpg" data-src="https://image.tmdb.org/t/p/w185/4uNhvGxBDiO0mU5UhxuXBsJwKF3.jpg" alt="Filmas Hungry / Alkis online"></div><div class="data"><h1 class="h1e">Alkis</h1><div style="padding: 10px 0 5px 0px;font-size:15px;">( Hungry )</div><div class="extra"> <span class="date">2026&nbsp;</span><span class="imdb2">4.9</span> <span class="runtime">93 min&nbsp;</span><span class="pt10">Lietuvių k.</span></div></div></div>
<script>var imid='tt34494076';var yt='5zwBu4XdK3U';var data='t/01/34494076||qubt61nlwkxx|jvVlA0BJdqczRGx|';var _0x55291f=_0x253f;</script>`

func TestParseListingKeepsMoviesOnce(t *testing.T) {
	got := parseListing(listingHTML)
	if len(got) != 3 {
		t.Fatalf("want 3 (the repeat left out), got %d: %+v", len(got), got)
	}
	if !got[1].Series || got[1].Path != "/serialai/kaulai-11-sezonas-online/" || got[0].Series {
		t.Errorf("series not told apart: %+v", got)
	}
	if got[0].Path != "/filmas/karo-masina-online/" || got[0].Title != "Karo Mašina" {
		t.Errorf("first movie = %+v", got[0])
	}
	if got[0].Poster != "https://image.tmdb.org/t/p/w185/rFhKkXhk7ClU03jQ5rHIApJDwev.jpg" {
		t.Errorf("poster = %q", got[0].Poster)
	}
	if got[2].Title != "Alkis" || got[2].Year != "2026" {
		t.Errorf("search-result layout read as %+v", got[2])
	}
}

func TestParsePage(t *testing.T) {
	page, err := parsePage(pageHTML)
	if err != nil {
		t.Fatal(err)
	}
	want := Movie{Path: "/filmas/alkis-online-3/", Title: "Alkis", Original: "Hungry", Year: "2026",
		Poster: "https://image.tmdb.org/t/p/w185/4uNhvGxBDiO0mU5UhxuXBsJwKF3.jpg", IMDb: "tt34494076"}
	if page.Movie != want {
		t.Errorf("movie = %+v\nwant   %+v", page.Movie, want)
	}
	if strings.Join(page.Servers, ",") != "t/01/34494076,,qubt61nlwkxx,jvVlA0BJdqczRGx" {
		t.Errorf("servers = %q", page.Servers)
	}
}

func TestParsePageTellsSeriesApart(t *testing.T) {
	series := strings.Replace(pageHTML, "var data='t/01/34494076||qubt61nlwkxx|jvVlA0BJdqczRGx|'",
		"var data='1=2-a/1/31510819||zlimpqfjjx79|6p0wbRqd1WI93l2|lt;'", 1)
	page, err := parsePage(series)
	if err != nil {
		t.Fatal(err)
	}
	if !page.Series || page.HasStreams() || len(page.EpisodeServers) != 1 || page.EpisodeServers[1][2] != "zlimpqfjjx79" {
		t.Fatalf("series page read as %+v", page)
	}
}

func TestSourcesOrder(t *testing.T) {
	site := NewSite("https://example.invalid", "https://127.0.0.1", nil)
	page, _ := parsePage(pageHTML)
	var names []string
	for _, source := range site.Sources(page) {
		names = append(names, source.Server)
	}
	if strings.Join(names, ",") != "server 3,server 2,imgsto.re" {
		t.Errorf("sources = %v", names)
	}
}

// A Streamtape embed page has several lines writing a link, most of them
// decoys; the robotlink one is assembled from two pieces.
func TestStreamtapeLink(t *testing.T) {
	// The script lines as streamtape.com served them for a real movie: the
	// link is split mid-word, one line has an empty string in the middle,
	// and only robotlink's assembles to the right token.
	body := `<script>document.getElementById('ideoolink').innerHTML = "/streamtape.com/get_vi" + ''+ ('xcdbdeo?id=jvVlA0BJdqczRGx&expires=1791200717&ip=F0MOKREAKxSHDN&token=sHWHjT4mBGvQ').substring(1).substring(2);
document.getElementById('botlink').innerHTML = '//streamtape.com/get_v'+ ('xyzaideo?id=jvVlA0BJdqczRGx&expires=1791200717&ip=F0MOKREAKxSHDN&token=sHWHjT4mBGvX').substring(4);
document.getElementById('robotlink').innerHTML = '//streamtape.com/get_v'+ ('xcdideo?id=jvVlA0BJdqczRGx&expires=1791200717&ip=F0MOKREAKxSHDN&token=sHWHjT4mBGvQ').substring(2).substring(1);</script>`
	got, err := streamtapeLink(body)
	if err != nil {
		t.Fatal(err)
	}
	want := "https://streamtape.com/get_video?id=jvVlA0BJdqczRGx&expires=1791200717&ip=F0MOKREAKxSHDN&token=sHWHjT4mBGvQ&stream=1"
	if got != want {
		t.Errorf("link = %q\nwant   %q", got, want)
	}
}

func TestDoodLink(t *testing.T) {
	got := doodLink("https://xyz.cloudatacdn.com/u5kj/abc~", "/pass_md5/123-45-678-1759600000-deadbeef/qubt61nlwkxx", time.UnixMilli(1759600000123))
	if !strings.HasPrefix(got, "https://xyz.cloudatacdn.com/u5kj/abc~") || !strings.HasSuffix(got, "?token=qubt61nlwkxx&expiry=1759600000123") {
		t.Errorf("link = %q", got)
	}
	if len(got) != len("https://xyz.cloudatacdn.com/u5kj/abc~")+10+len("?token=qubt61nlwkxx&expiry=1759600000123") {
		t.Errorf("random part is not 10 characters: %q", got)
	}
}

// The entry domain redirects to wherever the site is; a search follows it,
// remembers the address, and asks again when that address stops answering.
func TestSiteFollowsTheEntryRedirect(t *testing.T) {
	var current *httptest.Server
	origin := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Query().Get("s") != "alkis" {
			http.NotFound(w, r)
			return
		}
		w.Write([]byte(listingHTML))
	}))
	defer origin.Close()
	current = origin
	entry := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		http.Redirect(w, r, current.URL+r.URL.Path, http.StatusMovedPermanently)
	}))
	defer entry.Close()

	var remembered string
	// Start from an address that no longer answers.
	site := NewSite(entry.URL, "http://127.0.0.1:1", func(address string) { remembered = address })
	got, err := site.Search("alkis")
	if err != nil {
		t.Fatal(err)
	}
	if len(got) != 3 {
		t.Fatalf("got %d movies", len(got))
	}
	if remembered != origin.URL {
		t.Errorf("remembered %q, want %q", remembered, origin.URL)
	}
}

// The call as a Doodstream embed page made it, fetched from a home
// connection: the path ends in the token the link needs.
func TestDoodPassPath(t *testing.T) {
	body := `dsplayer.addClass("vjs-waiting"); $.get('/pass_md5/281281071-158-129-1791131115-9053d321a814cdbbc198d82c916fb47b/16e9jd3d6cmp6c6v5a9qohic', function(data) { if (data === "RELOAD"){location.reload();}`
	pass := doodPassPattern.FindString(body)
	if pass != "/pass_md5/281281071-158-129-1791131115-9053d321a814cdbbc198d82c916fb47b/16e9jd3d6cmp6c6v5a9qohic" {
		t.Fatalf("pass path = %q", pass)
	}
	if got := doodLink("https://a.cdn/x~", pass, time.UnixMilli(1)); !strings.HasSuffix(got, "?token=16e9jd3d6cmp6c6v5a9qohic&expiry=1") {
		t.Errorf("link = %q", got)
	}
}

// Cut from an imgsto.re player page fetched from a home connection.
func TestImgstoreLink(t *testing.T) {
	body := `function _0x40b1(){var _0x5bfc1f=['553dPhsbd','953418DmLPex','2290ZPZZKj','aHR0cHMlM0ElMkYlMkZpbWdzdG8ucmUlMkZhcGklMkYxJTJGdCUyRjAxJTJGTGtYV2RuT21DdkNrQTFXdWd6QTRnUSUyRjM0NDk0MDc2JTJGMTc5MTE0OTY5Mi5tcDQ=','8814kmeeTP'];`
	got, err := imgstoreLink(body)
	if err != nil {
		t.Fatal(err)
	}
	if want := "https://imgsto.re/api/1/t/01/LkXWdnOmCvCkA1WugzA4gQ/34494076/1791149692.mp4"; got != want {
		t.Errorf("link = %q\nwant   %q", got, want)
	}
}

func TestDropAdvertCues(t *testing.T) {
	srt := "1\r\n00:00:06,000 --> 00:00:12,074\r\nWatch Online Movies and Series for FREE\r\nwww.osdb.link/lm\r\n\r\n2\r\n00:01:14,908 --> 00:01:17,094\r\nWell, my dad was a farmer.\r\n"
	got := dropAdvertCues(srt)
	if strings.Contains(got, "osdb") || !strings.Contains(got, "farmer") {
		t.Errorf("got %q", got)
	}
	lt := "1\n00:00:30,000 --> 00:00:40,000\nwww.subtitrai.net\n\n2\n00:01:00,000 --> 00:01:02,000\nSee www.example.com for more\n"
	if got := dropAdvertCues(lt); strings.Contains(got, "subtitrai") || !strings.Contains(got, "example") {
		t.Errorf("got %q", got)
	}
}

func TestOpenSubtitlesQuery(t *testing.T) {
	if got := openSubtitlesQuery("tt0816692", Episode{}); got != "imdbid-0816692" {
		t.Errorf("film = %q", got)
	}
	if got := openSubtitlesQuery("tt0903747", Episode{Season: 2, Number: 5}); got != "episode-5/imdbid-0903747/season-2" {
		t.Errorf("episode = %q", got)
	}
}

// Cut from filmukas.com's search results.
func TestFilmukasListing(t *testing.T) {
	body := `<li id="li_3">
		<a href="/pilnametraziai/lape-ir-suo-703"><i class="far fa-play-circle play_button"></i>
		<div class="sound_bars_wrap"><span class="sound_bar" title="Garso takelis: LT"><i class="fa fa-headphones"></i> LT</span></div>
			<img class="leading2 lazyload_" data-src="/inc/i02/media/u/1779455995838.jpg" src="/media/elem/default-image.png" alt="Lapė ir šuo" title="Lapė ir šuo" />
			<span>Lapė ir šuo </span>
		</a>
		</li>
		<li id="li_1">
		<a href="/pilnametraziai/didele-bloga-lape-ir-kitos-istorijos-the-big-bad-fox-and-other-tales-2017-649"><img data-src="/inc/x.jpg" alt="Didelė bloga lapė" /></a>
		</li>
		<li id="li_2"><a href="/serialai/kas-nors-12"><img data-src="/inc/y.jpg" alt="Serialas" /></a></li>
		<li id="li_4"><a href="/pilnametraziai/wonka-736"><img data-src="/inc/z.jpg" alt="Vonka" /><span>Vonka <i class="fas fa-lock thumb_lock"></i></span></a></li>`
	got := NewFilmukas().parseListing(body)
	if len(got) != 2 {
		t.Fatalf("got %+v", got)
	}
	if got[0].Title != "Lapė ir šuo" || got[0].Poster != "https://www.filmukas.com/inc/i02/media/u/1779455995838.jpg" || got[0].Path != "/pilnametraziai/lape-ir-suo-703" {
		t.Errorf("first = %+v", got[0])
	}
	if got[1].Year != "2017" {
		t.Errorf("year = %q", got[1].Year)
	}
}

// Subtitles for the release vidsrc streams come before more downloaded ones
// for another release, and the hearing impaired ones after the plain.
func TestRankSubtitles(t *testing.T) {
	results := []openSubtitle{
		{FileName: "Interstellar.2014.720p.BluRay.x264-DAA.srt", Release: "Interstellar.2014.720p.BluRay.x264-DAA", Downloads: "2294580"},
		{FileName: "Interstellar.2014.1080p.BluRay.x264.YIFY-HI.srt", Release: "Interstellar.2014.1080p.BluRay.x264.YIFY", Downloads: "900000", HearingImpared: "1"},
		{FileName: "Interstellar.2014.1080p.BluRay.x264.YIFY.srt", Release: "Interstellar.2014.1080p.BluRay.x264.YIFY", Downloads: "570122"},
		{FileName: "Interstellar.2014.1080p.BluRay.x264.DTS-RARBG.eng.srt", Release: " Interstellar.2014.1080p.BluRay.x264.DTS-RARBG", Downloads: "274734"},
	}
	ranked := rankSubtitles(results, "Interstellar (2014) (2014) [1080p]/Interstellar.2014.2014.1080p.BluRay.x264.YIFY.mp4")
	if ranked[0].FileName != "Interstellar.2014.1080p.BluRay.x264.YIFY.srt" || ranked[1].HearingImpared != "1" {
		t.Errorf("ranked: %s, %s", ranked[0].FileName, ranked[1].FileName)
	}
	if ranked[3].Release != "Interstellar.2014.720p.BluRay.x264-DAA" {
		t.Errorf("last = %s", ranked[3].FileName)
	}
}

func TestFilmukasPageTitles(t *testing.T) {
	body := `<meta name="description" content="„Vonka“ („Wonka“) yra nuotykių ir fantazijos filmas" />{"datePublished":"2023","description":"x"}`
	if got := firstGroup(body, filmukasOriginalPattern); got != "Wonka" {
		t.Errorf("original = %q", got)
	}
	if got := firstGroup(body, filmukasPublishedPattern); got != "2023" {
		t.Errorf("year = %q", got)
	}
}

// A season page's data line lists each episode's stream ids.
func TestParseSeriesPage(t *testing.T) {
	body := `<link rel="canonical" href="https://176.97.124.32/serialai/kaulai-11-sezonas-online/">
<h1>Kaulai</h1><script>var imid='tt0460627';var data='1=t/01/a|n1|d1|s1|lt;2=|n2||s2|lt;3=||||;';</script>`
	page, err := parsePage(body)
	if err != nil {
		t.Fatal(err)
	}
	if !page.Series || len(page.EpisodeServers) != 2 {
		t.Fatalf("episodes = %v", page.EpisodeServers)
	}
	if got := page.EpisodeServers[2]; got[1] != "n2" || got[3] != "s2" || got[0] != "" {
		t.Errorf("episode 2 servers = %q", got)
	}
}

// The stream links are asked for with the token the player page carries,
// found the way the player finds it: the embed page names a player host,
// whose page holds the token.
func TestVidsrcAPIToken(t *testing.T) {
	var player *httptest.Server
	player = httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		switch r.URL.Path {
		case "/embed/tv/tt1":
			w.Write([]byte(`<script>window.CFG = {"playerUrl":"\/embed\/player\/tv\/tt1?vs=abc&x=1"};</script>`))
		case "/embed/player/tv/tt1":
			if r.URL.Query().Get("vs") != "abc" || r.Referer() == "" {
				http.Error(w, "gate", http.StatusForbidden)
				return
			}
			w.Write([]byte(`<script>window.CONFIG = {"apiToken":"tok.en","apiTokenRefresh":true};</script>`))
		default:
			http.NotFound(w, r)
		}
	}))
	defer player.Close()
	embed := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		q := r.URL.Query()
		if r.URL.Path != "/vs_src.php" || q.Get("type") != "tv" || q.Get("id") != "tt1" || q.Get("season") != "2" || q.Get("episode") != "3" {
			http.NotFound(w, r)
			return
		}
		w.Write([]byte(`{"src":"` + player.URL + `/embed/tv/tt1?vs=gate"}`))
	}))
	defer embed.Close()

	v := NewVidsrc()
	v.Embed = embed.URL
	token, origin, err := v.apiToken("tt1", Episode{Season: 2, Number: 3})
	if err != nil || token != "tok.en" || origin != player.URL {
		t.Fatalf("token = %q, origin = %q, err = %v", token, origin, err)
	}

	v.Embed = ""
	if token, _, err := v.apiToken("tt1", Episode{}); token != "" || err != nil {
		t.Errorf("no embed site should mean no token: %q %v", token, err)
	}
}

// A stream host hands out its playlist token only for the API token the
// streams were listed with, and serves the playlist only to the player's
// page, so the stream names the player as its referrer.
func TestVidsrcStreamTokenUsesAPIToken(t *testing.T) {
	host := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Path != "/generate.php" || r.URL.Query().Get("api_token") != "tok.en" {
			http.Error(w, "invalid or mismatched api token", http.StatusForbidden)
			return
		}
		w.Write([]byte("a.b.c\n"))
	}))
	defer host.Close()

	v := NewVidsrc()
	v.Client = host.Client()
	s, err := v.withToken(host.URL+"/pl/x/master.m3u8", "tok.en", "https://player.example")
	if err != nil {
		t.Fatal(err)
	}
	if s.URL != host.URL+"/pl/x/master.m3u8?token=a.b.c" || s.Referrer != "https://player.example/" || !s.HLS {
		t.Errorf("stream = %+v", s)
	}
	if _, err := v.withToken(host.URL+"/pl/x/master.m3u8", "", ""); err == nil {
		t.Error("a host that refused the token gave a stream")
	}
	if s, _ := v.withToken(host.URL+"/pl/__TOKEN__/m.m3u8", "tok.en", ""); s.URL != host.URL+"/pl/a.b.c/m.m3u8" || s.Referrer != "" {
		t.Errorf("stream = %+v", s)
	}
}

// The subtitle site names the format, which ends up in the file's name.
func TestSubtitleFilesStayInTheirFolder(t *testing.T) {
	site := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		z := gzip.NewWriter(w)
		z.Write([]byte("1\n00:00:01,000 --> 00:00:02,000\nHello\n"))
		z.Close()
	}))
	defer site.Close()
	dir := t.TempDir()
	t.Setenv("TMPDIR", dir)
	t.Setenv("TMP", dir)
	got, err := saveGzipped(site.Client(), site.URL, "tt1-eng-1.x/../../../outside")
	if err != nil {
		t.Fatal(err)
	}
	if filepath.Dir(got) != filepath.Join(dir, "otakase-subtitles") {
		t.Errorf("saved as %s", got)
	}
}
