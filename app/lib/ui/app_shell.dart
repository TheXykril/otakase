import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/sounds.dart';
import '../data/home_widgets.dart';
import '../data/app_links.dart';
import '../data/app_log.dart';
import '../data/app_updates.dart';
import '../data/auth.dart';
import '../data/catalog.dart';
import '../data/connection.dart';
import '../data/evening.dart';
import '../data/lit_windows.dart';
import '../cast/car_screen.dart';
import '../core.dart';
import '../data/models.dart';
import '../data/movies.dart';
import '../data/search.dart' show Search;
import '../data/notices.dart';
import '../player.dart';
import '../player/cast_session.dart';
import '../player/lock_screen.dart';
import '../services.dart';
import 'community_extras_page.dart';
import 'back_twice.dart';
import 'components.dart';
import 'device_status.dart';
import 'home_page.dart';
import 'more_page.dart';
import 'show_page.dart';
import 'tour.dart';
import 'community_page.dart';
import 'evening_dishes.dart';
import 'play.dart';
import 'episode_out.dart';
import 'downloads_page.dart';
import '../data/episode_alerts.dart';
import 'fireworks.dart';
import 'movie_page.dart';
import 'movies_pages.dart';
import 'note_pile.dart';
import 'notices_page.dart';
import 'page_groups.dart';
import 'kitchen_closed.dart' show kitchenClosedRoute;
import 'page_builder.dart';
import 'rate_prompt.dart';
import 'red_thread_tv.dart';
import 'remote_end_picks.dart';
import 'add_tv_page.dart';
import 'other_screen.dart' show toPlayFrom;
import 'screens_page.dart';
import 'tv_page.dart';
import 'opened_gate.dart';
import 'pile_notes.dart';
import 'playing_card.dart';
import 'night_packing.dart';
import 'ruler_message.dart';
import 'search_page.dart';
import 'ruler_door.dart';
import 'ruler_editor.dart';
import 'ruler_layer.dart';
import 'ruler_powers.dart';
import 'ruler_parts.dart' show Decree;
import 'ruler_touch.dart';
import 'look_arrival.dart' show pageNow, showLookArrival;
import 'year_page.dart';
import 'tv_remote_page.dart';
import 'update_page.dart';
import '../data/tv_remote.dart';
import '../data/to_play.dart';
import '../data/world.dart';
import '../desktop/desktop_core.dart';
import '../desktop/desktop_home.dart' show DesktopHero;
import '../desktop/top_bar.dart';
import '../desktop/window_frame.dart';
import '../desktop/launcher.dart';
import '../desktop/popups.dart';
import '../desktop/system_install.dart';
import '../host.dart';
import '../words/words.dart';
import 'hold_seam.dart';
import 'tab_books.dart';
import 'tab_note.dart';
import 'top_line.dart';

/// What the active profile shows; the shell sets it as it builds.
ContentMode shellContent = ContentMode.anime;

/// The top-level pages, the same for every content setting: films and series
/// share Home and Search with anime, and Schedule lives in More.
List<String> get rootTabs => const ['Home', 'Search', 'More'];

const _tabIcons = {
  'Home': LucideIcons.house,
  'Search': LucideIcons.search,
  'More': LucideIcons.menu,
};

/// The real app asks a new profile once what it wants to watch; tests and
/// the site demo leave it off.
bool askContentOnFirstRun = false;

/// Most tabs any content setting gives.
const _maxTabs = 3;
const _navSide = 40.0, _navDeep = 12.0, _navSeed = 5;
const _navPad = 4.0, _navGap = 4.0, _navHeight = 64.0, _navBottom = 16.0;

class AppShell extends StatefulWidget {
  const AppShell({super.key, required this.services, required this.isTV});
  final AppServices services;
  final bool isTV;
  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> with WidgetsBindingObserver {
  int selected = 0;
  int? focusedNav;

  /// The tab under the mouse on a computer; it brightens but stays closed.
  int? hoveredNav;
  bool rootIsCurrent = true;
  StreamSubscription<String>? remoteEvents;
  final navFocus = List.generate(
    _maxTabs,
    (i) => FocusNode(debugLabel: 'Tab $i navigation'),
  );
  final scopes = List.generate(
    _maxTabs,
    (i) => FocusScopeNode(
      debugLabel: 'Root $i',
      // On a computer Tab goes on from the page to the top bar.
      traversalEdgeBehavior: isDesktop
          ? TraversalEdgeBehavior.parentScope
          : TraversalEdgeBehavior.closedLoop,
    ),
  );
  List<String> shownTabs = const [];

  /// Each tab's page as it was last built. Only the chosen tab, and the one
  /// just left, get a new one: the others would build for nobody.
  final kept = <int, Widget>{};
  int? keptFor;
  final searchField = FocusNode(debugLabel: 'Search field');
  final searchPage = GlobalKey<SearchPageState>();
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final current = ModalRoute.isCurrentOf(context) ?? true;
    if (widget.isTV && current && !rootIsCurrent) {
      // The route can request focus before its children have been re-enabled.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !navFocus.any((node) => node.hasFocus)) {
          focusContent(selected);
        }
      });
    }
    if (current && !rootIsCurrent) unawaited(homeNote());
    rootIsCurrent = current;
  }

  @override
  void initState() {
    super.initState();
    connection = ConnectionNews(Connection.instance, sayConnection);
    widget.services.selectRoot = choose;
    widget.services.startTour = () => unawaited(tour());
    widget.services.availability.titleOf = (card) =>
        titleCardsOf(widget.services).title(card);
    // A little after start, so the first pages load first.
    if (widget.services.store.text('Content') != 'movies') {
      catalogRead = Timer(
        const Duration(seconds: 20),
        () => unawaited(widget.services.availability.refreshCatalog()),
      );
    }
    desktopCloseHook = closeWindow;
    widget.services.auth.remoteLink = remoteLink;
    remoteEvents = widget.services.tvRemote.events.listen((text) {
      if (mounted) communityMessage(context, text);
    });
    unawaited(startRemote());
    widget.services.tvRemote.addListener(remoteAsk);
    widget.services.remoteLink.addListener(watchTVScore);
    watchTVScore();
    if (findsTV) {
      WidgetsBinding.instance.addObserver(this);
      // A little after start, so the first pages load first.
      tvLookup = Timer(
        const Duration(seconds: 2),
        () => unawaited(widget.services.findPlayingTV()),
      );
    }
    if (!widget.isTV) CarScreen.instance.play = playOnCar;
    widget.services
      ..castSays = castSays
      ..castOver = castOver;
    widget.services.litWindows.start = startWithFriend;
    windowNews = widget.services.litWindows.notes.listen(fromWindow);
    if (widget.isTV) {
      widget.services.tvRemote.start = startFromPhone;
      widget.services.tvRemote.startTitle = startTitleFromPhone;
      widget.services.tvRemote.startMenu = serveFromPhone;
      widget.services.tvRemote.openThread = threadFromPhone;
      widget.services.hostRemote(true);
    }
    if (!desktopLauncher.value) night = NightShift(widget.services);
    // Trakt sits with the other trackers in Accounts and on More.
    unawaited(widget.services.trakt.load().then((_) => lookForSeries()));
    if ((Host.smallDevice || isDesktop) &&
        widget.services.store.flag('CheckUpdates')) {
      unawaited(widget.services.updates.check());
    }
    if (updates.available) {
      updateShown = updates.update!.name;
      pile?.version = updateShown;
    }
    updates.addListener(updateFound);
    updateTimer = Timer.periodic(const Duration(hours: 1), (_) {
      if (!outOfSight()) lookForUpdate();
      lookForSeries();
    });
    lockScreen = LockScreen(widget.services);
    widget.services.party.open = partyOpen;
    widget.services.discord.notify = fromDiscord;
    widget.services.episodeAlerts.show = episodeOut;
    widget.services.notices
      ..fallback = fromDiscord
      ..addListener(versionTold);
    widget.services.auth.openPage = openPage;
    AppLinks.instance.addListener(openLink);
    SystemPopups.instance.onOpen = openPopup;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final toured = widget.services.store.flag('Tour') ? tour() : null;
      if (Host.android) await AppLinks.instance.fetch(AuthService.platform);
      unawaited(openLink());
      await widget.services.discord.initialize();
      if (mounted && noticesEnabled && !desktopLauncher.value) {
        widget.services.notices.start();
        unawaited(openedFromNotice());
      }
      unawaited(widget.services.extras.refreshClub());
      await toured;
      if (mounted) await askContent();
      if (mounted && widget.services.store.flag('NoticePopups')) {
        await widget.services.notices.askPermission();
      }
      if (mounted && askContentOnFirstRun && !desktopLauncher.value) {
        await offerCrashReport(context, widget.services, widget.isTV);
      }
      if (mounted && isDesktop && !desktopLauncher.value) {
        await offerSystemInstall(context, widget.services.store.preferences);
      }
      if (mounted && noticesEnabled && !desktopLauncher.value) {
        world
          ..addListener(rulerSpeaks)
          ..addListener(skyLights)
          ..start();
        widget.services.outside.start();
        // They may have begun before the app was opened.
        unawaited(skyLights());
      }
    });
  }

  /// Packs the bento by night.
  NightShift? night;

  World get world => widget.services.world;
  bool telling = false;

  /// Shows what the ruler of Otakase says, and the gates that opened, over
  /// any page. It waits for a player or the ruler's editor to close and for
  /// the tour to end.
  Future<void> rulerSpeaks() async {
    if (telling) return;
    telling = true;
    try {
      while (mounted) {
        final message = world.unseen;
        final gate = message == null ? world.unseenGate : null;
        if (message == null && gate == null) return;
        if (noting ||
            RulerEditor.taken ||
            desktopLauncher.value ||
            widget.services.playerStatus != null) {
          await Future<void>.delayed(const Duration(seconds: 1));
          continue;
        }
        if (!mounted) return;
        if (message != null) {
          await showRulerMessage(context, message, world: world);
          await world.saw(message);
        } else {
          await showOpenedGate(context, gate!, world: world);
          await world.sawGate(gate);
        }
      }
    } finally {
      telling = false;
    }
  }

  /// When the last fireworks began that this app has shown.
  int lit = 0;
  bool looking = false;

  /// Shows the ruler's fireworks over any page. An app that is busy joins
  /// them as soon as it can, at the second they have come to.
  Future<void> skyLights() async {
    if (looking) return;
    looking = true;
    try {
      while (mounted) {
        final sky = world.sky;
        if (sky == null || sky.from == lit) return;
        if (noting ||
            RulerEditor.taken ||
            desktopLauncher.value ||
            widget.services.playerStatus != null) {
          await Future<void>.delayed(const Duration(seconds: 1));
          continue;
        }
        lit = sky.from;
        await showFireworks(context, world, sky);
      }
    } finally {
      looking = false;
    }
  }

  bool noting = false;

  /// The tour of Home, once there is something on it: after setup, and
  /// again from More, Help & app.
  Future<void> tour() async {
    if (noting) return;
    noting = true;
    try {
      final store = widget.services.store;
      if (!store.flag('Tour')) {
        await store.bringNotes();
        await store.set('Tour', true);
      }
      if (!mounted) return;
      if (selected != 0) choose(0);
      BuildContext? home, first;
      for (var wait = 0; wait < 40; wait++) {
        await Future<void>.delayed(const Duration(milliseconds: 250));
        if (!mounted || selected != 0 || !rootIsCurrent) return;
        home = scopes[0].context;
        if (home == null || !home.mounted) continue;
        first =
            NoteSpot.find(home, 'continue') ?? NoteSpot.find(home, 'covers');
        if (first != null && NoteSpot.find(home, 'loading') == null) break;
      }
      if (!mounted || home == null || !home.mounted) return;
      await showNotes(
        context,
        widget.services,
        tourNotes(home, context, widget.services, widget.isTV),
      );
      if (mounted && first != null && first.mounted) {
        final page = Scrollable.maybeOf(first, axis: Axis.vertical)?.position;
        if (MediaQuery.disableAnimationsOf(context)) {
          page?.jumpTo(0);
        } else {
          unawaited(
            page?.animateTo(
              0,
              duration: KageMotion.slow,
              curve: KageMotion.move,
            ),
          );
        }
      }
      await store.set('Tour', false);
    } finally {
      noting = false;
    }
  }

  /// Back on Home, what turned up there for the first time says what it is.
  Future<void> homeNote() async {
    if (noting || selected != 0) return;
    noting = true;
    try {
      for (final note in [continueNote, listsNote]) {
        if (!mounted || await showNoteOnce(context, widget.services, note)) {
          return;
        }
      }
    } finally {
      noting = false;
    }
  }

  /// A profile that never picked shows anime only, so movies and shows
  /// stayed hidden in More, Look & sound. Ask once instead.
  Future<void> askContent() async {
    final store = widget.services.store;
    if (!askContentOnFirstRun ||
        store.isSet('Content') ||
        store.flag('ContentAsked')) {
      return;
    }
    await store.set('ContentAsked', true);
    if (!mounted) return;
    final labels = contentLabels.values.toList();
    final chosen = await chooseValue(
      context,
      tr('What do you want to watch?'),
      labels,
      note: tr('You can change this later in More, Look & sound.'),
    );
    if (chosen == null) return;
    await store.set(
      'Content',
      contentLabels.entries.firstWhere((e) => e.value == chosen).key,
    );
  }

  /// A new episode of a followed show, a shared show or a reply arrived
  /// from Discord: say so; it waits behind the bell with the rest. New
  /// episode alerts on computers use it too.
  void fromDiscord(String text) {
    if (!mounted || widget.services.playerStatus != null) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      TabNote(
        content: Text(text, maxLines: 2, overflow: TextOverflow.ellipsis),
      ),
    );
  }

  StreamSubscription<WindowNote>? windowNews;

  /// A friend knocked, answered or got up. A player says it on its picture.
  void fromWindow(WindowNote note) {
    if (!mounted || widget.services.playerStatus != null) return;
    // It has a card in the pile.
    if (note.news == WindowNews.asked && pile != null) return;
    final windows = widget.services.litWindows;
    // A remote does not reach the button of a note.
    final (label, onPressed) = switch (note.news) {
      _ when widget.isTV && !isDesktop => (null, null),
      WindowNews.knock => (tr('Wave back'), () => windows.wave(note.who)),
      WindowNews.asked => (
        tr('See who'),
        () => openTogether(
          context,
          widget.services,
          widget.isTV,
          first: Together.windows,
        ),
      ),
      _ => (null, null),
    };
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      TabNote(
        mark: '窓',
        content: Text(note.text, maxLines: 2, overflow: TextOverflow.ellipsis),
        action: label == null
            ? null
            : SnackBarAction(label: label, onPressed: onPressed!),
      ),
    );
  }

  /// What a TV tells one after the other, the one on the screen first.
  final toTell = <EpisodeOut>[];

  void tellNext() {
    // Over an episode it would be in the way. The bell has them all.
    if (!mounted || widget.services.playerStatus != null) toTell.clear();
    if (toTell.isEmpty) return;
    tellEpisodeOut(
      Overlay.of(context),
      toTell.first,
      onGone: () {
        toTell.removeAt(0);
        tellNext();
      },
    );
  }

  /// A followed show's episode came out: a TV shows a card, computers pop it
  /// up.
  void episodeOut(EpisodeOut out) {
    if (Host.tv) {
      toTell.add(out);
      if (toTell.length == 1) tellNext();
      return;
    }
    unawaited(
      SystemPopups.instance
          .show(title: tr('New episode'), text: out.headline)
          .then((ok) {
            if (!ok) fromDiscord(out.headline);
          }),
    );
  }

  /// A pop-up was pressed on a computer.
  void openPopup(String page) {
    unawaited(showDesktopWindow());
    openPage(page);
  }

  AppUpdates get updates => widget.services.updates;
  Timer? updateTimer;

  /// Looks again now and then, for an app that stays open for days.
  void lookForUpdate() {
    if ((Host.smallDevice || isDesktop) &&
        widget.services.store.flag('CheckUpdates')) {
      unawaited(updates.checkAgain());
    }
  }

  /// The server told of a new version. The site may still give the old one for
  /// some minutes, so a second look follows.
  void versionTold() {
    final told = widget.services.notices.newVersion;
    if (told == null ||
        told == toldVersion ||
        updates.available && updates.update?.name == told) {
      return;
    }
    toldVersion = told;
    unawaited(updates.check());
    toldAgain?.cancel();
    toldAgain = Timer(const Duration(minutes: 6), () {
      if (!updates.available) unawaited(updates.check());
    });
  }

  String? toldVersion;
  Timer? toldAgain;

  void lookForSeries() {
    if (mounted && noticesEnabled) unawaited(widget.services.lookForSeries());
  }

  /// The update the shell shows. Its download redraws only the sign.
  String? updateShown;
  void updateFound() {
    widget.services.notices.learnChanges(updates.ownNotes);
    final name = updates.available ? updates.update!.name : null;
    // A new check forgets the old answer for a moment.
    if (name == updateShown || updates.phase == UpdatePhase.checking) return;
    if (!mounted) return;
    setState(() => updateShown = name);
    pile?.version = name;
  }

  void showUpdate() {
    pile?.clearUpdate();
    openPage('update');
  }

  /// The cards above a phone's tabs. TVs and computers have none.
  late final pile = widget.isTV
      ? null
      : Pile(widget.services, onUpdate: showUpdate, onStopTrying: stopTrying);

  /// The same of what plays elsewhere, outside of the app.
  late final LockScreen lockScreen;

  /// How much of a page the pile and the gap under it cover.
  double pileRoom(BuildContext context) => switch (pile?.notes.length) {
    null || 0 => 0,
    final cards => NotePile.heightOf(context, cards) + 10,
  };

  /// How much of a phone's page the tabs and what lies on them cover.
  double tabsRoom(BuildContext context) =>
      _navHeight +
      _navBottom +
      pileRoom(context) +
      math.max(
        MediaQuery.viewPaddingOf(context).bottom,
        MediaQuery.paddingOf(context).bottom,
      );

  /// The pages [openPage] opened that are still there.
  final opened = <String>{};

  /// Opens the page a pressed notification names. Playback goes on: over
  /// the player it only brings the app to the front.
  void openPage(String page) {
    if (HomeWidgets.isPage(page)) {
      unawaited(playFromWidget(page));
      return;
    }
    if (!mounted) return;
    final services = widget.services;
    switch (page.split(':')) {
      case ['downloads', 'pause']:
        unawaited(services.pauseDownloads());
        return;
      case ['downloads', 'cancel']:
        unawaited(services.cancelDownloads());
        return;
      case ['downloads', 'resume']:
        unawaited(resumeDownloads(context, services));
        page = 'downloads';
      case ['episode', final what, final id, final number]:
        unawaited(
          answerEpisodeOut(
            context,
            services,
            what: what,
            id: int.parse(id),
            number: int.parse(number),
          ),
        );
        return;
    }
    if (widget.services.playerStatus != null) return;
    final open = switch (page) {
      'notices' => openNotices,
      'update' => openUpdate,
      'downloads' => openDownloads,
      'playing' => openElsewhere,
      _ => null,
    };
    if (open == null || !opened.add(page)) return;
    unawaited(
      open(
        context,
        widget.services,
        widget.isTV,
      ).whenComplete(() => opened.remove(page)),
    );
  }

  void castSays(String text) {
    if (mounted) communityMessage(context, text);
  }

  /// What a player does as it closes, for a cast: the kitchen closes after
  /// the last of an evening, and a show or film that is finished is scored.
  void castOver(CastSession cast) {
    if (!mounted || widget.services.playerStatus != null) return;
    if (cast.evening case final evening?
        when cast.finished && cast.afterThis == null) {
      unawaited(
        Navigator.push(
          context,
          kitchenClosedRoute(widget.services, evening, widget.isTV),
        ),
      );
    }
    askScoreDue(
      widget.services,
      () => mounted ? context : null,
      isTV: widget.isTV,
    );
  }

  /// The app was started from an Android notification.
  Future<void> openedFromNotice() async {
    if (!Host.android) return;
    try {
      final page = await const MethodChannel('otakase/device')
          .invokeMethod<String>('initialPage');
      if (page != null) openPage(page);
    } catch (caught) {
      logCaught('app_shell', caught);
    }
  }

  /// Opens the show or watch party an otakase:// link names. Playing and
  /// joining still take a press there, since any web page can make a link.
  Future<void> openLink() async {
    if (!mounted) return;
    final link = AppLinks.instance.take();
    if (link == null) return;
    if (isDesktop) unawaited(showDesktopWindow());
    if (widget.services.playerStatus != null) {
      if (await _askLeavePlayer() != true || !mounted) return;
      await widget.services.stopPlayback?.call();
      if (!mounted) return;
      Navigator.of(context).popUntil((route) => route.isFirst);
    }
    switch (link) {
      case PlayLink(:final anilistId, :final episode):
        await openShowLink(anilistId, episode);
      case FriendLink(:final code):
        await openTogether(
          context,
          widget.services,
          widget.isTV,
          first: Together.windows,
          friend: code,
        );
      case PartyLink(:final id):
        await openTogether(context, widget.services, widget.isTV, invite: id);
    }
  }

  Future<void> openShowLink(int anilistId, int? episode) async {
    final Anime anime;
    try {
      anime = await widget.services.catalog.detail(
        Anime(id: anilistId, title: ''),
        adult: widget.services.store.adultAllowed,
      );
    } catch (e) {
      logCaught('links', e);
      if (mounted) communityMessage(context, errorMessage(e));
      return;
    }
    if (!mounted) return;
    await Navigator.push(
      context,
      OtakaseRoute<void>(
        builder: (_) => ShowPage(
          services: widget.services,
          anime: anime,
          isTV: widget.isTV,
          episode: episode,
        ),
      ),
    );
  }

  Future<bool?> _askLeavePlayer() => showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(tr('Stop watching and open the link?')),
      actions: [
        TextButton(
          autofocus: true,
          onPressed: () => Navigator.pop(c, false),
          child: Text(tr('Keep watching')),
        ),
        TextButton(
          onPressed: () => Navigator.pop(c, true),
          child: Text(tr('Open the link')),
        ),
      ],
    ),
  );

  /// A watch party member opens the host's show and episode.
  Future<void> partyOpen(int anilistId, int episode) async {
    if (!mounted) return;
    var anime = Anime(id: anilistId, title: tr('Watch party'));
    try {
      anime = await widget.services.catalog.detail(
        anime,
        adult: widget.services.store.adultAllowed,
      );
    } catch (caught) {
      logCaught('app_shell', caught);
      if (caught case CatalogFailure(statusCode: 403)) {
        if (mounted) communityMessage(context, errorMessage(caught));
        return;
      }
      // The player looks the show up by its AniList id anyway.
    }
    if (!mounted) return;
    unawaited(
      Navigator.push(
        context,
        OtakaseRoute<void>(
          builder: (_) => PlayerPage(
            services: widget.services,
            anime: anime,
            episode: episode,
            isTV: widget.isTV,
            mode: widget.services.store.text('SubOrDub'),
          ),
        ),
      ),
    );
  }

  late final ConnectionNews connection;

  void sayConnection(bool gone) {
    if (!mounted || widget.services.playerStatus != null) return;
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        TabNote(
          mark: gone ? TabNote.lost : TabNote.found,
          content: Text(
            gone
                ? tr('No internet. Saved episodes still play.')
                : tr('Back online'),
          ),
        ),
      );
  }

  @override
  void dispose() {
    connection.dispose();
    edit.dispose();
    unruled?.dispose();
    night?.close();
    lockScreen.dispose();
    catalogRead?.cancel();
    exitBack.dispose();
    tabSwipe.dispose();
    if (widget.services.party.open == partyOpen) {
      widget.services.party.open = null;
    }
    if (widget.services.discord.notify == fromDiscord) {
      widget.services.discord.notify = null;
    }
    if (widget.services.episodeAlerts.show == episodeOut) {
      widget.services.episodeAlerts.show = null;
    }
    toldAgain?.cancel();
    widget.services.notices.removeListener(versionTold);
    if (widget.services.notices.fallback == fromDiscord) {
      widget.services.notices.fallback = null;
    }
    if (widget.services.auth.openPage == openPage) {
      widget.services.auth.openPage = null;
    }
    world
      ..removeListener(rulerSpeaks)
      ..removeListener(skyLights);
    AppLinks.instance.removeListener(openLink);
    if (SystemPopups.instance.onOpen == openPopup) {
      SystemPopups.instance.onOpen = null;
    }
    bellFocus.dispose();
    booksOpen.dispose();
    updateFocus.dispose();
    updateTimer?.cancel();
    updates.removeListener(updateFound);
    pile?.dispose();
    widget.services
      ..castSays = null
      ..castOver = null
      ..auth.remoteLink = null;
    unawaited(remoteEvents?.cancel() ?? Future<void>.value());
    widget.services.selectRoot = null;
    if (desktopCloseHook == closeWindow) desktopCloseHook = null;
    for (final n in navFocus) {
      n.dispose();
    }
    for (final s in scopes) {
      s.dispose();
    }
    searchField.dispose();
    homeScroll.dispose();
    if (CarScreen.instance.play == playOnCar) CarScreen.instance.play = null;
    unawaited(windowNews?.cancel());
    if (widget.services.litWindows.start == startWithFriend) {
      widget.services.litWindows.start = null;
    }
    widget.services.remoteLink.removeListener(watchTVScore);
    tvLookup?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    scoreLink?.removeListener(tvScoreAsked);
    if (!widget.services.tvRemote.closed) {
      widget.services.tvRemote.removeListener(remoteAsk);
      if (widget.services.tvRemote.start == startFromPhone) {
        widget.services.tvRemote.start = null;
      }
      if (widget.services.tvRemote.startTitle == startTitleFromPhone) {
        widget.services.tvRemote.startTitle = null;
      }
      if (widget.services.tvRemote.startMenu == serveFromPhone) {
        widget.services.tvRemote.startMenu = null;
      }
      if (widget.services.tvRemote.openThread == threadFromPhone) {
        widget.services.tvRemote.openThread = null;
      }
    }
    super.dispose();
  }

  String? askShown;

  /// A phone looks for its TVs playing something whenever it opens, and
  /// shows the now playing bar for the first one found.
  bool get findsTV => !widget.isTV && !isDesktop;
  Timer? tvLookup;

  /// The device is short of memory: hand back what is not in use, so it need
  /// not close the app. Flutter drops its own pictures at the same time.
  @override
  void didHaveMemoryPressure() {
    if (!Host.smallDevice) return;
    widget.services.core.request({'operation': 'free_memory'}).ignore();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      connection.cameBack();
      tvLookup?.cancel();
      unawaited(widget.services.findPlayingTV());
      widget.services.notices.resumed();
      widget.services.episodeAlerts.resumed();
      lookForSeries();
      lookForUpdate();
    } else if (state == AppLifecycleState.paused) {
      connection.left();
      // A phone in a pocket is no remote: the TV asks for scores itself.
      unawaited(widget.services.leaveAutoTV());
    }
  }

  final tabBooks = GlobalKey<TabBooksState>();
  final booksOpen = ValueNotifier(false);

  /// What is new and the way to its screens, which a phone keeps behind More.
  /// Whatever puts the dot on More is among them.
  List<TabBook> moreBooks() {
    final services = widget.services;
    final link = services.remoteLink.value;
    return [
      if (updateShown case final name?)
        TabBook(
          'update',
          LucideIcons.circleArrowUp,
          '版',
          tr('Update Otakase'),
          showUpdate,
          caption: tr('{name} is out', {'name': name}),
          waiting: true,
        ),
      if (services.litWindows.asking > 0)
        TabBook(
          'windows',
          LucideIcons.lampDesk,
          '灯',
          tr('Lit windows'),
          () => unawaited(
            openTogether(context, services, false, first: Together.windows),
          ),
          caption: windowsCaption(services),
          waiting: true,
        ),
      TabBook(
        'notices',
        LucideIcons.bell,
        '報',
        tr('News'),
        () => openPage('notices'),
        caption: newsCaption(services),
        waiting: unread > 0,
      ),
      // To the TV it controls, else to all of them.
      TabBook(
        'tv',
        LucideIcons.tv,
        '繋',
        link == null ? tr('Your screens') : link.tv.name,
        () => unawaited(
          Navigator.push(
            context,
            OtakaseRoute<void>(
              builder: (_) => link != null
                  ? TVPage(services: services)
                  : ScreensPage(services: services),
            ),
          ),
        ),
        caption: link == null
            ? tr('TVs and computers to play on')
            : tr('Connected'),
        lit: link != null,
      ),
    ];
  }

  /// Holding More on a phone brings its books up.
  Widget holdsBooks(Widget tab) => MergeSemantics(
    child: Semantics(
      onLongPress: () => tabBooks.currentState?.open(),
      onLongPressHint: tr('News and your screens'),
      child: GestureDetector(
        excludeFromSemantics: true,
        onLongPressStart: (_) {
          if (!edit.on) tabBooks.currentState?.open();
        },
        onLongPressMoveUpdate: (at) =>
            tabBooks.currentState?.point(at.globalPosition),
        onLongPressEnd: (_) => tabBooks.currentState?.letGo(),
        onLongPressCancel: () => tabBooks.currentState?.close(),
        child: HoldSeam(open: booksOpen, quiet: edit.on, child: tab),
      ),
    ),
  );

  final bellFocus = FocusNode(debugLabel: 'Notifications');
  bool bellHot = false;

  /// The inbox beside the tabs on a TV and a computer.
  Widget bellTab() => Focus(
    canRequestFocus: false,
    skipTraversal: true,
    onKeyEvent: (_, event) {
      if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
        return KeyEventResult.ignored;
      }
      switch (event.logicalKey) {
        case LogicalKeyboardKey.arrowLeft:
          navFocus[rootTabs.length - 1].requestFocus();
        case LogicalKeyboardKey.arrowDown:
          focusContent(selected);
        case LogicalKeyboardKey.arrowRight:
          if (updateShown != null) updateFocus.requestFocus();
        case LogicalKeyboardKey.arrowUp:
          break;
        default:
          return KeyEventResult.ignored;
      }
      return KeyEventResult.handled;
    },
    child: FocusBox(
      key: const Key('nav-notices'),
      focusNode: bellFocus,
      isTV: true,
      radius: KageRadius.tab,
      frameGap: 5,
      focusFill: Colors.transparent,
      hoverColor: Colors.transparent,
      onHover: (value) => setState(() => bellHot = value),
      onFocusChanged: (_) => setState(() {}),
      onPressed: () => openPage('notices'),
      child: Container(
        constraints: const BoxConstraints(minHeight: 48, minWidth: 40),
        // In line with the tab names, which have their mark below.
        padding: const EdgeInsets.only(bottom: 10),
        alignment: Alignment.center,
        child: ListenableBuilder(
          listenable: FocusRings.instance,
          builder: (context, _) => NoticeBell(
            services: widget.services,
            size: 20,
            color: bellHot || FocusRings.show && bellFocus.hasFocus
                ? context.accent
                : muted,
          ),
        ),
      ),
    ),
  );

  final updateFocus = FocusNode(debugLabel: 'Update');

  /// A waiting update after the bell on a TV and a computer.
  Widget updateTab() => Focus(
    canRequestFocus: false,
    skipTraversal: true,
    onKeyEvent: (_, event) {
      if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
        return KeyEventResult.ignored;
      }
      switch (event.logicalKey) {
        case LogicalKeyboardKey.arrowLeft:
          bellFocus.requestFocus();
        case LogicalKeyboardKey.arrowDown:
          focusContent(selected);
        case LogicalKeyboardKey.arrowRight || LogicalKeyboardKey.arrowUp:
          break;
        default:
          return KeyEventResult.ignored;
      }
      return KeyEventResult.handled;
    },
    child: Padding(
      // In line with the tab names, which have their mark below.
      padding: const EdgeInsets.only(bottom: 10),
      child: FocusBox(
        key: const Key('nav-update'),
        focusNode: updateFocus,
        isTV: true,
        radius: KageRadius.button,
        onPressed: showUpdate,
        child: ListenableBuilder(
          listenable: updates,
          builder: (context, _) => UpdateSign(updates: updates),
        ),
      ),
    ),
  );

  /// The TV this phone controls, watched for a score it asks for.
  RemoteLink? scoreLink;
  String? scoreShown, endShown;

  void watchTVScore() {
    final link = widget.services.remoteLink.value;
    if (link == scoreLink) return;
    scoreLink?.removeListener(tvScoreAsked);
    scoreLink = link;
    link?.addListener(tvScoreAsked);
    tvScoreAsked();
  }

  /// The TV asks this phone for a score once something finished there.
  /// Also lists the TV's "Where to next?" picks once its end screen
  /// offers them.
  void tvScoreAsked() {
    final link = scoreLink;
    if (!mounted || link == null) return;
    final ask = link.status['rate'];
    if (ask is Map && ask['id'] != scoreShown) {
      scoreShown = '${ask['id']}';
      unawaited(answerTVScore(context, widget.services, link, ask));
      return;
    }
    final end = link.status['end'];
    if (ask == null && end is Map && end['id'] != endShown) {
      endShown = '${end['id']}';
      unawaited(showTVEndPicks(context, widget.services, link, end));
    }
  }

  /// A phone asked to control this TV or computer: ask whoever is
  /// watching, over any page or the player.
  void remoteAsk() {
    final ask = widget.services.tvRemote.ask;
    if (!mounted || ask == null || ask.id == askShown) return;
    askShown = ask.id;
    unawaited(
      showDialog<void>(
        context: context,
        useRootNavigator: true,
        builder: (_) =>
            RemoteAskDialog(remote: widget.services.tvRemote, ask: ask),
      ),
    );
  }

  /// The player this app opened to follow a friend's.
  Route<void>? beside;

  /// Plays what a friend watches. What they had on before makes room for it,
  /// and the page this person sat down from stays below.
  Future<void> startWithFriend(Playing theirs, int position) =>
      theirs.kind == 'anime'
      ? startFromPhone(
          theirs.id,
          math.max(1, theirs.episode),
          position,
          widget.services.store.text('SubOrDub'),
          along: true,
        )
      : startTitleFromPhone(
          {
            'kind': theirs.kind,
            'trakt': theirs.id,
            'title': theirs.title,
            'year': theirs.year,
            'imdb': theirs.imdb,
            'tmdb': theirs.tmdb,
          },
          theirs.season,
          theirs.episode,
          position,
          along: true,
        );

  void openPlayer(Widget player, {required bool along}) {
    final navigator = Navigator.of(context);
    final route = OtakaseRoute<void>(builder: (_) => player);
    final before = beside;
    beside = along ? route : null;
    if (along && (before?.isActive ?? false)) {
      navigator.popUntil((route) => route == before);
      unawaited(navigator.pushReplacement(route));
      return;
    }
    if (!along) navigator.popUntil((route) => route.isFirst);
    unawaited(navigator.push(route));
  }

  /// A paired phone picked an episode for this TV: close whatever plays
  /// and open it, at the phone's spot when it handed over.
  Future<void> startFromPhone(
    int id,
    int episode,
    int position,
    String mode, {
    bool along = false,
  }) async {
    await startAsked({
      'anilist_id': id,
      'episode': episode,
      'mode': mode,
      'position': position,
    }, along: along);
  }

  /// A paired phone picked a film or a series episode for this TV: close
  /// whatever plays and open it, at the phone's spot when it handed over.
  Future<void> startTitleFromPhone(
    Json sent,
    int season,
    int number,
    int position, {
    bool along = false,
  }) async {
    await startAsked({
      'title': sent,
      'season': season,
      'episode': number,
      'position': position,
    }, along: along);
  }

  Future<void> startAsked(Json start, {required bool along}) async {
    final services = widget.services;
    final what = await toPlayFrom(services, start);
    if (!mounted) return;
    await services.stopPlayback?.call();
    if (!mounted) return;
    openPlayer(playerFor(services, what, isTV: widget.isTV), along: along);
  }

  /// A paired phone put an evening together for this TV.
  Future<void> serveFromPhone(Json sent) async {
    final services = widget.services;
    final menu = await menuFromPhone(services, sent);
    if (!mounted) return;
    await services.stopPlayback?.call();
    if (!mounted) return;
    final navigator = Navigator.of(context);
    navigator.popUntil((route) => route.isFirst);
    unawaited(
      navigator.push(
        OtakaseRoute<void>(
          builder: (_) => playerFor(
            services,
            eveningPlay(services, Evening(menu, began: eveningClock())),
            isTV: widget.isTV,
          ),
        ),
      ),
    );
  }

  /// A paired phone wants to pick a title together on this TV.
  Future<void> threadFromPhone() async {
    await widget.services.stopPlayback?.call();
    if (!mounted) return widget.services.tvRemote.endThread();
    final navigator = Navigator.of(context);
    navigator.popUntil((route) => route.isFirst);
    unawaited(
      navigator.push(
        OtakaseRoute<void>(
          builder: (_) => ThreadTVPage(services: widget.services, asked: true),
        ),
      ),
    );
  }

  Future<void> startRemote() async {
    await widget.services.tvRemote.initialize();
    if (widget.services.closed) return;
    // Desktops only listen once a phone is paired, so a first launch never
    // opens a firewall prompt; the Phone remote page starts it on demand.
    if (widget.isTV &&
        (Host.smallDevice || isDesktop && widget.services.tvRemote.hasPhones)) {
      await widget.services.tvRemote.startTV();
    }
    try {
      final initial = await const MethodChannel('otakase/device')
          .invokeMethod<String>('initialRemote');
      if (initial != null && mounted) await remoteLink(Uri.parse(initial));
    } on MissingPluginException {
      /* No Android host is attached. */
    } on PlatformException {
      /* Pairing is also available through More. */
    }
  }

  Future<void> remoteLink(Uri uri) async {
    if (!mounted || widget.isTV) return;
    try {
      await const MethodChannel('otakase/device')
          .invokeMethod<String>('initialRemote');
      final code = RemotePairCode.fromUri(uri);
      if (!mounted) return;
      if (uri.queryParameters['page'] == 'thread') {
        await openTogether(
          context,
          widget.services,
          false,
          first: Together.thread,
          tv: code,
        );
        return;
      }
      await addTV(context, widget.services, pairCode: code);
    } catch (e) {
      if (mounted) communityMessage(context, errorMessage(e));
    }
  }

  void choose(int i, {bool focusNavigation = false}) {
    if (i != selected) Sounds.instance.play(Sound.tab, i);
    setState(() => selected = i);
    widget.services.root = i;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          selected != i ||
          ModalRoute.isCurrentOf(context) == false) {
        return;
      }
      if (widget.isTV && focusNavigation) {
        navFocus[i].requestFocus();
      } else {
        focusContent(i);
      }
    });
  }

  void focusContent(int index) {
    if (ModalRoute.isCurrentOf(context) == false || selected != index) return;
    // On desktop, Search starts in the field so typing searches at once.
    if (isDesktop && index == 1) {
      searchField.requestFocus();
      return;
    }
    // On a phone nothing takes focus: a focused search field would pop the
    // keyboard up every time the Search tab opens.
    if (!widget.isTV && !isDesktop) {
      FocusManager.instance.primaryFocus?.unfocus();
      return;
    }
    final scope = scopes[index];
    final remembered = scope.focusedChild;
    scope.requestFocus();
    if (remembered == null) scope.nextFocus();
  }

  KeyEventResult contentKey(FocusNode node, KeyEvent event) {
    if (!widget.isTV ||
        ModalRoute.isCurrentOf(context) == false ||
        (event is! KeyDownEvent && event is! KeyRepeatEvent) ||
        event.logicalKey != LogicalKeyboardKey.arrowUp) {
      return KeyEventResult.ignored;
    }
    final current = FocusManager.instance.primaryFocus;
    if (current == null || !scopes[selected].hasFocus) {
      return KeyEventResult.ignored;
    }
    if (!current.focusInDirection(TraversalDirection.up)) {
      navFocus[selected].requestFocus();
    }
    return KeyEventResult.handled;
  }

  Future<void> open(Anime a, {Object? heroTag}) {
    // Films and series on Home and Search come as cards; they open their
    // own page.
    if (titleCardsOf(widget.services).title(a) case final title?) {
      return openTitle(context, widget.services, title, widget.isTV);
    }
    return Navigator.push(
      context,
      OtakaseRoute<void>(
        builder: (_) => isOtakaseMovie(a)
            ? OtakaseMovie(services: widget.services, isTV: widget.isTV)
            : ShowPage(
                services: widget.services,
                anime: a,
                isTV: widget.isTV,
                heroTag: heroTag,
              ),
      ),
    );
  }

  /// The car screen picked a Continue watching episode: close whatever
  /// plays here and cast it to the car.
  Future<void> playOnCar(WatchEntry h) async {
    final services = widget.services;
    await services.stopPlayback?.call();
    if (!mounted) return;
    Navigator.of(context).popUntil((route) => route.isFirst);
    unawaited(
      CastSession.start(
        services,
        CarScreen.device,
        ToPlay(h.anime, h.episode, mode: services.store.text('SubOrDub')),
      ),
    );
  }

  /// The widget on the phone's home screen was pressed. What it shows may
  /// be playing already.
  Future<void> playFromWidget(String page) async {
    final services = widget.services;
    final show = HomeWidgets.instance.pressed(
      page,
      preferences: services.store.preferences,
      profile: services.profileId,
    );
    if (show == null || !mounted) return;
    final entry = show.entry, title = show.title;
    if (services.nowPlaying case final playing?) {
      final same = title != null
          ? '${playing['title']}'.startsWith(title.title)
          : playing['title'] == entry.anime.title &&
                playing['episode'] == entry.episode;
      if (same) return;
      await services.stopPlayback?.call();
      if (!mounted) return;
    }
    Navigator.of(context).popUntil((route) => route.isFirst);
    if (title != null) {
      await resumeTitle(context, services, title, widget.isTV);
    } else {
      resume(entry);
    }
  }

  void resume(WatchEntry h) {
    if (titleCardsOf(widget.services).title(h.anime) case final title?) {
      unawaited(resumeTitle(context, widget.services, title, widget.isTV));
      return;
    }
    unawaited(
      startPlaying(
        context,
        widget.services,
        ToPlay(
          h.anime,
          h.episode,
          mode: widget.services.store.text('SubOrDub'),
        ),
        isTV: widget.isTV,
      ),
    );
  }

  /// What is said, after asking for it with [prompt].
  Future<String?> voice([String? prompt]) async {
    try {
      return await CoreClient.channel.invokeMethod<String>(
        'voiceSearch',
        prompt ?? tr('Search Otakase'),
      );
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  final exitBack = BackTwice();

  /// Reads a source's catalog once the app has settled.
  Timer? catalogRead;

  /// How far a back swipe on Search or More has come, from 0 to 1. The page
  /// moves off and the tile of the tabs starts back to Home with it.
  final tabSwipe = ValueNotifier(0.0);

  @override
  bool handleStartBackGesture(PredictiveBackEvent backEvent) {
    if (widget.isTV ||
        backEvent.isButtonEvent ||
        !rootIsCurrent ||
        selected == 0 ||
        edit.on ||
        MediaQuery.viewInsetsOf(context).bottom > 0 ||
        selected == 1 && (searchPage.currentState?.browsing ?? false)) {
      return false;
    }
    tabSwipe.value = backEvent.progress;
    return true;
  }

  @override
  void handleUpdateBackGestureProgress(PredictiveBackEvent backEvent) =>
      tabSwipe.value = backEvent.progress;

  @override
  void handleCommitBackGesture() {
    tabSwipe.value = 0;
    unawaited(back());
  }

  @override
  void handleCancelBackGesture() => tabSwipe.value = 0;

  /// Also forgets the place in the page, so that Down starts from the top.
  void toTopOfHome() {
    final place = scopes[0].focusedChild;
    if (place?.context case final from?) {
      final page = Scrollable.maybeOf(from, axis: Axis.vertical)?.position;
      if (MediaQuery.disableAnimationsOf(context)) {
        page?.jumpTo(0);
      } else {
        unawaited(
          page?.animateTo(0, duration: KageMotion.slow, curve: KageMotion.move),
        );
      }
    }
    place?.unfocus();
  }

  Future<void> back() async {
    if (MediaQuery.viewInsetsOf(context).bottom > 0) {
      FocusManager.instance.primaryFocus?.unfocus();
      return;
    }
    if (tabBooks.currentState case final books? when books.isOpen) {
      return books.close();
    }
    if (edit.sending) return;
    if (trying != null) return stopTrying();
    if (edit.on) {
      if (!edit.back()) leaveEditor();
      return;
    }
    if (widget.isTV && BackTo.handle()) return;
    if (selected == 1 && (searchPage.currentState?.leave() ?? false)) return;
    // Esc on a computer first leaves the page for the tabs above it, and so
    // does Back on a TV's Home.
    if ((isDesktop || widget.isTV && selected == 0) &&
        scopes[selected].hasFocus) {
      if (!isDesktop) toTopOfHome();
      navFocus[selected].requestFocus();
      return;
    }
    if (selected != 0) {
      choose(0, focusNavigation: widget.isTV);
      return;
    }
    // Esc on Home leaves the window open; the close button closes it.
    if (isDesktop || leaving) return;
    final again = exitBack.press(context, tr('Press Back again to exit'));
    if (!again) {
      // Asked for now, so that the second Back does not wait for it.
      if (otakaseMovieEnabled) widget.services.heritage.prepareExit();
      return;
    }
    leaving = true;
    try {
      await leave();
    } finally {
      leaving = false;
    }
  }

  /// The second Back was pressed and the app is on its way out.
  bool leaving = false;

  Future<void> leave() async {
    final milestone = otakaseMovieEnabled
        ? await widget.services.heritage.milestoneOnExit()
        : 0;
    if (!mounted) return;
    if (milestone > 0) {
      await Navigator.push(
        context,
        OtakaseRoute<void>(
          builder: (_) => OtakaseMovie(
            services: widget.services,
            isTV: widget.isTV,
            milestone: milestone,
          ),
        ),
      );
      if (!mounted) return;
    }
    // Discord hears of it if it can; the app does not stay open for it.
    await widget.services.discord
        .stopWatching()
        .timeout(const Duration(milliseconds: 500))
        .catchError((Object caught) => logCaught('discord', caught));
    // Closed for good: nothing of it stays among the recent apps.
    bool? left;
    try {
      left = await const MethodChannel('otakase/device')
          .invokeMethod<bool>('leave');
    } on MissingPluginException {
      left = false;
    }
    if (left != true) await SystemNavigator.pop();
  }

  /// The desktop close button.
  /// Saves playback, signs out of Discord presence and closes the window.
  Future<void> closeWindow() async {
    await hideDesktopWindow();
    await widget.services.close().timeout(
      const Duration(seconds: 5),
      onTimeout: () {},
    );
    await closeDesktopWindow();
  }

  int get unread => widget.services.newsUnread;

  Widget nav(int index) {
    final label = rootTabs[index];
    final active = index == selected;
    return Focus(
      canRequestFocus: false,
      onKeyEvent: (_, event) {
        if (widget.isTV &&
            (event is KeyDownEvent || event is KeyRepeatEvent) &&
            (event.logicalKey == LogicalKeyboardKey.arrowLeft ||
                event.logicalKey == LogicalKeyboardKey.arrowRight)) {
          if (event.logicalKey == LogicalKeyboardKey.arrowRight &&
              index == rootTabs.length - 1) {
            bellFocus.requestFocus();
            return KeyEventResult.handled;
          }
          final step = event.logicalKey == LogicalKeyboardKey.arrowLeft
              ? -1
              : 1;
          navFocus[(index + step).clamp(0, rootTabs.length - 1)].requestFocus();
          return KeyEventResult.handled;
        }
        if (widget.isTV &&
            (event is KeyDownEvent || event is KeyRepeatEvent) &&
            event.logicalKey == LogicalKeyboardKey.arrowDown) {
          if (index != selected) {
            choose(index);
          } else {
            focusContent(index);
          }
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: FocusBox(
        key: ValueKey('nav-$label'),
        focusNode: navFocus[index],
        isTV: widget.isTV,
        radius: widget.isTV ? KageRadius.tab : KageRadius.navTile,
        frameGap: widget.isTV ? 5 : 0,
        showFocusBorder: !widget.isTV,
        focusFill: widget.isTV ? Colors.transparent : selectedPanel,
        hoverColor: widget.isTV ? Colors.transparent : null,
        // A TV remote moves between tabs by focus, so focus opens the tab.
        // A computer has a mouse: hovering only lights the tab up and a
        // click opens it.
        onHover: widget.isTV && !isDesktop
            ? (hovered) {
                if (hovered) navFocus[index].requestFocus();
              }
            : (hovered) => setState(
                () => hoveredNav = hovered
                    ? index
                    : hoveredNav == index
                    ? null
                    : hoveredNav,
              ),
        onFocusChanged: (value) => setState(() {
          focusedNav = value
              ? index
              : focusedNav == index
              ? null
              : focusedNav;
          if (widget.isTV && !isDesktop && value) {
            selected = index;
            widget.services.root = index;
          }
        }),
        selected: active,
        onPressed: () => choose(index),
        child: Container(
          constraints: BoxConstraints(minHeight: widget.isTV ? 48 : 50),
          padding: EdgeInsets.symmetric(horizontal: widget.isTV ? 6 : 0),
          // Only the tabs redraw when focus rings turn on or off.
          child: widget.isTV
              ? ListenableBuilder(
                  listenable: FocusRings.instance,
                  builder: (context, _) {
                    final focused = FocusRings.show && focusedNav == index;
                    // A focused or hovered tab turns Shu, which stands out
                    // from the open tab's white far more than a brighter
                    // white did; the open tab keeps the Shu mark. No glow,
                    // no scale.
                    return Column(
                      mainAxisSize: MainAxisSize.min,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          tr(label),
                          style: uiStyle(
                            context,
                            weight: focused || active
                                ? FontWeight.w600
                                : FontWeight.w500,
                            color: focused || hoveredNav == index
                                ? context.accent
                                : active
                                ? fg
                                : muted,
                          ),
                        ),
                        const SizedBox(height: 7),
                        Container(
                          width: 36,
                          height: 3,
                          color: active ? context.accent : Colors.transparent,
                        ),
                      ],
                    );
                  },
                )
              : ListenableBuilder(
                  listenable: Listenable.merge([
                    FocusRings.instance,
                    widget.services.news,
                    widget.services.litWindows,
                  ]),
                  builder: (context, _) => _PhoneTab(
                    label: tr(label),
                    icon: _tabIcons[label] ?? LucideIcons.circle,
                    active: active,
                    mark: label != 'More'
                        ? null
                        : updateShown != null
                        ? tr('Update available')
                        : unread > 0
                        ? tr('Notifications, {unread} new', {'unread': unread})
                        : widget.services.litWindows.asking > 0
                        ? windowsCaption(widget.services)
                        : null,
                    focused: FocusRings.show && focusedNav == index,
                  ),
                ),
        ),
      ),
    );
  }

  Widget get navTabs => NoteSpot(
    'tabs',
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < rootTabs.length; i++) ...[
          if (rootTabs[i] == 'More')
            NoteSpot('more', child: nav(i))
          else
            nav(i),
          if (i < rootTabs.length - 1) const SizedBox(width: 14),
        ],
        if (widget.isTV) ...[const SizedBox(width: 14), bellTab()],
        if (widget.isTV && updateShown != null) ...[
          const SizedBox(width: 14),
          updateTab(),
        ],
      ],
    ),
  );

  /// What the ruler does to the app while they are in it.
  late final edit = RulerEditor(
    world,
    find: (name) => Search(
      catalog: widget.services.catalog,
      trakt: widget.services.trakt,
      mode: ContentMode.both,
      adult: false,
      query: name,
    ).next(),
  );
  final editLayer = GlobalKey<EditLayerState>(), rootPage = GlobalKey();

  /// The page as it was before a power was opened.
  ui.Image? unruled;

  Widget logo() => ListenableBuilder(
    listenable: edit,
    builder: (context, child) => RulerDoor(
      session: () => widget.services.profiles?.accounts?.activeRun?.session,
      onEnter: (owner, from) => edit.enter(Throne(owner), from: from),
      onTap: edit.editing ? () => edit.open(const OpenWhole()) : null,
      child: child!,
    ),
    child: const Brand(),
  );

  void leaveEditor() {
    final kept = edit.changed;
    edit.leave();
    if (!kept) return;
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        TabNote(content: Text(tr('Not sent yet. It waits here for you.'))),
      );
  }

  /// Opens a power. Once the world has felt it, the ruler leaves with it. One
  /// that is opened [again] after a try keeps the page from before that.
  Future<void> usePower(
    Power power,
    AppLook? look, {
    bool again = false,
  }) async {
    FocusManager.instance.primaryFocus?.unfocus();
    final reign = edit.reign..clear();
    if (!again) {
      // Without the book and the marks of the editor.
      edit.sends(true);
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
      unruled?.dispose();
      unruled = pageNow(MediaQuery.devicePixelRatioOf(context), of: rootPage);
      unawaited(
        Future<void>.delayed(KageMotion.slow, () {
          if (mounted && edit.on) edit.sends(false);
        }),
      );
    }
    final size = MediaQuery.sizeOf(context);
    final sent = await Navigator.of(context).push(
      OtakaseRoute<Decree>(
        builder: (_) => powerPage(
          power,
          reign,
          find: edit.find,
          look: look,
          onTry: tryLook,
        ),
      ),
    );
    if (sent == null || !mounted || !edit.on) return;
    final apps = reign.world?.apps ?? 0;
    // The page of the power has gone by then.
    await Future<void>.delayed(KageMotion.slow);
    final layer = editLayer.currentState;
    final before = mounted && MediaQuery.sizeOf(context) == size
        ? unruled
        : null;
    if (before != null) unruled = null;
    await layer?.sent(() async => before);
    layer?.note('$apps ${sent.onApps(apps)}');
  }

  /// Shows how [look] comes into every app. [onCovered] is called while the
  /// page can't be seen.
  Future<void> playLook(AppLook look, {VoidCallback? onCovered}) async {
    edit.resting = true;
    await showLookArrival(
      Navigator.of(context),
      look,
      onCovered: onCovered ?? () {},
    );
  }

  /// The days of the look that only its ruler wears now, or null.
  String? trying;

  void tryLook(AppLook look, String days) {
    choose(0);
    setState(() => trying = days);
    pile?.trying = days;
    Navigator.of(context).popUntil((route) => route.isFirst);
    unawaited(playLook(look, onCovered: () => world.trying = look.name));
  }

  void stopTrying() {
    final look = AppLook.from(world.house, world.trying);
    world.trying = edit.look;
    setState(() => trying = null);
    pile?.trying = null;
    edit.resting = false;
    unawaited(usePower(Power.theme, look, again: true));
  }

  /// Desktop and TV share one top bar: tabs on an island in the middle, the
  /// logo on the left corner island. A computer has its window buttons on
  /// the right one (macOS swaps them with the logo); a TV its clock.
  Widget header() => isDesktop
      ? DesktopTopBar(brand: logo(), tabs: navTabs)
      : widget.isTV
      ? TVTopBar(tabs: navTabs)
      : Padding(
          padding: const EdgeInsets.only(bottom: _underLine),
          child: TopLine(
            leading: MediaQuery.withNoTextScaling(child: logo()),
            end: ListenableBuilder(
              listenable: edit,
              builder: (context, _) =>
                  edit.on && !edit.sending ? onlyYou() : const TopBarEnd(),
            ),
          ),
        );

  Widget onlyYou() => ConstrainedBox(
    constraints: const BoxConstraints(maxWidth: 160),
    child: Text(
      edit.changed
          ? tr('Only you see this')
          : tr('Press any part to change it'),
      textAlign: TextAlign.end,
      style: uiStyle(
        context,
        size: 14,
        height: 1.2,
        weight: FontWeight.w600,
        color: sealGold,
      ),
    ),
  );

  /// Everything new in one pile above a phone's tabs. It keeps its place
  /// while a keyboard hides it.
  Widget notePile(Pile pile, {required bool hidden}) => Positioned(
    left: 0,
    right: 0,
    bottom:
        math.max(
          MediaQuery.viewPaddingOf(context).bottom,
          MediaQuery.paddingOf(context).bottom,
        ) +
        _navBottom +
        _navHeight +
        10,
    child: Offstage(
      offstage: hidden,
      child: ListenableBuilder(
        listenable: pile,
        builder: (context, _) => NotePile(pile.notes),
      ),
    ),
  );

  /// How far Home has scrolled, for the look around it.
  final homeScroll = ValueNotifier(0.0);

  /// The other tabs have words where Home has pictures, so there the sky
  /// steps back as if Home was far down.
  static const _farDown = AlwaysStoppedAnimation(LookSky.far);

  bool homeScrolled(ScrollNotification scroll) {
    if (scroll.depth == 0 && scroll.metrics.axis == Axis.vertical) {
      homeScroll.value = math.max(0, scroll.metrics.pixels);
    }
    return false;
  }

  /// Where a phone's top bar ends.
  double get phoneHeader => TopSpace.of(context).height + _underLine;
  static const _underLine = 6.0;

  /// Where the first row of Home begins when nothing is put before it.
  double get homeGround => widget.isTV
      ? DesktopHero.heightOf(context, remote: !isDesktop) + 80
      : phoneHeader + ResumeCard.heightOf(context) + 111;

  /// How much of a page on a computer [castCard] covers.
  double castRoom(BuildContext context) =>
      isDesktop && widget.services.casting.value != null
      ? NotePile.cardHeight(context)
      : 0;

  /// A computer has no pile: what it casts lies in a corner of its own.
  Widget castCard() => ValueListenableBuilder(
    valueListenable: widget.services.casting,
    builder: (context, cast, _) => cast == null
        ? const SizedBox.shrink()
        : Positioned(
            right: 48,
            bottom: 24,
            width: 420,
            height: NotePile.cardHeight(context),
            child: DecoratedBox(
              decoration: const BoxDecoration(
                boxShadow: [
                  BoxShadow(color: scrim, offset: Offset(0, 8), blurRadius: 24),
                ],
              ),
              child: CastCard(
                services: widget.services,
                cast: cast,
                isTV: widget.isTV,
              ),
            ),
          ),
  );

  double get navBottom =>
      math.max(
        MediaQuery.viewPaddingOf(context).bottom,
        MediaQuery.paddingOf(context).bottom,
      ) +
      _navBottom;

  // Floating plate: hairline, one soft shadow, flat tiles.
  Widget phoneNav() => Positioned(
    left: _navSide,
    right: _navSide,
    bottom: navBottom,
    child: NoteSpot(
      'tabs',
      child: LookLies(
        deep: _navDeep,
        seed: _navSeed,
        radius: KageRadius.navBar,
        bar: true,
        child: Container(
          key: const Key('phone-bottom-bar'),
          height: _navHeight,
          padding: const EdgeInsets.all(_navPad),
          decoration: BoxDecoration(
            color: panel,
            borderRadius: BorderRadius.circular(KageRadius.navBar),
            border: Border.all(color: line),
            boxShadow: const [
              BoxShadow(color: scrim, offset: Offset(0, 8), blurRadius: 24),
            ],
          ),
          child: Stack(
            children: [
              Positioned.fill(
                child: _PhoneTabTile(
                  index: selected,
                  count: rootTabs.length,
                  swipe: tabSwipe,
                ),
              ),
              Row(
                children: [
                  for (var i = 0; i < rootTabs.length; i++) ...[
                    if (i > 0) const SizedBox(width: _navGap),
                    Expanded(
                      child: rootTabs[i] == 'More'
                          ? NoteSpot('more', child: holdsBooks(nav(i)))
                          : nav(i),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => PageBuilder(
    // A phone's Home also feeds the widgets on its home screen, from its
    // build, so there it goes on under the player.
    waits: widget.isTV,
    listenable: Listenable.merge([
      widget.services.store,
      widget.services.auth,
      widget.services.tracking,
      widget.services.discord,
      widget.services.trakt,
      widget.services.remoteLink,
    ]),
    builder: (context) {
      final keyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
      shellContent = contentModeOf(widget.services.store);
      final tabs = rootTabs;
      if (!listEquals(tabs, shownTabs)) {
        // The content setting changed: stay on the same tab where it still
        // exists, so changing it from More stays in More.
        final was = shownTabs.isEmpty ? 'Home' : shownTabs[selected];
        selected = math.max(0, tabs.indexOf(was));
        widget.services.root = selected;
        shownTabs = tabs;
        kept.clear();
      }
      final pages = <Widget>[
        NotificationListener(
          onNotification: homeScrolled,
          child: EditGround(
            onSend: () => unawaited(editLayer.currentState?.send()),
            child: HomePage(
              services: widget.services,
              isTV: widget.isTV,
              active: selected == 0 && rootIsCurrent,
              topInset: widget.isTV ? tvHeaderExtent(context) : 0,
              onOpen: open,
              onResume: resume,
              onSearch: () => choose(1),
            ),
          ),
        ),
        EditCover(
          child: SearchPage(
            key: searchPage,
            services: widget.services,
            isTV: widget.isTV,
            onOpen: open,
            onVoice: voice,
            fieldFocus: searchField,
            onNavigateUp: () => navFocus[1].requestFocus(),
            mode: shellContent,
          ),
        ),
        EditCover(
          leaf: RulerEditor.moreLeaf,
          child: MorePage(
            services: widget.services,
            isTV: widget.isTV,
            onOpen: open,
          ),
        ),
      ];
      for (final (i, page) in pages.indexed) {
        if (i == selected || i == keptFor || i == 0 && !widget.isTV) {
          kept[i] = page;
        } else {
          kept.putIfAbsent(i, () => page);
        }
      }
      keptFor = selected;
      return ExcludeFocus(
        excluding: widget.isTV && !rootIsCurrent,
        child: PopScope(
          canPop: false,
          onPopInvokedWithResult: (popped, result) {
            if (!popped) unawaited(back());
          },
          child: ListenableBuilder(
            listenable: Listenable.merge([pile, widget.services.outside]),
            builder: (context, child) => TabsEdge(
              bottom: widget.isTV || keyboard ? 0 : tabsRoom(context),
              side: _navSide,
              lying: switch (Scenery.under(
                context,
                widget.services.outside.now,
              ).lying) {
                final scene?
                    when !widget.isTV && !keyboard && pileRoom(context) == 0 =>
                  LyingPainter(
                    scene,
                    _navDeep,
                    _navSeed,
                    radius: KageRadius.navBar,
                  ),
                _ => null,
              },
              child: child!,
            ),
            child: RepaintBoundary(
              key: rootPage,
              child: Scaffold(
                body: LookStage(
                  outside: widget.services.outside,
                  wide: widget.isTV,
                  header: widget.isTV ? tvHeaderExtent(context) : phoneHeader,
                  ground: homeGround,
                  child: EditScope(
                    edit: edit,
                    child: Stack(
                      children: [
                        Positioned.fill(
                          child: LookSky(
                            scrolled: selected == 0 ? homeScroll : _farDown,
                          ),
                        ),
                        const Positioned.fill(child: LookBolt()),
                        // Always in its place, as the pages after it would start
                        // anew each time it came or went.
                        Positioned.fill(
                          child: selected == 0
                              ? LookFall(
                                  slow: widget.isTV && !isDesktop,
                                  behind: true,
                                )
                              : const SizedBox.shrink(),
                        ),
                        if (!widget.isTV)
                          Positioned.fill(child: SendGround(edit)),
                        EditPulled(
                          edit.pull,
                          child: Column(
                            children: [
                              if (!widget.isTV) header(),
                              Expanded(
                                child: ListenableBuilder(
                                  listenable: Listenable.merge([
                                    pile,
                                    if (isDesktop) widget.services.casting,
                                    edit,
                                  ]),
                                  builder: (context, child) => PageInsets(
                                    bottom: widget.isTV
                                        ? math.max(
                                                27,
                                                MediaQuery.paddingOf(context)
                                                    .bottom,
                                              ) +
                                              castRoom(context)
                                        : edit.editing && edit.opened != null
                                        // The part it is about stands over the book.
                                        ? EditLayer.bookHeight(
                                                MediaQuery.sizeOf(context)
                                                    .height,
                                              ) +
                                              40
                                        : keyboard
                                        ? 16
                                        : tabsRoom(context),
                                    child: child!,
                                  ),
                                  child: PosterNavigation(
                                    onOpen: (a, tag) => open(a, heroTag: tag),
                                    child: Focus(
                                      canRequestFocus: false,
                                      onKeyEvent: contentKey,
                                      child: _TabEntrance(
                                        index: selected,
                                        moves: !widget.isTV,
                                        swipe: tabSwipe,
                                        child: IndexedStack(
                                          index: selected,
                                          children: [
                                            for (
                                              var i = 0;
                                              i < pages.length;
                                              i++
                                            )
                                              // Two pages can hold the same cover, and only the one
                                              // on screen may animate it into a show. Nothing moves
                                              // on the others.
                                              HeroMode(
                                                enabled: i == selected,
                                                child: TickerMode(
                                                  enabled: i == selected,
                                                  child: ExcludeFocus(
                                                    excluding: i != selected,
                                                    child: FocusScope(
                                                      node: scopes[i],
                                                      child: FocusTraversalGroup(
                                                        policy: widget.isTV
                                                            ? TVViewport
                                                                  .traversal
                                                            : null,
                                                        child: !widget.isTV
                                                            ? kept[i]!
                                                            : i == 0
                                                            ? ScrollClearance(
                                                                top:
                                                                    tvHeaderExtent(
                                                                      context,
                                                                    ),
                                                                child: kept[i]!,
                                                              )
                                                            : Padding(
                                                                padding: EdgeInsets.only(
                                                                  top:
                                                                      tvHeaderExtent(
                                                                        context,
                                                                      ),
                                                                ),
                                                                child: kept[i]!,
                                                              ),
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                              ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (widget.isTV)
                          Positioned(
                            top: 0,
                            left: 0,
                            right: 0,
                            child: SizedBox(
                              height: tvHeaderExtent(context),
                              child: DecoratedBox(
                                key: const Key('tv-header-scrim'),
                                // The islands keep the bar readable over art and
                                // scrolled pages, on desktop and TV alike.
                                decoration: const BoxDecoration(),
                                child: WindowDragArea(child: header()),
                              ),
                            ),
                          ),
                        if (trying case final days? when widget.isTV)
                          Positioned(
                            left: 12,
                            right: 12,
                            bottom:
                                math.max(
                                  MediaQuery.viewPaddingOf(context).bottom,
                                  MediaQuery.paddingOf(context).bottom,
                                ) +
                                24,
                            child: Center(
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(
                                  maxWidth: 520,
                                ),
                                child: TryingBar(days, onBack: stopTrying),
                              ),
                            ),
                          ),
                        if (isDesktop) castCard(),
                        if (pile case final pile?)
                          notePile(pile, hidden: keyboard),
                        if (!widget.isTV)
                          Positioned.fill(
                            child: TabBooks(
                              key: tabBooks,
                              books: moreBooks,
                              open: booksOpen,
                              side: _navSide,
                              bottom: navBottom + _navHeight,
                            ),
                          ),
                        if (!widget.isTV && !keyboard) phoneNav(),
                        if (selected == 0)
                          Positioned.fill(
                            child: LookFall(slow: widget.isTV && !isDesktop),
                          ),
                        const Positioned.fill(child: LookStruck()),
                        Positioned.fill(
                          child: EditLayer(
                            edit,
                            key: editLayer,
                            page: rootPage,
                            room: widget.isTV ? 40 : tabsRoom(context) + 8,
                            places: () => [
                              for (final (_, places) in everyDestination(
                                context,
                                widget.services,
                                isTV: widget.isTV,
                                onOpen: open,
                              ))
                                for (final place in places) place.title,
                            ],
                            onUse: (power, look) =>
                                unawaited(usePower(power, look)),
                            onPlay: () => unawaited(
                              playLook(
                                AppLook.from(world.house, edit.look) ??
                                    AppLook.mixed(edit.recipe),
                              ).then((_) {
                                if (mounted) edit.resting = false;
                              }),
                            ),
                            onLeave: leaveEditor,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}

/// The TV top bar: the desktop island bar with the clock in place of the
/// window buttons, kept inside the screen's safe area.
class TVTopBar extends StatelessWidget {
  const TVTopBar({super.key, required this.tabs, this.leading});
  final Widget tabs;

  /// In place of the logo, such as the back button on a show.
  final Widget? leading;
  @override
  Widget build(BuildContext context) {
    final safe = MediaQuery.paddingOf(context);
    return DesktopTopBar(
      brand: const Brand(),
      tabs: tabs,
      leading: leading,
      trailing: const TopBarEnd(isTV: true),
      inset: EdgeInsets.fromLTRB(
        math.max(8, safe.left - 40),
        math.max(18, safe.top - 9),
        math.max(24, safe.right - 24),
        0,
      ),
    );
  }
}

/// One tab of the phone bar: line icon over a mono label. The open tab sits
/// on a flat darker tile with a short Shu mark under it.
class _PhoneTab extends StatelessWidget {
  const _PhoneTab({
    required this.label,
    required this.icon,
    required this.active,
    required this.focused,
    this.mark,
  });
  final String label;
  final IconData icon;
  final bool active, focused;

  /// What a dot on it says: a new version of the app, something unread, or
  /// someone who asks to be a friend.
  final String? mark;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: const BoxConstraints(
      minWidth: 64,
      minHeight: _navHeight - 2 * _navPad - 2,
    ),
    child: Padding(
      // Same lift on every tab so icons line up; room for the mark below.
      padding: const EdgeInsets.only(top: 4, bottom: 6),
      // The bar keeps its height; large system text shrinks to fit.
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            WaitingDot(
              key: mark == null ? null : const Key('more-dot'),
              shown: mark != null,
              child: Icon(
                icon,
                size: 22,
                color: active ? context.accentText : muted,
                semanticLabel: mark,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              label.toUpperCase(),
              maxLines: 1,
              style: mono.copyWith(
                fontSize: 12,
                height: 1.1,
                letterSpacing: 1.1,
                color: active || focused ? fgBright : muted,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// The tile and Shu mark under the open tab of a phone. They slide over when
/// another one opens.
class _PhoneTabTile extends StatelessWidget {
  const _PhoneTabTile({
    required this.index,
    required this.count,
    required this.swipe,
  });
  final int index, count;
  final ValueListenable<double> swipe;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => ValueListenableBuilder(
      valueListenable: swipe,
      builder: (context, swiped, child) => AnimatedAlign(
        duration: swiped > 0 || MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : KageMotion.base,
        curve: KageMotion.enter,
        alignment: Alignment(
          count < 2 ? 0 : index * (1 - swiped / 2) * 2 / (count - 1) - 1,
          0,
        ),
        child: child,
      ),
      child: SizedBox(
        width: (box.maxWidth - _navGap * (count - 1)) / count,
        child: Container(
          // The tab's own frame stands around the tile.
          margin: const EdgeInsets.all(2),
          padding: const EdgeInsets.only(bottom: 3),
          alignment: Alignment.bottomCenter,
          decoration: BoxDecoration(
            color: selectedPanel,
            borderRadius: BorderRadius.circular(KageRadius.navTile),
          ),
          child: SizedBox(
            width: 22,
            height: 3,
            child: ColoredBox(color: context.accent),
          ),
        ),
      ),
    ),
  );
}

/// A phone's tabs come in from the side they lie on in the bar.
class _TabEntrance extends StatefulWidget {
  const _TabEntrance({
    required this.index,
    required this.moves,
    required this.swipe,
    required this.child,
  });
  final int index;
  final bool moves;
  final ValueListenable<double> swipe;
  final Widget child;
  @override
  State<_TabEntrance> createState() => _TabEntranceState();
}

class _TabEntranceState extends State<_TabEntrance>
    with SingleTickerProviderStateMixin {
  late final motion = AnimationController(
    vsync: this,
    duration: KageMotion.base,
    value: 1,
  );
  late final eased = CurvedAnimation(parent: motion, curve: KageMotion.enter);
  double side = 1;

  @override
  void didUpdateWidget(_TabEntrance old) {
    super.didUpdateWidget(old);
    if (old.index == widget.index || !widget.moves) return;
    side = widget.index > old.index ? 1 : -1;
    motion.forward(from: MediaQuery.disableAnimationsOf(context) ? 1 : 0);
  }

  @override
  void dispose() {
    eased.dispose();
    motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
    opacity: eased,
    child: SlideTransition(
      position: eased.drive(
        Tween(begin: KageMotion.pageSide * side, end: Offset.zero),
      ),
      child: ValueListenableBuilder(
        valueListenable: widget.swipe,
        builder: (context, swiped, child) => Opacity(
          opacity: 1 - swiped * .6,
          child: FractionalTranslation(
            translation: KageMotion.pageSide * swiped,
            child: child,
          ),
        ),
        child: widget.child,
      ),
    ),
  );
}
