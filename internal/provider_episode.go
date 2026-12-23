package internal

import (
	"errors"
	"fmt"
	"slices"
	"strings"
)

// noStreamsError is the alternate audio coming up empty on every provider,
// as opposed to a provider failing to answer.
type noStreamsError struct{ mode string }

func (e noStreamsError) Error() string {
	return fmt.Sprintf("no %s streams available", e.mode)
}

// providerForID returns the provider a qualified id names with the id
// inside it, or GetProvider and the id as given when it is bare.
func providerForID(id string) (Provider, string, error) {
	providerName, rawID, ok := ParseProviderQualifiedID(id)
	if !ok {
		return GetProvider(), id, nil
	}
	provider, err := ProviderByName(providerName)
	return provider, rawID, err
}

// EpisodesList lists a show's episode numbers as its provider writes them.
func EpisodesList(showID, mode string) ([]string, error) {
	provider, rawID, err := providerForID(showID)
	if err != nil {
		return nil, err
	}
	return provider.EpisodesList(rawID, mode)
}

// GetEpisodeURL resolves an episode of a show by id, in config.SubOrDub.
func GetEpisodeURL(config Config, id string, epNo int) ([]string, error) {
	provider, rawID, err := providerForID(id)
	if err != nil {
		return nil, err
	}
	return getProviderEpisodeURLForMode(provider, config, rawID, epNo, config.SubOrDub)
}

func getProviderEpisodeURLForModeWithHints(provider Provider, config Config, id string, epNo int, mode string) ([]string, map[string]StreamPlaybackHint, error) {
	mode = normalizeTranslationType(mode)
	if resolver, ok := provider.(providerHintResolver); ok {
		return resolver.GetEpisodeURLForModeWithHints(config, id, epNo, mode)
	}
	links, err := getProviderEpisodeURLForMode(provider, config, id, epNo, mode)
	return links, nil, err
}

func getProviderEpisodeURLForMode(provider Provider, config Config, id string, epNo int, mode string) ([]string, error) {
	mode = normalizeTranslationType(mode)
	if resolver, ok := provider.(ProviderModeResolver); ok {
		return resolver.GetEpisodeURLForMode(config, id, epNo, mode)
	}
	config.SubOrDub = mode
	return provider.GetEpisodeURL(config, id, epNo)
}

// episodeModeResult resolves an episode in one audio across the providers
// suited to the show.
func episodeModeResult(config Config, anime *Anime, epNo int, mode string) (ProviderEpisodeResult, error) {
	mode = normalizeTranslationType(mode)
	if anime == nil {
		config.SubOrDub = mode
		links, err := GetEpisodeURL(config, "", epNo)
		return ProviderEpisodeResult{Links: links, ProviderName: GetProvider().Name(), Mode: mode}, err
	}
	return episodeModeResultWithProviders(config, anime, epNo, mode, providerNamesForAnime(&config, anime))
}

// episodeModeResultWithProviders tries providerNames in order and takes the
// first that has the episode in mode. The anime's mapping is moved to that
// provider, so the next episode starts there.
func episodeModeResultWithProviders(config Config, anime *Anime, epNo int, mode string, providerNames []string) (ProviderEpisodeResult, error) {
	mode = normalizeTranslationType(mode)
	if len(providerNames) == 0 {
		providerNames = []string{firstEnabledProviderName()}
	}

	var failures []string
	for _, providerName := range providerNames {
		provider, err := ProviderByName(providerName)
		if err != nil {
			failures = append(failures, err.Error())
			continue
		}

		providerID, err := findProviderIDForAnime(provider, &config, anime, mode)
		if err != nil {
			noteProviderResult(providerName, "lookup", err)
			failures = append(failures, fmt.Sprintf("%s lookup: %v", providerName, err))
			continue
		}

		links, linkHints, err := getProviderEpisodeURLForModeWithHints(provider, config, providerID, epNo, mode)

		// A stored id can belong to a different host: otakase used to write the id
		// of whichever provider served an episode next to the name of the first
		// *configured* one, so anineko slugs ended up filed under "anipub" and
		// were handed back to anipub on every later run. Re-derive the mapping
		// once by searching before believing the provider does not carry it.
		if (err != nil || len(links) == 0) && storedProviderIDMatches(anime, providerName, providerID) {
			if fresh, searchErr := searchProviderIDForAnime(provider, &config, anime, mode); searchErr == nil && fresh != providerID {
				Log(fmt.Sprintf("Stored %s id %q did not work; re-derived %q", providerName, providerID, fresh))
				if freshLinks, freshHints, freshErr := getProviderEpisodeURLForModeWithHints(provider, config, fresh, epNo, mode); freshErr == nil && len(freshLinks) > 0 {
					providerID, links, linkHints, err = fresh, freshLinks, freshHints, nil
				}
			}
		}

		if err == nil && len(links) == 0 {
			err = fmt.Errorf("no episode links")
		}
		noteProviderResult(providerName, "episode", err)
		if err != nil {
			failures = append(failures, fmt.Sprintf("%s episode: %v", providerName, err))
			continue
		}

		anime.ProviderName = providerName
		anime.ProviderId = providerID
		result := ProviderEpisodeResult{
			Links:        links,
			LinkHints:    linkHints,
			ProviderName: providerName,
			ProviderID:   providerID,
			Mode:         mode,
		}
		// Every way an episode is resolved for playing, casting or
		// downloading ends here, so the quality is chosen once for all.
		applyQualityPreference(&config, anime, &result)
		return result, nil
	}

	return ProviderEpisodeResult{}, fmt.Errorf("no %s episode links found across providers %s for %q episode %d: %s",
		mode, strings.Join(providerNames, ","), animeSearchTitle(anime), epNo, strings.Join(failures, "; "))
}

// filterExcludedProviders drops the excluded providers, however they are
// spelled, and keeps the rest as given.
func filterExcludedProviders(providerNames []string, exclude []string) []string {
	excluded := uniqueProviderNames(exclude)
	return slices.DeleteFunc(slices.Clone(providerNames), func(name string) bool {
		return slices.Contains(excluded, normalizeProviderName(name))
	})
}

// ResolveEpisodeURLExcludingProvidersMode resolves an episode in an explicit
// audio, skipping the providers in exclude: the ones whose stream just failed.
func ResolveEpisodeURLExcludingProvidersMode(config Config, anime *Anime, epNo int, exclude []string, mode string) (ProviderEpisodeResult, error) {
	providerNames := filterExcludedProviders(providerNamesForAnime(&config, anime), exclude)
	if len(providerNames) == 0 {
		return ProviderEpisodeResult{}, fmt.Errorf("no providers left to try")
	}
	return episodeModeResultWithProviders(config, anime, epNo, mode, providerNames)
}

// isNoStreamsError reports whether err says the other audio has nothing
// anywhere, so offering it again is pointless.
func isNoStreamsError(err error) bool {
	var noStreams noStreamsError
	return errors.As(err, &noStreams)
}

// ResolveEpisodeURL resolves an episode in config.SubOrDub, with no fallback.
func ResolveEpisodeURL(config Config, anime *Anime, epNo int) (ProviderEpisodeResult, error) {
	return episodeModeResult(config, anime, epNo, config.SubOrDub)
}

func audioFallbackPrompt(preferredMode, fallbackMode string) string {
	unavailable := "Sub"
	if normalizeTranslationType(preferredMode) == "dub" {
		unavailable = "Dub"
	}
	return unavailable + " is unavailable for this episode. Play " + fallbackMode + " instead?"
}
