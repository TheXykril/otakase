import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:window_manager/window_manager.dart';

import '../core.dart';
import '../data/app_log.dart';
import '../data/models.dart';
import '../data/movies.dart';
import '../data/trakt.dart';
import '../services.dart';
import '../ui/components.dart';
import '../ui/movies_pages.dart';
import '../ui/seal.dart';
import 'desktop_core.dart';
import 'launcher_playback.dart';
import 'window_frame.dart';
import 'tiling.dart';
import '../host.dart';
import '../words/words.dart';

/// True while the app shows the launcher instead of the full window. Set by
/// `otakase --launcher`; "Open full app" turns it off in the same process.
final desktopLauncher = ValueNotifier<bool>(false);

/// Reads the command line the desktop app was started with.
void readDesktopArguments(List<String> args) {
  desktopLauncher.value = args.contains('--launcher');
}

const launcherSize = Size(680, 560);

/// Window title in launcher mode, so tiling window managers can float it
/// with a rule.
String get launcherTitle => tr('Otakase Launcher');
const launcherPlayerSize = Size(1280, 760);

const launcherMinimumSize = Size(480, 360);
const _launcherFadeDuration = Duration(milliseconds: 144);

bool get launcherFadesContent =>
    Host.linux && (Host.environment['WAYLAND_DISPLAY'] ?? '').isNotEmpty;

final _launcherClosing = ValueNotifier(false);
Completer<void>? _launcherFadeOut;
var _launcherOpacity = 0.0;

/// Blur during placement comes from the compositor moving the window.
bool _launcherPlaced = false;
bool _launcherLayerSurface = false;

HyprlandLauncherAnchor? _launcherAnchor;

Future<void> _stopLauncherAnchor() async {
  final anchor = _launcherAnchor;
  _launcherAnchor = null;
  await anchor?.stop();
}

Future<void> prepareLauncherWindow({bool fadeContent = false}) async {
  await _stopLauncherAnchor();
  _launcherPlaced = false;
  _launcherClosing.value = false;
  await windowManager.ensureInitialized();
  _launcherLayerSurface = false;
  if (isDesktop && Host.linux) {
    _launcherLayerSurface =
        await const MethodChannel('otakase/launcher_surface')
            .invokeMethod<bool>('isLayerSurface') ??
        false;
  }
  if (_launcherLayerSurface) {
    await windowManager.setBackgroundColor(Colors.transparent);
    return;
  }
  if (!fadeContent) await _setLauncherOpacity(0);
  windowMinimumSize = launcherMinimumSize;
  await windowManager.waitUntilReadyToShow(
    WindowOptions(
      title: launcherTitle,
      size: launcherSize,
      minimumSize: launcherMinimumSize,
      center: true,
      backgroundColor: fadeContent ? Colors.transparent : bg,
    ),
  );
  await _setLauncherWindowControls(true);
}

Future<void> revealLauncherWindow({
  required bool reduceMotion,
  bool fadeContent = false,
  String? workspace,
}) async {
  if (_launcherLayerSurface) {
    await windowManager.show();
    _launcherPlaced = true;
    return;
  }
  await showDesktopWindow();
  final placed = await placeOnTiler(
    size: launcherSize,
    raise: true,
    workspace: workspace,
  );
  if (fadeContent) await _waitForLauncherSize();
  _launcherPlaced = true;
  if (placed &&
      !_launcherClosing.value &&
      tilerFrom(Host.environment) == Tiler.hyprland) {
    final anchor = HyprlandLauncherAnchor(
      processId: pid,
      restore: (home) async {
        await placeOnTiler(
          size: launcherSize,
          raise: true,
          workspace: home ?? workspace,
          attempts: 1,
          run: (exe, args) =>
              Process.run(exe, args).timeout(const Duration(milliseconds: 350)),
        );
      },
    );
    _launcherAnchor = anchor;
    unawaited(anchor.start());
  }

  if (!fadeContent) {
    await _fadeNativeLauncher(closing: false, reduceMotion: reduceMotion);
  }
}

Future<void> dismissLauncherWindow({
  required bool reduceMotion,
  required bool fadeContent,
}) async {
  if (_launcherClosing.value) return;

  final fadeOut = fadeContent && !reduceMotion ? Completer<void>() : null;
  _launcherFadeOut = fadeOut;
  _launcherClosing.value = true;
  final stopped = _stopLauncherAnchor();
  if (fadeOut != null) {
    // An unfocused window may stop getting frames on some compositors.
    await fadeOut.future.timeout(
      _launcherFadeDuration + const Duration(milliseconds: 100),
      onTimeout: () {},
    );
    _launcherFadeOut = null;
  } else if (!fadeContent) {
    await _fadeNativeLauncher(closing: true, reduceMotion: reduceMotion);
  }
  await stopped;
  await windowManager.hide();
}

Future<void> _setLauncherOpacity(double opacity) async {
  _launcherOpacity = opacity;
  await windowManager.setOpacity(opacity);
}

Future<void> _fadeNativeLauncher({
  required bool closing,
  required bool reduceMotion,
}) async {
  final from = _launcherOpacity;
  final to = closing ? 0.0 : 1.0;
  if (!reduceMotion && from != to) {
    const step = Duration(milliseconds: 16);
    final frames = _launcherFadeDuration.inMilliseconds ~/ step.inMilliseconds;
    for (var frame = 1; frame < frames; frame++) {
      await Future<void>.delayed(step);
      if (!closing && _launcherClosing.value) return;
      final progress = KageMotion.enter.transform(frame / frames);
      await _setLauncherOpacity(from + (to - from) * progress);
    }
  }
  if (closing || !_launcherClosing.value) await _setLauncherOpacity(to);
}

Future<void> _waitForLauncherSize() async {
  final view = WidgetsBinding.instance.platformDispatcher.implicitView;
  if (view == null) return;

  // A compositor accepts the resize before Flutter receives the new metrics.
  // Keep the launcher usable if a compositor overrides the requested size.
  for (var frame = 0; frame < 30; frame++) {
    final size = view.physicalSize / view.devicePixelRatio;
    if ((size.width - launcherSize.width).abs() <= 1 &&
        (size.height - launcherSize.height).abs() <= 1) {
      await WidgetsBinding.instance.endOfFrame;
      return;
    }
    await Future<void>.delayed(const Duration(milliseconds: 16));
  }
}

/// Fades the pixels drawn by Flutter on Wayland, where the native opacity
/// request does not hide the window while the compositor places it.
class LauncherStartup extends StatelessWidget {
  const LauncherStartup({
    super.key,
    required this.ready,
    required this.reduceMotion,
    required this.child,
  });

  final Future<void> ready;
  final bool reduceMotion;
  final Widget child;

  @override
  Widget build(BuildContext context) => FutureBuilder<void>(
    future: ready,
    builder: (context, snapshot) {
      return ValueListenableBuilder(
        valueListenable: _launcherClosing,
        child: child,
        builder: (context, closing, child) {
          final visible =
              snapshot.connectionState == ConnectionState.done && !closing;
          return IgnorePointer(
            ignoring: !visible,
            child: AnimatedOpacity(
              opacity: visible ? 1 : 0,
              duration: reduceMotion ? Duration.zero : _launcherFadeDuration,
              curve: KageMotion.enter,
              onEnd: () {
                final fadeOut = _launcherFadeOut;
                if (closing && fadeOut != null && !fadeOut.isCompleted) {
                  fadeOut.complete();
                }
              },
              child: child,
            ),
          );
        },
      );
    },
  );
}

Future<void> _setLauncherWindowControls(bool launcher) async {
  await windowManager.setResizable(!launcher);
  await windowManager.setMinimizable(!launcher);
  if (Host.windows) await windowManager.setMaximizable(!launcher);
  if (Host.macOS) await windowManager.setMovable(!launcher);
  await windowManager.setTitleBarStyle(
    TitleBarStyle.hidden,
    windowButtonVisibility: !launcher,
  );
  await windowManager.setAlwaysOnTop(launcher);
  await windowManager.setSkipTaskbar(launcher);
}

/// Restores normal window controls for the app and player.
Future<void> resizeDesktopWindow({
  required bool launcher,
  bool player = false,
  bool place = true,
}) async {
  if (!isDesktop) return;
  await _stopLauncherAnchor();
  _launcherPlaced = false;
  final size = launcher
      ? launcherSize
      : (player ? launcherPlayerSize : fullAppSize);
  if (!launcher) await _setLauncherWindowControls(false);
  await windowManager.setTitle(launcher ? launcherTitle : 'Otakase');
  windowMinimumSize = launcher || player
      ? launcherMinimumSize
      : fullAppMinimumSize;
  await windowManager.setMinimumSize(windowMinimumSize);
  await windowManager.setSize(size);
  await windowManager.center();
  if (place) {
    await placeOnTiler(size: launcher || player ? size : null, raise: launcher);
  }
  if (launcher) await _setLauncherWindowControls(true);
  _launcherPlaced = launcher;
}

/// One row of a launcher menu.
class LauncherItem {
  const LauncherItem(
    this.label, {
    required this.icon,
    required this.onSelect,
    this.detail = '',
    this.keepWhenFiltering = false,
  });
  final String label, detail;
  final IconData icon;
  final FutureOr<void> Function() onSelect;

  /// Stays visible whatever is typed (for example "Search for ...").
  final bool keepWhenFiltering;
}

/// A menu: a title, its rows and an optional row built from the typed text.
class LauncherMenu {
  LauncherMenu(
    this.title,
    this.items, {
    this.detail = '',
    this.typed,
    this.loading = false,
  });
  final String title, detail;
  final List<LauncherItem> items;
  final LauncherItem? Function(String query)? typed;
  bool loading;
}

/// The keyboard-first menu: type to filter, arrows to move, Enter to pick,
/// Esc to go back.
class LauncherPage extends StatefulWidget {
  const LauncherPage({super.key, required this.services, this.onOpenApp});
  final AppServices services;

  /// Leaves the launcher for the full window.
  final VoidCallback? onOpenApp;
  @override
  State<LauncherPage> createState() => LauncherPageState();
}

class LauncherPageState extends State<LauncherPage> with WindowListener {
  final query = TextEditingController();
  final input = FocusNode(debugLabel: 'Launcher input');
  final scroll = ScrollController();
  final menus = <LauncherMenu>[];
  final _menuHistory = <({String filter, int selected, double offset})>[];
  int selected = 0;
  String? message;
  List<ListEntry> watching = [];

  AppServices get services => widget.services;
  bool get adult => services.store.adultAllowed;
  ContentMode get content => contentModeOf(services.store);

  /// The profile shows anime (Content: anime or both).
  bool get showsAnime => content != ContentMode.movies;

  /// The profile shows films and series (Content: movies or both).
  bool get showsTitles => content != ContentMode.anime;

  /// Saves playback and closes the window. The full app's shell replaces
  /// this hook once the launcher turns into the full app.
  Future<void> quit({bool fromPlayer = false}) async {
    if (_quitting || playing && !fromPlayer) return;
    _quitting = true;
    if (isDesktop) {
      await dismissLauncherWindow(
        reduceMotion: WidgetsBinding
            .instance
            .platformDispatcher
            .accessibilityFeatures
            .disableAnimations,
        fadeContent: launcherFadesContent,
      );
    }
    await services.close().timeout(
      const Duration(seconds: 5),
      onTimeout: () {},
    );
    await closeDesktopWindow();
  }

  bool _quitting = false;

  /// The close button or the window manager asked to close: quit even while
  /// a player runs, which saves and stops it first.
  Future<void> closeRequested() => quit(fromPlayer: true);

  /// True while a player runs from the launcher.
  bool playing = false;

  /// Like rofi, the launcher goes away when another window takes focus,
  /// but not while it plays or right after the compositor moved it.
  @override
  void onWindowBlur() {
    if (playing || !_launcherPlaced || !desktopLauncher.value || !mounted) {
      return;
    }
    if (ModalRoute.of(context)?.isCurrent == false) return;
    unawaited(quit());
  }

  @override
  void onWindowFocus() {
    if (!mounted ||
        playing ||
        _quitting ||
        ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    input.requestFocus();
  }

  KeyEventResult _escape(KeyEvent event) {
    if (event.logicalKey != LogicalKeyboardKey.escape ||
        playing ||
        !mounted ||
        ModalRoute.of(context)?.isCurrent != true) {
      return KeyEventResult.ignored;
    }
    if (!_quitting && event is KeyDownEvent) {
      if (!back()) unawaited(quit());
    }
    return KeyEventResult.handled;
  }

  @override
  void initState() {
    super.initState();
    if (isDesktop) windowManager.addListener(this);
    FocusManager.instance.addEarlyKeyEventHandler(_escape);
    desktopCloseHook = closeRequested;
    menus.add(mainMenu());
    query.addListener(() => setState(() => selected = 0));
    unawaited(loadLists());
  }

  @override
  void dispose() {
    if (isDesktop) windowManager.removeListener(this);
    FocusManager.instance.removeEarlyKeyEventHandler(_escape);
    if (desktopCloseHook == closeRequested) desktopCloseHook = null;
    query.dispose();
    input.dispose();
    scroll.dispose();
    super.dispose();
  }

  Future<void> loadLists() async {
    if (showsTitles) unawaited(loadTitles());
    if (!showsAnime || !services.auth.hasAccounts) return;
    menus.first.loading = true;
    try {
      final page = await services.tracking.combinedList(adult: adult);
      watching = page.entries.where((e) => e.status == 'CURRENT').toList();
    } catch (e) {
      message = tr('Lists could not load: {reason}', {
        'reason': errorMessage(e),
      });
    }
    if (!mounted) return;
    setState(() {
      menus[0] = mainMenu();
    });
  }

  /// Trakt's watchlist and progress, when signed in.
  Future<void> loadTitles() async {
    try {
      await services.movies.sync();
    } catch (caught) {
      logCaught('launcher', caught);
      /* The saved lists still show. */
    }
    if (!mounted || menus.isEmpty) return;
    setState(() => menus[0] = mainMenu());
  }

  LauncherMenu mainMenu() {
    // The opening menu is Home: 18+ titles stay off it even when watched.
    final resumable = services.store.continuing
        .where((h) => !h.anime.isAdult)
        .toList();
    final shown = watching.where((e) => !e.anime.isAdult).toList();
    final last = showsAnime ? resumable.firstOrNull : null;
    final listed = {for (final e in shown) e.anime.key};
    final movies = services.movies;
    final continuing = showsTitles ? movies.continuing : <MovieEntry>[];
    final continued = {for (final e in continuing) e.title.key};
    // The newest thing watched comes first, anime or not.
    final titleFirst =
        continuing.isNotEmpty &&
        (last == null || continuing.first.updated >= last.updated);
    return LauncherMenu(
      'Otakase',
      [
        if (titleFirst) continueTitle(continuing.first, detail: 'Enter'),
        if (last != null)
          LauncherItem(
            tr('Continue: {title} · Ep {episode}', {
              'title': last.anime.title,
              'episode': last.episode,
            }),
            icon: LucideIcons.rotateCcw,
            detail: 'Enter',
            onSelect: () => play(last.anime, last.episode),
          ),
        for (final e in continuing.skip(titleFirst ? 1 : 0)) continueTitle(e),
        for (final e in shown)
          LauncherItem(
            e.anime.title,
            icon: LucideIcons.tv,
            detail: e.anime.episodes > 0
                ? '${e.progress}/${e.anime.episodes}'
                : '${e.progress}',
            onSelect: () => openShow(e.anime, e.progress),
          ),
        if (showsAnime)
          for (final h in resumable.skip(1))
            if (!listed.contains(h.anime.key))
              LauncherItem(
                h.anime.title,
                icon: LucideIcons.history,
                detail: tr('Ep {episode}', {'episode': h.episode}),
                onSelect: () => openShow(h.anime, math.max(0, h.episode - 1)),
              ),
        for (final t in movies.watchlist)
          if (showsTitles && !continued.contains(t.key))
            LauncherItem(
              t.title,
              icon: t.isShow ? LucideIcons.tv : LucideIcons.clapperboard,
              detail: tr('Watchlist'),
              onSelect: () => openTitle(t),
            ),
        LauncherItem(
          switch (content) {
            ContentMode.anime => tr('Search anime'),
            ContentMode.movies => tr('Search movies & shows'),
            ContentMode.both => tr('Search anime, movies & shows'),
          },
          icon: LucideIcons.search,
          detail: tr('type a title'),
          onSelect: () {
            input.requestFocus();
            setState(() => message = tr('Type a title, then Enter.'));
          },
        ),
        if (showsTitles)
          LauncherItem(
            tr('Trending movies & shows'),
            icon: LucideIcons.flame,
            onSelect: trending,
          ),
        LauncherItem(
          tr('Open full app'),
          icon: LucideIcons.appWindow,
          detail: 'Ctrl+W',
          onSelect: openFullApp,
        ),
        LauncherItem(tr('Quit'), icon: LucideIcons.x, onSelect: quit),
      ],
      typed: (q) => LauncherItem(
        tr('Search for “{query}”', {'query': q}),
        icon: LucideIcons.search,
        keepWhenFiltering: true,
        onSelect: () => search(q),
      ),
    );
  }

  void push(LauncherMenu menu) {
    setState(() {
      _menuHistory.add((
        filter: query.text,
        selected: selected,
        offset: scroll.hasClients ? scroll.offset : 0,
      ));
      menus.add(menu);
      selected = 0;
      message = null;
      query.clear();
    });
    _restoreScroll(0);
    input.requestFocus();
  }

  void _restoreScroll(double offset) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !scroll.hasClients) return;
      scroll.jumpTo(offset.clamp(0, scroll.position.maxScrollExtent));
    });
  }

  bool back() {
    if (query.text.isNotEmpty) {
      query.clear();
      return true;
    }
    if (menus.length > 1) {
      final previous = _menuHistory.removeLast();
      setState(() {
        final left = menus.removeLast();
        // The main menu shows what changed meanwhile (watchlist, progress).
        if (menus.length == 1) menus[0] = mainMenu();
        // The words a search was made from are done with: back from its
        // results goes to the plain list, so the next Esc closes.
        final searched =
            left.title == tr('Search') && left.detail == previous.filter;
        query.text = searched ? '' : previous.filter;
        query.selection = TextSelection.collapsed(offset: query.text.length);
        selected = searched ? 0 : previous.selected;
        message = null;
      });
      _restoreScroll(previous.offset);
      input.requestFocus();
      return true;
    }
    return false;
  }

  Future<void> search(String q) async {
    final menu = LauncherMenu(tr('Search'), [], detail: q, loading: true);
    push(menu);
    final failures = <String>[];
    // Anime and Trakt are asked together; each shows what it found.
    final found = await Future.wait([
      if (showsAnime)
        services.catalog
            .search(q, adult: adult)
            .then<List<LauncherItem>>(
              (page) => [
                for (final a in page.items)
                  LauncherItem(
                    a.title,
                    icon: LucideIcons.tv,
                    detail: [
                      if (showsTitles) tr('Anime'),
                      if (a.year > 0) '${a.year}',
                      if (a.episodes > 0)
                        tr('{episodes} eps', {'episodes': a.episodes}),
                    ].join(' · '),
                    onSelect: () => openShow(a, 0),
                  ),
              ],
            )
            .catchError((Object e) {
              failures.add(
                tr('Anime search failed: {reason}', {
                  'reason': errorMessage(e),
                }),
              );
              return <LauncherItem>[];
            }),
      if (showsTitles)
        services.trakt
            .search(q)
            .then<List<LauncherItem>>(
              (titles) => [for (final t in titles) titleRow(t)],
            )
            .catchError((Object e) {
              failures.add(
                tr('Movie search failed: {reason}', {
                  'reason': errorMessage(e),
                }),
              );
              return <LauncherItem>[];
            }),
    ]);
    menu.items.addAll(found.expand((rows) => rows));
    menu.loading = false;
    if (!mounted || menus.last != menu) return;
    setState(() {
      if (failures.isNotEmpty) {
        message = failures.join('\n');
      } else if (menu.items.isEmpty) {
        message = showsTitles
            ? tr('Nothing matches.')
            : tr('No matching anime.');
      }
    });
  }

  LauncherItem titleRow(MediaTitle t) => LauncherItem(
    t.title,
    icon: t.isShow ? LucideIcons.tv : LucideIcons.clapperboard,
    detail: [
      t.isShow ? tr('Series') : tr('Movie'),
      if (t.year > 0) '${t.year}',
    ].join(' · '),
    onSelect: () => openTitle(t),
  );

  /// What is trending and popular on Trakt, films and series mixed.
  Future<void> trending() async {
    final menu = LauncherMenu(tr('Trending movies & shows'), [], loading: true);
    push(menu);
    try {
      final rows = await shelvesOf(services).load();
      final seen = <String>{};
      for (final list in rows.values) {
        for (final t in list) {
          if (seen.add(t.key)) menu.items.add(titleRow(t));
        }
      }
    } catch (caught) {
      logCaught('launcher', caught);
      if (menus.last == menu) message = tr('Trakt could not be reached.');
    }
    if (mounted) setState(() => menu.loading = false);
  }

  /// A Continue row for a film or series in progress.
  LauncherItem continueTitle(MovieEntry e, {String? detail}) => LauncherItem(
    e.title.isShow
        ? tr('Continue: {title} · {code}', {
            'title': e.title.title,
            'code': e.code,
          })
        : tr('Continue: {title}', {'title': e.title.title}),
    icon: LucideIcons.rotateCcw,
    detail: detail ?? (e.title.isShow ? tr('Series') : tr('Movie')),
    onSelect: () async {
      if (!e.title.isShow) return playTitle(e.title);
      final list = await episodesOf(e.title);
      // The episode stopped in, or the one after a finished one.
      final at = titleUpNext(services.movies, e.title, list);
      await playTitle(
        e.title,
        episode: at ?? TitleEpisode(season: e.season, number: e.episode),
        episodes: list,
      );
    },
  );

  Future<List<TitleEpisode>> episodesOf(MediaTitle t) async {
    try {
      return await services.trakt.episodes(t);
    } catch (caught) {
      logCaught('launcher', caught);
      if (mounted) {
        setState(() => message = tr('Episodes could not be loaded.'));
      }
      return [];
    }
  }

  /// A film's or series' menu: play or carry on, pick an episode, keep it on
  /// the watchlist.
  Future<void> openTitle(MediaTitle t) async {
    final movies = services.movies;
    final menu = LauncherMenu(
      t.title,
      [],
      detail: [
        t.isShow ? tr('Series') : tr('Movie'),
        if (t.year > 0) '${t.year}',
      ].join(' · '),
      loading: t.isShow,
    );
    LauncherItem watchlistRow() {
      final on = movies.onWatchlist(t);
      return LauncherItem(
        on ? tr('Remove from watchlist') : tr('Add to watchlist'),
        icon: on ? LucideIcons.bookmarkMinus : LucideIcons.bookmarkPlus,
        onSelect: () async {
          await movies.setWatchlist(t, !on);
          if (!mounted) return;
          setState(() {
            final i = menu.items.indexWhere(
              (r) => r.label.endsWith('watchlist'),
            );
            if (i >= 0) menu.items[i] = watchlistRow();
            message = on
                ? tr('Removed from the watchlist.')
                : tr('On the watchlist.');
          });
        },
      );
    }

    final open = LauncherItem(
      tr('Open in full app'),
      icon: LucideIcons.externalLink,
      onSelect: openFullApp,
    );
    if (!t.isShow) {
      final e = movies.entry(t);
      menu.items.addAll([
        LauncherItem(
          e != null && e.started ? tr('Resume') : tr('Play'),
          icon: LucideIcons.play,
          onSelect: () => playTitle(t),
        ),
        watchlistRow(),
        open,
      ]);
      push(menu);
      return;
    }
    push(menu);
    final list = await episodesOf(t);
    final next = nextTitleEpisode(movies, t, list);
    menu.items.addAll([
      if (next != null)
        LauncherItem(
          tr('Play next: {label}', {'label': next.label}),
          icon: LucideIcons.play,
          onSelect: () => playTitle(t, episode: next, episodes: list),
        ),
      if (list.isNotEmpty)
        LauncherItem(
          tr('Choose episode…'),
          icon: LucideIcons.list,
          detail: tr('{list} episodes', {'list': list.length}),
          onSelect: () => chooseTitleEpisode(t, list, next),
        ),
      watchlistRow(),
      open,
    ]);
    if (mounted) setState(() => menu.loading = false);
  }

  void chooseTitleEpisode(
    MediaTitle t,
    List<TitleEpisode> list,
    TitleEpisode? next,
  ) {
    final movies = services.movies;
    push(
      LauncherMenu(t.title, [
        for (final x in list)
          LauncherItem(
            x.label,
            icon: movies.watched(t, season: x.season, episode: x.number)
                ? LucideIcons.check
                : LucideIcons.play,
            detail: identical(x, next) ? 'next' : '',
            onSelect: () => playTitle(t, episode: x, episodes: list),
          ),
      ], detail: tr('Choose episode')),
    );
    final at = next == null ? -1 : list.indexOf(next);
    if (at > 0) move(at, list.length);
  }

  Future<void> playTitle(
    MediaTitle t, {
    TitleEpisode? episode,
    List<TitleEpisode> episodes = const [],
  }) => runPlayer(
    LauncherPlayback.title(services.profileId, t, episode, episodes),
  );

  void openShow(Anime anime, int progress) {
    final saved = services.store.continuing
        .where((c) => c.anime.key == anime.key)
        .firstOrNull;
    // A search result knows nothing about progress; the history does.
    if (saved != null) progress = math.max(progress, saved.episode - 1);
    final next = progress + 1;
    final total = anime.episodes;
    final finished = total > 0 && progress >= total;
    push(
      LauncherMenu(
        anime.title,
        [
          if (!finished)
            LauncherItem(
              saved != null && saved.episode == next
                  ? tr('Play next: resume episode {next}', {'next': next})
                  : tr('Play next: episode {next}', {'next': next}),
              icon: LucideIcons.play,
              onSelect: () => play(anime, next),
            ),
          LauncherItem(
            tr('Choose episode…'),
            icon: LucideIcons.list,
            detail: total > 0 ? tr('{total} episodes', {'total': total}) : '',
            onSelect: () => chooseEpisode(anime, progress),
          ),
          if (progress > 0)
            LauncherItem(
              tr('Replay episode {progress}', {'progress': progress}),
              icon: LucideIcons.rotateCcw,
              onSelect: () => play(anime, progress),
            ),
          LauncherItem(
            tr('Open in full app'),
            icon: LucideIcons.externalLink,
            onSelect: openFullApp,
          ),
        ],
        detail: total > 0
            ? tr('Ep {progress}/{total}', {
                'progress': progress,
                'total': total,
              })
            : tr('Ep {progress}', {'progress': progress}),
      ),
    );
  }

  void chooseEpisode(Anime anime, int progress) {
    final total = anime.episodes > 0
        ? anime.episodes
        : math.max(progress + 1, 1);
    push(
      LauncherMenu(
        anime.title,
        [
          for (var i = 1; i <= total; i++)
            LauncherItem(
              tr('Episode {number}', {'number': i}),
              icon: i <= progress ? LucideIcons.check : LucideIcons.play,
              detail: i == progress + 1 ? 'next' : '',
              onSelect: () => play(anime, i),
            ),
        ],
        detail: tr('Choose episode'),
        typed: (q) {
          final n = int.tryParse(q);
          return n != null && n > 0
              ? LauncherItem(
                  tr('Episode {n}', {'n': n}),
                  icon: LucideIcons.play,
                  keepWhenFiltering: true,
                  onSelect: () => play(anime, n),
                )
              : null;
        },
      ),
    );
    // Start on the next episode.
    move(progress, total);
  }

  Future<void> play(Anime anime, int episode) =>
      runPlayer(LauncherPlayback.anime(services.profileId, anime, episode));

  Future<void> openFullApp() async {
    if (!_launcherLayerSurface) {
      widget.onOpenApp?.call();
      return;
    }
    if (playing || _quitting) return;
    playing = true;
    if (await _handOff(LauncherPlayback.fullApp(services.profileId))) return;
    playing = false;
    if (mounted) {
      setState(() => message = tr('Otakase could not open a window.'));
    }
  }

  Future<bool> _handOff(LauncherPlayback request) async {
    final File handoff;
    try {
      handoff = await request.start();
    } on ProcessException {
      return false;
    } on FileSystemException {
      return false;
    }
    await dismissLauncherWindow(
      reduceMotion: _reduceMotion,
      fadeContent: launcherFadesContent,
    );
    try {
      await services.close().timeout(
        const Duration(seconds: 5),
        onTimeout: () {},
      );
    } finally {
      try {
        await request.handOff(handoff);
      } finally {
        await closeDesktopWindow();
      }
    }
    return true;
  }

  bool get _reduceMotion => WidgetsBinding
      .instance
      .platformDispatcher
      .accessibilityFeatures
      .disableAnimations;

  /// The player window opens the profile again, which would ask twice.
  bool get _asksForCode =>
      services.profiles?.asks(services.profiles!.active) ?? false;

  Future<void> runPlayer(LauncherPlayback request) async {
    if (playing || _quitting) return;
    playing = true;
    if (isDesktop &&
        (_launcherLayerSurface || !_asksForCode) &&
        await _handOff(request)) {
      return;
    }
    if (_launcherLayerSurface) {
      playing = false;
      if (mounted) {
        setState(() => message = tr('The player window could not open.'));
      }
      return;
    }

    // A locked profile's unlocked session must stay in this process.
    if (isDesktop) {
      await dismissLauncherWindow(
        reduceMotion: _reduceMotion,
        fadeContent: launcherFadesContent,
      );
      await resizeDesktopWindow(launcher: false, player: true, place: false);
    }
    if (!mounted) return;
    if (isDesktop) setState(() {});
    final playback = Navigator.push(
      context,
      OtakaseRoute<void>(
        builder: (_) =>
            DesktopFrame(child: TVViewport(child: request.player(services))),
      ),
    );
    if (isDesktop) {
      await WidgetsBinding.instance.endOfFrame;
      if (!launcherFadesContent) await _setLauncherOpacity(1);
      _launcherClosing.value = false;
      await showDesktopWindow();
    }
    await playback;
    if (isDesktop) {
      await quit(fromPlayer: true);
      return;
    }
    playing = false;
    if (!mounted) return;
    setState(() {
      _menuHistory.clear();
      menus
        ..clear()
        ..add(mainMenu());
      selected = 0;
    });
    input.requestFocus();
    unawaited(loadLists());
  }

  List<LauncherItem> visible() {
    final menu = menus.last;
    final q = query.text.trim();
    if (q.isEmpty) return menu.items;
    final lower = q.toLowerCase();
    final words = lower.split(RegExp(r'\s+'));
    final ranked = <({LauncherItem item, int score, int index})>[];
    for (final (index, item) in menu.items.indexed) {
      final label = item.label.toLowerCase();
      final tokens = label.split(RegExp(r'[\s:·()/–—-]+'));
      final score = label == lower
          ? 0
          : label.startsWith(lower)
          ? 1
          : words.every((word) => tokens.any((token) => token.startsWith(word)))
          ? 2
          : label.contains(lower)
          ? 3
          : item.keepWhenFiltering
          ? 4
          : -1;
      if (score >= 0) ranked.add((item: item, score: score, index: index));
    }
    ranked.sort((a, b) {
      final byScore = a.score.compareTo(b.score);
      return byScore == 0 ? a.index.compareTo(b.index) : byScore;
    });
    final rows = [for (final entry in ranked) entry.item];
    final extra = menu.typed?.call(q);
    if (extra == null) return rows;
    final clearMatch = ranked.isNotEmpty && ranked.first.score <= 2;
    return clearMatch ? [...rows, extra] : [extra, ...rows];
  }

  void move(int by, int count) {
    if (count == 0) return;
    setState(() => selected = (selected + by).clamp(0, count - 1));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!scroll.hasClients) return;
      const row = 44.0;
      final top = selected * row;
      final view = scroll.position.viewportDimension;
      if (top < scroll.offset) {
        scroll.jumpTo(top);
      } else if (top + row > scroll.offset + view) {
        scroll.jumpTo(top + row - view);
      }
    });
  }

  KeyEventResult key(FocusNode node, KeyEvent event) {
    if (_quitting) return KeyEventResult.handled;
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final rows = visible();
    final k = event.logicalKey;
    final control = HardwareKeyboard.instance.isControlPressed;
    if (k == LogicalKeyboardKey.arrowDown ||
        control && k == LogicalKeyboardKey.keyJ) {
      move(1, rows.length);
    } else if (k == LogicalKeyboardKey.arrowUp ||
        control && k == LogicalKeyboardKey.keyK) {
      move(-1, rows.length);
    } else if (k == LogicalKeyboardKey.pageDown) {
      move(8, rows.length);
    } else if (k == LogicalKeyboardKey.pageUp) {
      move(-8, rows.length);
    } else if (k == LogicalKeyboardKey.enter ||
        k == LogicalKeyboardKey.numpadEnter) {
      if (event is KeyDownEvent && selected < rows.length) {
        unawaited(Future.sync(rows[selected].onSelect));
      }
    } else if (k == LogicalKeyboardKey.keyW &&
        HardwareKeyboard.instance.isControlPressed) {
      unawaited(openFullApp());
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    if (isDesktop && playing) return const ColoredBox(color: bg);
    final menu = menus.last;
    final rows = visible();
    if (selected >= rows.length) selected = math.max(0, rows.length - 1);
    // The launcher window is not scaled like the app canvas, so it reads
    // the native desktop sizes.
    return AppLayout(
      isTV: true,
      minText: KageType.launcher,
      child: Scaffold(
        backgroundColor: bg,
        body: Container(
          decoration: BoxDecoration(
            border: Border.all(color: line),
            color: bg,
          ),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
                child: Row(
                  children: [
                    if (menus.length > 1)
                      IconButton(
                        tooltip: tr('Back'),
                        icon: const Icon(LucideIcons.chevronLeft, size: 18),
                        onPressed: back,
                      )
                    else
                      const OtakaseSeal(size: 22),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        menu.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: uiStyle(
                          context,
                          size: 15,
                          weight: FontWeight.w600,
                          color: fgBright,
                        ),
                      ),
                    ),
                    if (menu.detail.isNotEmpty)
                      Text(
                        menu.detail,
                        style: mono.copyWith(fontSize: 12, color: muted),
                      ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Focus(
                  canRequestFocus: false,
                  onKeyEvent: key,
                  child: FieldName(
                    tr('Search or pick'),
                    controller: query,
                    child: TextField(
                      key: const Key('launcher-input'),
                      controller: query,
                      focusNode: input,
                      autofocus: true,
                      style: uiStyle(context, size: 15),
                      decoration: InputDecoration(
                        hintText: tr('Search or pick…'),
                        prefixIcon: const Icon(LucideIcons.search, size: 18),
                      ),
                    ),
                  ),
                ),
              ),
              if (menu.loading)
                LinearProgressIndicator(minHeight: 2, color: context.accent),
              Expanded(
                child: ListView.builder(
                  key: const Key('launcher-list'),
                  controller: scroll,
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  itemCount: rows.length,
                  itemExtent: 44,
                  itemBuilder: (context, i) => _LauncherRow(
                    item: rows[i],
                    selected: i == selected,
                    onHover: () {
                      if (selected != i) setState(() => selected = i);
                    },
                    onTap: () {
                      if (_quitting) return;
                      setState(() => selected = i);
                      unawaited(Future.sync(rows[i].onSelect));
                      input.requestFocus();
                    },
                  ),
                ),
              ),
              if (message != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 0, 18, 8),
                  child: Text(
                    message!,
                    style: uiStyle(context, size: 13, color: warn),
                  ),
                ),
              Container(
                decoration: const BoxDecoration(
                  border: Border(top: BorderSide(color: line)),
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 8,
                ),
                child: Row(
                  children: [
                    for (final hint in [
                      tr('↑↓ move'),
                      tr('Enter pick'),
                      tr('Esc back'),
                    ]) ...[
                      Text(hint, style: mono.copyWith(fontSize: 11)),
                      const SizedBox(width: 16),
                    ],
                    const Spacer(),
                    Text(
                      tr('Ctrl+W full app'),
                      style: mono.copyWith(fontSize: 11),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LauncherRow extends StatelessWidget {
  const _LauncherRow({
    required this.item,
    required this.selected,
    required this.onHover,
    required this.onTap,
  });
  final LauncherItem item;
  final bool selected;
  final VoidCallback onHover, onTap;
  @override
  Widget build(BuildContext context) => MouseRegion(
    cursor: SystemMouseCursors.click,
    // Select when the pointer enters a row, not on every move, so a resting
    // mouse never fights the arrow keys.
    onEnter: (_) {
      if (!DesktopInput.keyboard) onHover();
    },
    child: Semantics(
      button: true,
      selected: selected,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 18),
          decoration: BoxDecoration(
            color: selected ? selectedPanel : Colors.transparent,
            border: Border(
              left: BorderSide(
                color: selected ? context.accent : Colors.transparent,
                width: 3,
              ),
            ),
          ),
          child: Row(
            children: [
              Icon(item.icon, size: 18, color: selected ? fgBright : muted),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  item.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: uiStyle(
                    context,
                    size: 15,
                    color: selected ? fgBright : fg,
                  ),
                ),
              ),
              if (item.detail.isNotEmpty)
                Text(item.detail, style: mono.copyWith(fontSize: 12)),
            ],
          ),
        ),
      ),
    ),
  );
}

/// The series episode to carry on with: the one stopped in, else the one
/// after the last watched, else the first not watched.
TitleEpisode? nextTitleEpisode(
  MovieService movies,
  MediaTitle title,
  List<TitleEpisode> episodes,
) {
  if (episodes.isEmpty) return null;
  final e = movies.entry(title);
  if (e != null && e.episode > 0) {
    final i = episodes.indexWhere(
      (x) => x.season == e.season && x.number == e.episode,
    );
    if (i >= 0) {
      if (!movies.watched(title, season: e.season, episode: e.episode)) {
        return episodes[i];
      }
      if (i + 1 < episodes.length) return episodes[i + 1];
    }
  }
  return episodes.firstWhere(
    (x) => !movies.watched(title, season: x.season, episode: x.number),
    orElse: () => episodes.first,
  );
}
