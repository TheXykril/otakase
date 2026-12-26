import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core.dart';
import '../data/auth.dart';
import '../desktop/desktop_core.dart';
import '../host.dart';
import '../data/in_season.dart';
import '../data/models.dart';
import '../services.dart';
import 'catalog_pages.dart';
import 'components.dart';
import 'device_status.dart';
import 'seal.dart';
import 'tracker_sign_in.dart';
import 'update_page.dart';
import 'settings.dart';
import 'downloads_page.dart';
import 'evening_page.dart' show openEvening;
import 'lit_windows_page.dart' show openLitWindows;
import 'season_page.dart' show openSeason;
import '../data/movies.dart';
import 'movies_pages.dart' show openTitle, titleCardsOf, traktSignIn;
import 'show_page.dart';
import 'profiles_page.dart';
import 'red_thread_page.dart';
import 'red_thread_tv.dart';
import 'community_page.dart';
import 'community_extras_page.dart';
import 'watch_party_page.dart';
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
      appBar: AppBar(
        leading: const AppBackButton(),
        actions: [
          TopBarEnd(isTV: isTV),
          const SizedBox(width: 24),
        ],
      ),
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
      listenable: Listenable.merge([services.updates, services.litWindows]),
      builder: (context, _) => ListView(
        key: const PageStorageKey('more-scroll'),
        padding: EdgeInsets.fromLTRB(20, 12, 20, contentBottom(context)),
        children: [
          const PageHeading('More', '設'),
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
                            identity.isEmpty ? 'Your accounts' : identity,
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
                        'Accounts',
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
          // Nothing mentions 18+ unless the viewer's AniList allows it.
          if (services.store.adultAllowed) ...[
            const SizedBox(height: 12),
            Text(
              '18+ follows your AniList setting',
              style: uiStyle(context, size: 15, color: muted),
            ),
          ],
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

/// Where one of the books on the More page leads: a settings section
/// ([section]) or a page of its own ([open]).
class MoreDestination {
  const MoreDestination(
    this.title,
    this.icon,
    this.kanji, {
    this.subtitle = '',
    this.section,
    this.open,
  }) : assert((section == null) != (open == null));
  final String title;
  final String subtitle;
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
          band: Icon(
            to.icon,
            size: isDesktop ? 20 : 26,
            color: chosen ? bgDeep : fg,
          ),
          title: to.title,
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
  void detail(Widget page) => unawaited(openDetail(context, page, isTV));
  void push(Widget page) => unawaited(
    Navigator.push(context, OtakaseRoute<void>(builder: (_) => page)),
  );
  final store = services.store;
  final updates = services.updates;
  return [
    if (updates.available)
      (
        'New version',
        [
          MoreDestination(
            'Update Otakase',
            LucideIcons.circleArrowUp,
            '版',
            subtitle: '${updates.update!.name} is out',
            open: () => unawaited(openUpdate(context, services, isTV)),
          ),
        ],
      ),
    (
      'Watching',
      [
        const MoreDestination(
          'Playback',
          LucideIcons.circlePlay,
          '再',
          subtitle: 'Resume, skips & quality',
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
            subtitle: 'Watch offline',
            open: () => openDownloads(context, services, isTV),
          ),
        MoreDestination(
          "Tonight's menu",
          LucideIcons.utensils,
          '献',
          subtitle: 'An evening that ends at bedtime',
          open: () => unawaited(openEvening(context, services, isTV)),
        ),
        MoreDestination(
          'Pick together',
          LucideIcons.spool,
          '縁',
          subtitle: 'Two phones, one title',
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
          subtitle: switch (services.litWindows.asking) {
            0 => 'See what friends watch, join them',
            1 => 'Someone wants to be your friend',
            final asks => '$asks people want to be your friends',
          },
          open: () => unawaited(openLitWindows(context, services, isTV)),
        ),
        if (contentModeOf(store) != ContentMode.movies)
          MoreDestination(
            'In season',
            LucideIcons.leaf,
            '旬',
            subtitle: 'The new anime of ${Season.due(seasonClock()).name}',
            open: () => unawaited(openSeason(context, services, isTV)),
          ),
        if (scheduleShown(services))
          MoreDestination(
            'Schedule',
            LucideIcons.calendarDays,
            '暦',
            subtitle: 'This week · ${Host.timeZoneName}',
            open: () => openSchedule(context, services, isTV),
          ),
      ],
    ),
    (
      'Your profile',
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
          subtitle: 'A book of what you watched',
          open: () => unawaited(openYourYear(context, services, isTV)),
        ),
        MoreDestination(
          'Display',
          LucideIcons.palette,
          '色',
          subtitle: contentLabels[store.text('Content')] ?? '',
          section: 'Display',
        ),
        if (notificationSettingsShown(isTV))
          const MoreDestination(
            'Notifications',
            LucideIcons.bell,
            '鈴',
            subtitle: 'New episodes, news & versions',
            section: 'Notifications',
          ),
      ],
    ),
    (
      'Devices',
      [
        MoreDestination(
          isTV ? 'Phone remote' : 'Control TV',
          LucideIcons.tv,
          '繋',
          subtitle: 'Pair on your local network',
          open: () => detail(TVRemotePage(services: services, isTV: isTV)),
        ),
      ],
    ),
    (
      'Community',
      [
        MoreDestination(
          'Discord',
          LucideIcons.messagesSquare,
          '話',
          subtitle: services.discord.linked
              ? services.discord.name
              : 'Link this profile',
          open: () => detail(DiscordPage(services: services, isTV: isTV)),
        ),
        MoreDestination(
          'Watch parties',
          LucideIcons.partyPopper,
          '宴',
          subtitle: services.party.active
              ? 'In ${services.party.show}'
              : 'Planned in the Discord · watch in sync',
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
      'Help & app',
      [
        if (services.startTour case final start?)
          MoreDestination(
            'Show me around',
            LucideIcons.signpost,
            '道',
            subtitle: 'A short tour of Home',
            open: start,
          ),
        MoreDestination(
          'Diagnostics',
          LucideIcons.activity,
          '診',
          subtitle: 'Playback checks',
          open: () => push(DiagnosticsHub(services: services, isTV: isTV)),
        ),
        MoreDestination(
          'Report a problem',
          LucideIcons.lifeBuoy,
          '報',
          subtitle: 'Tell the team what broke',
          open: () => detail(ReportPage(services: services, isTV: isTV)),
        ),
        MoreDestination(
          'About & updates',
          LucideIcons.info,
          '版',
          subtitle: updates.available
              ? 'Update available · ${updates.update!.label}'
              : 'Otakase · Android phone and TV',
          section: 'About & updates',
        ),
      ],
    ),
  ];
}

/// Desktop settings: sections in a sidebar, the chosen settings section
/// beside it as grouped cards. Pages that are more than settings, such as
/// Discord, still open on their own.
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

  /// Down from the last setting stays in the pane. Without this the remote
  /// fell diagonally into the middle of the sidebar.
  KeyEventResult paneKey(FocusNode _, KeyEvent event) {
    if (isDesktop ||
        (event is! KeyDownEvent && event is! KeyRepeatEvent) ||
        event.logicalKey != LogicalKeyboardKey.arrowDown) {
      return KeyEventResult.ignored;
    }
    final current = FocusManager.instance.primaryFocus;
    final context = current?.context;
    if (current == null || context == null || !current.rect.isFinite) {
      return KeyEventResult.ignored;
    }
    final below = pane.traversalDescendants.any(
      (n) =>
          n != current &&
          n.rect.isFinite &&
          !n.rect.isEmpty &&
          n.rect.top > current.rect.bottom - 1,
    );
    if (below) return KeyEventResult.ignored;
    // Text below the last row still scrolls into view.
    final position = Scrollable.maybeOf(context)?.position;
    if (position != null &&
        position.hasContentDimensions &&
        position.pixels < position.maxScrollExtent - .5) {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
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
        ? rows.putIfAbsent(to.title, () => FocusNode(debugLabel: to.title))
        : null,
    onOpen: to.open ?? () => choose(to.title),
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
        const PageHeading('More', '設'),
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
                          identity.isEmpty ? 'Your accounts' : identity,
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
        const _GroupName('Settings'),
        for (final d in destinations.where((d) => d.open == null)) item(d),
        const _GroupName('Go to'),
        for (final d in destinations.where((d) => d.open != null)) item(d),
      ],
    );
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Tab goes down the list before it goes into the settings.
        SizedBox(
          width: 432,
          child: FocusTraversalGroup(
            policy: TVViewport.traversal,
            child: sidebar,
          ),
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
                    onKeyEvent: paneKey,
                    child: FocusTraversalGroup(
                      policy: TVViewport.traversal,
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
          : 'Not connected. Keeps your movie and show watchlist, what you '
                'watched and where you stopped in sync.',
      alert: trakt.signedIn && failing,
      detail: trakt.lastError,
      buttons: [
        AppButton(
          key: const Key('accounts-trakt'),
          label: trakt.signedIn ? 'Log out of Trakt' : 'Sign in to Trakt',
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
    appBar: pageBar(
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
            const PageHeading('Accounts', '帳'),
            const SizedBox(height: KageSpace.s3),
            OtakaseAccountSection(services: widget.services, isTV: widget.isTV),
            const GroupHeading(
              'Trackers',
              padding: EdgeInsets.only(top: 24, bottom: 12),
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
                      ? '${account.username} · Login expired. Sign in again '
                            'to sync.'
                      : '${account.username} · '
                            '${widget.services.tracking.progressStatus(service)}',
                  alert:
                      account.expired ||
                      widget.services.tracking.needsAttention(service),
                  buttons: [
                    if (account.expired)
                      AppButton(
                        label: 'Sign in again',
                        focusNode: serviceFocus[service],
                        autofocus: service == 'AniList',
                        size: ButtonSize.sm,
                        filled: true,
                        onPressed: () => login(service),
                        isTV: widget.isTV,
                      ),
                    AppButton(
                      label: 'Log out of $service',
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
                  status:
                      'Not connected. Keeps your anime list, episode '
                      'progress and scores in sync with $service.',
                  buttons: [
                    AppButton(
                      label: 'Sign in to $service',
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
                title: 'Sync AniList and MAL',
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
                title: 'Sync now',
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
