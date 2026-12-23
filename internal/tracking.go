package internal

import (
	"errors"
	"strings"
)

// Values of Config.TrackingRemote.
const (
	// TrackingRemoteNone keeps local history only.
	TrackingRemoteNone = "none"

	// TrackingRemoteAniList and TrackingRemoteMyAnimeList track on one site.
	TrackingRemoteAniList = "anilist"

	TrackingRemoteMyAnimeList = "myanimelist"

	// TrackingRemoteBoth keeps AniList and MyAnimeList in step.
	TrackingRemoteBoth = "anilist+myanimelist"
)

// promptTrackingInput asks for one piece of tracker setup: a client id, a
// secret, a pasted callback URL.
//
// These used to be bare line reads from a reader made for that one read, which
// dropped anything typed past the line, so pasting the id and secret together
// lost the secret. Escaping out of an optional question (where empty already
// meant "skip") counts as skipping it; on a required one it is refused as an
// empty answer always was.
func promptTrackingInput(question string, optional bool) (string, error) {
	hint := "esc to go back"
	if optional {
		hint = "leave empty to skip · esc to skip"
	}

	answer, backedOut, promptErr := promptCancelable(GetGlobalConfig(), "Tracker", question, hint)
	if promptErr != nil {
		return "", promptErr
	}
	if !backedOut {
		return answer, nil
	}
	if optional {
		return "", nil
	}
	return "", errors.New("input required")
}

// hasToken reports whether a token lookup produced something usable.
func hasToken(token string, err error) bool {
	return err == nil && strings.TrimSpace(token) != ""
}
