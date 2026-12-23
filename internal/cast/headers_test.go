package cast

import (
	"strings"
	"testing"
)

// One host 403s its video segments unless Origin names the player's domain, and
// a Referer -- even the right one -- does not do. mpv was always sent it; the
// cast never was, so that provider's casts could not fetch a segment.
func TestInputHeadersCarryTheProvidersHeaders(t *testing.T) {
	headers := map[string]string{"Origin": "https://player.test", "Referer": "https://kaa.test/"}
	for name, args := range map[string][]string{
		"remux": BuildRemuxArgs("https://host/master.m3u8", headers),
		"burn":  BuildBurnArgs("https://host/master.m3u8", "s.vtt", Encoder{Name: "libx264"}, 0, headers),
		"probe": ProbeStreamArgs("https://host/master.m3u8", headers),
	} {
		joined := strings.Join(args, " ")
		want := "-headers Origin: https://player.test\r\nReferer: https://kaa.test/\r\n "
		at := strings.Index(joined, want)
		if at < 0 || at > strings.Index(joined, "-i https://host/") {
			t.Errorf("%s: headers missing, doubled, or after the input:\n%q", name, joined)
		}
	}
}

func TestInputHeadersEmpty(t *testing.T) {
	if got := inputHeaderArgs(map[string]string{"Origin": " "}); len(got) != 0 {
		t.Errorf("sent headers with nothing to send: %q", got)
	}
}
