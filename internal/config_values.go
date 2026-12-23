package internal

// Values of Config.TrackingRemote.
const (
	// TrackingRemoteNone keeps local history only.
	TrackingRemoteNone = "none"

	// TrackingRemoteAniList and TrackingRemoteMyAnimeList track on one site.
	TrackingRemoteAniList     = "anilist"
	TrackingRemoteMyAnimeList = "myanimelist"

	// TrackingRemoteBoth keeps AniList and MyAnimeList in step.
	TrackingRemoteBoth = "anilist+myanimelist"
)

// Defaults of settings the helper writes to the config file but never reads.
const (
	CastBrowserSubtitlesSoft = "soft"
	CastNextEpisodeCountdown = "countdown"
	DefaultDiscordBotURL     = "https://bot.xyverion.com"
	OtakaseDiscordAppID      = "1556589176164589578"
)

// allProviders is MovieProvider's value for searching every provider at once.
const allProviders = "all"
