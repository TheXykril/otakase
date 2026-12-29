// Which look the phone's wallpaper has, painted small from the shows that are
// being watched.
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../data/wall_pictures.dart';
import '../data/wall_plan.dart';
import '../services.dart';
import '../words/words.dart';
import 'components.dart';
import 'cover_wallpaper.dart';
import 'tab_note.dart';
import 'top_line.dart';
import 'wallpaper_art.dart';

class WallpaperPage extends StatefulWidget {
  const WallpaperPage({super.key, required this.services, required this.isTV});
  final AppServices services;
  final bool isTV;
  @override
  State<WallpaperPage> createState() => _WallpaperPageState();
}

class _WallpaperPageState extends State<WallpaperPage> {
  final wallpaper = CoverWallpaper.instance;
  late WallLook lock, home;
  late bool daily;
  late final List<WallShow> shows, done;
  late final now = DateTime.now();
  Map<String, WallImages>? images;

  /// The picked look is in sight from the start.
  late final lockRow = _startAt(lock), homeRow = _startAt(home);
  bool working = false;

  String get profile => widget.services.profileId;
  bool get on => wallpaper.isOn(widget.services.store.preferences, profile);

  @override
  void initState() {
    super.initState();
    final watched = wallpaper.shows;
    shows = watched.shows;
    done = watched.done;
    final picked = wallpaper.picked(widget.services.store.preferences, profile);
    lock = picked.lock;
    home = picked.home;
    daily = picked.daily;
    unawaited(load());
  }

  static ScrollController _startAt(WallLook look) => ScrollController(
    initialScrollOffset: math.max(0, _order.indexOf(look) - 1) * _Look.step,
  );

  @override
  void dispose() {
    lockRow.dispose();
    homeRow.dispose();
    for (final one in images?.values ?? const <WallImages>[]) {
      one.dispose();
    }
    super.dispose();
  }

  Future<void> load() async {
    final needed = [...shows.take(4), ...done];
    final found = await Future.wait([
      for (final show in needed)
        wallpaper.art.load(show, wide: needed.length < 4),
    ]);
    final all = {for (final (i, show) in needed.indexed) show.key: found[i]};
    if (mounted) return setState(() => images = all);
    for (final one in found) {
      one.dispose();
    }
  }

  Future<void> put() async {
    setState(() => working = true);
    final up = await wallpaper.set(
      widget.services.store.preferences,
      profile,
      lock: lock,
      home: home,
      daily: daily,
    );
    if (!mounted) return;
    setState(() => working = false);
    ScaffoldMessenger.of(context).showSnackBar(
      TabNote(
        mark: up ? TabNote.usual : TabNote.failed,
        content: Text(
          up
              ? tr('Your wallpaper is up.')
              : tr(
                  'Could not set the wallpaper. Check your connection and try '
                  'again.',
                ),
        ),
      ),
    );
  }

  Future<void> stop() async {
    await wallpaper.stop();
    if (!mounted) return;
    setState(() {});
    ScaffoldMessenger.of(context).showSnackBar(
      TabNote(
        content: Text(tr('It stays as it is now until you pick another one.')),
        action: SnackBarAction(
          label: tr('Pick one'),
          onPressed: () => unawaited(wallpaper.openPhones()),
        ),
      ),
    );
  }

  static final _order = [...WallLook.values.skip(1), WallLook.none];

  static String nameOf(WallLook look) => switch (look) {
    WallLook.none => tr('Your own'),
    WallLook.poster => tr('Whole poster'),
    WallLook.kanji => tr('Window in kanji'),
    WallLook.shelf => tr('Book on shelf'),
    WallLook.gold => tr('Joined with gold'),
  };

  Widget looks({required bool isHome}) {
    final picked = isHome ? home : lock;
    final turn = planWallpaper(shows, daily: false, now: now).first;
    return SizedBox(
      height: _Look.heightOf(context),
      child: ListView(
        key: Key(isHome ? 'looks-home' : 'looks-lock'),
        controller: isHome ? homeRow : lockRow,
        scrollDirection: Axis.horizontal,
        clipBehavior: Clip.none,
        children: [
          for (final look in _order)
            _Look(
              key: ValueKey('${isHome ? 'home' : 'lock'}-${look.name}'),
              name: nameOf(look),
              scene: look == WallLook.none
                  ? null
                  : WallScene(look: look, home: isHome, turn: turn, done: done),
              images: images,
              isHome: isHome,
              now: now,
              picked: look == picked,
              isTV: widget.isTV,
              onPressed: () =>
                  setState(() => isHome ? home = look : lock = look),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final nothing = lock == WallLook.none && home == WallLook.none;
    final saved = wallpaper.picked(widget.services.store.preferences, profile);
    final same = on && saved == (lock: lock, home: home, daily: daily);
    final locked = switch (widget.services.profiles) {
      final all? => all.asks(all.active),
      _ => false,
    };
    Text words(String text) =>
        Text(text, style: roleStyle(context, TextRole.body, color: muted));
    return Scaffold(
      appBar: PageBar(isTV: widget.isTV),
      body: ListView(
        padding: pagePadding(context),
        children: [
          PageHeading(tr('Wallpaper'), '壁'),
          words(
            locked
                ? tr(
                    'This profile has a code, so its shows stay off the '
                    'wallpaper. It has our kanji in gold instead.',
                  )
                : shows.isEmpty
                ? tr(
                    'Made of the shows you watch. Until you start one, it has '
                    'our kanji in gold.',
                  )
                : tr(
                    'Made of the shows you watch. It changes by itself, also '
                    'while Otakase is closed.',
                  ),
          ),
          const SizedBox(height: KageSpace.s6),
          SectionLabel(tr('Lock screen')),
          const SizedBox(height: KageSpace.s3),
          looks(isHome: false),
          const SizedBox(height: KageSpace.s4),
          SectionLabel(tr('Home screen')),
          const SizedBox(height: KageSpace.s3),
          looks(isHome: true),
          const SizedBox(height: KageSpace.s4),
          FrameOutdent(
            by: 23,
            child: AppRow(
              key: const Key('wallpaper-daily'),
              isTV: widget.isTV,
              title: tr('Another show every day'),
              subtitle: tr(
                'Your shows take turns. Off, it is always the one you watched '
                'last.',
              ),
              toggle: daily,
              onTap: () => setState(() => daily = !daily),
            ),
          ),
          const SizedBox(height: KageSpace.s4),
          AppButton(
            key: const Key('wallpaper-set'),
            label: working
                ? tr('Painting…')
                : same
                ? tr('Your wallpaper is up')
                : tr('Set wallpaper'),
            filled: true,
            isTV: widget.isTV,
            onPressed: working || nothing || same ? null : put,
          ),
          if (on) ...[
            const SizedBox(height: KageSpace.s3),
            AppButton(
              key: const Key('wallpaper-stop'),
              label: tr('Turn off'),
              isTV: widget.isTV,
              onPressed: working ? null : stop,
            ),
          ],
          const SizedBox(height: KageSpace.s4),
          words(
            on
                ? tr(
                    'Pick another wallpaper in your phone’s settings and '
                    'Otakase leaves that screen alone.',
                  )
                : tr(
                    'This replaces the wallpaper you have now. Android does '
                    'not let Otakase keep it, so make sure you have the '
                    'picture.',
                  ),
          ),
        ],
      ),
    );
  }
}

/// One look, as the phone would have it.
class _Look extends StatelessWidget {
  const _Look({
    super.key,
    required this.name,
    required this.scene,
    required this.images,
    required this.isHome,
    required this.now,
    required this.picked,
    required this.isTV,
    required this.onPressed,
  });
  final String name;

  /// Null for the wallpaper the phone has by itself.
  final WallScene? scene;
  final Map<String, WallImages>? images;
  final bool isHome, picked, isTV;
  final DateTime now;
  final VoidCallback onPressed;

  static const _width = 118.0, _height = 256.0, _frame = 5.0, _gap = 4.0;

  /// From one look to the next.
  static const step = _width + _frame * 2 + _gap;

  static double _label(BuildContext context) =>
      MediaQuery.textScalerOf(context)
              .scale(uiStyle(context, size: 15).fontSize!) *
          1.3 *
          2 +
      6;

  static double heightOf(BuildContext context) =>
      _height + 8 + _label(context) + _frame * 2;

  @override
  Widget build(BuildContext context) {
    final scene = this.scene, images = this.images;
    return Padding(
      padding: const EdgeInsets.only(right: _gap),
      child: FocusBox(
        isTV: isTV,
        frameGap: _frame,
        selected: picked,
        semanticLabel: name,
        onPressed: onPressed,
        child: SizedBox(
          width: _width,
          child: Column(
            children: [
              Container(
                height: _height,
                foregroundDecoration: BoxDecoration(
                  border: Border.all(
                    color: picked ? context.accent : line,
                    width: picked ? 3 : 1,
                  ),
                  borderRadius: BorderRadius.circular(KageRadius.poster),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(KageRadius.poster),
                  child: ColoredBox(
                    color: scene == null ? panelRaised : WallColors.night,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        if (scene != null &&
                            (images != null || scene.needed.isEmpty))
                          RepaintBoundary(
                            child: CustomPaint(
                              painter: WallpaperPainter(
                                scene,
                                images ?? const {},
                              ),
                            ),
                          ),
                        if (scene == null)
                          Icon(LucideIcons.smartphone, color: muted, size: 28),
                        CustomPaint(painter: _PhoneParts(now, isHome: isHome)),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Expanded(
                child: Text(
                  name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: uiStyle(
                    context,
                    size: 15,
                    weight: picked ? FontWeight.w600 : FontWeight.w500,
                    color: picked ? fgBright : muted,
                  ).copyWith(height: 1.3),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// What the phone lays over its wallpaper: the clock, or the apps.
class _PhoneParts extends CustomPainter {
  const _PhoneParts(this.now, {required this.isHome});
  final DateTime now;
  final bool isHome;
  @override
  void paint(Canvas canvas, Size size) {
    if (isHome) {
      final paint = Paint()..color = WallColors.title.withValues(alpha: .28);
      final step = size.width / 4.6;
      for (final row in const [.66, .77, .88]) {
        for (var i = 0; i < 4; i++) {
          canvas.drawCircle(
            Offset(size.width / 2 + (i - 1.5) * step, size.height * row),
            step * .33,
            paint,
          );
        }
      }
      return;
    }
    String two(int n) => n.toString().padLeft(2, '0');
    final text = TextPainter(
      text: TextSpan(
        text: '${two(now.hour)}:${two(now.minute)}',
        style: TextStyle(
          fontFamily: 'Inter',
          fontWeight: FontWeight.w600,
          fontSize: size.width * .22,
          color: WallColors.title,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    text.paint(
      canvas,
      Offset((size.width - text.width) / 2, size.height * .11),
    );
    text.dispose();
  }

  @override
  bool shouldRepaint(_PhoneParts old) => old.now != now || old.isHome != isHome;
}
