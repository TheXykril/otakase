// The page of a screen of the house: what plays there with its controls, or
// what to start there.
import 'dart:async';

import 'package:flutter/material.dart';

import '../cast/screens.dart';
import '../data/app_log.dart';
import '../data/evening.dart';
import '../data/tv_remote.dart';
import '../desktop/desktop_core.dart';
import '../services.dart';
import 'components.dart';
import 'device_status.dart';
import 'evening_dishes.dart';
import 'gold.dart';
import 'other_screen.dart';
import 'play.dart';
import 'play_controls.dart';
import 'screen_controls.dart';
import 'screen_menu.dart';
import 'screen_orientation.dart';
import 'tv_controls.dart';
import '../words/words.dart';

/// The Otakase TV this device controls. The page follows it: from one show to
/// the next, and to what could be started while nothing plays. It goes when
/// the TV is let go.
class TVPage extends StatefulWidget {
  const TVPage({super.key, required this.services});
  final AppServices services;
  @override
  State<TVPage> createState() => _TVPageState();
}

class _TVPageState extends State<TVPage> {
  late final links = widget.services.remoteLink;

  @override
  void initState() {
    super.initState();
    // The remote is held like a phone, never turned sideways.
    ScreenOrientation.lockUpright();
    // Opened by the viewer: no longer one that was only found playing.
    widget.services.autoLink = null;
    links.addListener(left);
  }

  @override
  void dispose() {
    links.removeListener(left);
    ScreenOrientation.release();
    super.dispose();
  }

  void left() {
    if (links.value != null || !mounted) return;
    final route = ModalRoute.of(context);
    if (route != null && route.isActive) {
      Navigator.of(context).removeRoute(route);
    }
  }

  @override
  Widget build(BuildContext context) => WithOtherScreen(
    services: widget.services,
    plays: (screen) => screen is OnTV,
    builder: (context, screen) => switch ((screen, links.value)) {
      (final screen?, _) => pageOf(
        screen,
        isTV: isDesktop,
        key: ValueKey(screen.key ?? ''),
      ),
      (_, final link?) => NothingPlayingPage(
        services: widget.services,
        target: PlayOnTV(link.tv),
      ),
      _ => const Scaffold(),
    },
  );
}

/// A screen that plays nothing: what is being watched, to start it there with
/// one press.
class NothingPlayingPage extends StatefulWidget {
  const NothingPlayingPage({
    super.key,
    required this.services,
    required this.target,
    this.dishes = eveningDishes,
  });
  final AppServices services;
  final PlayTarget target;
  final Future<List<Dish>> Function(AppServices services, {bool ongoing})
  dishes;
  @override
  State<NothingPlayingPage> createState() => _NothingPlayingPageState();
}

class _NothingPlayingPageState extends State<NothingPlayingPage> {
  AppServices get services => widget.services;

  /// What is being watched, null until it was looked up.
  List<Dish>? dishes;

  /// The one that was pressed.
  Dish? pressed;

  @override
  void initState() {
    super.initState();
    unawaited(load());
  }

  Future<void> load() async {
    var found = const <Dish>[];
    try {
      found = await widget.dishes(services, ongoing: true);
    } catch (caught) {
      // Search still works.
      logCaught('tv_page', caught);
    }
    if (mounted) setState(() => dishes = found);
  }

  Future<void> start(Dish dish) async {
    if (pressed != null) return;
    setState(() => pressed = dish);
    services.screens.choose(widget.target);
    await startPlaying(
      context,
      services,
      dishPlay(services, dish, dish.servings.first),
      isTV: isDesktop,
      // The page of a TV turns into the controls by itself.
      onPage: widget.target is PlayOnTV,
      replace: true,
    );
    if (mounted) setState(() => pressed = null);
  }

  void search() {
    services.screens.choose(widget.target);
    Navigator.of(context).popUntil((route) => route.isFirst);
    services.selectRoot?.call(1);
  }

  RemoteLink? get link => switch (widget.target) {
    PlayOnTV(:final tv) => switch (services.remoteLink.value) {
      final link? when link.tv.id == tv.id => link,
      _ => null,
    },
    _ => null,
  };

  @override
  Widget build(BuildContext context) {
    final link = this.link;
    final all = dishes;
    final begun = [
      for (final d in all ?? const <Dish>[])
        if (d.servings.first.position > 0) d,
    ];
    final next = [
      for (final d in all ?? const <Dish>[])
        if (d.servings.first.position <= 0) d,
    ];
    Widget rows(String title, String kanji, List<Dish> dishes) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 28),
        SectionLabel(title, kanji: kanji),
        const SizedBox(height: 10),
        for (final dish in dishes.take(5))
          DishRow(
            dish: dish,
            waiting: dish == pressed,
            onPressed: () => unawaited(start(dish)),
          ),
      ],
    );
    return Scaffold(
      appBar: pageBar(
        isTV: isDesktop,
        leading: AppBackButton(autofocus: isDesktop),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: ListView(
            padding: pagePadding(context),
            children: [
              ListenableBuilder(
                listenable: link ?? const AlwaysStoppedAnimation(0),
                builder: (context, _) => head(context, link),
              ),
              if (all == null) ...[
                const SizedBox(height: 28),
                const SkeletonList(rows: 3, height: 90),
              ],
              if (begun.isNotEmpty) rows(tr('Continue watching'), '続', begun),
              if (next.isNotEmpty) rows(tr('Next episodes'), '待', next),
              const SizedBox(height: 28),
              FrameOutdent(
                child: AppButton(
                  key: const Key('idle-search'),
                  label: all != null && all.isEmpty
                      ? tr('Search for something')
                      : tr('Search for something else'),
                  icon: LucideIcons.search,
                  isTV: isDesktop,
                  onPressed: search,
                ),
              ),
              if (link != null)
                ListenableBuilder(
                  listenable: link,
                  builder: (context, _) => foot(context, link),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget head(BuildContext context, RemoteLink? link) {
    final state = link == null ? '' : remoteStateText(link);
    final live = link?.live ?? true;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 8),
        Row(
          children: [
            Icon(widget.target.icon, size: 20, color: sealGold),
            const SizedBox(width: 9),
            Expanded(
              child: Text(
                link?.tv.name ?? widget.target.name,
                style: uiStyle(
                  context,
                  weight: FontWeight.w600,
                  color: sealGold,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Semantics(
          container: true,
          header: true,
          namesRoute: true,
          child: Text(
            live ? tr('Nothing playing') : state,
            key: const Key('remote-idle'),
            style: display,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          live
              ? [
                  if (state.isNotEmpty) '$state.',
                  tr('Press a title and it starts there.'),
                ].join(' ')
              : link?.error ?? tr('It has to be on, with Otakase open.'),
          style: uiStyle(context, color: live ? fg : warn),
        ),
      ],
    );
  }

  Widget foot(BuildContext context, RemoteLink link) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (link.status['volume'] case final num volume) ...[
        const SizedBox(height: 20),
        VolumeLine(
          level: volume,
          onChanged: (to) =>
              unawaited(steerTV(context, link, 'volume', args: {'volume': to})),
        ),
      ],
      const SizedBox(height: 24),
      ButtonLine([
        AppButton(
          key: const Key('remote-disconnect'),
          label: tr('Disconnect'),
          icon: LucideIcons.unplug,
          size: ButtonSize.sm,
          variant: ButtonVariant.text,
          isTV: isDesktop,
          onPressed: () => unawaited(services.leaveTV()),
        ),
        AppButton(
          key: const Key('remote-forget'),
          label: tr('Forget it'),
          icon: LucideIcons.trash2,
          size: ButtonSize.sm,
          variant: ButtonVariant.text,
          isTV: isDesktop,
          onPressed: () => unawaited(forgetTV(services, link.tv)),
        ),
      ]),
    ],
  );
}

/// A show or film to go on with: its still with how far it is, its name and
/// what is next of it.
class DishRow extends StatelessWidget {
  const DishRow({
    super.key,
    required this.dish,
    required this.onPressed,
    this.waiting = false,
  });
  final Dish dish;
  final VoidCallback onPressed;

  /// It was pressed and is being sent.
  final bool waiting;

  @override
  Widget build(BuildContext context) {
    final serving = dish.servings.first;
    final cover = dish.anime?.cover ?? dish.title!.poster;
    final picture = dish.picture(serving);
    final caption = [
      if (serving.season > 0)
        'S${serving.season} E${serving.episode}'
      else if (serving.episode > 0 && dish.anime?.episodes != 1)
        tr('Episode {number}', {'number': serving.episode}),
      if (serving.position > 0)
        tr('{minutes} min left', {
          'minutes': (serving.left / 60).ceil().clamp(1, 9999),
        }),
    ].join(', ');
    final still = ClipRRect(
      borderRadius: BorderRadius.circular(KageRadius.md),
      child: SizedBox(
        width: 136,
        height: 77,
        child: Stack(
          fit: StackFit.expand,
          children: [
            CoverImage(
              picture.isEmpty ? cover : picture,
              width: 136,
              height: 77,
            ),
            if (serving.position > 0)
              Align(
                alignment: Alignment.bottomCenter,
                child: GoldBar(serving.position / serving.length),
              ),
          ],
        ),
      ),
    );
    final words = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          dish.name,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: uiStyle(
            context,
            weight: FontWeight.w600,
            color: fgBright,
            height: 1.3,
          ),
        ),
        if (caption.isNotEmpty)
          Text(caption, style: uiStyle(context, size: 15, color: muted)),
      ],
    );
    // Large text has no room beside the picture on a phone.
    final under =
        MediaQuery.sizeOf(context).width /
            MediaQuery.textScalerOf(context).scale(1) <
        300;
    return FrameOutdent(
      child: FocusBox(
        key: ValueKey('dish-${dish.key}'),
        isTV: isDesktop,
        radius: KageRadius.md,
        onPressed: onPressed,
        child: Row(
          children: [
            Expanded(
              child: under
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 8,
                      children: [still, words],
                    )
                  : Row(
                      spacing: 14,
                      children: [
                        still,
                        Expanded(child: words),
                      ],
                    ),
            ),
            const SizedBox(width: 12),
            SizedBox.square(
              dimension: 24,
              child: waiting
                  ? WorkingLine(label: tr('Starting'))
                  : Icon(LucideIcons.play, size: 22, color: context.accentText),
            ),
            const SizedBox(width: 4),
          ],
        ),
      ),
    );
  }
}
