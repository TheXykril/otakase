package providers

// SelectionOption is one show a provider's search found.
type SelectionOption struct {
	// Key is the provider's own id for the show, and Label is the line a
	// menu shows for it.
	Key, Label string
	Title      string
	Thumbnail  string
	// ExtraData is anything else the search returned that can tie the result
	// to a tracker entry. A provider that knows a result's MAL id or episode
	// count attaches a SearchHit.
	ExtraData any
}

// SearchHit is the ExtraData a provider attaches when its search result
// carries a MAL id or an episode count. Zero means unknown.
type SearchHit struct {
	MalID    int
	Episodes int
}

// StreamPlaybackHint is what the player needs to know about one stream URL
// beyond the URL itself.
type StreamPlaybackHint struct {
	Referrer, Subtitle string
	// Headers are extra HTTP headers the stream's CDN requires, passed to the
	// player as they are. A referrer alone is not always enough: one host
	// answers its own video segments with 403 unless Origin names the player's
	// domain.
	Headers map[string]string
	// FlixCloudKey decodes this embed's playlist; reanime.StartRelay takes it.
	FlixCloudKey string
	// Subtitles lists every subtitle track the host offers for the stream, so
	// the player can use a language other than the one Subtitle defaults to.
	// Empty when the host offers one track or none.
	Subtitles []SubtitleTrack
	// HLS marks a stream that is an HLS playlist although its address does
	// not say so (no .m3u8 in it).
	HLS bool
}

// SubtitleTrack is one external subtitle file a host offers.
type SubtitleTrack struct {
	URL string
	// Language is whatever the host calls it: a code ("en", "por") or a name
	// ("English", "Portuguese - Brazilian"). CanonicalLanguage reads either.
	Language string
	// Label is the host's own name for the track, shown in the player.
	Label string
}

// Provider is an anime source: it finds shows and lists their episodes.
type Provider interface {
	// Name is the source's name in the sources package.
	Name() string
	// SearchAnime looks a title up in the given audio.
	SearchAnime(title, mode string) ([]SelectionOption, error)
	// EpisodesList lists a show's episodes by the labels the host uses.
	EpisodesList(id, mode string) ([]string, error)
}

// StreamResolver is a source that turns an episode into stream URLs, best
// first, with what the player needs to know about each. A torrent source is
// not one: it names releases, and torrentstream plays them.
type StreamResolver interface {
	Streams(id string, epNo int, mode string) (links []string, hints map[string]StreamPlaybackHint, err error)
}

// EpisodeChecker answers whether a source has an episode with fewer
// requests than resolving it: no host checks, no second copy once one
// answers. A nil error means the episode is there.
type EpisodeChecker interface {
	HasEpisode(id string, epNo int, mode string) error
}

// CatalogEntry is one show on a source's own listing, under its names.
type CatalogEntry struct {
	Title    string `json:"title"`
	AltTitle string `json:"alt_title,omitempty"`
}

// Cataloguer lists the shows a source carries, a page at a time: sorted by
// one of the source's own orders, or found by a search word. Every show on
// the list can be played from the source, so one page answers for many.
type Cataloguer interface {
	Catalog(sort, query string, page int) ([]CatalogEntry, error)
}

// SkipRanger reports the intro and outro of an episode as [start, end] second
// pairs. A provider that already knows them -- because its stream response
// carries them -- can answer without a second service being asked at all.
type SkipRanger interface {
	SkipRange(id, mode string, epNo int) (intro, outro []int, err error)
}
