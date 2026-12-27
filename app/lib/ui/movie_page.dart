import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/app_log.dart';
import '../data/heritage.dart';
import '../data/models.dart';
import '../services.dart';
import 'components.dart';
import '../words/words.dart';

/// The film is switched off until it plays reliably; searching "otakase" and
/// the milestone showing are both behind this.
bool otakaseMovieEnabled = false;

const otakaseMovieEntry = Anime(
  id: -1,
  malId: -1,
  title: 'Otakase: The Movie',
  nativeTitle: '終',
  format: 'SPECIAL',
  description: 'A short film about your journey through anime.',
);
bool isOtakaseMovie(Anime anime) => anime.id == -1 && anime.malId == -1;

class OtakaseMovie extends StatefulWidget {
  const OtakaseMovie({
    super.key,
    required this.services,
    required this.isTV,
    this.milestone = 0,
  });
  final AppServices services;
  final bool isTV;
  final int milestone;
  @override
  State<OtakaseMovie> createState() => _OtakaseMovieState();
}

class _OtakaseMovieState extends State<OtakaseMovie> {
  WatchStats? stats;
  List<Anime> favourites = [];
  Timer? timer;
  int elapsed = 0;
  bool paused = false;
  int get chapter => (elapsed ~/ 7000).clamp(0, 4);
  @override
  void initState() {
    super.initState();
    unawaited(load());
    timer = Timer.periodic(const Duration(milliseconds: 100), (_) {
      if (!mounted || paused) return;
      if (elapsed >= 35000) {
        timer?.cancel();
        Navigator.pop(context);
        return;
      }
      setState(() => elapsed += 100);
    });
  }

  Future<void> load() async {
    final snapshot = await widget.services.heritage.stats.snapshot();
    if (!mounted) return;
    setState(() => stats = snapshot);
    if (widget.services.auth.signedIn('AniList')) {
      try {
        final r = await widget.services.auth.graph(
          'query { Viewer { favourites { anime(perPage:12) { nodes { id idMal title { romaji english native } coverImage { large } isAdult } } } } }',
          {},
        );
        final nodes =
            r['Viewer']?['favourites']?['anime']?['nodes'] as List? ?? [];
        if (mounted) {
          setState(
            () => favourites = nodes
                .whereType<Map>()
                .map((m) => Anime.fromJson(m.cast<String, dynamic>()))
                .where(widget.services.store.visible)
                .toList(),
          );
        }
      } catch (caught) {
        logCaught('movie_page', caught);
        /* The film continues when favourites are unavailable. */
      }
    }
  }

  void jump(int delta) =>
      setState(() => elapsed = ((chapter + delta).clamp(0, 4)) * 7000);
  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final name =
        widget.services.auth.account('AniList')?.username ??
        widget.services.auth.account('MAL')?.username ??
        widget.services.profiles?.active.name ??
        'you';
    final titles = [
      tr('Counting the Stars'),
      tr('The Voices'),
      tr('Memories That Never Fade'),
      tr('Legendary Conquests'),
      tr('The Journey Continues'),
    ];
    return Scaffold(
      backgroundColor: bgDeep,
      body: Focus(
        autofocus: true,
        onKeyEvent: (node, e) {
          if (e is! KeyDownEvent || !node.hasPrimaryFocus) {
            return KeyEventResult.ignored;
          }
          if (e.logicalKey == LogicalKeyboardKey.arrowRight) {
            jump(1);
            return KeyEventResult.handled;
          }
          if (e.logicalKey == LogicalKeyboardKey.arrowLeft) {
            jump(-1);
            return KeyEventResult.handled;
          }
          if ([
            LogicalKeyboardKey.select,
            LogicalKeyboardKey.enter,
            LogicalKeyboardKey.space,
          ].contains(e.logicalKey)) {
            setState(() => paused = !paused);
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: Stack(
          fit: StackFit.expand,
          children: [
            ExcludeSemantics(
              child: CustomPaint(
                painter: _NightSky(
                  MediaQuery.disableAnimationsOf(context) ? 0 : elapsed / 35000,
                ),
              ),
            ),
            SafeArea(
              child: Padding(
                padding: EdgeInsets.all(widget.isTV ? 48 : 20),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            tr('OTAKASE: THE MOVIE'),
                            style: mono.copyWith(color: muted, fontSize: 15),
                          ),
                        ),
                        IconButton(
                          tooltip: tr('Close film'),
                          onPressed: () => Navigator.pop(context),
                          icon: const Icon(LucideIcons.x),
                        ),
                      ],
                    ),
                    Expanded(
                      child: Center(
                        child: SingleChildScrollView(
                          child: AnimatedSwitcher(
                            duration: MediaQuery.disableAnimationsOf(context)
                                ? Duration.zero
                                : KageMotion.hero,
                            child: Column(
                              key: ValueKey(chapter),
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  chapter < 4
                                      ? const ['I', 'II', 'III', 'IV'][chapter]
                                      : '終',
                                  style: display.copyWith(
                                    color: context.accent,
                                    fontSize: chapter < 4 ? 40 : 72,
                                  ),
                                ),
                                const SizedBox(height: 18),
                                Text(
                                  titles[chapter],
                                  textAlign: TextAlign.center,
                                  style: display.copyWith(
                                    fontSize: widget.isTV ? 44 : 30,
                                  ),
                                ),
                                const SizedBox(height: 28),
                                if (chapter == 0)
                                  Text(
                                    stats == null
                                        ? tr('Every episode, one at a time.')
                                        : tr(
                                            '{episodes} episodes\n{completed} stories completed\n{minutes} minutes in other worlds',
                                            {
                                              'episodes': stats!.episodes,
                                              'completed': stats!.completed,
                                              'minutes': stats!.minutes,
                                            },
                                          ),
                                    textAlign: TextAlign.center,
                                    style: uiStyle(
                                      context,
                                      size: widget.isTV ? 26 : 20,
                                      height: 1.8,
                                    ),
                                  ),
                                if (chapter == 1)
                                  Text(
                                    tr(
                                      '“There. The one still watching.”\n“{name}?”\n“Yes. {value}”\n“Can they hear us?”\n“Sometimes. In the quiet between episodes, they almost do.”',
                                      {
                                        'name': name,
                                        'value':
                                            stats != null && stats!.episodes > 0
                                            ? tr(
                                                '{episodes} episodes, and still going.',
                                                {'episodes': stats!.episodes},
                                              )
                                            : tr(
                                                'Every episode, one at a time.',
                                              ),
                                      },
                                    ),
                                    textAlign: TextAlign.center,
                                    style: uiStyle(
                                      context,
                                      size: widget.isTV ? 24 : 18,
                                      height: 1.8,
                                    ),
                                  ),
                                if (chapter == 2) ...[
                                  if (favourites.isEmpty)
                                    Text(
                                      tr('The stories stay with you.'),
                                      style: uiStyle(context, size: 22),
                                    )
                                  else
                                    Wrap(
                                      alignment: WrapAlignment.center,
                                      spacing: 10,
                                      runSpacing: 10,
                                      children: [
                                        for (final a in favourites.take(
                                          widget.isTV ? 10 : 6,
                                        ))
                                          SizedBox(
                                            width: widget.isTV ? 90 : 70,
                                            child: Column(
                                              children: [
                                                ClipRRect(
                                                  borderRadius:
                                                      BorderRadius.circular(
                                                        KageRadius.thumb,
                                                      ),
                                                  child: AspectRatio(
                                                    aspectRatio: 2 / 3,
                                                    child: CoverImage(
                                                      a.cover,
                                                      width: widget.isTV
                                                          ? 90
                                                          : 70,
                                                      height: widget.isTV
                                                          ? 135
                                                          : 105,
                                                    ),
                                                  ),
                                                ),
                                                const SizedBox(height: 5),
                                                Text(
                                                  a.title,
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: uiStyle(
                                                    context,
                                                    size: 12,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                      ],
                                    ),
                                ],
                                if (chapter == 3)
                                  Text(
                                    [
                                      if (widget.milestone > 0)
                                        tr(
                                          '{milestone} episodes. A milestone worth keeping.',
                                          {'milestone': widget.milestone},
                                        )
                                      else if (stats != null &&
                                          stats!.completed > 0)
                                        tr(
                                          '{completed} endings, and still curious.',
                                          {'completed': stats!.completed},
                                        ),
                                      tr('The one who stayed for the credits.'),
                                    ].join('\n'),
                                    textAlign: TextAlign.center,
                                    style: uiStyle(
                                      context,
                                      size: widget.isTV ? 26 : 20,
                                      height: 1.8,
                                    ),
                                  ),
                                if (chapter == 4)
                                  Text(
                                    tr('Mata ne, {name}.', {'name': name}),
                                    textAlign: TextAlign.center,
                                    style: uiStyle(context, size: 24),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    LinearProgressIndicator(
                      value: elapsed / 35000,
                      minHeight: 3,
                      color: context.accent,
                      backgroundColor: line,
                    ),
                    const SizedBox(height: 14),
                    Wrap(
                      alignment: WrapAlignment.center,
                      spacing: 14,
                      children: [
                        TextButton(
                          onPressed: () => jump(-1),
                          child: Text(tr('Previous')),
                        ),
                        TextButton(
                          onPressed: () => setState(() => paused = !paused),
                          child: Text(
                            paused ? trAs('control', 'Play') : tr('Pause'),
                          ),
                        ),
                        TextButton(
                          onPressed: () => jump(1),
                          child: Text(tr('Next chapter')),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _NightSky extends CustomPainter {
  const _NightSky(this.time);
  final double time;
  @override
  void paint(Canvas canvas, Size size) {
    final random = math.Random(12);
    for (var i = 0; i < 90; i++) {
      final x = random.nextDouble() * size.width,
          y = random.nextDouble() * size.height;
      final glow = .15 + .35 * (.5 + .5 * math.sin(time * math.pi * 4 + i));
      canvas.drawCircle(
        Offset(x, y),
        random.nextDouble() * 1.5 + .5,
        Paint()..color = fg.withValues(alpha: glow),
      );
    }
    canvas.drawCircle(
      Offset(size.width * .82, size.height * .22),
      size.shortestSide * .18,
      Paint()
        ..shader =
            RadialGradient(
              colors: [shu.withValues(alpha: .08), Colors.transparent],
            ).createShader(
              Rect.fromCircle(
                center: Offset(size.width * .82, size.height * .22),
                radius: size.shortestSide * .18,
              ),
            ),
    );
  }

  @override
  bool shouldRepaint(_NightSky old) => time != old.time;
}
