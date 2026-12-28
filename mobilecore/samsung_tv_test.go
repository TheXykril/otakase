package mobilecore

import (
	"context"
	"io"
	"net"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/thexykril/otakase/internal/dnsfallback"
	"github.com/thexykril/otakase/internal/localserve"
)

// onSamsungTV makes the core behave as on a Samsung TV for one test.
func onSamsungTV(t *testing.T) {
	t.Helper()
	tv, every := samsungTV, localserve.EveryAddress
	samsungTV, localserve.EveryAddress = true, true
	t.Cleanup(func() { samsungTV, localserve.EveryAddress = tv, every })
}

// The TV's player cannot send a Referer, so even a host the network finds
// plays through a relay there, which sends it.
func TestSamsungTVPlaysEveryStreamThroughRelay(t *testing.T) {
	source := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Header.Get("Referer") != "https://player.example/" {
			http.Error(w, "no referer", http.StatusForbidden)
			return
		}
		io.WriteString(w, "film")
	}))
	defer source.Close()
	_, port, _ := net.SplitHostPort(source.Listener.Addr().String())
	r := dnsfallback.New()
	r.Local = func(context.Context, string) ([]net.IP, error) {
		return []net.IP{net.ParseIP("127.0.0.1")}, nil
	}
	old := dnsfallback.SetDefault(r)
	defer dnsfallback.SetDefault(old)
	onSamsungTV(t)
	c := NewCore()
	defer c.Close()

	s := stream{URL: "http://localhost:" + port + "/film.mp4", Headers: map[string]string{"Referer": "https://player.example/"}}
	stop := c.bypassBlockedHost(context.Background(), &s)
	if stop == nil {
		t.Fatal("stream not relayed")
	}
	defer stop()
	if !strings.HasPrefix(s.URL, "http://127.0.0.1:") || !strings.HasSuffix(s.URL, ".mp4") || len(s.Headers) != 0 {
		t.Fatalf("stream %+v", s)
	}
	resp, err := http.Get(s.URL)
	if err != nil {
		t.Fatal(err)
	}
	defer resp.Body.Close()
	if body, _ := io.ReadAll(resp.Body); string(body) != "film" {
		t.Fatalf("got %d %q", resp.StatusCode, body)
	}
}

// A TV that keeps its player from 127.0.0.1 is asked at its network address,
// and then the addresses inside a playlist have to be there too.
func TestSamsungTVPlaylistStaysOnTheAddressAsked(t *testing.T) {
	source := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if strings.HasSuffix(r.URL.Path, ".ts") {
			io.WriteString(w, "segment")
			return
		}
		io.WriteString(w, "#EXTM3U\n#EXTINF:4.0,\n/1.ts\n#EXT-X-ENDLIST\n")
	}))
	defer source.Close()
	var home string
	addrs, _ := net.InterfaceAddrs()
	for _, a := range addrs {
		if n, ok := a.(*net.IPNet); ok && n.IP.To4() != nil && !n.IP.IsLoopback() {
			home = n.IP.String()
		}
	}
	if home == "" {
		t.Skip("this machine has no network address")
	}
	onSamsungTV(t)
	c := NewCore()
	defer c.Close()
	s := stream{URL: strings.Replace(source.URL, "127.0.0.1", "localhost", 1) + "/index.m3u8", HLS: true}
	stop := c.bypassBlockedHost(context.Background(), &s)
	if stop == nil {
		t.Fatal("stream not relayed")
	}
	defer stop()
	get := func(address string) string {
		resp, err := http.Get(address)
		if err != nil {
			t.Fatal(err)
		}
		defer resp.Body.Close()
		body, _ := io.ReadAll(resp.Body)
		return string(body)
	}
	for _, host := range []string{"127.0.0.1", home} {
		playlist := get(strings.Replace(s.URL, "127.0.0.1", host, 1))
		var segment string
		for _, line := range strings.Split(playlist, "\n") {
			if strings.HasPrefix(line, "http") {
				segment = line
			}
		}
		if !strings.HasPrefix(segment, "http://"+host+":") {
			t.Fatalf("asked at %s, got\n%s", host, playlist)
		}
		if got := get(segment); got != "segment" {
			t.Fatalf("segment at %s: %q", host, got)
		}
	}
}

func TestSamsungTVLeavesOwnRelaysAlone(t *testing.T) {
	onSamsungTV(t)
	c := NewCore()
	defer c.Close()
	for _, u := range []string{"http://127.0.0.1:4000/torrent/1", "file:///opt/usr/video.mp4"} {
		s := stream{URL: u, Headers: map[string]string{"Referer": "https://player.example/"}}
		if stop := c.bypassBlockedHost(context.Background(), &s); stop != nil {
			stop()
			t.Fatalf("%s went through a second relay", u)
		}
	}
}
