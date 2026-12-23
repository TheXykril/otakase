package internal

import (
	"net/http"

	_ "github.com/thexykril/otakase/internal/loadproviders"

	"github.com/thexykril/otakase/internal/providerhost"
	"github.com/thexykril/otakase/internal/providers"
)

// The providers package cannot import this one, so what it needs from the
// app is handed to it here.
func init() {
	providerhost.HTTPClient = func() *http.Client { return sharedHTTPClient }
	providerhost.Log = func(msg string) { _ = Log(msg) }
}

// normalizeTranslationType is the canonical "sub" or "dub" for an audio value.
func normalizeTranslationType(audio string) string {
	return providers.NormalizeTranslationType(audio)
}

// alternateTranslationType is the other audio: dub for sub and vice versa.
func alternateTranslationType(audio string) string {
	return providers.AlternateTranslationType(audio)
}

func toPlaybackConfig(config Config) providers.PlaybackConfig {
	return providers.PlaybackConfig{SubOrDub: config.SubOrDub, SubStyle: config.SubStyle}
}

// fromStreamHints converts a provider's stream hints to this package's type.
// No hints come back as nil.
func fromStreamHints(in map[string]providers.StreamPlaybackHint) map[string]StreamPlaybackHint {
	if len(in) == 0 {
		return nil
	}
	converted := make(map[string]StreamPlaybackHint, len(in))
	for link, hint := range in {
		converted[link] = StreamPlaybackHint{
			Referrer:     hint.Referrer,
			Subtitle:     hint.Subtitle,
			Headers:      hint.Headers,
			FlixCloudKey: hint.FlixCloudKey,
			Subtitles:    hint.Subtitles,
			HLS:          hint.HLS,
		}
	}
	return converted
}

// providerAdapter presents a providers.Provider as this package's Provider,
// whose methods take the whole Config.
type providerAdapter struct {
	inner providers.Provider // the host being adapted
}

func wrapProvider(provider providers.Provider) Provider {
	return &providerAdapter{inner: provider}
}

func (a *providerAdapter) Name() string { return a.inner.Name() }

func (a *providerAdapter) SearchAnime(title, mode string) ([]SelectionOption, error) {
	found, err := a.inner.SearchAnime(title, mode)
	if len(found) == 0 {
		return nil, err
	}
	options := make([]SelectionOption, len(found))
	for i, option := range found {
		options[i] = SelectionOption{
			Key:       option.Key,
			Label:     option.Label,
			Title:     option.Title,
			Thumbnail: option.Thumbnail,
			ExtraData: option.ExtraData,
		}
	}
	return options, err
}

func (a *providerAdapter) EpisodesList(id, mode string) ([]string, error) {
	return a.inner.EpisodesList(id, mode)
}

func (a *providerAdapter) GetEpisodeURL(config Config, id string, epNo int) ([]string, error) {
	playback := toPlaybackConfig(config)
	return a.inner.GetEpisodeURL(playback, id, epNo)
}

// GetEpisodeURLForMode asks for mode even of a provider that only reads
// SubOrDub, by setting it to mode.
func (a *providerAdapter) GetEpisodeURLForMode(config Config, id string, epNo int, mode string) ([]string, error) {
	moded, ok := a.inner.(providers.ModeResolver)
	if !ok {
		config.SubOrDub = mode
		return a.GetEpisodeURL(config, id, epNo)
	}
	return moded.GetEpisodeURLForMode(toPlaybackConfig(config), id, epNo, mode)
}

func (a *providerAdapter) GetEpisodeURLForModeWithHints(config Config, id string, epNo int, mode string) ([]string, map[string]StreamPlaybackHint, error) {
	resolver, ok := a.inner.(providers.HintResolver)
	if !ok {
		links, err := a.GetEpisodeURLForMode(config, id, epNo, mode)
		return links, nil, err
	}
	links, hints, err := resolver.GetEpisodeURLForModeWithHints(toPlaybackConfig(config), id, epNo, mode)
	return links, fromStreamHints(hints), err
}

// SkipRange passes on the opening and ending a provider ships with its streams.
// Without it the adapter hid them: the skip lookup asks for this method, and
// no provider it was handed ever had it. A provider with nothing to say
// reports nothing, which the lookup reads as "ask the next source".
func (a *providerAdapter) SkipRange(id, mode string, epNo int) (intro, outro []int, err error) {
	if ranger, ok := a.inner.(providers.SkipRanger); ok {
		return ranger.SkipRange(id, mode, epNo)
	}
	return nil, nil, nil
}
