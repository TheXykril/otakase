// Every screen of the house on one page: what plays on them, and the way to
// each.
import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../cast/screens.dart';
import '../data/app_log.dart';
import '../data/models.dart';
import '../data/tv_install.dart';
import '../data/tv_remote.dart';
import '../desktop/desktop_core.dart';
import '../services.dart';
import 'add_tv_page.dart';
import 'components.dart';
import 'top_line.dart';
import 'gold.dart';
import 'other_screen.dart';
import 'play_controls.dart' show RoundButton;
import 'playing_page.dart' show namedEpisode;
import 'screen_menu.dart';
import 'screen_orientation.dart';
import 'tv_controls.dart';
import 'tv_install_page.dart';
import 'tv_page.dart';
import '../words/words.dart';

/// "Frieren, episode 7", of what a TV or a cast says that it plays.
String playingName(Json status) => switch (namedEpisode(status)) {
  > 0 && final episode => tr('{title}, episode {episode}', {
    'title': status['title'] ?? '',
    'episode': episode,
  }),
  _ => '${status['title'] ?? ''}',
};

/// Android phones and tablets have the pieces it needs. A TV has none of these
/// pages.
bool get canPutOnTV => !isDesktop && !kIsWeb;

/// The TVs, computers and cast devices something can play on. Pressing one
/// opens its page.
class ScreensPage extends StatefulWidget {
  const ScreensPage({
    super.key,
    required this.services,
    this.findTVs = discoverTVs,
    this.findBare,
    this.pick = false,
  });
  final AppServices services;
  final Future<List<TVDevice>> Function() findTVs;

  /// Finds the TVs that can take Otakase, for tests.
  final Future<List<HomeTV>> Function()? findBare;

  /// Lists only the TVs and computers with Otakase, and goes back with the
  /// chosen one.
  final bool pick;
  @override
  State<ScreensPage> createState() => _ScreensPageState();
}

class _ScreensPageState extends State<ScreensPage> {
  AppServices get services => widget.services;
  TVRemote get remote => services.tvRemote;

  /// Otakase on this network that this device does not control yet.
  List<TVDevice> strangers = const [];

  /// TVs on this network that can take Otakase, whether they have it or not.
  List<HomeTV> home = const [];

  /// What each TV said that it does, null for one that did not answer.
  final said = <String, Json?>{};
  bool looking = false;

  @override
  void initState() {
    super.initState();
    ScreenOrientation.lockUpright();
    unawaited(look());
  }

  @override
  void dispose() {
    ScreenOrientation.release();
    super.dispose();
  }

  Future<void> look() async {
    setState(() => looking = true);
    await remote.initialize();
    if (!mounted) return;
    final asked = askAll();
    await Future.wait([
      // Every cast device, and the TVs of the account.
      services.screens.search(),
      findTVs(services, widget.findTVs).then((found) {
        if (mounted) setState(() => strangers = found);
      }),
      if (canPutOnTV && !widget.pick) lookForBare(),
    ]);
    await asked;
    // One with a new address answers now.
    if (mounted) await askAll(again: true);
    if (mounted) setState(() => looking = false);
  }

  Future<void> lookForBare() async {
    try {
      final found = await (widget.findBare?.call() ?? tvsAtHome(services.core));
      if (mounted) setState(() => home = found);
    } catch (caught) {
      logCaught('screens_page', caught);
    }
  }

  /// The TVs that nobody has seen Otakase on.
  List<HomeTV> get bare {
    final have = {
      for (final tv in [
        ...remote.paired,
        ...strangers,
        ...services.screens.account,
      ])
        tv.host,
    };
    return [
      for (final tv in home)
        if (!tv.tooOld && !have.contains(tv.address)) tv,
    ];
  }

  Future<void> putOnTV([HomeTV? tv]) async {
    await Navigator.push(
      context,
      OtakaseRoute<void>(
        builder: (_) => TVInstallPage(services: services, tv: tv),
      ),
    );
    // It may answer as one with Otakase now.
    if (mounted) await look();
  }

  Future<void> askAll({bool again = false}) => Future.wait([
    for (final tv in remote.paired)
      if (!again || said[tv.id] == null) ask(tv),
  ]);

  Future<void> ask(TVDevice tv) async {
    Json? status;
    try {
      status = await remote.send(tv);
    } catch (_) {
      // Off, or not on this network.
    }
    if (!mounted) return;
    setState(() => said[tv.id] = status);
    if (status?['has_player'] == true && services.remoteLink.value == null) {
      await services.findPlayingTV();
    }
  }

  void open(PlayTarget target) {
    if (target is PlayOnTV) {
      if (widget.pick) return Navigator.pop(context, target.tv);
      services.controlTV(target.tv, findTVs: widget.findTVs);
    }
    unawaited(
      Navigator.push(
        context,
        OtakaseRoute<void>(
          builder: (_) => target is PlayOnTV
              ? TVPage(services: services)
              : NothingPlayingPage(services: services, target: target),
        ),
      ),
    );
  }

  Future<void> add([TVDevice? tv]) async {
    final added = await Navigator.push(
      context,
      OtakaseRoute<TVDevice>(
        builder: (_) =>
            AddTVPage(services: services, tv: tv, findTVs: widget.findTVs),
      ),
    );
    if (added == null || !mounted) return;
    setState(
      () => strangers = [
        for (final s in strangers)
          if (s.id != added.id) s,
      ],
    );
    open(PlayOnTV(added));
  }

  RemoteLink? linkTo(TVDevice tv) => switch (services.remoteLink.value) {
    final link? when link.tv.id == tv.id => link,
    _ => null,
  };

  /// The last that [tv] said.
  Json? told(TVDevice tv) => linkTo(tv)?.status ?? said[tv.id];

  /// What [tv] does right now, and whether it is something to see.
  (String, Color) state(TVDevice tv) {
    final current = linkTo(tv);
    if (current != null && !current.live) {
      final why = current.error ?? '';
      return (
        [remoteStateText(current), if (why.isNotEmpty) why].join(' '),
        warn,
      );
    }
    final status = told(tv);
    if (status?['has_player'] == true) {
      return (
        remoteVisible(services, status!) ? playingName(status) : tr('Playing'),
        sealGold,
      );
    }
    if (status != null) {
      final away = current == null ? '' : remoteStateText(current);
      return (away.isEmpty ? tr('Nothing playing') : away, muted);
    }
    if (services.screens.account.any((t) => t.id == tv.id)) {
      return (tr('On your Otakase account'), muted);
    }
    return (
      looking && !said.containsKey(tv.id)
          ? ''
          : tr('Off, or Otakase is closed'),
      muted,
    );
  }

  Widget row({
    required Key key,
    required PlayTarget target,
    IconData? icon,
    required String caption,
    Color? captionColor,
    bool stranger = false,
    required VoidCallback onPressed,
  }) {
    final chosen = !widget.pick && services.screens.chosen.key == target.key;
    return FrameOutdent(
      by: 3,
      child: FocusBox(
        key: key,
        isTV: isDesktop,
        radius: KageRadius.spine,
        frameGap: 1,
        selected: chosen,
        onPressed: onPressed,
        child: BookTile(
          height: 66,
          bandWidth: 60,
          band: Icon(
            icon ?? target.icon,
            size: 24,
            color: stranger ? muted : fg,
          ),
          edge: chosen ? sealGold : lineStrong,
          title: target.name,
          caption: caption,
          captionColor: captionColor,
          trailing: chosen
              ? Icon(LucideIcons.check, size: 22, color: sealGold)
              : stranger
              ? Icon(LucideIcons.plus, size: 20, color: muted)
              : null,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      remote,
      services.screens,
      services.remoteLink,
      services.casting,
    ]),
    builder: (context, _) {
      final playing = widget.pick
          ? const <OtherScreen>[]
          : OtherScreen.of(services, found: true);
      final shown = {for (final p in playing) p.target.key};
      final casts = [
        for (final browser in const [false, true])
          for (final device in services.screens.casts)
            if (device.isBrowser == browser) PlayOnCast(device),
      ];
      final tvs = [for (final tv in services.screens.tvs) PlayOnTV(tv)];
      return Scaffold(
        appBar: PageBar(
          isTV: isDesktop,
          leading: AppBackButton(autofocus: isDesktop),
        ),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: ListView(
              padding: pagePadding(context),
              children: [
                PageHeading(
                  widget.pick ? tr('Choose a TV') : tr('Your screens'),
                  '繋',
                ),
                const SizedBox(height: 16),
                for (final screen in playing) PlayingScreen(screen: screen),
                for (final target in tvs)
                  if (!shown.contains(target.key))
                    ListenableBuilder(
                      listenable:
                          linkTo(target.tv) ?? const AlwaysStoppedAnimation(0),
                      builder: (context, _) {
                        final (caption, color) = state(target.tv);
                        return row(
                          key: Key('screen-${target.key}'),
                          target: target,
                          icon: told(target.tv)?['computer'] == true
                              ? LucideIcons.monitor
                              : null,
                          caption: caption,
                          captionColor: color,
                          onPressed: () => open(target),
                        );
                      },
                    ),
                for (final tv in strangers)
                  if (!tvs.any((t) => t.tv.id == tv.id))
                    row(
                      key: Key('screen-new-${tv.id}'),
                      target: PlayOnTV(tv),
                      caption: tr('Has Otakase, press to add it'),
                      stranger: true,
                      onPressed: () => unawaited(add(tv)),
                    ),
                if (!widget.pick) ...[
                  for (final target in casts)
                    if (!shown.contains(target.key))
                      row(
                        key: Key('screen-${target.key}'),
                        target: target,
                        caption: target.kind,
                        onPressed: () => open(target),
                      ),
                  row(
                    key: const Key('screen-here'),
                    target: const PlayHere(),
                    caption: services.screens.chosen is PlayHere
                        ? tr('Titles play here')
                        : tr('Press to play titles here again'),
                    onPressed: () => services.screens.choose(const PlayHere()),
                  ),
                ],
                if (!widget.pick)
                  for (final tv in bare)
                    FrameOutdent(
                      by: 3,
                      child: FocusBox(
                        key: Key('screen-bare-${tv.address}'),
                        isTV: false,
                        radius: KageRadius.spine,
                        frameGap: 1,
                        onPressed: () => unawaited(putOnTV(tv)),
                        child: BookTile(
                          height: 66,
                          bandWidth: 60,
                          band: Icon(
                            LucideIcons.monitorDown,
                            size: 24,
                            color: muted,
                          ),
                          edge: lineStrong,
                          title: tv.label,
                          caption: tr('Press to put Otakase on it'),
                          trailing: Icon(
                            LucideIcons.plus,
                            size: 20,
                            color: muted,
                          ),
                        ),
                      ),
                    ),
                // Kept in place when the search ends, so that no row jumps.
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: SizedBox(
                    height: 2,
                    child: looking
                        ? WorkingLine(label: tr('Looking for screens'))
                        : null,
                  ),
                ),
                const SizedBox(height: 8),
                FrameOutdent(
                  child: AppButton(
                    key: const Key('screens-add'),
                    label: tr('Add a TV or computer'),
                    icon: LucideIcons.plus,
                    isTV: isDesktop,
                    onPressed: () => unawaited(add()),
                  ),
                ),
                if (canPutOnTV && !widget.pick) ...[
                  const SizedBox(height: 12),
                  FrameOutdent(
                    child: AppButton(
                      key: const Key('screens-put'),
                      label: tr('Put Otakase on a TV'),
                      icon: LucideIcons.monitorDown,
                      onPressed: () => unawaited(putOnTV()),
                    ),
                  ),
                ],
                if (services.relay.setupHint case final hint?)
                  Padding(
                    padding: const EdgeInsets.only(top: 16),
                    child: Text(
                      hint,
                      key: const Key('tv-away-hint'),
                      style: uiStyle(context, size: 15, color: muted),
                    ),
                  ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

/// The TVs and computers with Otakase on this network. What this device
/// already controls keeps the address it was found at.
Future<List<TVDevice>> findTVs(
  AppServices services,
  Future<List<TVDevice>> Function() ask,
) async {
  Future<void> lock(bool on) async {
    try {
      await const MethodChannel('otakase/device')
          .invokeMethod<void>('localDiscovery', on);
    } catch (caught) {
      // Ethernet needs no Wi-Fi lock.
      logCaught('screens_page', caught);
    }
  }

  await lock(true);
  try {
    final found = await ask();
    for (final tv in found) {
      services.tvRemote.found(tv);
    }
    return [
      for (final tv in found)
        if (!services.tvRemote.isPaired(tv.id)) tv,
    ];
  } catch (caught) {
    logCaught('screens_page', caught);
    return const [];
  } finally {
    await lock(false);
  }
}

/// What plays on another screen, bound in gold: its picture, its name, where
/// it plays and one button to pause it.
class PlayingScreen extends StatelessWidget {
  const PlayingScreen({super.key, required this.screen});
  final OtherScreen screen;

  Listenable get follows => switch (screen) {
    OnCast(:final cast) => Listenable.merge([cast, cast.positionValue]),
    OnTV(:final link) => link,
  };

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: follows,
    builder: (context, _) {
      final (status, title, state, steady) = switch (screen) {
        OnCast(:final cast) => (
          cast.toJson(),
          playingName(cast.toJson()),
          cast.problem.isNotEmpty
              ? cast.problem
              : cast.busy
              ? cast.status
              : '',
          cast.problem.isEmpty && !cast.busy,
        ),
        OnTV(:final link, :final name, :final visible) => (
          visible ? link.status : const <String, dynamic>{},
          link.starting != null || !visible ? name : playingName(link.status),
          link.starting != null ? tr('Starting') : remoteStateText(link),
          link.live && link.starting == null,
        ),
      };
      final length = number(status['duration']);
      final picture = [
        for (final key in ['banner', 'cover'])
          if ('${status[key] ?? ''}' case final url when url.isNotEmpty) url,
      ].firstOrNull;
      final playing = status['playing'] == true;
      return Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: FrameOutdent(
          child: Stack(
            alignment: Alignment.bottomRight,
            children: [
              FocusBox(
                key: Key('screen-${screen.target.key}'),
                isTV: isDesktop,
                radius: KageRadius.md,
                semanticLabel: tr('{title}, on {name}', {
                  'title': title,
                  'name': screen.target.name,
                }),
                onPressed: () => unawaited(
                  Navigator.push(
                    context,
                    OtakaseRoute<void>(
                      builder: (_) => screen is OnTV
                          ? TVPage(services: screen.services)
                          : pageOf(screen, isTV: isDesktop),
                    ),
                  ),
                ),
                child: Container(
                  clipBehavior: Clip.antiAlias,
                  foregroundDecoration: BoxDecoration(
                    border: Border.all(color: sealGold),
                    borderRadius: BorderRadius.circular(KageRadius.md),
                  ),
                  decoration: BoxDecoration(
                    color: panel,
                    borderRadius: BorderRadius.circular(KageRadius.md),
                  ),
                  child: AspectRatio(
                    aspectRatio: isDesktop ? 2.4 : 1.4,
                    child: LayoutBuilder(
                      builder: (context, box) => Stack(
                        fit: StackFit.expand,
                        children: [
                          if (picture != null)
                            CoverImage(
                              picture,
                              width: box.maxWidth,
                              height: box.maxHeight,
                              banner: true,
                            ),
                          DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                stops: [.35, .8],
                                colors: [Colors.transparent, bgDeep],
                              ),
                            ),
                          ),
                          Positioned(
                            left: 16,
                            right: 92,
                            bottom: 24,
                            child: words(context, title, state, steady),
                          ),
                          Align(
                            alignment: Alignment.bottomCenter,
                            child: GoldBar(
                              length > 0
                                  ? number(status['position']) / length
                                  : 0,
                              height: 5,
                              track: trackRest,
                              burning: playing,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(0, 0, 16, 24),
                child: RoundButton(
                  key: Key('screen-toggle-${screen.target.key}'),
                  icon: playing ? LucideIcons.pause : LucideIcons.play,
                  label: playing ? tr('Pause') : trAs('control', 'Play'),
                  size: 54,
                  fill: context.accent,
                  color: bgDeep,
                  isTV: isDesktop,
                  onPressed: steady ? () => unawaited(screen.toggle()) : null,
                ),
              ),
            ],
          ),
        ),
      );
    },
  );

  Widget words(BuildContext context, String title, String state, bool steady) =>
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: uiStyle(
              context,
              size: 18,
              weight: FontWeight.w700,
              color: fgBright,
              height: 1.25,
            ),
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              Icon(screen.target.icon, size: 18, color: sealGold),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  [screen.target.name, if (state.isNotEmpty) state].join(', '),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: uiStyle(
                    context,
                    color: steady ? sealGold : warn,
                    height: 1.3,
                  ),
                ),
              ),
            ],
          ),
        ],
      );
}
