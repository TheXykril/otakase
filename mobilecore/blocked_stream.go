package mobilecore

import (
	"context"
	"net"
	"net/http"
	"net/url"
	"time"

	"github.com/thexykril/otakase/internal/cast"
	"github.com/thexykril/otakase/internal/dnsfallback"
)

// blockedLookupLimit bounds the check of a stream's host before playback.
const blockedLookupLimit = 6 * time.Second

// bypassBlockedHost hands s to the player through a relay on this device
// when this network's DNS hides the host the stream comes from, and always
// on a Samsung TV (see NewTVCore). The player
// looks hosts up itself and would fail; the relay fetches through the core,
// which finds the host's public address. It returns the relay's stop, or nil
// when s plays as it is.
//
// A signed stream (one whose host wants its token on every address) always
// plays through the relay, which adds the token the player would leave out.
func (c *Core) bypassBlockedHost(ctx context.Context, s *stream) func() {
	address, err := url.Parse(s.URL)
	if err != nil || (address.Scheme != "http" && address.Scheme != "https") {
		return nil
	}
	if samsungTV {
		// A relay or torrent of our own already serves from this TV.
		if ip := net.ParseIP(address.Hostname()); ip != nil && ip.IsLoopback() {
			return nil
		}
	} else if !s.signed {
		check, cancel := context.WithTimeout(ctx, blockedLookupLimit)
		defer cancel()
		if !dnsfallback.Default().Blocked(check, address.Hostname()) {
			return nil
		}
	}
	relay, err := cast.NewLocalRelay(&http.Client{Transport: c.transport})
	if err != nil {
		return nil
	}
	relayed := cast.RelayStream{}
	if s.signed {
		relayed = relay.ServeSigned(s.URL, s.Headers)
	} else {
		relayed = relay.Serve(s.URL, s.Headers, "")
	}
	if s.HLS {
		s.URL = relayed.Playlist
	} else {
		s.URL = relayed.File
	}
	// The relay sends the source's headers itself.
	s.Headers = map[string]string{}
	s.Referrer = ""
	return func() { relay.Close() }
}
