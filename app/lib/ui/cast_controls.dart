// What the page of a show or film turns into while it plays on a cast
// device.
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../cast/screens.dart';
import '../data/models.dart';
import '../desktop/desktop_core.dart';
import '../player/cast_session.dart';
import '../services.dart';
import '../words/words.dart';
import 'components.dart';
import 'gold.dart';
import 'note_pile.dart' show largeText;
import 'open_book.dart' show BookPlaying;
import 'play.dart';
import 'play_controls.dart';
import 'screen_menu.dart';

/// Rebuilds a page with the cast that [plays] what the page is about, and
/// with null while there is none. It follows the chosen screen too.
class WithCast extends StatelessWidget {
  const WithCast({
    super.key,
    required this.services,
    required this.plays,
    required this.builder,
  });
  final AppServices services;
  final bool Function(CastSession cast) plays;
  final Widget Function(BuildContext context, CastSession? cast) builder;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: services.casting,
    builder: (context, cast, _) => ListenableBuilder(
      listenable: Listenable.merge([services.screens, cast]),
      builder: (context, _) =>
          builder(context, cast != null && plays(cast) ? cast : null),
    ),
  );
}

/// What the head of the page shows while [cast] plays what it is about.
BookPlaying castHead(
  CastSession cast, {
  required bool isTV,
  Widget? episode,
  String still = '',
}) => BookPlaying(
  screen: CastScreenName(cast: cast, isTV: isTV),
  episode: episode,
  controls: CastControls(cast: cast, isTV: isTV),
  still: still,
);

/// Moves what [cast] plays to the screen the viewer picked, at the same spot.
Future<void> moveCast(
  BuildContext context,
  AppServices services,
  CastSession cast,
  PlayTarget to, {
  required bool isTV,
}) async {
  switch (to) {
    case PlayHere():
      final what = await cast.letGo();
      services.screens.choose(to);
      if (!context.mounted) return;
      await Navigator.push(
        context,
        OtakaseRoute<void>(
          builder: (_) => playerFor(services, what, isTV: isTV, onPage: true),
        ),
      );
    case PlayOnTV(:final tv):
      if (await playOnTV(context, services, tv, cast.now)) {
        services.screens.choose(to);
        await cast.letGo();
      }
    case PlayOnCast(:final device):
      services.screens.choose(to);
      await cast.moveTo(device);
  }
}

/// The gold name of the screen it plays on, with how much is left. Pressing
/// it moves what plays to another screen.
class CastScreenName extends StatefulWidget {
  const CastScreenName({super.key, required this.cast, this.isTV = false});
  final CastSession cast;
  final bool isTV;
  @override
  State<CastScreenName> createState() => _CastScreenNameState();
}

class _CastScreenNameState extends State<CastScreenName> {
  final place = GlobalKey();

  Future<void> choose() async {
    final cast = widget.cast, services = cast.services;
    final picked = await openScreenMenu(
      context,
      services,
      under: place,
      selected: PlayOnCast(cast.device),
    );
    if (picked == null || !mounted || cast.gone) return;
    await moveCast(context, services, cast, picked, isTV: widget.isTV);
  }

  String left(Duration position) {
    final cast = widget.cast, viewers = cast.castStatus?.viewers ?? 0;
    final seconds = (cast.duration - position).inSeconds;
    return [
      if (viewers > 1) trn(viewers, '{n} screen', '{n} screens'),
      // The time line of a computer stands right under it and says so.
      if (!isDesktop && !cast.busy && seconds > 0)
        tr('{minutes} min left', {'minutes': math.max(1, seconds ~/ 60)}),
    ].join(', ');
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      FrameOutdent(
        child: FocusBox(
          key: const Key('cast-screen'),
          isTV: widget.isTV,
          radius: KageRadius.button,
          semanticHint: tr('Move it to another screen'),
          onPressed: () => unawaited(choose()),
          child: ConstrainedBox(
            key: place,
            constraints: const BoxConstraints(minHeight: 38),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(widget.cast.device.screenIcon, size: 20, color: sealGold),
                const SizedBox(width: 9),
                Flexible(
                  child: Text(
                    widget.cast.device.screenName,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: uiStyle(
                      context,
                      weight: FontWeight.w600,
                      color: sealGold,
                      height: 1.25,
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                const Icon(LucideIcons.chevronDown, size: 16, color: muted),
              ],
            ),
          ),
        ),
      ),
      ValueListenableBuilder(
        valueListenable: widget.cast.positionValue,
        builder: (context, position, _) => switch (left(position)) {
          '' => const SizedBox.shrink(),
          final text => Text(
            text,
            key: const Key('cast-left'),
            style: uiStyle(context, size: 15, color: muted),
          ),
        },
      ),
    ],
  );
}

/// The number and the name of the episode that plays.
class CastEpisode extends StatelessWidget {
  const CastEpisode(this.number, this.name, {super.key});
  final int number;

  /// Empty while it has none, or none to show yet.
  final String name;

  @override
  Widget build(BuildContext context) => Text.rich(
    TextSpan(
      children: name.isEmpty
          ? [
              TextSpan(text: tr('Episode {number}', {'number': number})),
            ]
          : [
              TextSpan(
                text: '$number',
                style: TextStyle(
                  color: context.accentText,
                  fontWeight: FontWeight.w700,
                ),
              ),
              TextSpan(text: '  $name'),
            ],
    ),
    maxLines: 2,
    overflow: TextOverflow.ellipsis,
    style: uiStyle(context, size: 18, color: fgBright, height: 1.3),
  );
}

/// The controls of [cast]. In place of them stands what it is busy with,
/// what went wrong, the link of a browser, or the next episode.
class CastControls extends StatelessWidget {
  const CastControls({super.key, required this.cast, this.isTV = false});
  final CastSession cast;
  final bool isTV;

  bool get wide => isDesktop;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([cast, cast.upcoming.seconds]),
    builder: (context, _) {
      final device = cast.castStatus;
      final body = cast.problem.isNotEmpty
          ? trouble(context)
          : cast.busy ||
                device == null ||
                const {'connecting', 'loading'}.contains(device.state)
          ? waiting(context, cast.busy ? cast.status : device?.label ?? '')
          : device.link.isNotEmpty && device.viewers == 0
          ? link(context, device.link)
          : cast.upcoming.showing
          ? next(context)
          : controls(context, cast.toJson());
      return ConstrainedBox(
        constraints: BoxConstraints(maxWidth: wide ? 860 : double.infinity),
        child: body,
      );
    },
  );

  /// The buttons in place of the controls, in line with the words above.
  Widget choices(List<Widget> buttons) =>
      FrameOutdent(child: Wrap(spacing: 2, runSpacing: 2, children: buttons));

  Widget stop({bool tight = false}) => AppButton(
    key: const Key('cast-stop'),
    label: tr('Stop'),
    icon: tight ? null : LucideIcons.square,
    size: ButtonSize.sm,
    isTV: isTV,
    onPressed: () => unawaited(cast.stop()),
  );

  Widget waiting(BuildContext context, String text) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const SizedBox(height: 8),
      ExcludeSemantics(child: WorkingLine(label: text)),
      const SizedBox(height: 12),
      Semantics(
        liveRegion: true,
        child: Text(
          text,
          key: const Key('cast-status'),
          style: uiStyle(context),
        ),
      ),
      const SizedBox(height: 10),
      choices([stop()]),
    ],
  );

  Widget trouble(BuildContext context) {
    final device = cast.castStatus;
    final allow = device != null && device.blocked && device.canAllow;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 8),
        Semantics(
          container: true,
          liveRegion: true,
          child: Text(
            cast.problem,
            key: const Key('cast-error'),
            style: uiStyle(context, color: warn),
          ),
        ),
        const SizedBox(height: 16),
        choices([
          if (allow)
            AppButton(
              key: const Key('cast-allow'),
              label: tr('Allow casting'),
              icon: LucideIcons.shieldCheck,
              filled: true,
              size: ButtonSize.sm,
              isTV: isTV,
              onPressed: () => unawaited(cast.allow()),
            ),
          AppButton(
            key: const Key('cast-again'),
            label: tr('Try again'),
            icon: LucideIcons.rotateCw,
            filled: !allow,
            size: ButtonSize.sm,
            isTV: isTV,
            onPressed: () => unawaited(cast.tryAgain()),
          ),
          if (cast.hasOtherCopy)
            AppButton(
              key: const Key('cast-other-copy'),
              label: tr('Another copy'),
              icon: LucideIcons.refreshCw,
              size: ButtonSize.sm,
              isTV: isTV,
              onPressed: () => unawaited(cast.tryAnotherCopy()),
            ),
          stop(),
        ]),
      ],
    );
  }

  /// The link of a cast to a browser, until some screen has opened it.
  Widget link(BuildContext context, String link) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const SizedBox(height: 8),
      Row(
        children: [
          Container(
            color: qrPaper,
            padding: const EdgeInsets.all(8),
            child: QrImageView(
              data: link,
              size: 116,
              padding: EdgeInsets.zero,
              backgroundColor: qrPaper,
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  tr(
                    'Scan the code or open this link on the other screen. It '
                    'has to be on the same network.',
                  ),
                  style: uiStyle(context, size: 15),
                ),
                const SizedBox(height: 8),
                SelectableText(
                  link,
                  key: const Key('cast-link'),
                  style: mono.copyWith(fontSize: 16, color: fgBright),
                ),
              ],
            ),
          ),
        ],
      ),
      const SizedBox(height: 10),
      choices([stop()]),
    ],
  );

  /// The countdown to the next one.
  Widget next(BuildContext context) {
    final seconds = cast.upcoming.seconds.value;
    return Column(
      key: const Key('cast-next'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 8),
        Text(
          'Next: ${cast.nextName}',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: uiStyle(
            context,
            size: 18,
            weight: FontWeight.w600,
            color: fgBright,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          cast.asksBeforeNext
              ? tr('Continue the story?')
              : trn(seconds, 'Plays in {n} second', 'Plays in {n} seconds'),
          style: uiStyle(context, color: muted),
        ),
        const SizedBox(height: 12),
        GoldBar(seconds / 10, height: 4, round: 2, track: trackRest),
        const SizedBox(height: 16),
        choices([
          AppButton(
            key: const Key('cast-play-next'),
            label: tr('Play now'),
            icon: LucideIcons.play,
            filled: true,
            size: ButtonSize.sm,
            isTV: isTV,
            onPressed: () => unawaited(cast.next()),
          ),
          AppButton(
            key: const Key('cast-cancel-next'),
            label: tr('Stop here'),
            size: ButtonSize.sm,
            isTV: isTV,
            onPressed: () => unawaited(cast.cancelNext()),
          ),
        ]),
      ],
    );
  }

  Widget controls(BuildContext context, Json status) {
    final note = cast.castStatus?.note ?? '';
    // Three buttons side by side have no room for icons on a narrow phone.
    final tight = !wide && tightActions(context);
    final time = ValueListenableBuilder(
      valueListenable: cast.positionValue,
      builder: (context, position, _) => TimeLine(
        position: position.inMilliseconds / 1000,
        duration: cast.duration.inMilliseconds / 1000,
        playing: cast.playing,
        spans: [for (final s in cast.skips.spans) (s.start, s.end)],
        onSeek: (to) =>
            unawaited(cast.control('seek_to', {'position': to.round()})),
        middleHeight: 48,
        middle: middle(context, status),
      ),
    );
    final transport = TransportRow(
      status: status,
      send: send,
      tight: wide,
      isTV: isTV,
    );
    final volume = VolumeLine(
      level: cast.volume,
      onChanged: (to) => unawaited(cast.control('volume', {'volume': to})),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        time,
        if (wide)
          FrameOutdent(
            child: Wrap(
              spacing: 17,
              runSpacing: 12,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                transport,
                Container(
                  width: 207,
                  padding: const EdgeInsets.only(left: 7),
                  child: volume,
                ),
                Wrap(
                  spacing: 4,
                  runSpacing: 8,
                  children: [...tracks(context, status), stop()],
                ),
              ],
            ),
          )
        else ...[
          transport,
          const SizedBox(height: 14),
          volume,
          const SizedBox(height: 14),
          tools(context, [
            ...tracks(context, status, tight: tight),
            stop(tight: tight),
          ]),
        ],
        if (note.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(
            note,
            key: const Key('cast-note'),
            style: uiStyle(context, size: 15, color: muted),
          ),
        ],
      ],
    );
  }

  Future<void> send(String action, {Json args = const {}}) =>
      cast.control(action, args);

  /// What stands between the two times: the way past an opening, or back to
  /// one that was left out, or that the device waits for more of the video.
  Widget? middle(BuildContext context, Json status) {
    if (cast.leftOut != null) {
      return AppButton(
        key: const Key('cast-opening'),
        label: tr('Play the opening'),
        size: ButtonSize.sm,
        variant: ButtonVariant.text,
        isTV: isTV,
        onPressed: () => unawaited(cast.playOpening()),
      );
    }
    if (status['skip'] case final String skip) {
      return AppButton(
        key: const Key('remote-skip'),
        label: skip,
        icon: LucideIcons.fastForward,
        size: ButtonSize.sm,
        isTV: isTV,
        onPressed: () => unawaited(cast.control('party_skip')),
      );
    }
    if (cast.castStatus?.state != 'buffering') return null;
    return Text(tr('Loading'), style: uiStyle(context, size: 15, color: muted));
  }

  List<Widget> tracks(
    BuildContext context,
    Json status, {
    bool tight = false,
  }) => [
    for (final (key, action, label, icon, least) in [
      ('subtitles', 'subtitle', tr('Subtitles'), LucideIcons.captions, 1),
      ('audio', 'audio', tr('Audio'), LucideIcons.audioLines, 2),
    ])
      if (tracksOf(status, key) case final choices when choices.length >= least)
        AppButton(
          key: Key('cast-$key'),
          label: label,
          icon: tight ? null : icon,
          size: ButtonSize.sm,
          isTV: isTV,
          onPressed: () => unawaited(
            pickTrack(
              context,
              title: label,
              choices: choices,
              action: action,
              send: send,
            ),
          ),
        ),
  ];

  /// The buttons side by side across the page, under each other for large
  /// text.
  Widget tools(BuildContext context, List<Widget> buttons) => largeText(context)
      ? Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: buttons,
        )
      : FrameOutdent(
          child: Row(
            children: [
              for (final button in buttons)
                Expanded(
                  // A longer word takes more of the row.
                  flex: 7 + ((button as AppButton).label.length * .55).round(),
                  child: button,
                ),
            ],
          ),
        );
}
