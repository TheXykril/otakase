// Package sources lists the anime sources the app plays from and the bot
// checks.
package sources

import (
	"net/http"

	"github.com/thexykril/otakase/internal/providers"
	"github.com/thexykril/otakase/internal/providers/anikoto"
	"github.com/thexykril/otakase/internal/providers/animex"
	"github.com/thexykril/otakase/internal/providers/anizone"
	"github.com/thexykril/otakase/internal/providers/kickassanime"
	"github.com/thexykril/otakase/internal/providers/megavid"
	"github.com/thexykril/otakase/internal/providers/nyaa"
	"github.com/thexykril/otakase/internal/providers/reanime"
)

// General is every source for all viewers, in the order the app tries them.
// The torrent source comes last: it needs peers before the first frame.
var General = []string{"anikoto", "megavid", "animex", "kickassanime", "anizone", "reanime", "nyaa"}

// Adult is every source that carries only 18+ titles.
var Adult = []string{"sukebei"}

// New builds a source, or returns false for a name that is not one. Sources
// that take a client send every request through it, so cancelling the client's
// requests stops them; anizone, kickassanime and the torrent sources use
// providerhost.HTTPClient and stop at its timeout.
func New(name string, client *http.Client) (providers.Provider, bool) {
	switch name {
	case "anikoto":
		return anikoto.New(client), true
	case "megavid":
		return megavid.New(client), true
	case "animex":
		return animex.New(client), true
	case "reanime":
		return reanime.New(client), true
	case "anizone":
		return &anizone.Provider{}, true
	case "kickassanime":
		return &kickassanime.Provider{}, true
	case "nyaa":
		return nyaa.New(), true
	case "sukebei":
		return nyaa.NewSukebei(), true
	}
	return nil, false
}
