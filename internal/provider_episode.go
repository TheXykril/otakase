package internal

import (
	"fmt"
	"strings"
)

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
