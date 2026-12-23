package mobilecore

import (
	"context"
	"encoding/json"
	"io"
	"net"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/thexykril/otakase/internal/dnsfallback"
)

// hideHost makes this network's DNS hide every name while public DNS sends
// it to this machine, where the test's servers listen.
func hideHost(t *testing.T) {
	t.Helper()
	r := dnsfallback.New()
	r.Local = func(_ context.Context, host string) ([]net.IP, error) {
		return nil, &net.DNSError{Err: "no such host", Name: host, IsNotFound: true}
	}
	r.Public = func(context.Context, string) ([]net.IP, error) {
		return []net.IP{net.ParseIP("127.0.0.1")}, nil
	}
	old := dnsfallback.SetDefault(r)
	t.Cleanup(func() { dnsfallback.SetDefault(old) })
}

// A stream from a host the network hides reaches the player through a relay
// on this device, which still sends the source's headers.
func TestBlockedStreamPlaysThroughRelay(t *testing.T) {
	var referers []string
	source := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		referers = append(referers, r.Header.Get("Referer"))
		switch r.URL.Path {
		case "/index.m3u8":
			io.WriteString(w, "#EXTM3U\n#EXTINF:4,\nseg1.ts\n#EXT-X-ENDLIST\n")
		case "/seg1.ts":
			io.WriteString(w, "segment")
		default:
			http.NotFound(w, r)
		}
	}))
	defer source.Close()
	_, port, _ := net.SplitHostPort(source.Listener.Addr().String())
	hideHost(t)
	c := NewCore()
	defer c.Close()

	s := stream{URL: "http://video-host.net:" + port + "/index.m3u8", HLS: true, Headers: map[string]string{"Referer": "https://player.example/"}, Referrer: "https://player.example/"}
	stop := c.bypassBlockedHost(context.Background(), &s)
	if stop == nil {
		t.Fatal("stream not relayed")
	}
	defer stop()
	if !strings.HasPrefix(s.URL, "http://127.0.0.1:") || len(s.Headers) != 0 || s.Referrer != "" {
		t.Fatalf("stream %+v", s)
	}
	resp, err := http.Get(s.URL)
	if err != nil {
		t.Fatal(err)
	}
	playlist, _ := io.ReadAll(resp.Body)
	resp.Body.Close()
	var segment string
	for _, line := range strings.Split(string(playlist), "\n") {
		if strings.HasPrefix(line, "http://127.0.0.1:") {
			segment = line
		}
	}
	if segment == "" {
		t.Fatalf("playlist %q", playlist)
	}
	resp, err = http.Get(segment)
	if err != nil {
		t.Fatal(err)
	}
	body, _ := io.ReadAll(resp.Body)
	resp.Body.Close()
	if string(body) != "segment" {
		t.Fatalf("segment %q", body)
	}
	for _, r := range referers {
		if r != "https://player.example/" {
			t.Fatalf("source saw Referer %q", r)
		}
	}
}

// A stream whose host the network finds plays as it is.
func TestOpenStreamIsNotRelayed(t *testing.T) {
	r := dnsfallback.New()
	r.Local = func(context.Context, string) ([]net.IP, error) {
		return []net.IP{net.ParseIP("104.21.1.1")}, nil
	}
	r.Public = func(context.Context, string) ([]net.IP, error) {
		t.Error("public DNS asked for a host the network found")
		return nil, nil
	}
	defer dnsfallback.SetDefault(dnsfallback.SetDefault(r))
	c := NewCore()
	defer c.Close()
	for _, u := range []string{"https://video-host.net/index.m3u8", "http://127.0.0.1:4000/torrent", "magnet:?xt=urn:btih:abc"} {
		s := stream{URL: u}
		if stop := c.bypassBlockedHost(context.Background(), &s); stop != nil || s.URL != u {
			t.Fatalf("%s relayed to %s", u, s.URL)
		}
	}
}

// The app turns the workaround off and on, and learns how many hosts the
// network hid.
func TestDNSFallbackOperation(t *testing.T) {
	hideHost(t)
	c := NewCore()
	defer c.Close()
	if !dnsfallback.Default().Blocked(context.Background(), "video-host.net") {
		t.Fatal("not blocked")
	}
	var got struct {
		Data struct {
			Enabled bool `json:"enabled"`
			Blocked int  `json:"blocked_hosts"`
		} `json:"data"`
	}
	for _, c2 := range []struct {
		input string
		want  bool
	}{
		{`{"version":1,"operation":"dns_fallback","enabled":false}`, false},
		{`{"version":1,"operation":"dns_fallback"}`, false},
		{`{"version":1,"operation":"dns_fallback","enabled":true}`, true},
	} {
		if err := json.Unmarshal([]byte(c.execute(context.Background(), c2.input)), &got); err != nil {
			t.Fatal(err)
		}
		if got.Data.Enabled != c2.want || got.Data.Blocked != 1 {
			t.Fatalf("%s: %+v", c2.input, got.Data)
		}
	}
}

// A resolve made while a copy plays (the other audio lookup, a download)
// keeps the playing copy's relay open; StopPlayback releases them all.
func TestLaterResolveKeepsPlayingRelay(t *testing.T) {
	c := NewCore()
	defer c.Close()
	closed := map[string]bool{}
	relay := func(name string) playbackRelay {
		return playbackRelay{name, func() { closed[name] = true }}
	}
	if !c.keepRelays(relay("playing")) || !c.keepRelays(relay("lookup")) {
		t.Fatal("relays refused")
	}
	if closed["playing"] || closed["lookup"] {
		t.Fatalf("relay closed by a later resolve: %v", closed)
	}
	c.StopPlayback()
	if !closed["playing"] || !closed["lookup"] {
		t.Fatalf("StopPlayback left relays open: %v", closed)
	}
}
