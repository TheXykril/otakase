# Android TV

The same APK runs on phones and on Android TV (Android 7.0 or newer). On a TV
it switches to a layout made for the remote.

## Moving around

- **Left/Right** on the top bar switch between Home, Search, List and More; **Down**
  or **OK** enters the page, and **Up** from the top of a page goes back to the
  bar.
- Left and Right stay inside each cover row and stop at either end.
  Anime episodes appear directly on the details page in a four-column grid,
  with the same thumbnail cards as desktop. Left/Right moves across a row;
  Up/Down moves between rows and scrolls further episodes into view.
  **Back** from a show returns to the same cover.
- Search keeps the keyboard closed while you move around. Press **OK** on the
  search field to type, then submit to reach the filters and results.
- **Back** on Home asks whether to leave, with Exit already selected.
- Play, pause, seek and next buttons on the remote work in the player.
- On a long page, **Down** past the last button in view scrolls on to the
  next one, or further down the page when only text is left.
- In the player, **Back** hides the controls; with the controls hidden it
  leaves the player.
- If video shows as blocks, dots or green flashes, change **More > Playback >
  Video decoding**. Automatic copies frames on TVs; Software works on every
  TV but uses more power.
- If the whole screen flickers or ghosts, change **More > Playback > Screen
  drawing** and restart the app. Automatic uses Skia on TVs.

Menus scale to your screen by themselves, and Android's larger text setting
still applies.

## Finding an episode

Anime details include **Go to episode**, with current/latest shortcuts and a
keypad. While this dialog is open, the remote's number buttons also enter an
episode number. Confirming selects that card; it does not start playback.
Otakase consumes the number presses it receives in this dialog. Some TVs reserve
these buttons before apps receive them, so this depends on the TV and remote.

The selected card's title appears in a reserved line above the grid.
**Episode details** (or the remote's Info button on a card) opens its full title,
airdate, duration, saved resume point and a synopsis when the source supplies one.
Back returns to the same card. Pressing OK on a card still starts playback.

**More > Playback > Hide episode spoilers** is off by default. When enabled,
unwatched episode titles are hidden, and covers are blurred with a crossed-out
eye. Use **Reveal this episode** in its details to show that episode for this
visit; revealing it does not mark it watched. Watched episodes stay visible.
The setting belongs to the current profile and also applies on phone and desktop,
and to series episodes on a show's page (movies & shows) as well as anime.

## Signing in

Typing a password with a remote is no fun, so the TV shows a QR code and a
short check code. Scan it with your phone, check that the code matches, and
sign in there. Phone and TV must be on the same home network.

**Type on phone** opens a temporary page on your network for typing longer
text.

## Your phone as a remote

On the phone, More > Control TV finds TVs and computers running Otakase on the
same network. Tap one and the TV asks **Allow** over whatever is on screen,
showing two numbers that the phone shows too, so you can tell your phone from
someone else's. Pick Allow and the phone is paired. Not now refuses; after
three refusals in a row phones wait 30 seconds before asking again.

If the phone finds nothing, open More > Phone remote on the TV. It shows a QR
code and a pairing code that lasts ten minutes, with the TV's address under
it: scan the QR code with the phone camera, or tap Enter code on the phone and
type the code (and the address if needed). A computer works the same way from
More > Phone remote. If its firewall is on (Linux or Windows), that page
shows **Allow phone remote**: tap it and enter your password once. Otherwise
allow port 8654 (TCP and UDP) yourself.
Pair once and the phone opens the remote for that TV: cover art, a seek bar
with the opening and ending marked, Skip Intro when it shows on the TV,
ten-second jumps, previous and next episode, volume, and buttons for
episodes, subtitles, audio, quality and stop. While the TV plays, a bar above
the phone's tabs shows what is on and opens the remote again. The remote's
menu disconnects or forgets the TV.

You can also start from the phone. On an anime, film or show page, **Play
on…** lists your paired TVs and computers, this phone, and cast devices
(Chromecast, DLNA, Kodi, any browser) in one place. Pick a TV and the episode
or film starts there while the phone becomes its remote. While watching on
the phone, the player's cast button offers the same list: pick a paired TV
and it moves there at the same spot. Downloads still play on the phone or go
through casting.

While the TV plays something, **Play on…** also offers **Add to queue**:
the episode or film plays on the TV after what is on now. The remote lists
the queue under **Up next on TV**, where the cross takes something off. With
nothing playing, it starts straight away.

When a show or film finishes while a phone controls the TV, the score is
asked on the phone and the TV only shows **Rate it on your phone**. Pick a
score or **Not now**. With no answer in 10 seconds the score is skipped.
Once it ends, the phone also lists the TV's **Where to next?** picks: tap
one to open it on the phone, then Play on.

The TV button at the top of the phone app opens the remote. When one of your
TVs or computers is playing something as you open the app, the now playing
bar shows on its own.

TVs, computers and phones show under their own device name: the name set in
Android's settings (else the maker and model), or the computer's name. The
remote stays upright on the phone and does not turn sideways.

Away from home, or on another network, the remote still works when the
phone and the TV or computer are signed in to the same Otakase account. Keep
Otakase open on the TV. Both only connect out to the internet, so no port or
firewall rule is needed. When the Wi-Fi can't reach the TV the phone controls
it through the account, says **Away, through your Otakase account** and
moves back to the Wi-Fi on its own. When it
can't reach the TV at all, Control TV says why, for example that the TV is
not online on your account or that this phone isn't signed in. The TV's Phone
remote page says whether phones on other networks can reach it. Your TVs show
in Control TV and Play on as **Your account** and pair without a code or
Allow. Turn this off with Settings > Playback > Phone remote from anywhere.

While something plays, the remote's volume slider shows and sets the TV's
own volume on Android TVs, so it matches the TV remote. TVs with a fixed
volume (an amplifier or sound bar sets it) keep using the player's volume. The phone stays connected and shows what the TV is
doing as it happens; if the connection drops it reconnects on its own and
finds the TV again when its address changed, for example after a router
restart. Pairings belong to each profile; forget a TV on the
phone, or every paired phone on the TV.
