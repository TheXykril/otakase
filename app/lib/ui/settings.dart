import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../data/app_log.dart';
import '../core.dart';
import '../diagnostics.dart';
import '../services.dart';
import '../data/crash_reports.dart';
import '../data/movies.dart';
import '../data/store.dart';
import 'community_extras_page.dart';
import 'components.dart';
import 'device_status.dart';
import 'app_updates.dart';
import 'update_page.dart';
import '../desktop/desktop_core.dart';
import '../desktop/launcher_shortcut.dart';
import '../desktop/system_install.dart';
import '../host.dart';

Future<void> openSettings(
  BuildContext context,
  AppServices services,
  bool isTV, {
  String? section,
}) => openSubPage<void>(
  context,
  SettingsPage(services: services, isTV: isTV, section: section),
  isTV: isTV,
  label: 'Settings',
);

// Friendly names for settings. The keys match the CLI config, so they stay
// the storage keys; only the label shown to the viewer changes.
const settingLabels = <String, String>{
  'HideEpisodeSpoilers': 'Hide episode spoilers',
  'SubsLanguage': 'Subtitle language',
  'AudioLanguages': 'Audio languages',
  'SubtitleFont': 'Subtitle font',
  'SubtitleSize': 'Subtitle size',
  'SubtitleColour': 'Subtitle colour',
  'SubtitleBackground': 'Subtitle background',
  'SubtitleOutline': 'Subtitle outline',
  'SubtitlePosition': 'Subtitle position',
  'SubOrDub': 'Sub or dub',
  'SubStyle': 'Subtitle style',
  'AutoAudioFallback': 'Fall back to other audio',
  'NextEpisodePrompt': 'Ask before next episode',
  'SkipOp': 'Skip openings',
  'SkipEd': 'Skip endings',
  'SkipRecap': 'Skip recaps',
  'NormalizeVolume': 'Even out volume',
  'SkipFiller': 'Skip filler episodes',
  'IntroDBSkipTimes': 'TheIntroDB skip times',
  'AnimeSkipTimes': 'Anime-Skip skip times',
  'ScoreOnCompletion': 'Rate when I finish a show',
  'DiscordPresence': 'Show what I watch in Discord',
  'SkipDelay': 'Skip delay',
  'Quality': 'Quality',
  'VideoDecoding': 'Video decoding',
  'Renderer': 'Screen drawing',
  'TorrentSources': 'Torrent sources',
  'TorrentOnMobileData': 'Torrents on mobile data',
  'HideUnplayable': 'Hide titles with no source',
  'DNSWorkaround': 'Get around DNS blocks',
  'PercentageToMarkComplete': 'Count as watched at',
  'ResumePlayback': 'Resume where you left off',
  'CheckUpdates': 'Check for updates',
  'DevBuilds': 'Dev builds',
  'KeepScreenOn': 'Keep screen on',
  'EpisodeAlerts': 'New episode alerts',
  'NoticePopups': 'News and new versions',
  'RemoteAnywhere': 'Phone remote from anywhere',
  'DiscordWatchWithMe': 'Watch with me',
  'Notifications': 'Notifications',
  'Updates': 'Updates',
  'Diagnostics': 'Diagnostics',
  'About': 'About',
  'Content': 'This profile shows',
  'MovieLanguages': 'Movie & show languages',
};

String settingLabel(String key) => settingLabels[key] ?? key;

/// Plain names for stored values the viewer picks from a list. The stored
/// value stays the same; only what the viewer reads changes.
const settingValueNames = <String, Map<String, String>>{
  'SubtitleColour': {
    '#FFFFFF': 'White',
    '#FFFFCC': 'Cream',
    '#FFF3A3': 'Yellow',
    '#D84836': 'Red',
    '#A6E3FF': 'Light blue',
  },
  'SubtitleBackground': {
    '#00000000': 'None',
    '#80000000': 'See-through dark',
    '#CC000000': 'Dark',
  },
  'SubStyle': {'soft': 'Original styling', 'plain': 'My subtitle settings'},
  'SubOrDub': {'sub': 'Subtitled', 'dub': 'Dubbed'},
  'VideoDecoding': {
    'auto': 'Automatic',
    'direct': 'Hardware',
    'copy': 'Hardware, copied',
    'software': 'Software',
  },
  'Renderer': {
    'auto': 'Automatic',
    'impeller': 'Impeller',
    'opengl': 'Impeller, OpenGL',
    'skia': 'Skia',
  },
  'Quality': {
    'best': 'Best available',
    '1080': '1080p',
    '720': '720p',
    '480': '480p',
    '360': '360p',
  },
};

/// How a stored setting value reads in settings.
String settingValue(AppStore store, String key) {
  final raw = store.text(key);
  return settingValueNames[key]?[raw] ?? raw;
}

/// TVs show no notifications. Computers draw settings with isTV on.
bool notificationSettingsShown(bool isTV) => isDesktop || !isTV && Host.android;

class SettingsPage extends StatefulWidget {
  const SettingsPage({
    super.key,
    required this.services,
    required this.isTV,
    this.section,
    this.embedded = false,
  });
  final String? section;

  /// Shown inside the desktop settings page: no app bar, each group drawn
  /// as one card of rows.
  final bool embedded;
  final AppServices services;
  final bool isTV;
  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  final systemInstall = SystemInstall();
  final scope = RequestScope();
  AppStore get store => widget.services.store;
  @override
  void dispose() {
    scope.cancel();
    super.dispose();
  }

  Future<void> edit(String key, {String? title}) async {
    final controller = TextEditingController(text: store.text(key));
    final result = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title ?? settingLabel(key)),
        content: RemoteTextInput(
          isTV: widget.isTV,
          builder: (focus) => TextField(
            focusNode: focus,
            autofocus: true,
            controller: controller,
            decoration: const InputDecoration(hintText: 'Enter a value'),
            onSubmitted: (v) => Navigator.pop(context, v),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, controller.text),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (result != null) {
      await store.set(key, result.trim());
      widget.services.catalog.clear();
    }
    // Dialog transitions can still paint the text field after its future completes.
    await Future<void>.delayed(const Duration(milliseconds: 250));
    controller.dispose();
  }

  Future<void> choose(String key, List<String> values) async {
    final names = settingValueNames[key] ?? const <String, String>{};
    String name(String v) => names[v] ?? v;
    final result = await chooseValue(
      context,
      settingLabel(key),
      values.map(name).toList(),
      selected: name(store.text(key)),
    );
    if (result != null) {
      await store.set(key, values.firstWhere((v) => name(v) == result));
    }
  }

  /// A language list from [presets] (label → stored value), or Custom to
  /// type one. The current value shows even when it is not a preset.
  Future<void> chooseLanguages(String key, Map<String, String> presets) async {
    const custom = 'Custom…';
    final current = store.text(key);
    final named = presets.entries
        .where((e) => e.value == current)
        .map((e) => e.key)
        .firstOrNull;
    final options = [
      ...presets.keys,
      if (named == null) languageListLabel(current),
      custom,
    ];
    final result = await chooseValue(
      context,
      settingLabel(key),
      options,
      selected: named ?? languageListLabel(current),
    );
    if (result == null || !mounted) return;
    if (result == custom) return edit(key);
    if (presets[result] case final value?) await store.set(key, value);
  }

  Future<void> numberChoice(String key, List<int> values) async {
    final result = await chooseValue(
      context,
      settingLabel(key),
      values.map((v) => '$v').toList(),
      selected: store.text(key),
    );
    if (result != null) {
      await store.set(key, int.parse(result));
    }
  }

  Future<void> chooseContent() async {
    final labels = contentLabels.values.toList();
    final result = await chooseValue(
      context,
      settingLabel('Content'),
      labels,
      selected: contentLabels[store.text('Content')] ?? '',
    );
    if (result == null) return;
    final key = contentLabels.entries.firstWhere((e) => e.value == result).key;
    await store.set('Content', key);
  }

  Future<void> chooseMovieLanguages() async {
    final names = movieLanguageNames.values.toList();
    final orders = [
      for (final first in names) [first, ...names.where((n) => n != first)],
    ];
    String label(List<String> order) =>
        order.map(languageTitle).join(', then ');
    final result = await chooseValue(
      context,
      settingLabel('MovieLanguages'),
      orders.map(label).toList(),
      selected: label(widget.services.movies.languages),
    );
    if (result == null) return;
    await store.set(
      'MovieLanguages',
      orders.firstWhere((o) => label(o) == result),
    );
  }

  // [section] names the More page that shows this group. Long pages, like
  // Playback, are several groups under one section.
  Widget group(
    String title,
    IconData icon,
    List<Widget> children, {
    String? section,
  }) => widget.section != null && widget.section != (section ?? title)
      ? const SizedBox.shrink()
      : widget.embedded
      ? Padding(
          padding: const EdgeInsets.only(bottom: 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(left: 4, bottom: 10),
                child: Text(
                  title.toUpperCase(),
                  style: mono.copyWith(fontSize: 15, letterSpacing: 2.5),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(vertical: 6),
                decoration: BoxDecoration(
                  color: panel,
                  border: Border.all(color: line),
                  borderRadius: BorderRadius.circular(KageRadius.panel),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var i = 0; i < children.length; i++) ...[
                      if (i > 0)
                        const Divider(height: 1, indent: 16, endIndent: 16),
                      children[i],
                    ],
                  ],
                ),
              ),
            ],
          ),
        )
      : Padding(
          padding: const EdgeInsets.only(top: 24, bottom: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              GroupHeading(
                title,
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
              ),
              ...children,
            ],
          ),
        );
  // Settings rows carry no icons: the title and the line under it say
  // enough, and mixed icon and no-icon rows never line up.
  Widget row(
    String key,
    String description, {
    VoidCallback? onTap,
    String? value,
    IconData? icon,
    bool enabled = true,
  }) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
    child: AppRow(
      isTV: widget.isTV,
      title: settingLabel(key),
      subtitle: description,
      value: value,
      enabled: enabled,
      onTap: onTap,
    ),
  );
  Widget toggle(String key, String description, {IconData? icon}) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
    child: AppRow(
      isTV: widget.isTV,
      title: settingLabel(key),
      subtitle: description,
      toggle: store.flag(key),
      onTap: () => store.set(key, !store.flag(key)),
    ),
  );
  @override
  Widget build(BuildContext context) => widget.embedded
      ? ListenableBuilder(
          listenable: store,
          builder: (context, _) => content(context),
        )
      : Scaffold(
          backgroundColor: panel,
          appBar: AppBar(
            backgroundColor: panel,
            title: Text(widget.section ?? 'Settings'),
            actions: [
              TopBarEnd(isTV: widget.isTV),
              const SizedBox(width: 24),
            ],
            leading: IconButton(
              tooltip: 'Back',
              autofocus: true,
              onPressed: () => Navigator.pop(context),
              icon: const Icon(LucideIcons.arrowLeft),
            ),
          ),
          body: SafeArea(
            top: false,
            child: ListenableBuilder(
              listenable: store,
              builder: (context, child) => content(context),
            ),
          ),
        );

  Widget content(BuildContext context) => ListView(
    padding: EdgeInsets.only(bottom: contentBottom(context)),
    children: [
      if (widget.section == null && !widget.embedded)
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 24),
          child: PageHeading('Settings', '設'),
        ),
      group('Display', LucideIcons.palette, [
        row(
          'Content',
          'Anime, movies & shows, or both. Each profile keeps its own '
              'choice, so one can show only movies and another only anime.',
          value: contentLabels[store.text('Content')] ?? store.text('Content'),
          icon: LucideIcons.clapperboard,
          onTap: chooseContent,
        ),
        if (Host.android)
          toggle(
            'KeepScreenOn',
            'Stop the screen turning off while Otakase is open. '
                'Videos, downloads and updates keep it on either way.',
            icon: LucideIcons.sun,
          ),
      ]),
      group('Subtitles & languages', LucideIcons.captions, [
        row(
          'SubsLanguage',
          'Language to show subtitles in. Custom takes several in order.',
          value: languageListLabel(store.text('SubsLanguage')),
          onTap: () => chooseLanguages('SubsLanguage', const {
            'Off': 'off',
            'English': 'english',
            'Spanish': 'spanish',
            'Portuguese': 'portuguese',
            'French': 'french',
            'German': 'german',
            'Italian': 'italian',
            'Russian': 'russian',
            'Arabic': 'arabic',
            'Indonesian': 'indonesian',
            'Lithuanian': 'lithuanian',
          }),
        ),
        row(
          'AudioLanguages',
          'Which audio to pick first when an episode has several.',
          value: languageListLabel(store.text('AudioLanguages')),
          onTap: () => chooseLanguages('AudioLanguages', const {
            'Japanese, Chinese, English': 'japanese,chinese,english',
            'English, Japanese, Chinese': 'english,japanese,chinese',
            'Chinese, Japanese, English': 'chinese,japanese,english',
          }),
        ),
        // Only matters once movies & shows are on.
        if (contentModeOf(store) != ContentMode.anime)
          row(
            'MovieLanguages',
            'Movies and episodes are looked for in the first language, then '
                'the next.',
            value: widget.services.movies.languages
                .map(languageTitle)
                .join(', then '),
            icon: LucideIcons.languages,
            onTap: chooseMovieLanguages,
          ),
        row(
          'SubtitleFont',
          'Built into the app. Covers Japanese text and on-screen signs.',
          value: store.text('SubtitleFont'),
        ),
        row(
          'SubtitleSize',
          'How big subtitle text is.',
          value: store.text('SubtitleSize'),
          onTap: () => numberChoice('SubtitleSize', [
            24,
            30,
            36,
            40,
            44,
            48,
            54,
            60,
            72,
          ]),
        ),
        row(
          'SubtitleColour',
          'Colour of subtitle text.',
          value: settingValue(store, 'SubtitleColour'),
          onTap: () => choose('SubtitleColour', [
            '#FFFFFF',
            '#FFFFCC',
            '#FFF3A3',
            '#D84836',
            '#A6E3FF',
          ]),
        ),
        row(
          'SubtitleBackground',
          'Box behind subtitle text.',
          value: settingValue(store, 'SubtitleBackground'),
          onTap: () => choose('SubtitleBackground', [
            '#00000000',
            '#80000000',
            '#CC000000',
          ]),
        ),
        row(
          'SubtitleOutline',
          'How thick the edge around subtitle text is.',
          value: store.text('SubtitleOutline'),
          onTap: () => numberChoice('SubtitleOutline', [0, 1, 2, 3, 4, 5]),
        ),
        row(
          'SubtitlePosition',
          'Height on screen. Higher numbers sit lower.',
          value: store.text('SubtitlePosition'),
          onTap: () =>
              numberChoice('SubtitlePosition', [10, 25, 50, 75, 90, 95, 100]),
        ),
        row(
          'SubStyle',
          'Original styling keeps the fonts and signs the subtitles came with. '
              'My subtitle settings uses the size, colour and position above.',
          value: settingValue(store, 'SubStyle'),
          onTap: () => choose('SubStyle', ['soft', 'plain']),
        ),
        row(
          'SubOrDub',
          'Which version to play when an episode has both.',
          value: settingValue(store, 'SubOrDub'),
          onTap: () => choose('SubOrDub', ['sub', 'dub']),
        ),
        toggle(
          'AutoAudioFallback',
          'Play the dubbed version when no subtitled one is found, or the other way round.',
          icon: LucideIcons.globe,
        ),
      ]),
      group('Watching', LucideIcons.circlePlay, section: 'Playback', [
        toggle(
          'HideEpisodeSpoilers',
          'Blur unwatched episode artwork and hide episode titles until you reveal them.',
          icon: LucideIcons.eyeOff,
        ),
        toggle(
          'NextEpisodePrompt',
          'Wait for you at the end of an episode. Off counts down and plays the next one.',
        ),
        toggle(
          'ResumePlayback',
          'Start where you stopped last time on this device.',
        ),
        row(
          'PercentageToMarkComplete',
          'An episode or movie you leave after this point counts as '
              'watched, even if you skipped there. Leaving during the ending '
              'or going to the next episode counts too. The default is 85%, '
              'and your Otakase account carries your choice to every device.',
          value: '${store.integer('PercentageToMarkComplete')}%',
          onTap: () => numberChoice('PercentageToMarkComplete', [
            70,
            75,
            80,
            85,
            90,
            95,
            100,
          ]),
        ),
        toggle(
          'ScoreOnCompletion',
          'Ask for a score after a film, or after the last episode of a show that has ended.',
          icon: LucideIcons.star,
        ),
        toggle(
          'NormalizeVolume',
          'Raise quiet dialogue and soften loud effects.',
          icon: LucideIcons.audioLines,
        ),
      ]),
      group('Skipping', LucideIcons.skipForward, section: 'Playback', [
        toggle('SkipOp', 'Jump past the opening when its times are known.'),
        toggle('SkipEd', 'Jump past the ending when its times are known.'),
        toggle('SkipRecap', 'Jump past recaps when their times are known.'),
        row(
          'SkipDelay',
          'Wait this many seconds before an automatic skip.',
          value: '${store.integer('SkipDelay')} s',
          onTap: () => numberChoice('SkipDelay', [0, 1, 2, 3, 5, 10]),
        ),
        toggle(
          'SkipFiller',
          'Leave out known filler episodes when the next episode plays on its own.',
        ),
        toggle(
          'IntroDBSkipTimes',
          'Also get skip times from TheIntroDB. Series episodes use it for their intros and credits. AniSkip is always used for anime.',
          icon: LucideIcons.flag,
        ),
        toggle(
          'AnimeSkipTimes',
          'Also get skip times from Anime-Skip.',
          icon: LucideIcons.flag,
        ),
      ]),
      group('Sources & quality', LucideIcons.gauge, section: 'Playback', [
        row(
          'Quality',
          'Picture quality to play when there is a choice.',
          value: settingValue(store, 'Quality'),
          onTap: () => choose('Quality', ['best', '1080', '720', '480', '360']),
        ),
        if (Host.android)
          row(
            'VideoDecoding',
            'Change this if the picture shows blocks, dots or green flashes. '
                'Automatic copies frames on TVs and decodes straight to the '
                'screen on phones. Software works everywhere but uses more power.',
            value: settingValue(store, 'VideoDecoding'),
            onTap: () =>
                choose('VideoDecoding', ['auto', 'direct', 'copy', 'software']),
          ),
        if (Host.android)
          row(
            'Renderer',
            'Change this if the screen flickers or ghosts. Automatic uses '
                'Skia on TVs and Impeller on phones. Restart the app to apply.',
            value: settingValue(store, 'Renderer'),
            onTap: () =>
                choose('Renderer', ['auto', 'impeller', 'opengl', 'skia']),
          ),
        toggle(
          'TorrentSources',
          'Play from other viewers when no site has the episode. '
              'They can see your IP address.',
          icon: LucideIcons.share2,
        ),
        toggle(
          'TorrentOnMobileData',
          'Torrents download the whole episode. Off waits for Wi-Fi.',
          icon: LucideIcons.signal,
        ),
        toggle(
          'HideUnplayable',
          'Titles no source can play are greyed out. On, search and '
              'browse leave them out. Your own lists always show them.',
          icon: LucideIcons.eyeOff,
        ),
        toggle(
          'DNSWorkaround',
          'When your internet provider, router or DNS filter hides a '
              'source, look it up through public DNS (Cloudflare, Google, '
              'Quad9) instead. Off follows your network, family filters '
              'included.',
          icon: LucideIcons.globe,
        ),
      ]),
      group('This device', LucideIcons.monitorSmartphone, section: 'Playback', [
        toggle(
          'RemoteAnywhere',
          'With this profile signed in to your Otakase account, your '
              'phones control this device and your TVs when they are not on '
              'the same Wi-Fi, with no port to open, and pair without a '
              'code.',
          icon: LucideIcons.tv,
        ),
        if (isDesktop)
          toggle(
            'DiscordPresence',
            store.adultAllowed
                ? 'Your Discord status shows the show and episode playing. 18+ titles never show.'
                : 'Your Discord status shows the show and episode playing.',
            icon: LucideIcons.messageCircle,
          ),
        if (isDesktop) ...[
          if (systemInstall.available)
            FutureBuilder<bool>(
              future: systemInstall.installed(),
              builder: (context, done) => row(
                'Add to apps and terminal',
                Host.macOS ? 'Adds the otakase command to your terminal.' : 'Adds Otakase to your app menu and the otakase command to your terminal.',
                value: done.data == true ? 'Added' : '',
                icon: LucideIcons.squareTerminal,
                onTap: () async {
                  await runSystemInstall(context, systemInstall);
                  if (mounted) setState(() {});
                },
              ),
            ),
          row(
            'Launcher shortcut',
            'A key that opens the launcher from anywhere.',
            value: '',
            onTap: () => Navigator.push(
              context,
              OtakaseRoute<void>(
                builder: (_) => LauncherShortcutPage(services: widget.services),
              ),
            ),
          ),
        ],
      ]),
      if (notificationSettingsShown(widget.isTV))
        group('Notifications', LucideIcons.bell, [
          toggle(
            'EpisodeAlerts',
            Host.android
                ? 'Get a notification when a new episode of a show you watch '
                      'comes out. Checked a few times a day.'
                : 'Get a pop-up when a new episode of a show you watch comes '
                      'out, while Otakase is open.',
            icon: LucideIcons.bellRing,
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
            child: AppRow(
              key: const Key('notice-popups'),
              isTV: widget.isTV,
              title: settingLabel('NoticePopups'),
              subtitle: Host.android
                  ? 'Get a notification for news about Otakase and new '
                        'versions. They are always in the inbox behind the '
                        'bell.'
                  : 'Get a pop-up for news about Otakase and new versions, '
                        'while Otakase is open. They are always in the inbox '
                        'behind the bell.',
              toggle: store.flag('NoticePopups'),
              onTap: () async {
                final on = !store.flag('NoticePopups');
                await store.set('NoticePopups', on);
                if (on) {
                  await widget.services.notices.askPermission(again: true);
                }
                widget.services.notices.settingChanged();
              },
            ),
          ),
        ]),
      group('About & updates', LucideIcons.shield, [
        toggle(
          'CheckUpdates',
          'Look for a new version when the app starts.',
          icon: LucideIcons.download,
        ),
        if (Host.android || isDesktop)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
            child: AppRow(
              key: const Key('dev-builds'),
              isTV: widget.isTV,
              title: settingLabel('DevBuilds'),
              subtitle:
                  'Update to test builds of the next version before it is '
                  'released. They can be broken. Turn off to go back to '
                  'stable with the next release.',
              toggle: store.flag('DevBuilds'),
              onTap: () async {
                await store.set('DevBuilds', !store.flag('DevBuilds'));
                unawaited(widget.services.updates.recheck());
              },
            ),
          ),
        AppUpdatePanel(
          updates: widget.services.updates,
          isTV: widget.isTV,
          autoCheck: store.flag('CheckUpdates'),
          onOpen: () => openUpdate(context, widget.services, widget.isTV),
        ),
      ]),
    ],
  );
}

class DiagnosticsHub extends StatefulWidget {
  const DiagnosticsHub({super.key, required this.services, required this.isTV});
  final AppServices services;
  final bool isTV;
  @override
  State<DiagnosticsHub> createState() => _DiagnosticsHubState();
}

class _DiagnosticsHubState extends State<DiagnosticsHub> {
  final scope = RequestScope();
  List<String> sources = [];
  // Shown only while the viewer's AniList allows 18+ content.
  List<String> adultSources = [];
  // Film and series sources, checked and shown after the anime ones.
  List<MovieSource> movieSources = [];
  bool checking = false;
  // Hosts this network's DNS hid that the last check got around.
  int hiddenHosts = 0;
  // Times the app closed on an error, for a bug report.
  CrashReports crashes = const CrashReports();
  @override
  void initState() {
    super.initState();
    unawaited(
      CrashReports.load(widget.services.core).then((v) {
        if (mounted) setState(() => crashes = v);
      }),
    );
    widget.services.store.addListener(loadAdult);
    unawaited(
      widget.services.movies
          .sources()
          .then((v) {
            if (mounted) setState(() => movieSources = v);
          })
          .catchError((_) {}),
    );
    unawaited(
      widget.services.resolver
          .providerOrder()
          .then((v) {
            if (mounted) setState(() => sources = v);
          })
          .catchError((_) {}),
    );
    loadAdult();
  }

  void loadAdult() {
    unawaited(
      widget.services.resolver
          .adultOrder()
          .then((v) {
            if (mounted && !listEquals(v, adultSources)) {
              setState(() => adultSources = v);
            }
          })
          .catchError((_) {}),
    );
  }

  @override
  void dispose() {
    widget.services.store.removeListener(loadAdult);
    scope.cancel();
    super.dispose();
  }

  Future<void> check() async {
    setState(() => checking = true);
    final adult = widget.services.store.adultAllowed ? adultSources : [];
    for (final provider in [...sources, ...adult]) {
      if (scope.cancelled) break;
      widget.services.store.health(provider, 'Checking');
      try {
        await widget.services.core.request(
          {
            'operation': 'search',
            'provider': provider,
            'mode': widget.services.store.text('SubOrDub'),
            // A title each kind of source is sure to carry.
            'query': adult.contains(provider) ? 'Overflow' : 'Frieren',
          },
          scope: scope,
          // A network that needs the DNS workaround answers slower; a short
          // limit showed sources that play as unavailable.
          timeout: const Duration(seconds: 30),
        );
        widget.services.store.health(provider, 'Working');
      } on CoreFailure catch (e) {
        // A network that hides the source says so, so the viewer knows a
        // setting or another network can fix it.
        // The reason shows under the source, so a network that hides it
        // says so and the viewer knows a setting or another network can fix
        // it.
        widget.services.store.health(
          provider,
          'Unavailable (${failureReason(e)})',
        );
      } catch (caught) {
        logCaught('settings', caught);
        widget.services.store.health(provider, 'Unavailable');
      }
    }
    for (final source in movieSources) {
      if (scope.cancelled) break;
      try {
        await widget.services.movies.check(source, scope);
      } catch (caught) {
        logCaught('settings', caught);
        break;
      }
    }
    var hidden = 0;
    try {
      final d = await widget.services.core.request({
        'operation': 'dns_fallback',
      }, scope: scope);
      hidden = (d['blocked_hosts'] as num?)?.toInt() ?? 0;
    } catch (caught) {
      logCaught('settings', caught);
    }
    if (mounted) {
      setState(() {
        checking = false;
        hiddenHosts = hidden;
      });
    }
  }

  /// Opens the report form; the crash details go along with the app log.
  Future<void> reportCrash() async {
    final last = crashes.entries.isEmpty ? null : crashes.entries.first;
    await Navigator.push(
      context,
      OtakaseRoute<void>(
        builder: (_) => ReportPage(
          services: widget.services,
          isTV: widget.isTV,
          initialTitle: last == null ? '' : 'The app closed: ${last.reason}',
          crash: last != null,
        ),
      ),
    );
  }

  Future<void> clearCrashes() async {
    await CrashReports.clear(widget.services.core);
    if (mounted) setState(() => crashes = const CrashReports());
  }

  /// When the app last closed on an error, and buttons to report or forget it.
  List<Widget> crashSection(BuildContext context) {
    final last = crashes.entries.isEmpty ? null : crashes.entries.first;
    final when = last?.at;
    return [
      const SizedBox(height: 32),
      const SectionLabel('Crashes'),
      const SizedBox(height: 12),
      Text(
        last == null
            ? 'The app has not closed on an error. Some errors were caught and skipped.'
            : 'Last closed on an error${when == null ? '' : ' on ${MaterialLocalizations.of(context).formatShortDate(when)} at ${MaterialLocalizations.of(context).formatTimeOfDay(TimeOfDay.fromDateTime(when))}'} (${last.reason}). '
                  '${crashes.entries.length > 1 ? '${crashes.entries.length} reports saved. ' : ''}'
                  'Report it to help get it fixed.',
        key: const Key('crash-note'),
        style: uiStyle(context, color: muted),
      ),
      const SizedBox(height: 16),
      Wrap(
        spacing: 12,
        runSpacing: 12,
        children: [
          AppButton(
            label: 'Report it',
            variant: ButtonVariant.secondary,
            onPressed: reportCrash,
            isTV: widget.isTV,
          ),
          AppButton(
            label: 'Clear',
            variant: ButtonVariant.secondary,
            onPressed: clearCrashes,
            isTV: widget.isTV,
          ),
        ],
      ),
    ];
  }

  /// One source's row. "Unavailable (timed out)": the word stays on the
  /// right and the reason goes under the name, so a long reason never
  /// squeezes the name on a phone.
  Widget sourceRow(
    BuildContext context, {
    Key? key,
    required String number,
    required String name,
    required String? health,
  }) {
    final status = health ?? 'Not checked';
    final reason = RegExp(r'^(.*?) \((.+)\)$').firstMatch(status);
    return Container(
      key: key,
      padding: const EdgeInsets.symmetric(vertical: 16),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: line)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(number, style: uiStyle(context, color: muted)),
          const SizedBox(width: 20),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name, style: uiStyle(context)),
                if (reason != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    reason.group(2)!,
                    style: uiStyle(context, size: 15, color: muted),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 12),
          Text(
            reason?.group(1) ?? status,
            style: uiStyle(context, size: 15, color: muted),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Diagnostics'),
      leading: IconButton(
        tooltip: 'Back',
        onPressed: () => Navigator.pop(context),
        icon: const Icon(LucideIcons.arrowLeft),
      ),
    ),
    body: ListenableBuilder(
      listenable: Listenable.merge([
        widget.services.store,
        widget.services.store.healthChanged,
      ]),
      builder: (context, _) => ListView(
        padding: EdgeInsets.fromLTRB(24, 16, 24, contentBottom(context)),
        children: [
          // The bar already says Diagnostics; the page starts with what it
          // does.
          Text(
            'Playback chooses a source automatically and remembers what worked for each show.',
            style: uiStyle(context, color: muted),
          ),
          const SizedBox(height: 24),
          // Both buttons sit above the source list, so a remote reaches
          // them without scrolling past every source.
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              AppButton(
                label: checking ? 'Checking' : 'Check all',
                onPressed: checking ? null : check,
                isTV: widget.isTV,
              ),
              AppButton(
                label: 'HLS / ASS probe',
                variant: ButtonVariant.secondary,
                onPressed: () => Navigator.push(
                  context,
                  OtakaseRoute<void>(
                    builder: (_) => const DiagnosticsPage(probe: true),
                  ),
                ),
                isTV: widget.isTV,
              ),
            ],
          ),
          if (!crashes.isEmpty) ...crashSection(context),
          if (hiddenHosts > 0) ...[
            const SizedBox(height: 24),
            Text(
              widget.services.store.flag('DNSWorkaround')
                  ? 'Your network hides ${hiddenHosts == 1 ? 'one source address' : '$hiddenHosts source addresses'}. Otakase gets around it.'
                  : 'Your network hides ${hiddenHosts == 1 ? 'one source address' : '$hiddenHosts source addresses'}. Turn on Get around DNS blocks in Playback.',
              key: const Key('dns-hidden-note'),
              style: uiStyle(context, color: muted),
            ),
          ],
          const SizedBox(height: 32),
          const SectionLabel('Anime sources'),
          const SizedBox(height: 12),
          // Sources are never named to the viewer.
          for (var i = 0; i < sources.length; i++)
            sourceRow(
              context,
              number: '${i + 1}'.padLeft(2, '0'),
              name: 'Source ${i + 1}',
              health: widget.services.store.providerHealth[sources[i]],
            ),
          if (widget.services.store.adultAllowed)
            for (final source in adultSources)
              sourceRow(
                context,
                number: '18',
                name: '18+ source',
                health: widget.services.store.providerHealth[source],
              ),
          if (movieSources.isNotEmpty) ...[
            const SizedBox(height: 32),
            const SectionLabel('Movie & show sources'),
            const SizedBox(height: 12),
            // Named by language only, like the anime sources.
            for (var i = 0; i < movieSources.length; i++)
              sourceRow(
                context,
                key: ValueKey('movie-source-$i'),
                number: '${i + 1}'.padLeft(2, '0'),
                name:
                    'Source ${i + 1} · '
                    '${languageTitle(movieSources[i].languageName)}',
                health: widget
                    .services
                    .store
                    .providerHealth['movie:${movieSources[i].name}'],
              ),
          ],
        ],
      ),
    ),
  );
}
