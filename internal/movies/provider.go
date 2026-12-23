package movies

import "fmt"

// Provider is a place movies are played from. Some know a title by its IMDb
// id; the rest are a Searcher.
type Provider interface {
	// Open fills in what the provider knows about a movie and lists its
	// servers, in the order to try them.
	Open(movie Movie) (Movie, []Source, error)
}

// Searcher is a provider whose titles are found by name.
type Searcher interface {
	Provider
	// Search returns the movies found for a title.
	Search(query string) ([]Movie, error)
}

// SeriesProvider is a provider with series as well as films. A series is a
// Movie with Series set; it is played an episode at a time.
type SeriesProvider interface {
	Provider
	// OpenEpisode lists one episode's servers, in the order to try them.
	OpenEpisode(show Movie, episode Episode) ([]Source, error)
}

// Provider names.
const (
	// FilmaiName is 8Filmai, in Lithuanian.
	FilmaiName = "8filmai"
	// VidsrcName is vidsrc, in English.
	VidsrcName = "vidsrc"
	// FilmukasName is filmukas.com, family films in Lithuanian.
	FilmukasName = "filmukas"
	// DramacoolName is dramacool.com.tr, Asian dramas and films with English
	// subtitles.
	DramacoolName = "dramacool"
	// TwoEmbedName is 2embed's player, vidsrc.buzz, in English.
	TwoEmbedName = "2embed"
)

// filmai is 8Filmai as a Provider.
type filmai struct {
	site *Site
}

// NewFilmai is 8Filmai as a provider. The caller builds its site, because the
// site remembers its address between runs.
func NewFilmai(site *Site) SeriesProvider { return filmai{site: site} }

func (f filmai) Search(query string) ([]Movie, error) {
	found, err := f.site.Search(query)
	for i := range found {
		found[i].Provider = FilmaiName
	}
	return found, err
}

func (f filmai) Open(movie Movie) (Movie, []Source, error) {
	page, err := f.site.Page(movie.Path)
	if err != nil {
		return movie, nil, err
	}
	page.Provider = FilmaiName
	return page.Movie, f.site.Sources(page), nil
}

func (f filmai) OpenEpisode(show Movie, episode Episode) ([]Source, error) {
	page, err := f.site.Page(show.Path)
	if err != nil {
		return nil, err
	}
	servers, ok := page.EpisodeServers[episode.Number]
	if !ok {
		return nil, fmt.Errorf("8Filmai has no episode %d on %s", episode.Number, show.Path)
	}
	page.Servers = servers
	return f.site.Sources(page), nil
}
