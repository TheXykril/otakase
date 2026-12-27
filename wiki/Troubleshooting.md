# Troubleshooting

## No results, or an error with Retry

No results means the search worked but nothing matched. Try another spelling
or clear the filters.

An error with **Retry** means the request failed. Retry asks again and keeps
your search, your filters and what is already on the page.

When Play or Download is greyed out, the line next to it says why: the anime
has not aired yet, episode information is still loading, or the request failed.

## A show is not found, or playback never starts

Otakase keeps trying until the episode plays and remembers what worked for
each show. When nothing works, the problem is usually on the other end and
passes on its own, so try again a little later. **Diagnostics** (in More or
Settings, under **Help & app**) shows what went wrong.

On a playback error, choose **Report playback problem**. It fills in what you
were watching. Nothing is sent until you choose **Send report**, and you can
switch off **Send the app log too**. You need no account.

## The video shows blocks, dots or green flashes

Change **Playback > Video decoding** to Software. The graphics card then stays
out of it, which works everywhere but uses more power.

## The app closes by itself

After the app closes on an error, **Diagnostics** shows a **Crashes** section
with when it happened and why (an error, out of memory, or the app froze).
**Report it** sends it to the team with the app log. Logins, names and
addresses are taken out first. **Clear** removes the saved reports.

## It works on one network but not on another

Some internet providers, routers with a family filter and ad-blocking DNS
services hide addresses Otakase needs. Otakase notices this and looks the
address up through public DNS (Cloudflare, Google or Quad9) instead.
**Diagnostics** tells you when your network does this.

Turn off **Get around DNS blocks** in Playback if you want Otakase to follow
your network's filter. It can't help when a network blocks the connection
itself. Another network or a VPN does.

## An update reports a different signing key

Android only updates an app when the new APK has the same signing key as the
installed one. If you see this message, download the APK from the
[website](https://otakase.com/#download) and open it. Android then checks the
key itself.

If Android refuses it too, the installed app was not an official release.
Uninstall it and install the APK from the website. Uninstalling removes your
history and settings from the device, so sign in to an Otakase account first to
keep them. If the installed app did come from the website, report the problem
with the device model and Android version instead of uninstalling.

## Subtitles show only now and then

The chosen track probably has only signs and songs. In the player, open
**Tracks** (Audio & subs on phones and TVs) and pick a full dialogue track, not
one labelled Forced, Signs or Songs.

If subtitles still stop partway, send a playback report with the episode, the
time, and whether you skipped or jumped before it happened.

## Progress didn't update on AniList or MyAnimeList

Updates are sent in the background and can take a moment. When a tracker is
down, Otakase keeps the update and tries again by itself.

The Accounts card shows when something needs attention. Inside **Accounts** you
see updates being sent, failures and the last update sent since you opened the
app. If a tracker rejected your sign-in, sign in again there.

## The TV can't finish signing in

Phone and TV need to be on the same home network. Guest Wi-Fi often keeps
devices apart. Check that the code on the phone matches the one on the TV.

## Linux asks for a keyring password when signing in

Otakase keeps sign-ins in your system keyring. Desktops like GNOME and KDE
unlock it when you log in. On a window manager without one (Hyprland, Sway and
similar), the first sign-in asks you to create a "Default keyring". Pick a
password, or leave it empty to keep it unlocked. To skip the question on later
logins, unlock the keyring at login through PAM (gnome-keyring or KWallet).

## The browser doesn't open to sign in

Choose **Copy link** in the sign-in window. Paste the link into any browser on
the same computer and finish there.

## The desktop app doesn't open on macOS

It is not signed by Apple yet. Right-click Otakase in Applications and choose
**Open** the first time.

## Something else is broken

Open **More**, then **Report a problem**, and say in a few words what went
wrong. You need no account. The app log goes along unless you switch it off. It
says what the app did lately, with the titles you opened and where it tried to
play them from. Logins, names and addresses are taken out, and only the Otakase
team can read it.

Still stuck? Ask in the support forum on
[Discord](https://otakase.com/discord/).
