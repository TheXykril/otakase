# Desktop

The desktop app runs on Windows, macOS and Linux. Download it from the
[website](https://otakase.com/#download).

## Opening it

Once installed, Otakase is in your app menu (the Start menu, Launchpad or
your Linux launcher) and `otakase` opens it from a terminal; `otakase
--launcher` opens the launcher.

- **Windows:** the installer does both, and adds **Otakase Launcher** to the
  Start menu.
- **macOS:** with Otakase in Applications, choose **Settings > Playback > Add
  to apps and terminal** for the command. macOS asks for your password when
  `/usr/local/bin` needs it.
- **Linux:** run the AppImage with `--install`, or accept the offer the app
  makes on its first start (also under **Settings > Playback > Add to apps
  and terminal**). It moves to `~/.local/share/otakase-app`, links
  `~/.local/bin/otakase` and adds the app menu entry and icon. If your
  terminal cannot find `otakase`, add `~/.local/bin` to your `PATH`.
  `otakase --uninstall` takes it all out again and keeps your profiles and
  progress.

## The window

The pages are in a bar at the top, with window buttons in the style of your
system. **Esc** goes back. In the player, move the mouse to show the controls.

You can also move with the arrow keys and Tab. They show an outline around what
is selected, which goes away when you use the mouse.

## Finding an episode

**Go to episode** on an anime's page jumps to a number without playing it.
**Episode details** shows the title, air date and synopsis of the episode under
the mouse or the outline. Holding the mouse button on an episode, or pressing
the Menu key, opens the same details.

Turn on **Settings > Playback > Hide episode spoilers** to hide the titles and
blur the pictures of episodes you have not watched. **Reveal this episode** in
the details shows that one until you leave the page.

## Small window

Press **T** in the player, or its **Small window** button, and the video moves
to a small window in the corner of the screen. It stays above your other
windows and goes on with the next episode.

- Drag it anywhere, and pull its edges to make it bigger or smaller.
- Move the mouse over it for the buttons. The player's keys work there too.
- Double click it, or press **T** or **Esc**, for the big window.
- **×** stops the video and puts Otakase away in the taskbar.

On Linux with Wayland only the desktop decides which window is on top. Otakase
does it by itself on Hyprland and sway. On GNOME and KDE, right click the small
window and choose **Always on Top** (**Keep Above Others** on KDE).

## Player keys

The player takes mpv's keys. **?** shows this list in the player.

| Key | Does |
| --- | --- |
| Space / P | Play / pause |
| ← / → | Seek 10 seconds (Shift: 1 second) |
| ↑ / ↓ | Volume (9 / 0 for small steps) |
| M | Mute |
| F | Fullscreen (Esc leaves it) |
| T | Small window on top, and back |
| Enter | Skip the opening or ending |
| < / > | Previous / next episode |
| PgUp / PgDn | Previous / next chapter |
| J / Shift+J | Next / previous subtitles |
| V | Subtitles on / off |
| Z / X | Subtitles earlier / later |
| # | Next audio track |
| [ / ] | Slower / faster ({ / } halve or double, Backspace back to normal) |
| Hold the mouse button on the picture | Double speed while you hold |
| , / . | Frame back / forward |
| S | Screenshot, saved in Pictures/Otakase |
| Q | Leave the player |
| Alt+O / Alt+E | Mark the opening / ending; press again where it ends |
| Alt+S | Send your marks to AniSkip |
| Alt+R | Forget your marks |
| Alt+U / Alt+D | The skip you got is right / wrong |
| Alt+K / Alt+N | In a watch party: vote to skip / for the next episode |

## The launcher

The launcher is a small popup you open with a keyboard shortcut from anywhere.
**Settings > Playback > Launcher shortcut** sets it up. On Hyprland it adds
Super+Shift+A for you. On other desktops it shows the command to bind in the
system's keyboard settings, which is the app with `--launcher`. Pressing the
shortcut again closes the popup.

| Key | Does |
| --- | --- |
| Any letters | Filter the list: parts of a title such as "solo lev" are enough |
| Arrows, Page Up / Page Down, Ctrl+J / Ctrl+K | Move |
| Enter | Pick |
| Esc | Clear the filter, then go back, then close |

**Search for…** searches everything instead of filtering the list. Picking an
episode closes the popup and opens the player in a normal window. If your
profile is locked, that window may ask for the code again. Tick **Don't ask on
this computer** there to stop that.

When your profile shows movies & shows (**Settings > Look & sound > This profile
shows**), the launcher lists the films and series you are watching and your
Trakt watchlist, searches them along with anime, and has a **Trending movies &
shows** list.

The popup opens in front of other windows, on the screen you are using. On older
Hyprland versions, and on Sway and i3, it is a floating window.

## Discord status

With the Discord app open on the same computer, your Discord status shows
what is playing: the show, the episode, its cover and the time left, with
links to AniList and MyAnimeList (or a **Watch with me** button while Watch with
me is on). Films and series show too. Turn it off under **Settings >
Playback > Show what I watch in Discord**.

## Updates

The app checks for new releases and installs them:

- **Windows:** runs the new installer silently.
- **macOS:** swaps in the new app. It is not signed by Apple yet, so the
  first start needs right-click > Open.
- **Linux:** replaces the AppImage it was started from (the installed one
  after `--install`, so the menu entry and `otakase` stay the same). If it can't
  replace the file, it links to the download page instead.

**Dev builds** (**Settings > About & updates**) also offers test builds of the
next version. Turn it off and the next stable release replaces the test build.
