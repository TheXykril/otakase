package internal

// Watch with me: with DiscordWatchWithMe on and the app linked, playing an
// episode asks the bot for a synced party this app hosts
//
//	POST /v1/party/start {"anilist_id":154587,"episode":12,"title":"Frieren"} → {"id","join_url"}
//
// and the Discord status gets a Watch with me button with the join link.
// Whoever presses it follows this player like in any synced party. Nothing
// is posted anywhere: the link is only on the button. The party ends when
// nothing has played for watchWithMeIdle, when the option is turned off, or
// when the bot ends it; the next episode then starts a new one.

// watchWithMeIdle is how long the party waits for the next episode, and
// watchWithMePoll how often it looks. Tests shorten them.
var ()

// The Community menu's switch.
