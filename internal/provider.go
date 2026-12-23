package internal

import (
	"errors"
	"fmt"
	"io"
	"net"
	"slices"
	"strings"

	"github.com/thexykril/otakase/internal/providers"
)

// isRetryableProviderError reports whether a provider failure looks transient
// (timeout, reset connection, truncated response) rather than a definitive
// "this host has no such show" answer, which must not be retried.
func isRetryableProviderError(err error) bool {
	if err == nil {
		return false
	}

	var netErr net.Error
	if errors.As(err, &netErr) && netErr.Timeout() {
		return true
	}
	if errors.Is(err, io.EOF) || errors.Is(err, io.ErrUnexpectedEOF) {
		return true
	}

	message := strings.ToLower(err.Error())
	for _, transient := range []string{
		"timeout",
		"deadline exceeded",
		"connection reset",
		"connection refused",
		"unexpected eof",
		"eof",
		"temporary failure",
		"no such host",
		"broken pipe",
		"server misbehaving",
		// Throttling is temporary by definition. Without these a rate-limited
		// provider is treated as a definitive answer: not retried, not cooled
		// down, and reported to the user as though the show does not exist.
		"too many requests",
		"rate limited",
		"rate limit",
		"status 429",
	} {
		if strings.Contains(message, transient) {
			return true
		}
	}
	return false
}

// Provider is a streaming host as the rest of the app sees it: a
// providers.Provider whose episode lookups take the whole Config.
type Provider interface {
	// Name is the provider's id as the Provider setting spells it.
	Name() string
	// SearchAnime finds shows by title in the given audio (sub or dub).
	SearchAnime(title, mode string) ([]SelectionOption, error)
	// EpisodesList is a show's episodes, labelled as the host labels them.
	EpisodesList(id, mode string) ([]string, error)
	// GetEpisodeURL resolves one episode in config.SubOrDub.
	GetEpisodeURL(config Config, id string, epNo int) ([]string, error)
}

// ProviderModeResolver is a Provider that can be asked for a given audio
// rather than the one config.SubOrDub names.
type ProviderModeResolver interface {
	GetEpisodeURLForMode(config Config, id string, epNo int, mode string) ([]string, error)
}

// providerHintResolver also reports the player hints for each stream.
type providerHintResolver interface {
	GetEpisodeURLForModeWithHints(config Config, id string, epNo int, mode string) ([]string, map[string]StreamPlaybackHint, error)
}

// ProviderEpisodeResult is a resolved episode: its stream links and which
// provider, show id and audio they came from.
type ProviderEpisodeResult struct {
	Links     []string                      // stream URLs, preferred first
	LinkHints map[string]StreamPlaybackHint // keyed by link; may be nil

	ProviderName string // host the links came from
	ProviderID   string // the show's id on that host
	Mode         string // audio the links are in
}

// providerIDSeparator joins a provider name to one of its show ids, as in
// "anikoto::21". Stacked search results are keyed this way, since an id means
// nothing to any other host.
const providerIDSeparator = "::" // not valid inside a provider name

// CurrentProvider caches GetProvider's answer. Changing the Provider setting
// resets it to nil.
var CurrentProvider Provider

// normalizeProviderName is the canonical spelling of a provider name, or ""
// when it names no provider.
func normalizeProviderName(name string) string {
	return providers.NormalizeName(name)
}

// uniqueProviderNames returns the canonical form of each name that is a
// provider, keeping the first of any repeats.
func uniqueProviderNames(names []string) []string {
	unique := make([]string, 0, len(names))
	for _, name := range names {
		if name = normalizeProviderName(name); name != "" && !slices.Contains(unique, name) {
			unique = append(unique, name)
		}
	}
	return unique
}

// splitProviderList splits a list written with any of the separators the
// Provider setting has accepted over time.
func splitProviderList(raw string) []string {
	return strings.FieldsFunc(raw, func(r rune) bool {
		return strings.ContainsRune(",+|;", r)
	})
}

// parseProviderConfigParts splits a Provider value into the names it lists,
// unchecked. The value is a JSON list when written by otakase, but anything
// that splits into names is accepted.
func parseProviderConfigParts(value string) []string {
	if parts := parseStringArray(value); len(parts) > 0 {
		return parts
	}
	return splitProviderList(value)
}

// parseProviderConfig returns the providers a Provider value names, in order.
// The stack stands for itself, and a value naming nothing usable falls back
// to the first enabled provider.
func parseProviderConfig(raw string) []string {
	value := strings.TrimSpace(raw)
	if value == "" || isStackedProviderConfig(value) {
		return defaultEnabledProviderStack()
	}

	names := uniqueProviderNames(parseProviderConfigParts(value))
	if len(names) == 0 {
		// parseStringArray splits on commas only, so "anikoto+anineko" comes
		// back as one name that is not a provider.
		names = uniqueProviderNames(splitProviderList(value))
	}
	if len(names) == 0 {
		return []string{firstEnabledProviderName()}
	}
	return names
}

func configuredProviderNames(config *Config) []string {
	raw := ""
	if config != nil {
		raw = config.Provider
	}
	return ensureEnabledProviderNames(parseProviderConfig(raw))
}

// ProviderByName returns a fresh instance of a provider, unless it is
// disabled.
func ProviderByName(requested string) (Provider, error) {
	name := normalizeProviderName(requested)
	if why := providerDisabledReason(name); why != "" {
		return nil, fmt.Errorf("provider %q is disabled: %s", name, why)
	}
	impl, err := providers.New(name)
	if err != nil {
		return nil, err
	}
	return wrapProvider(impl), nil
}

// GetProvider returns the provider at the head of the configured stack,
// falling back to the first enabled one. It is only the right provider for
// ids that came from it; a show's own provider is providerIDForAnime's.
func GetProvider() Provider {
	if CurrentProvider == nil {
		// Stays nil, and is retried next call, when nothing can be made.
		CurrentProvider = headProvider()
	}
	return CurrentProvider
}

// headProvider makes the provider at the head of the configured stack, or
// the first enabled one when that fails. It is nil when neither can be made.
func headProvider() Provider {
	if head, err := ProviderByName(configuredProviderNames(GetGlobalConfig())[0]); err == nil {
		return head
	}
	fallback, err := ProviderByName(firstEnabledProviderName())
	if err != nil {
		return nil
	}
	return fallback
}

// ParseProviderQualifiedID splits an id made by QualifyProviderID. A bare id
// comes back unchanged with ok false.
func ParseProviderQualifiedID(qualified string) (providerName, rawProviderID string, ok bool) {
	name, rawID, found := strings.Cut(qualified, providerIDSeparator)
	if name = normalizeProviderName(name); !found || name == "" || rawID == "" {
		return "", qualified, false
	}
	return name, rawID, true
}

func providerNameForAnime(anime *Anime) string {
	name, _ := providerIDForAnime(anime)
	return name
}

// providerIDForAnime reads the provider and id stored for an anime. A
// qualified id names its own provider; otherwise ProviderName does, and
// without either the id is taken to be GetProvider's.
func providerIDForAnime(anime *Anime) (name, id string) {
	if anime != nil {
		id = anime.ProviderId
		if owner, rawID, ok := ParseProviderQualifiedID(id); ok {
			return owner, rawID
		}
		if owner := normalizeProviderName(anime.ProviderName); owner != "" {
			return owner, id
		}
	}
	return GetProvider().Name(), id
}

// providerNamesForAnime is the order providers are tried in for a show: the
// stack that suits it, then the provider its stored id belongs to, when that
// one is usable for it but not already in the stack.
func providerNamesForAnime(config *Config, anime *Anime) []string {
	names := uniqueProviderNamesKeepingOrder(providerNamesForShow(config, anime))

	stored := normalizeProviderName(providerNameForAnime(anime))
	if stored != "" && ProviderEnabled(stored) && providerSuitsShow(config, anime, stored) && !slices.Contains(names, stored) {
		names = append(names, stored)
	}
	if len(names) == 0 {
		names = append(names, firstEnabledProviderName())
	}
	return names
}

// uniqueProviderNamesKeepingOrder drops repeats from names that are already
// canonical.
func uniqueProviderNamesKeepingOrder(names []string) []string {
	unique := make([]string, 0, len(names))
	for _, name := range names {
		if !slices.Contains(unique, name) {
			unique = append(unique, name)
		}
	}
	return unique
}
