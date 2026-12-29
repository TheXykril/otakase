# Casting

Otakase plays on a Chromecast, a DLNA TV or Kodi on the same network. Most
smart TVs (LG, Samsung, Sony, Hisense, Philips) are DLNA renderers and show up
in the list on their own. **Any browser** shows a link and a QR code: open it
on another phone, TV or console on the network and the episode plays there.

Open a show or film and press the screen button beside **Play**. Pick your TV
once, and everything you play goes there until you pick **This phone** (or
**This computer**) again. While something plays in the player, its cast button
moves it to the TV at the same spot.

While it plays on the TV, the page of the show turns into the controls: seek
bar, pause, skip, volume, subtitles, audio and stop, with the episodes below.
Press another episode to play that one. The next episode starts by itself.

You can leave the page, look around in the app or put the phone away. The TV
plays on. A card above the tabs (on a computer in the corner) has a pause
button and leads back to the controls. **Stop** ends it. So does playing
something on this device. To move the video, press the name of the TV on the
page and pick another screen.

A picture that stands still can burn into a TV. So after five minutes of pause
the TV goes back to its own screen. Press play and the episode goes on where
it was. In a browser the picture goes dark after two minutes; press any key or
tap to see it again.

Downloaded episodes and films cast the same way: the TV fetches the file
from this device, so keep it on and on the same network while it plays.

## Pause when the phone rings

On an Android phone, turn on **Pause the TV when the phone rings** in
Settings, Playback. The TV pauses while you are called and plays on after the
call. It works for a TV this phone casts to and for one it controls on the
same Wi-Fi.

A phone on silent pauses the TV once you answer. To pause it as soon as such a
call comes in, turn on **Also when the phone is silent**. Android then asks
about phone calls. Otakase uses that only to know that the phone rings.

## No TVs found

- The TV must be on (not in deep standby) and on the same network as this
  device, not a guest Wi-Fi.
- On a DLNA TV, check that its "media renderer" or "DLNA" setting is on.
- **On a computer, a firewall is the usual cause.** TVs answer the search
  over UDP, which ufw and firewalld drop by default. A quick test on Linux:
  `sudo ufw disable`, search again, `sudo ufw enable`. If the TV shows up
  with the firewall off, allow your home network in, for example:

  ```bash
  sudo ufw allow from 192.168.0.0/24 comment 'otakase cast'
  ```

  Replace `192.168.0.0/24` with your own network. On Windows, allow Otakase
  on private networks when Windows asks.

## The TV shows nothing, or stops partway

The TV fetches the video from this device, so the same firewall can block
it after the TV was found. Allow your home network as above and cast again.
If it still fails, open **Diagnostics** (in More or Settings) and send what
it shows in the support forum on
[Discord](https://otakase.com/discord/).

## No subtitles on the TV

Some TVs ignore separate subtitle tracks. On a computer with
[ffmpeg](https://ffmpeg.org) installed, Otakase draws the subtitles into the
picture instead, on its own.
