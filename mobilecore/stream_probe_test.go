package mobilecore

import (
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
)

func TestProbeStreamFollowsPlaylistToFirstSegment(t *testing.T) {
	var asked []string
	segment := http.StatusOK
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		asked = append(asked, r.URL.Path+" "+r.Header.Get("Referer")+" "+r.Header.Get("Range"))
		switch r.URL.Path {
		case "/master.m3u8":
			_, _ = w.Write([]byte("#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=1\nhd/index.m3u8\n"))
		case "/hd/index.m3u8":
			_, _ = w.Write([]byte("#EXTM3U\n#EXTINF:4,\nseg0.ts\n#EXTINF:4,\nseg1.ts\n"))
		case "/hd/seg0.ts", "/film.mp4":
			w.WriteHeader(segment)
		default:
			http.NotFound(w, r)
		}
	}))
	t.Cleanup(server.Close)
	s := stream{URL: server.URL + "/master.m3u8", HLS: true, Referrer: "https://site.example/"}
	if err := probeStream(server.Client(), s); err != nil {
		t.Fatal(err)
	}
	want := "/master.m3u8 https://site.example/ |/hd/index.m3u8 https://site.example/ |/hd/seg0.ts https://site.example/ bytes=0-65535"
	if got := strings.Join(asked, "|"); got != want {
		t.Fatalf("asked %q", got)
	}
	segment = http.StatusForbidden
	err := probeStream(server.Client(), s)
	if err == nil || sourceProblem(err) != "site answered 403" {
		t.Fatalf("refused segment gave %v", err)
	}
	segment = http.StatusOK
	if err := probeStream(server.Client(), stream{URL: server.URL + "/film.mp4"}); err != nil {
		t.Fatal(err)
	}
	if err := probeStream(server.Client(), stream{URL: server.URL + "/gone.mp4"}); err == nil {
		t.Fatal("a missing file passed")
	}
}

func TestProbeStreamCarriesSignedHostToken(t *testing.T) {
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Query().Get("token") != "t" {
			http.Error(w, "no token", http.StatusForbidden)
			return
		}
		switch r.URL.Path {
		case "/pl":
			_, _ = w.Write([]byte("#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=1\n/pl/hd\n"))
		case "/pl/hd":
			_, _ = w.Write([]byte("#EXTM3U\n#EXTINF:4,\n/content/seg0\n"))
		}
	}))
	t.Cleanup(server.Close)
	s := stream{URL: server.URL + "/pl?token=t", HLS: true}
	if err := probeStream(server.Client(), s); err == nil {
		t.Fatal("an unsigned probe passed a host that wants the token")
	}
	s.signed = true
	if err := probeStream(server.Client(), s); err != nil {
		t.Fatal(err)
	}
}
