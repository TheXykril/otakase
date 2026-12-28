import 'dart:async';

import 'package:flutter/material.dart';

import '../core.dart';
import '../data/auth.dart';
import '../desktop/desktop_core.dart';
import '../data/house.dart';
import '../host.dart';
import '../data/in_season.dart';
import '../data/models.dart';
import '../services.dart';
import 'catalog_pages.dart';
import 'components.dart';
import 'top_line.dart';
import 'seal.dart';
import 'tracker_sign_in.dart';
import 'update_page.dart';
import 'notices_page.dart';
import 'settings.dart';
import 'downloads_page.dart';
import 'evening_page.dart' show openEvening;
import 'lit_windows_page.dart' show openLitWindows;
import 'season_page.dart' show openSeason;
import '../data/movies.dart';
import '../words/words.dart';
import 'movies_pages.dart' show openTitle, titleCardsOf, traktSignIn;
import 'show_page.dart';
import 'profiles_page.dart';
import 'red_thread_page.dart';
import 'red_thread_tv.dart';
import 'ruler_touch.dart' show EditScope;
import 'community_extras_page.dart';
import 'watch_party_page.dart';
import 'screens_page.dart';
import 'tv_remote_page.dart';
import 'account_sync_status.dart';
import 'account_page.dart';
import 'your_year.dart';

Future<void> openAccounts(
  BuildContext context,
  AppServices services,
  bool isTV,
) => openDetail(context, AccountsPage(services: services, isTV: isTV), isTV);

/// The names of every signed-in tracker: AniList, MAL, then Trakt.
List<String> accountNames(AppServices services) => [
  for (final a in services.auth.accounts.values) a.username,
  if (services.trakt.signedIn)
    services.trakt.username.isEmpty ? 'Trakt' : services.trakt.username,
];

/// The airing schedule as its own page, opened from More.
Future<void> openSchedule(
  BuildContext context,
  AppServices services,
  bool isTV,
) => Navigator.push(
  context,
  OtakaseRoute<void>(
    builder: (_) => Scaffold(
      appBar: PageBar(isTV: isTV),
      body: SchedulePage(
        services: services,
        isTV: isTV,
        onOpen: (a) {
          // Series rows open their own page.
          if (titleCardsOf(services).title(a) case final title?) {
            unawaited(openTitle(context, services, title, isTV));
            return;
          }
          unawaited(
            Navigator.push(
              context,
              OtakaseRoute<void>(
                builder: (_) =>
                    ShowPage(services: services, anime: a, isTV: isTV),
              ),
            ),
          );
        },
      ),
    ),
  ),
);

/// Schedule shows anime airing, and the viewer's series once movies &
/// shows are on and Trakt is signed in.
bool scheduleShown(AppServices services) =>
    contentModeOf(services.store) != ContentMode.movies ||
    services.trakt.signedIn;

Future<void> openDetail(BuildContext context, Widget page, bool isTV) =>
    openSubPage<void>(context, page, isTV: isTV);

class MorePage extends StatelessWidget {
  const MorePage({
    super.key,
    required this.services,
    required this.isTV,
    required this.onOpen,
  });
  final AppServices services;
  final bool isTV;
  final void Function(Anime) onOpen;
  @override
  Widget build(BuildContext context) {
    // TV shares the desktop two-pane settings: the sections on the left,
    // the chosen one on the right.
    if (isDesktop || isTV) {
      return DesktopMore(services: services, onOpen: onOpen);
    }
    final identity = accountNames(services).join(' · ');
    // The About row says when an update is waiting, and Lit windows when
    // someone asks to be a friend.
    return ListenableBuilder(
      listenable: Listenable.merge([
        services.updates,
        services.litWindows,
        services.news,
      ]),
      builder: (context, _) => ListView(
        key: const PageStorageKey('more-scroll'),
        padding: EdgeInsets.fromLTRB(20, 12, 20, contentBottom(context)),
        children: [
          PageHeading(tr('More'), '設'),
          const SizedBox(height: 16),
          FrameOutdent(
            child: FocusBox(
              key: const Key('more-Accounts'),
              autofocus: true,
              isTV: isTV,
              radius: KageRadius.tile,
              onPressed: () => openAccounts(context, services, isTV),
              child: Container(
                constraints: const BoxConstraints(minHeight: 84),
                padding: const EdgeInsets.all(13),
                decoration: BoxDecoration(
                  color: panel,
                  border: Border.all(color: line),
                  borderRadius: BorderRadius.circular(KageRadius.tile),
                ),
                child: Row(
                  children: [
                    if (services.profiles case final manager?)
                      ProfileAvatar(
                        manager.active,
                        size: 38,
                        gold: manager.golden(manager.active),
                      )
                    else
                      const OtakaseSeal(size: 38),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            identity.isEmpty ? tr('Your accounts') : identity,
                            style: uiStyle(context, weight: FontWeight.w600),
                          ),
                          AccountSyncStatus(services: services),
                        ],
                      ),
                    ),
                    // Large text needs the whole width for the names.
                    if (MediaQuery.textScalerOf(context).scale(1) <= 1.5) ...[
                      const SizedBox(width: 12),
                      Text(
                        tr('Accounts'),
                        style: uiStyle(
                          context,
                          size: 15,
                          color: context.accentText,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
          for (final (heading, items) in moreDestinations(
            context,
            services,
            isTV: isTV,
            onOpen: onOpen,
          )) ...[
            _GroupName(heading),
            for (final d in items)
              MoreBook(
                d,
                caption: d.subtitle,
                onOpen:
                    d.open ??
                    () => openSettings(
                      context,
                      services,
                      isTV,
                      section: d.section,
                    ),
              ),
          ],
        ],
      ),
    );
  }
}

/// What the way to the notifications says about them.
String newsCaption(AppServices services) => switch (services.newsUnread) {
  0 => tr('Nothing new'),
  final unread => tr('{n} new', {'n': unread}),
};

/// What the way to Lit windows says: who asks to be a friend, if anyone.
String windowsCaption(AppServices services) =>
    switch (services.litWindows.asking) {
      0 => tr('See what friends watch, join them'),
      1 => tr('Someone wants to be your friend'),
      final asks => tr('{asks} people want to be your friends', {'asks': asks}),
    };

/// Where one of the books on the More page leads: a settings section
/// ([section]) or a page of its own ([open]).
class MoreDestination {
  const MoreDestination(
    this.title,
    this.icon,
    this.kanji, {
    this.subtitle = '',
    this.waiting = false,
    this.section,
    this.open,
  }) : assert((section == null) != (open == null));

  /// In English, as its own name in the code; the book shows it in the
  /// viewer's language.
  final String title;
  final String subtitle;

  /// Whether something there waits to be seen, which gives it a dot.
  final bool waiting;
  final IconData icon;

  /// The one before the name of the page it leads to.
  final String kanji;
  final String? section;
  final VoidCallback? open;
}

/// One of the books lying on the More page. Its icon is on the band, which is
/// red for the settings shown beside the list.
class MoreBook extends StatelessWidget {
  const MoreBook(
    this.to, {
    super.key,
    required this.onOpen,
    this.isTV = false,
    this.caption,
    this.chosen = false,
    this.focusNode,
  });
  final MoreDestination to;
  final VoidCallback onOpen;
  final bool isTV, chosen;
  final String? caption;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) {
    // A computer shows the TV's list, but is read up close.
    final size = isDesktop ? 48.0 : 62.0;
    return FrameOutdent(
      by: 3,
      child: FocusBox(
        key: ValueKey('more-${to.title}'),
        focusNode: focusNode,
        isTV: isTV,
        radius: KageRadius.spine,
        // The books lie on each other, so the ring sits close.
        frameGap: 1,
        selected: chosen ? true : null,
        onPressed: onOpen,
        child: BookTile(
          isTV: isTV,
          height: size,
          bandWidth: size,
          bandColor: chosen ? context.accent : panelRaised,
          edge: chosen ? context.accent : lineStrong,
          band: WaitingDot(
            shown: to.waiting,
            child: Icon(
              to.icon,
              size: isDesktop ? 20 : 26,
              color: chosen ? bgDeep : fg,
            ),
          ),
          title: tr(to.title),
          caption: caption,
          trailing: KanjiMark(to.kanji, size: isDesktop ? 20 : 26),
        ),
      ),
    );
  }
}

/// The name over some of the books.
class _GroupName extends StatelessWidget {
  const _GroupName(this.title);
  final String title;
  @override
  Widget build(BuildContext context) => GroupHeading(
    title,
    padding: const EdgeInsets.only(top: KageSpace.s5, bottom: KageSpace.s2),
  );
}

/// Every More destination, in groups. The phone and TV list and the
/// computer sidebar both draw this list, so they never drift apart.
List<(String, List<MoreDestination>)> moreDestinations(
  BuildContext context,
  AppServices services, {
  required bool isTV,
  required void Function(Anime) onOpen,
}) {
  final groups = everyDestination(
    context,
    services,
    isTV: isTV,
    onOpen: onOpen,
  );
  // The ruler sees every change at once.
  EditScope.of(context);
  final house = services.world.house;
  if (house.menu.isEmpty && house.hidden.isEmpty) return groups;
  // The ruler moves a place anywhere: it joins the group of the one it
  // stands behind.
  final all = {
    for (final (_, places) in groups)
      for (final place in places) place.title: place,
  };
  final heads = {for (final (name, places) in groups) places.first.title: name};
  final arranged = <(String, List<MoreDestination>)>[];
  for (final title in House.ordered([...all.keys], house.menu)) {
    if (heads[title] case final name?) arranged.add((name, []));
    if (house.hidden.contains(title) && !fixedDestinations.contains(title)) {
      continue;
    }
    if (arranged.isEmpty) arranged.add((heads.values.first, []));
    arranged.last.$2.add(all[title]!);
  }
  return [
    for (final group in arranged)
      if (group.$2.isNotEmpty) group,
  ];
}

List<(String, List<MoreDestination>)> everyDestination(
  BuildContext context,
  AppServices services, {
  required bool isTV,
  required void Function(Anime) onOpen,
}) {
  void detail(Widget page) => unawaited(openDetail(context, page, isTV));
  void push(Widget page) => unawaited(
    Navigator.push(context, OtakaseRoute<void>(builder: (_) => page)),
  );
  final store = services.store;
  final updates = services.updates;
  return [
    if (updates.available)
      (
        tr('New version'),
        [
          MoreDestination(
            'Update Otakase',
            LucideIcons.circleArrowUp,
            '版',
            subtitle: tr('{name} is out', {'name': updates.update!.name}),
            waiting: true,
            open: () => unawaited(openUpdate(context, services, isTV)),
          ),
        ],
      ),
    (
      trAs('settings', 'Watching'),
      [
        MoreDestination(
          'Playback',
          LucideIcons.circlePlay,
          '再',
          subtitle: tr('Resume, skips & quality'),
          section: 'Playback',
        ),
        MoreDestination(
          'Subtitles & languages',
          LucideIcons.captions,
          '字',
          subtitle:
              '${languageListLabel(store.text('SubsLanguage'))} · '
              '${settingValue(store, 'SubOrDub')}',
          section: 'Subtitles & languages',
        ),
        // TVs have no downloads; computers render with isTV on.
        if (!isTV || isDesktop)
          MoreDestination(
            'Downloads',
            LucideIcons.download,
            '蔵',
            subtitle: tr('Watch offline'),
            open: () => openDownloads(context, services, isTV),
          ),
        // A TV and a computer have the bell beside their tabs.
        if (!isTV && !isDesktop)
          MoreDestination(
            'News',
            LucideIcons.bellRing,
            '報',
            subtitle: newsCaption(services),
            waiting: services.newsUnread > 0,
            open: () => detail(NoticesPage(services: services, isTV: isTV)),
          ),
        MoreDestination(
          "Tonight's menu",
          LucideIcons.utensils,
          '献',
          subtitle: tr('An evening that ends at bedtime'),
          open: () => unawaited(openEvening(context, services, isTV)),
        ),
        MoreDestination(
          'Pick together',
          LucideIcons.spool,
          '縁',
          subtitle: tr('Two phones, one title'),
          open: () => detail(
            isTV
                ? ThreadTVPage(services: services)
                : RedThreadPage(services: services),
          ),
        ),
        MoreDestination(
          'Lit windows',
          LucideIcons.lampDesk,
          '灯',
          subtitle: windowsCaption(services),
          waiting: services.litWindows.asking > 0,
          open: () => unawaited(openLitWindows(context, services, isTV)),
        ),
        if (contentModeOf(store) != ContentMode.movies)
          MoreDestination(
            'In season',
            LucideIcons.leaf,
            '旬',
            subtitle: tr('The new anime of {name}', {
              'name': Season.due(seasonClock()).name,
            }),
            open: () => unawaited(openSeason(context, services, isTV)),
          ),
        if (scheduleShown(services))
          MoreDestination(
            'Schedule',
            LucideIcons.calendarDays,
            '暦',
            subtitle: tr('This week · {zone}', {'zone': Host.timeZoneName}),
            open: () => openSchedule(context, services, isTV),
          ),
      ],
    ),
    (
      tr('Your profile'),
      [
        if (services.profiles case final manager?)
          MoreDestination(
            'Profiles',
            LucideIcons.users,
            '人',
            subtitle: manager.active.name,
            open: () => push(ProfilesPage(manager: manager)),
          ),
        MoreDestination(
          'Your year',
          LucideIcons.bookOpen,
          '年',
          subtitle: tr('A book of what you watched'),
          open: () => unawaited(openYourYear(context, services, isTV)),
        ),
        MoreDestination(
          'Look & sound',
          LucideIcons.palette,
          '色',
          subtitle: contentLabels[store.text('Content')] ?? '',
          section: 'Look & sound',
        ),
        if (notificationSettingsShown)
          MoreDestination(
            'Notifications',
            LucideIcons.bell,
            '鈴',
            subtitle: tr('New episodes, news & versions'),
            section: 'Notifications',
          ),
      ],
    ),
    (
      tr('Devices'),
      [
        MoreDestination(
          isTV ? tr('Phone remote') : tr('Your screens'),
          LucideIcons.tv,
          '繋',
          subtitle: isTV
              ? tr('Pair on your local network')
              : canPutOnTV
              ? tr('Play on them, or put Otakase on a TV')
              : tr('TVs and computers to play on'),
          open: () => detail(
            isTV
                ? PhoneRemotePage(services: services)
                : ScreensPage(services: services),
          ),
        ),
      ],
    ),
    (
      tr('Community'),
      [
        MoreDestination(
          'Watch parties',
          LucideIcons.partyPopper,
          '宴',
          subtitle: services.party.active
              ? tr('In {show}', {'show': services.party.show})
              : tr('Planned in the Discord · watch in sync'),
          open: () => detail(WatchPartiesPage(services: services, isTV: isTV)),
        ),
        if (services.extras.club case final club?)
          MoreDestination(
            'Server club',
            LucideIcons.flag,
            '友',
            subtitle: clubLabel(club),
            open: () => onOpen(Anime(id: club.anilistId, title: club.title)),
          ),
      ],
    ),
    (
      tr('Help & app'),
      [
        if (services.startTour case final start?)
          MoreDestination(
            'Show me around',
            LucideIcons.signpost,
            '道',
            subtitle: tr('A short tour of Home'),
            open: start,
          ),
        MoreDestination(
          'Diagnostics',
          LucideIcons.activity,
          '診',
          subtitle: tr('Playback checks'),
          open: () => push(DiagnosticsHub(services: services, isTV: isTV)),
        ),
        MoreDestination(
          'Report a problem',
          LucideIcons.lifeBuoy,
          '報',
          subtitle: tr('Tell the team what broke'),
          open: () => detail(ReportPage(services: services, isTV: isTV)),
        ),
        MoreDestination(
          'About & updates',
          LucideIcons.info,
          '版',
          subtitle: updates.available
              ? tr('Update available · {label}', {
                  'label': updates.update!.label,
                })
              : tr('Otakase · Android phone and TV'),
          section: 'About & updates',
        ),
      ],
    ),
  ];
}

/// Desktop settings: sections in a sidebar, the chosen settings section
/// beside it as grouped cards. Pages that are more than settings, such as
/// Watch parties, still open on their own.
class DesktopMore extends StatefulWidget {
  const DesktopMore({super.key, required this.services, required this.onOpen});
  final AppServices services;
  final void Function(Anime) onOpen;
  @override
  State<DesktopMore> createState() => _DesktopMoreState();
}

class _DesktopMoreState extends State<DesktopMore> {
  String section = 'Playback';

  AppServices get services => widget.services;

  // The sidebar row of each section, so Back in the pane returns to it.
  final rows = <String, FocusNode>{};
  final pane = FocusNode(debugLabel: 'Settings pane', skipTraversal: true);

  /// On a TV, choosing a section takes the remote to its first setting.
  void choose(String title) {
    setState(() => section = title);
    if (isDesktop) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      pane.descendants
          .where((n) => n.canRequestFocus && !n.skipTraversal)
          .firstOrNull
          ?.requestFocus();
    });
  }

  @override
  void dispose() {
    pane.dispose();
    for (final node in rows.values) {
      node.dispose();
    }
    super.dispose();
  }

  Widget item(MoreDestination to) => MoreBook(
    to,
    isTV: true,
    chosen: to.section == section,
    focusNode: to.open == null
        ? rows.putIfAbsent(to.section!, () => FocusNode(debugLabel: to.section))
        : null,
    onOpen: to.open ?? () => choose(to.section!),
  );

  @override
  Widget build(BuildContext context) {
    final identity = accountNames(services).join(' · ');
    final destinations = [
      for (final (_, items) in moreDestinations(
        context,
        services,
        isTV: true,
        onOpen: widget.onOpen,
      ))
        ...items,
    ];
    final sidebar = ListView(
      key: const PageStorageKey('more-scroll'),
      padding: EdgeInsets.fromLTRB(48, 16, 0, contentBottom(context)),
      children: [
        PageHeading(tr('More'), '設'),
        const SizedBox(height: 16),
        FrameOutdent(
          child: FocusBox(
            key: const Key('more-Accounts'),
            isTV: true,
            radius: KageRadius.tile,
            onPressed: () => openAccounts(context, services, true),
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: panel,
                border: Border.all(color: line),
                borderRadius: BorderRadius.circular(KageRadius.tile),
              ),
              child: Row(
                children: [
                  if (services.profiles case final manager?)
                    ProfileAvatar(
                      manager.active,
                      size: 38,
                      gold: manager.golden(manager.active),
                    )
                  else
                    const OtakaseSeal(size: 38),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          identity.isEmpty ? tr('Your accounts') : identity,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: uiStyle(context, weight: FontWeight.w600),
                        ),
                        AccountSyncStatus(services: services),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        // The settings shown beside the list first, then the rows that open
        // a page of their own, so the two kinds never mix.
        _GroupName(tr('Settings')),
        for (final d in destinations.where((d) => d.open == null)) item(d),
        _GroupName(tr('Go to')),
        for (final d in destinations.where((d) => d.open != null)) item(d),
      ],
    );
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Tab goes down the list before it goes into the settings.
        SizedBox(
          width: 432,
          child: RemoteColumn(landing: () => rows[section], child: sidebar),
        ),
        const SizedBox(width: 48),
        Expanded(
          child: Align(
            alignment: Alignment.topLeft,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1400),
              child: Padding(
                padding: const EdgeInsets.only(top: 16, right: 48),
                child: BackTo(
                  onBack: () => rows[section]?.requestFocus(),
                  child: Focus(
                    focusNode: pane,
                    canRequestFocus: false,
                    child: RemoteColumn(
                      landing: () => pane.traversalDescendants.firstOrNull,
                      child: SettingsPage(
                        key: ValueKey('desktop-settings-$section'),
                        services: services,
                        isTV: true,
                        section: section,
                        embedded: true,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class AccountsPage extends StatefulWidget {
  const AccountsPage({super.key, required this.services, required this.isTV});
  final AppServices services;
  final bool isTV;
  @override
  State<AccountsPage> createState() => _AccountsPageState();
}

class _AccountsPageState extends State<AccountsPage> {
  String? error;
  final backFocus = FocusNode(debugLabel: 'Accounts back');
  // The first button of each tracker, kept across sign in and log out so the
  // remote stays on that tracker when its buttons change.
  final serviceFocus = {
    for (final service in ['AniList', 'MAL', 'Trakt'])
      service: FocusNode(debugLabel: 'Accounts $service'),
  };

  @override
  void initState() {
    super.initState();
    unawaited(widget.services.trakt.load());
  }

  @override
  void dispose() {
    backFocus.dispose();
    for (final node in serviceFocus.values) {
      node.dispose();
    }
    super.dispose();
  }

  /// The letters and colour on a tracker's band.
  static const marks = {
    'AniList': ('AL', aniListFill),
    'MAL': ('MAL', malFill),
  };

  Future<void> logout(String service) async {
    await widget.services.auth.logout(service);
    if (!mounted || !widget.isTV) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && ModalRoute.isCurrentOf(context) == true) {
        serviceFocus[service]!.requestFocus();
      }
    });
  }

  Future<void> traktLogout() async {
    await widget.services.trakt.signOut();
    if (!mounted || !widget.isTV) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && ModalRoute.isCurrentOf(context) == true) {
        serviceFocus['Trakt']!.requestFocus();
      }
    });
  }

  /// Trakt signs in through the browser on a computer and with a code
  /// entered at trakt.tv on phones and TVs.
  Future<void> traktLogin() async {
    await traktSignIn(context, widget.services, widget.isTV);
    if (!mounted || !widget.isTV) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && ModalRoute.isCurrentOf(context) == true) {
        serviceFocus['Trakt']!.requestFocus();
      }
    });
  }

  Future<void> login(String service) async {
    setState(() => error = null);
    try {
      await signInTracker(context, widget.services, service, widget.isTV);
    } catch (e) {
      if (mounted) setState(() => error = errorMessage(e));
    } finally {
      if (mounted && widget.isTV) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && ModalRoute.isCurrentOf(context) == true) {
            backFocus.requestFocus();
          }
        });
      }
    }
  }

  /// One tracker as a lying book in its own colour, with its name, status
  /// and buttons. Same shape for AniList, MAL and Trakt; the book is dark
  /// until the tracker is signed in.
  Widget tracker({
    required String name,
    required String mark,
    required Color colour,
    required bool connected,
    required String status,
    bool alert = false,
    String? detail,
    required List<Widget> buttons,
  }) {
    final tv = widget.isTV && !isDesktop;
    return Padding(
      key: ValueKey('tracker-$name'),
      padding: const EdgeInsets.only(bottom: 10),
      child: BookTile(
        isTV: widget.isTV,
        bandWidth: tv ? 84 : 64,
        bandColor: connected ? colour : panelRaised,
        edge: connected ? colour : lineStrong,
        band: ExcludeSemantics(
          child: Text(
            mark,
            textScaler: TextScaler.noScaling,
            style: display.copyWith(
              fontSize: (tv ? 30 : 24) - mark.length * 2,
              color: connected ? trackerInk : muted,
            ),
          ),
        ),
        title: name,
        caption: status,
        captionColor: alert ? warn : muted,
        lines: 5,
        children: [
          if (detail != null) ...[
            const SizedBox(height: 2),
            Text(detail, style: uiStyle(context, size: 15, color: warn)),
          ],
          const SizedBox(height: KageSpace.s3),
          FrameOutdent(
            child: Wrap(
              spacing: KageSpace.s2,
              runSpacing: KageSpace.s2,
              children: buttons,
            ),
          ),
        ],
      ),
    );
  }

  /// Trakt keeps films and series in sync, laid out like AniList and MAL.
  Widget traktSection() {
    final trakt = widget.services.trakt;
    final failing =
        widget.services.movies.lastError != null || trakt.lastError != null;
    return tracker(
      name: 'Trakt',
      mark: 'T',
      colour: traktFill,
      connected: trakt.signedIn,
      status: trakt.signedIn
          ? [
              if (trakt.username.isNotEmpty) trakt.username,
              traktSyncStatus(widget.services),
            ].join(' · ')
          : tr(
              'Not connected. Keeps your movie and show watchlist, what you '
              'watched and where you stopped in sync.',
            ),
      alert: trakt.signedIn && failing,
      detail: trakt.lastError,
      buttons: [
        AppButton(
          key: const Key('accounts-trakt'),
          label: trakt.signedIn
              ? tr('Log out of Trakt')
              : tr('Sign in to Trakt'),
          focusNode: serviceFocus['Trakt'],
          size: ButtonSize.sm,
          isTV: widget.isTV,
          onPressed: trakt.signedIn ? traktLogout : traktLogin,
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: PageBar(
      isTV: widget.isTV,
      leading: AppBackButton(focusNode: widget.isTV ? backFocus : null),
    ),
    body: SafeArea(
      top: false,
      child: ListenableBuilder(
        listenable: Listenable.merge([
          widget.services.auth,
          widget.services.store,
          widget.services.listSync,
          widget.services.trakt,
          widget.services.tracking,
          widget.services.movies,
        ]),
        builder: (context, _) => ListView(
          padding: pagePadding(context),
          children: [
            PageHeading(tr('Accounts'), '帳'),
            const SizedBox(height: KageSpace.s3),
            OtakaseAccountSection(services: widget.services, isTV: widget.isTV),
            GroupHeading(
              tr('Trackers'),
              padding: const EdgeInsets.only(top: 24, bottom: 12),
            ),
            if (error != null)
              Text(error!, style: uiStyle(context, color: warn)),
            if (widget.services.auth.lastError != null)
              Text(
                widget.services.auth.lastError!,
                style: uiStyle(context, color: warn),
              ),
            for (final service in ['AniList', 'MAL'])
              if (widget.services.auth.account(service)
                  case final Account account)
                tracker(
                  name: service,
                  mark: marks[service]!.$1,
                  colour: marks[service]!.$2,
                  connected: true,
                  status: account.expired
                      ? tr(
                          '{username} · Login expired. Sign in again to sync.',
                          {'username': account.username},
                        )
                      : '${account.username} · '
                            '${widget.services.tracking.progressStatus(service)}',
                  alert:
                      account.expired ||
                      widget.services.tracking.needsAttention(service),
                  buttons: [
                    if (account.expired)
                      AppButton(
                        label: tr('Sign in again'),
                        focusNode: serviceFocus[service],
                        autofocus: service == 'AniList',
                        size: ButtonSize.sm,
                        filled: true,
                        onPressed: () => login(service),
                        isTV: widget.isTV,
                      ),
                    AppButton(
                      label: tr('Log out of {service}', {'service': service}),
                      focusNode: account.expired ? null : serviceFocus[service],
                      autofocus: !account.expired && service == 'AniList',
                      size: ButtonSize.sm,
                      onPressed: () => logout(service),
                      isTV: widget.isTV,
                    ),
                  ],
                )
              else
                tracker(
                  name: service,
                  mark: marks[service]!.$1,
                  colour: marks[service]!.$2,
                  connected: false,
                  status: tr(
                    'Not connected. Keeps your anime list, episode progress and scores in sync with {service}.',
                    {'service': service},
                  ),
                  buttons: [
                    AppButton(
                      label: tr('Sign in to {service}', {'service': service}),
                      focusNode: serviceFocus[service],
                      isTV: widget.isTV,
                      autofocus: service == 'AniList',
                      size: ButtonSize.sm,
                      onPressed: () => login(service),
                    ),
                  ],
                ),
            traktSection(),
            // Only means something once both lists are signed in.
            if (widget.services.auth.signedIn('AniList') &&
                widget.services.auth.signedIn('MAL'))
              AppRow(
                title: tr('Sync AniList and MAL'),
                subtitle: widget.services.listSync.status,
                toggle: widget.services.store.flag('SyncAniListMAL'),
                isTV: widget.isTV,
                divider: true,
                onTap: () => widget.services.store.set(
                  'SyncAniListMAL',
                  !widget.services.store.flag('SyncAniListMAL'),
                ),
              ),
            if (widget.services.listSync.ready)
              AppRow(
                title: tr('Sync now'),
                icon: LucideIcons.refreshCw,
                isTV: widget.isTV,
                enabled: !widget.services.listSync.running,
                onTap: widget.services.listSync.refresh,
              ),
          ],
        ),
      ),
    ),
  );
}
