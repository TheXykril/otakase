# Android TV

The same APK runs on phones and on Android TV (Android 7.0 or newer). On a TV
it switches to a layout made for the remote.

## Moving around

- **Left** and **Right** on the top bar switch between Home, Search and More.
  **Down** or **OK** enters the page, and **Up** from the top of a page goes
  back to the bar.
- Left and Right stay inside a row of covers and stop at either end. **Back**
  from a show returns to the cover you opened.
- On a show's page the episodes are in rows of four. Left and Right move
  along a row, Up and Down between rows.
- The keyboard stays closed in Search until you press **OK** on the search
  field. Submit to reach the filters and results.
- On a long page, **Down** past the last button in view scrolls on.
- In the player, **Back** hides the controls. With the controls hidden it
  leaves the player. The play, pause, seek and next buttons on the remote
  work too.
- Two minutes after you pause, the picture goes dark so that it does not burn
  into the screen. **OK** or play plays on, any other button shows the picture
  again.
- Hold **OK** while something plays and it runs twice as fast until you let go.
- **Back** on Home asks whether to leave, with Exit already selected.

Menus scale to your screen by themselves, and Android's larger text setting
still applies.

## The picture looks wrong

- Blocks, dots or green flashes in the video: change **More > Playback >
  Video decoding**. Software works on every TV but uses more power.
- The whole screen flickers or ghosts: change **More > Playback > Screen
  drawing** and restart the app.

## Finding an episode

**Go to episode** on an anime's page jumps to a number. Use the keypad on the
screen or the number buttons on the remote. Some TVs keep the number buttons
for themselves, and then only the keypad works. This selects the episode and
does not start it. Press OK on it to play.

**Episode details**, or the remote's Info button on an episode, shows the full
title, air date, length, where you stopped and a synopsis when there is one.

### Hiding spoilers

Turn on **More > Playback > Hide episode spoilers** to hide the titles and
blur the pictures of episodes you have not watched. **Reveal this episode** in
the episode's details shows that one until you leave the page, without marking
it watched. The setting belongs to your profile, covers series too, and works
the same on phones and computers.

## Signing in

The TV shows a QR code and a short check code, so you never type a password
with the remote. Scan the QR code with your phone, check that the codes match
and sign in there. Phone and TV must be on the same home network.

For longer text, such as a problem report, **Type on phone** shows a QR code.
Scan it and type on the phone instead.

## Your phone as a remote

### Pairing

1. On the phone, open **More > Control TV**. It lists the TVs and computers
   running Otakase on the same network, by the name set on each device.
2. Tap one. The TV asks **Allow** and shows two numbers. The phone shows the
   same two, so you know the request is yours.
3. Pick **Allow** on the TV. You only pair once.

**Not now** refuses. After three refusals in a row phones have to wait 30
seconds before asking again.

If the phone finds nothing, open **More > Phone remote** on the TV or
computer. Scan the QR code there with the phone camera, or tap **Enter code**
on the phone and type the pairing code (and the address, if it asks). A code
lasts ten minutes.

On a computer with a firewall, that page shows **Allow phone remote**. Tap it
and enter your password once, or allow port 8654 (TCP and UDP) yourself.

Pairings belong to each profile. Forget a TV on the phone, or every paired
phone on the TV.

### Using the remote

The remote shows the cover, a seek bar with the opening and ending marked,
ten-second jumps, previous and next episode, volume, and buttons for episodes,
subtitles, audio, quality and stop. A skip button shows when the TV offers one.
The remote stays upright when you turn the phone.

The TV button at the top of the phone app opens the remote. While a TV or
computer of yours plays something, a card above the phone's tabs shows what is
on, pauses it, and opens the remote too. Other news may lie behind it: swipe up
or down to see it.

On Android TVs the volume slider sets the TV's own volume. When an amplifier
or sound bar sets the volume instead, the slider changes the player's volume.

If the connection drops, the phone reconnects on its own and finds the TV
again even when its address changed.

### Starting something from the phone

**Play on…** on an anime, film or show page lists your paired TVs and
computers, this phone and cast devices in one place. Pick a TV and it plays
there, with the phone as its remote. The player's cast button has the same
list and moves what you are watching to the TV at the same spot. Downloads
play on the phone or go through casting.

While the TV plays something, **Play on…** also offers **Add to queue**. The
remote lists the queue under **Up next on TV**, where the cross takes
something off.

When a show or film ends, the phone asks for the score and the TV only shows
**Rate it on your phone**. With no answer in 10 seconds the score is skipped.
The phone then lists the TV's **Where to next?** picks. Tap one to open it on
the phone.

### Away from home

The remote also works from another network when the phone and the TV or
computer are signed in to the same Otakase account. Keep Otakase open on the
TV. You need no port or firewall rule for this, and TVs on your account need no
code or Allow.

The remote then says **Away, through your Otakase account**. It goes back to
the Wi-Fi on its own when it can. If it can't reach the TV at all, Control TV
says why, for example that the TV is not online or this phone isn't signed in.

Turn this off under **More > Playback > Phone remote from anywhere**.
