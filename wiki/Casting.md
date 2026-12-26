# Casting

The cast button in the player sends the episode to a Chromecast, a DLNA TV
or Kodi on the same network. Most smart TVs (LG, Samsung, Sony, Hisense,
Philips) are DLNA renderers and show up in the list on their own. The last
entry, **Any phone, TV or console on this network**, shows a link and a QR
code: open it in any browser on the network and the episode plays there.

While casting, your phone turns into the TV's remote: play, skip, volume,
episodes, subtitles and audio on one upright screen. The menu at the top right
moves the cast to another device or tries another copy. **Stop casting**
brings the video back to the phone. Leaving the screen ends the cast, so it
asks for a second Back. On a computer the player's own controls drive the TV.

A picture that stands still can burn into a TV. So after five minutes of pause
the TV goes back to its own screen. Press play and the episode goes on where
it was. In a browser the picture goes dark after two minutes; press any key or
tap to see it again.

Downloaded episodes and films cast the same way: the TV fetches the file
from this device, so keep it on and on the same network while it plays.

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
