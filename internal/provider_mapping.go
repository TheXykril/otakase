package internal

import (
	"errors"
	"fmt"
	"regexp"
	"strconv"
	"strings"

	"github.com/thexykril/otakase/internal/icons"
	"github.com/thexykril/otakase/internal/providers"
)

// ProviderMappingOutcome is how a provider search for a show ended.
type ProviderMappingOutcome int

// How a provider search can end.
const (
	ProviderMappingOK   ProviderMappingOutcome = iota // the show is mapped
	ProviderMappingBack                               // the user backed out
	ProviderMappingQuit                               // the user quit, or a menu broke
)

// providerMappingSearchState is where a provider search for a show stands.
// It starts on the whole stack at once; "try next provider" switches to one
// provider at a time, in stack order.
type providerMappingSearchState struct {
	query string // the term being searched for
	// allProviders is the provider stack, in order.
	allProviders []string
	// sequential is set once "try next provider" is used; from then on only
	// allProviders[providerIndex] is searched.
	sequential    bool // one provider at a time
	providerIndex int  // the one provider, when sequential
	// queryVariants holds alternate titles to try when the primary query finds
	// nothing, so a romaji-only AniList title still resolves on English-indexed
	// providers. It is cleared once the user types a query of their own.
	queryVariants []string
}

// setManualQuery records a user-supplied search term and drops the automatic title
// variants, so an explicit search is never silently replaced by a title guess.
func (st *providerMappingSearchState) setManualQuery(query string) {
	st.query = query
	st.queryVariants = nil
}

// currentProvider is the one provider being searched, or "" when the search
// spans the stack or has run past its end.
func (st *providerMappingSearchState) currentProvider() string {
	if !st.sequential || st.providerIndex >= len(st.allProviders) {
		return ""
	}
	return st.allProviders[st.providerIndex]
}

// activeProviders is what the next search runs against: the whole stack, the
// one provider being tried, or nothing once the stack has run out.
func (st *providerMappingSearchState) activeProviders() []string {
	if st.sequential {
		if name := st.currentProvider(); name != "" {
			return []string{name}
		}
		return nil
	}
	return st.allProviders
}

// currentProviderLabel names the search scope in prompts: "every source" or
// "source 2", never the site.
func (st *providerMappingSearchState) currentProviderLabel() string {
	if st.sequential {
		if name := st.currentProvider(); name != "" {
			return strings.Trim(sourceTag(name), "[]")
		}
		return ""
	}
	return "every source"
}

// nextProviderLabel names the provider "try next provider" would search, or
// "" when there is none. From the whole stack that is its first provider.
func (st *providerMappingSearchState) nextProviderLabel() string {
	var next int
	switch {
	case st.sequential:
		next = st.providerIndex + 1
	case len(st.allProviders) < 2:
		// Searching the only provider on its own would repeat the search.
		return ""
	}
	if next >= len(st.allProviders) {
		return ""
	}
	return st.allProviders[next]
}

// advanceToNextProvider moves the search one provider along the stack. It
// reports false when there is nowhere left to go.
func (st *providerMappingSearchState) advanceToNextProvider() bool {
	switch {
	case st.sequential:
		if len(st.allProviders) == 0 {
			return false
		}
		st.providerIndex++
		return st.providerIndex < len(st.allProviders)
	case len(st.allProviders) < 2:
		return false
	default:
		st.sequential, st.providerIndex = true, 0
		return true
	}
}

// resetToAllProviders goes back to searching the whole stack at once.
func (st *providerMappingSearchState) resetToAllProviders() {
	st.sequential, st.providerIndex = false, 0
}

func searchAnimeForMapping(config *Config, state *providerMappingSearchState, mode string) ([]SelectionOption, error) {
	names := state.activeProviders()
	if len(names) == 0 {
		return nil, nil // the stack has run out
	}

	runSearch := func(query string) ([]SelectionOption, error) {
		return searchAnimeWithProviders(names, query, mode)
	}
	defer BeginBusy(config, "Searching "+state.currentProviderLabel())()

	queries := state.queryVariants
	if len(queries) == 0 {
		queries = []string{state.query}
	}

	var firstErr error
	for _, query := range queries {
		results, err := runSearch(query)
		if err != nil {
			if firstErr == nil {
				firstErr = err
			}
			Log(fmt.Sprintf("Search variant %q failed: %v", query, err))
			continue
		}
		if len(results) > 0 {
			if query != state.query {
				Log(fmt.Sprintf("Search variant %q matched after %q found nothing", query, state.query))
				// Adopt the query that worked so recovery prompts and any later
				// retry stay on the term that actually resolves this show.
				state.query = query
			}
			return results, nil
		}
	}

	return nil, firstErr
}

// optionDisplayName is the most readable name a search result has.
func optionDisplayName(option SelectionOption) string {
	for _, name := range []string{option.Label, option.Title} {
		if name != "" {
			return name
		}
	}
	return option.Key
}

var (
	// anilistCoverID is the AniList media id in an AniList cover URL.
	anilistCoverID = regexp.MustCompile(`anilistcdn/media/anime/cover/(?:large|medium)/(?:bx)?(\d+)`)
	// malImageFile is the file name of a MyAnimeList picture, which only
	// identifies the show once looked up among its pictures on Jikan.
	malImageFile = regexp.MustCompile(`myanimelist\.net/images/anime/[^/]+/([^/]+\.jpg)`)
	// posterMalID is the MAL id in hosts' "/posters/<id>.webp" covers.
	posterMalID = regexp.MustCompile(`/posters/(\d+)(?:\.webp)?`)
)

// ensureMalID looks up the anime's MAL id from its AniList id when it is not
// known yet. It returns the id, 0 when the lookup found nothing.
func ensureMalID(anime *Anime) int {
	if anime.MalId == 0 {
		id, _ := GetAnimeMalID(anime.AnilistId)
		anime.MalId = id
	}
	return anime.MalId
}

// providerListingMatch says how a search result is known to be the anime, or
// "" when it is not.
func providerListingMatch(anime *Anime, option SelectionOption, malPictures func() []string) string {
	if malID := malIDFromProviderExtraData(option.ExtraData); malID != 0 && malID == anime.MalId {
		return "the MAL id in its search data"
	}
	thumbnail := option.Thumbnail
	switch {
	case strings.Contains(thumbnail, "anilist.co"):
		if m := anilistCoverID.FindStringSubmatch(thumbnail); m != nil && m[1] == strconv.Itoa(anime.AnilistId) {
			return "its AniList cover"
		}
	case strings.Contains(thumbnail, "myanimelist.net"):
		m := malImageFile.FindStringSubmatch(thumbnail)
		if m == nil {
			break
		}
		for _, picture := range malPictures() {
			if strings.Contains(picture, m[1]) {
				return "its MyAnimeList cover " + m[1]
			}
		}
	case strings.Contains(thumbnail, "/posters/"):
		if m := posterMalID.FindStringSubmatch(thumbnail); m != nil && anime.MalId != 0 && m[1] == strconv.Itoa(anime.MalId) {
			return "the MAL id in its poster"
		}
	}
	return ""
}

// malPictureLoader returns a function that fetches the anime's pictures from
// Jikan on its first call and remembers them. Most searches have no
// MyAnimeList covers, and those never pay for the request.
func malPictureLoader(anime *Anime) func() []string {
	var pictures []string
	loaded := false
	return func() []string {
		if loaded {
			return pictures
		}
		loaded = true
		if ensureMalID(anime) == 0 {
			return nil
		}
		urls, err := ShowPictures(anime.MalId)
		if err != nil {
			Log(fmt.Sprintf("Failed to fetch Jikan pictures: %v", err))
		}
		pictures = urls
		return pictures
	}
}

// nextProviderOption is the "try next provider" entry, when there is a next
// provider to try.
func nextProviderOption(state *providerMappingSearchState) []SelectionOption {
	next := state.nextProviderLabel()
	if next == "" {
		return nil
	}
	return []SelectionOption{{Key: "next_provider", Label: fmt.Sprintf("Try next source (%s)", strings.Trim(sourceTag(next), "[]")), Icon: icons.Skip}}
}

// recoveryAction reads a recovery menu's answer, folding the menu's own exit
// entries into "back" and "quit".
func recoveryAction(selected SelectionOption) string {
	selected = NormalizeSelectionKey(selected)
	switch {
	case SelectionMeansQuit(selected):
		return "quit"
	case SelectionMeansBack(selected) || selected.Key == "back":
		return "back"
	default:
		return selected.Key
	}
}

// activeProviderName is the provider an unqualified result came from: the
// one being searched on its own, else the head of the stack.
func activeProviderName(config *Config, state *providerMappingSearchState) string {
	if state != nil {
		if single := state.currentProvider(); single != "" {
			return single
		}
	}
	stack := configuredProviderNames(config)
	if len(stack) == 0 {
		return firstEnabledProviderName()
	}
	return stack[0]
}

// providerNameFromSelectionLabel reads the provider from the " [name]" a
// stacked search appends to a label.
func providerNameFromSelectionLabel(text string) string {
	label := strings.TrimSpace(text)
	open := strings.LastIndex(label, " [")
	if open <= 0 || !strings.HasSuffix(label, "]") {
		return ""
	}
	return normalizeProviderName(strings.TrimSpace(label[open+2 : len(label)-1]))
}

// providerNameFromSelection works out which provider a picked result belongs
// to: from a qualified key, the label's suffix, or the search scope.
func providerNameFromSelection(config *Config, state *providerMappingSearchState, option SelectionOption) string {
	name, _, qualified := ParseProviderQualifiedID(option.Key)
	if !qualified {
		name = providerNameFromSelectionLabel(option.Label)
	}
	if name == "" {
		name = activeProviderName(config, state)
	}
	return name
}

// assignProviderMapping stores id on the anime. A qualified id names its own
// provider; for a bare one, owner says which provider it came from.
func assignProviderMapping(anime *Anime, id string, owner func() string) {
	if name, rawID, ok := ParseProviderQualifiedID(id); ok {
		anime.ProviderName, anime.ProviderId = name, rawID
		return
	}
	anime.ProviderId, anime.ProviderName = id, owner()
}

// applyMatchedProviderMapping files the id auto-matching put in
// anime.ProviderId under the provider it came from.
func applyMatchedProviderMapping(config *Config, state *providerMappingSearchState, anime *Anime) {
	assignProviderMapping(anime, anime.ProviderId, func() string {
		return activeProviderName(config, state)
	})
}

// applySelectedProviderMapping maps the anime to a result the user picked.
func applySelectedProviderMapping(config *Config, state *providerMappingSearchState, anime *Anime, selected SelectionOption) {
	assignProviderMapping(anime, selected.Key, func() string {
		return providerNameFromSelection(config, state, selected)
	})
}

// promptCustomProviderSearchQuery asks what to search the providers for,
// starting from the name that has been tried so far.
//
// Escape, or an emptied field, cancels: this question is one keypress away from
// a list of results, and changing your mind about it should leave the search as
// it was rather than run it again for nothing.
func promptCustomProviderSearchQuery(config *Config, currentQuery, hint string) (string, bool, error) {
	return customProviderQueryFromAnswer(currentQuery, func() (string, bool, error) {
		return promptCancelableWithDefault(config, "Search", "Search under a different name", hint, currentQuery)
	})
}

// customProviderQueryFromAnswer turns an answer into the name to search for.
//
// The asking is a parameter so the rule worth pinning -- that backing out
// leaves the search as it was, rather than clearing it -- can be tested without
// a terminal, which the prompt itself needs.
func customProviderQueryFromAnswer(currentQuery string, ask func() (string, bool, error)) (string, bool, error) {
	answer, cancelled, err := ask()
	switch {
	case err != nil:
		return currentQuery, false, err
	case cancelled:
		return currentQuery, true, nil
	default:
		return answer, false, nil
	}
}

// persistRemappedProvider saves a new mapping to the history, keeping the
// episode and position already saved for the show. A show not in the history
// yet starts at the episode after its tracker progress.
func persistRemappedProvider(historyPath string, history *[]Anime, entry *Entry, anime *Anime, title string) error {
	if anime == nil || entry == nil {
		return errors.New("missing anime data")
	}

	episode, position, duration := 1, 0, 0
	if history != nil {
		if prev := LocalFindAnime(*history, anime.AnilistId, ""); prev != nil {
			episode, position, duration = prev.Ep.Number, prev.Ep.Player.PlaybackTime, prev.Ep.Duration
			if name := GetAnimeName(*prev); name != "" {
				title = name
			}
		}
	}
	if episode < 1 {
		episode = max(nextEpisodeFromProgress(entry.Progress), 1)
	}

	err := LocalRemapAnimeProvider(historyPath, anime.AnilistId, anime.ProviderName, anime.ProviderId, title, episode, position, duration)
	if err == nil && history != nil {
		*history = LocalGetAllAnime(historyPath)
	}
	return err
}

// translationModeOf is the configured audio, normalised; sub without a config.
func translationModeOf(config *Config) string {
	if config == nil {
		return "sub"
	}
	return normalizeTranslationType(config.SubOrDub)
}

// episodeLinkFailureRecoveryOptions lists what can be done about an episode
// that resolved nowhere, most useful first. The menu keeps this order.
func episodeLinkFailureRecoveryOptions(mode string, withAudio bool) []SelectionOption {
	options := []SelectionOption{{Key: "remap", Label: "Search for this anime again", Icon: icons.Search}}
	if withAudio {
		alternate := alternateTranslationType(mode)
		options = append(options, SelectionOption{Key: "audio", Label: fmt.Sprintf("Try other audio (%s)", alternate), Icon: icons.Audio})
	}
	return append(options, SelectionOption{Key: "episode", Label: "Change episode number (if this one is wrong)", Icon: icons.Number})
}

// episodeLinkFailureDiagnosis says which episode was looked for, where, and
// why that failed, in a few lines.
func episodeLinkFailureDiagnosis(config *Config, anime *Anime, lastErr error) string {
	title, episode := "this anime", 0
	if anime != nil {
		episode = anime.Ep.Number
		if named := strings.TrimSpace(GetAnimeName(*anime)); named != "" {
			title = named
		}
	}
	tried := strings.Join(providerNamesForShow(config, anime), ", ")
	if tried == "" {
		tried = "none"
	}

	diagnosis := fmt.Sprintf("Couldn't find Episode %d (%s) for %q\nTried: %s", episode, translationModeOf(config), title, tried)
	if lastErr == nil {
		return diagnosis
	}
	reason := strings.TrimSpace(lastErr.Error())
	if reason == "" {
		return diagnosis
	}
	// One short line; the full error is in the log.
	if len(reason) > 160 {
		reason = reason[:157] + "..."
	}
	return diagnosis + "\nReason: " + reason
}

// episodeRecovery is what resolveEpisodeLinksWithRecovery remembers between
// attempts at the same episode.
type episodeRecovery struct {
	config *Config
	anime  *Anime
	entry  *Entry

	// offerAudio is whether the menu still offers the other audio. It goes
	// once that language is known to have nothing either.
	offerAudio     bool
	triedAutoAudio bool
	// triedRemap bounds a spawned cast window, which has nobody to back out
	// of the menu and answers it itself: one automatic remap, then stop.
	// Ignored when a viewer is present.
	triedRemap bool
}

// changeEpisode asks for a different episode number. Backing out returns to
// the menu this was chosen from; a number that is not one is asked for again
// by the prompt rather than costing the menu.
func (r *episodeRecovery) changeEpisode() {
	hint := "a number · esc to go back"
	if name, id := AnimeProviderID(r.anime); id != "" {
		listed, err := EpisodesList(QualifyProviderID(name, id), r.config.SubOrDub)
		if err == nil && len(listed) > 0 {
			hint = fmt.Sprintf("the source lists up to %v · esc to go back", listed[len(listed)-1])
		}
	}
	number, cancelled, err := promptEpisodeCancelable(r.config, "Episode",
		"Change the episode number, if this one is wrong",
		hint)
	switch {
	case err != nil:
		Log("Episode number prompt failed: " + err.Error())
	case !cancelled:
		r.anime.Ep.Number = number
		r.anime.Ep.NextEpisode = NextEpisode{}
	}
}

// malIDFromProviderExtraData is the MAL id a provider attached to a search
// result, or 0.
func malIDFromProviderExtraData(data any) int {
	switch hit := data.(type) {
	case providers.SearchHit:
		return hit.MalID
	default:
		return 0
	}
}
