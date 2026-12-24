<p align="center">
  <img src="site/img/icon.svg" width="128" height="128" alt="">
</p>

<h1 align="center">Otakase</h1>

<p align="center"><b>Leave it to Otakase.</b><br>Anime, movies and shows, served on every screen you own. One app that plays whatever you want, remembers every episode and picks up wherever you are. You pick, Otakase handles the rest.</p>

<p align="center">
  <a href="https://github.com/TheXykril/otakase/releases/latest"><img src="https://img.shields.io/github/v/release/TheXykril/otakase?label=release&color=d2492f" alt="Latest release"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/licence-GPL--3.0-c99a2e" alt="GPL-3.0"></a>
  <a href="https://otakase.com/discord/"><img src="https://img.shields.io/badge/discord-join-d2492f?logo=discord&logoColor=white" alt="Discord"></a>
  <a href="https://github.com/TheXykril/otakase/releases"><img src="https://img.shields.io/github/downloads/TheXykril/otakase/total?label=downloads&color=c99a2e" alt="Downloads"></a>
  <a href="#install"><img src="https://img.shields.io/badge/platform-android%20%C2%B7%20android%20tv%20%C2%B7%20windows%20%C2%B7%20macOS%20%C2%B7%20linux-c99a2e" alt="Android, Android TV, Windows, macOS, Linux"></a>
  <a href="#features"><img src="https://img.shields.io/badge/sync-AniList%20%C2%B7%20MAL%20%C2%B7%20Trakt-c99a2e" alt="Syncs with AniList, MyAnimeList and Trakt"></a>
</p>

<p align="center">
  <a href="https://otakase.com/">Website</a> ·
  <a href="#install">Install</a> ·
  <a href="https://otakase.com/help/">Help</a> ·
  <a href="https://otakase.com/discord/">Discord</a>
</p>

Otakase finds the episode, plays it, skips the opening and ending, and
updates AniList or MyAnimeList when you are done. One app for Android phones,
Android TV, Windows, macOS and Linux.

> *Omakase* (「お任せ」) means "I'll leave it to you". Add a little *otaku*
> and you get *otakase*: pick a show and leave the rest to it.

## Features

- Pick a show and press play, with no links to hunt for
- Syncs progress, status, scores and resume position with AniList, MyAnimeList, or both
- Skips openings, endings and filler episodes
- Resumes where you left off, on any of your devices
- Continue watching, the day and time of your next episodes, and a weekly Schedule
- Films and series next to your anime, synced with Trakt, if you turn them on
- Up to eight profiles, each with its own accounts, history and settings
- Android TV with full remote control, sign-in by QR code, and your phone as a remote
- On a computer, a full window or a small keyboard launcher you open with a shortcut
- Works with the Otakase Discord: watch parties, queued shows, and problem reports from the app
- Updates itself on every platform

## Install

The app has its own player, so there is nothing else to install.

### Android phone and Android TV

Install [otakase-android.apk](https://github.com/TheXykril/otakase/releases/latest/download/otakase-android.apk)
(Android 7.0 or newer). Android asks once to allow installing apps from your
browser or file manager.

### Windows

Run [otakase-app-windows-setup.exe](https://github.com/TheXykril/otakase/releases/latest/download/otakase-app-windows-setup.exe).
It installs for your user only, so it needs no administrator rights, and adds
Otakase to the Start menu and the `otakase` command to your terminal.

### macOS

Download [otakase-app-macos.zip](https://github.com/TheXykril/otakase/releases/latest/download/otakase-app-macos.zip),
unzip it and move **Otakase** to Applications. It works on Apple Silicon and
Intel. The app is not signed by Apple yet, so the first time, right-click it
and choose **Open**. For the `otakase` terminal command, choose **Settings >
Playback > Add to apps and terminal** in the app.

### Linux

Download [otakase-app-linux-x86_64.AppImage](https://github.com/TheXykril/otakase/releases/latest/download/otakase-app-linux-x86_64.AppImage)
and install it:

```bash
chmod +x otakase-app-linux-x86_64.AppImage
./otakase-app-linux-x86_64.AppImage --install
```

That puts Otakase in your app menu and the `otakase` command in
`~/.local/bin`, for your user only; afterwards you can delete the download.
Running the AppImage without `--install` also works, and the app offers to
install itself the first time. `otakase --uninstall` removes it again and
keeps your profiles and progress.

### Updates

The app checks for new releases itself and shows when one is out: a line
above the tabs on a phone, an **Update** button beside the tabs on a TV or
computer. Open it to see what is new and press **Update now**. Android asks
you to confirm the first time. After that, on Android 12 and later, updates
install without asking: Otakase closes, and you open it again. On the
computer it offers the update and installs it for you. Your profiles and
progress stay in place.

To try new features early, turn on **Dev builds** in the same place. The app
then also updates to test builds of the next version, which can be broken.
Turn it off to go back to stable: you stay on the test build until the next
release replaces it.

## Getting started

The first start asks a few questions, and you can skip any of them. Sign in with
Discord or Google to keep your profiles on all your devices, or go on without an
account and keep everything on this one. On a TV, scan the code with your phone.

To sync with AniList, MyAnimeList or Trakt, sign in there when it asks, or later
under **Accounts**.

Pick a show, pick an episode, and it plays. **Sub/Dub** and the **Tracks**
button in the player (the subtitles icon on phones and TVs) choose the audio
and subtitles. Skips, quality and volume are under **More > Playback**, or
**Settings > Playback** on a computer.

On a computer, the launcher is a small popup you open with a keyboard shortcut
from anywhere: type to filter, Enter to pick, Esc to go back. Set the shortcut
under **Settings > Playback > Launcher shortcut**.

More on the [help pages](https://otakase.com/help/).

## Help

See [Troubleshooting](https://otakase.com/help/Troubleshooting). **Diagnostics**
in the app shows what went wrong, and **Report a problem** sends it to the team
without an account. Still stuck? Ask on
[Discord](https://otakase.com/discord/) or
[open an issue](https://github.com/TheXykril/otakase/issues).

## Licence

GPL-3.0. See [LICENSE](LICENSE).
