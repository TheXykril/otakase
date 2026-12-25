# Skip times

Openings, endings and recaps skip on their own, as set under **More >
Playback** (**Settings > Playback** on a computer). Otakase first uses the
times that come with the video. If the opening or ending is missing there, it
asks [AniSkip](https://api.aniskip.com/api-docs), [TheIntroDB](https://theintrodb.org)
and [Anime-Skip](https://anime-skip.com). Some episodes have times for only one
of the two, or for neither.

Skipping the ending jumps to the end of the credits, so a scene after them
still plays.

The opening plays the first time you watch a show and is skipped after that,
with a **Play it** button in case you want to hear it. After 12 episodes there
is usually a new song, so it plays once more. **Skip openings** can also be set
to **Always** or **Never**.

TheIntroDB files episodes under TMDB show numbers, so the first time it is
needed Otakase downloads a small lookup table (about 6 MB, refreshed monthly).
Playback is never held up for it.

You can turn off **TheIntroDB skip times** and **Anime-Skip skip times** in the
same place. AniSkip is always on. Anime-Skip limits how often apps may ask, so
it sometimes has no answer.

## Movies and TV series

Films and series get their intro, recap and credits times from TheIntroDB and
follow the same Playback settings. Marking and voting are for anime only.

## See where a skip came from, and vote

In the player, press **Skip times** (the » icon on phones and TVs, the flag
button on desktop). The panel lists every skip in the episode with the service
it came from. Pick one to watch it. For skips from AniSkip, answer **Right
times?** with Yes or No. Your vote goes to AniSkip and helps everyone get
better times.

## Mark missing or wrong times

From the same panel, pick **Mark opening**, **Mark ending** or **Mark recap**
(it says **Fix** when one is already there). A card stays on the video while
it plays:

- **Now** sets the start or the end to the moment playing.
- **−1s** and **+1s** nudge either by a second.
- **Watch start** and **Watch end** jump just before each point, so you can
  check them.
- **Send** sends the times to AniSkip. The player uses them straight away.

A new mark starts where you are, with a typical length (1:30 for openings and
endings), so often only the end needs a nudge. Back closes the card.

Marked times are public, and every player that uses AniSkip gets them. They
are sent with a random id the app makes for your profile and nothing else about
you. You can't mark times for a show that is not on MyAnimeList, because
AniSkip sorts them by its MyAnimeList id.
