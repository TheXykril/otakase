// What the page of a show or film turns into while it plays on a cast
// device.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../data/models.dart';
import '../desktop/desktop_core.dart';
import '../player/cast_session.dart';
import '../words/words.dart';
import 'components.dart';
import 'gold.dart';
import 'other_screen.dart';
import 'screen_controls.dart';

/// The name of the device that [screen] casts to, with how much is left.
class CastScreenName extends StatelessWidget {
  const CastScreenName({super.key, required this.screen, this.isTV = false});
  final OnCast screen;
  final bool isTV;

  String left(CastSession cast) {
    final viewers = cast.castStatus?.viewers ?? 0;
    return [
      if (viewers > 1) trn(viewers, '{n} screen', '{n} screens'),
      if (!cast.busy) minutesLeft(cast.duration - cast.position),
    ].where((s) => s.isNotEmpty).join(', ');
  }

  @override
  Widget build(BuildContext context) => ScreenName(
    screen: screen,
    icon: screen.cast.device.screenIcon,
    name: screen.cast.device.screenName,
    isTV: isTV,
    caption: ListenableBuilder(
      listenable: Listenable.merge([screen.cast, screen.cast.positionValue]),
      builder: (context, _) => ScreenCaption(left(screen.cast)),
    ),
  );
}

/// The controls of [cast]. In place of them stands what it is busy with,
/// what went wrong, the link of a browser, or the next episode.
class CastControls extends StatelessWidget {
  const CastControls({super.key, required this.cast, this.isTV = false});
  final CastSession cast;
  final bool isTV;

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
          ? ScreenBusy(cast.busy ? cast.status : device?.label ?? '', [stop()])
          : device.link.isNotEmpty && device.viewers == 0
          ? link(context, device.link)
          : cast.upcoming.showing
          ? next(context)
          : controls(context, cast.toJson());
      return ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: isDesktop ? 860 : double.infinity,
        ),
        child: body,
      );
    },
  );

  AppButton stop({bool tight = false}) => AppButton(
    key: const Key('playing-stop'),
    label: tr('Stop'),
    icon: tight ? null : LucideIcons.square,
    size: ButtonSize.sm,
    isTV: isTV,
    onPressed: () => unawaited(cast.stop()),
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
        ButtonLine([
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
      ButtonLine([stop()]),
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
        ButtonLine([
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

  Widget controls(BuildContext context, Json status) => ScreenControls(
    status: status,
    position: cast.positionValue,
    duration: cast.duration.inMilliseconds / 1000,
    spans: [for (final s in cast.skips.spans) (s.start, s.end)],
    send: send,
    middle: middle(context, status),
    tools: (tight) => [
      [
        ...trackButtons(context, status, send, tight: tight, isTV: isTV),
        stop(tight: tight),
      ],
    ],
    note: cast.castStatus?.note ?? '',
    isTV: isTV,
  );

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
}
