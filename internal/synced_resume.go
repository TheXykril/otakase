package internal

// Synced resume carries the last watch position between devices in the list
// entry itself: one tag in the AniList notes and the MyAnimeList comments,
// [otakase:5@754] meaning episode 5, 754 seconds in. Anything else the viewer
// wrote in the note is left exactly as it was; only the tag is replaced.
//
// The history file stays the source for this device. The tag only matters to
// a device that has not played that far, and it is only trusted for the
// episode it names.

type syncedResume struct {
	Episode int
	Seconds int
}

func (p syncedResume) valid() bool {
	return p.Episode > 0 && p.Seconds > 0
}
