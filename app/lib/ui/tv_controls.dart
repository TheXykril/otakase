// The controls of an Otakase TV or computer this device is the remote of.
import 'dart:async';

import 'package:flutter/material.dart';

import '../core.dart' show errorMessage;
import '../data/models.dart';
import '../data/tv_remote.dart';
import '../desktop/desktop_core.dart';
import '../player/track_labels.dart';
import '../services.dart';
import 'community_page.dart' show communityMessage;
import 'components.dart';
import 'other_screen.dart';
import 'play_controls.dart' show SendControl;
import 'screen_controls.dart';
import '../words/words.dart';

/// Whether this device may show what the TV plays: 18+ titles stay hidden
/// on a phone whose AniList has adult content off.
bool remoteVisible(AppServices services, Json status) =>
    status['adult'] != true || services.store.adultAllowed;

/// How the connection to the TV stands, empty while there is nothing to say.
String remoteStateText(RemoteLink link) => switch (link.state) {
  LinkState.live || LinkState.polling => '',
  LinkState.away =>
    link.via.isEmpty
        ? tr('Away from home')
        : tr('Away, through {way}', {'way': link.via}),
  LinkState.lost => tr('Reconnecting…'),
  LinkState.connecting => tr('Connecting…'),
};

/// The name of the TV, with how much is left there or what is wrong with the
/// connection.
class TVScreenName extends StatelessWidget {
  const TVScreenName({super.key, required this.screen, this.isTV = false});
  final OnTV screen;
  final bool isTV;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: screen.link,
    builder: (context, _) {
      final link = screen.link, status = link.status;
      final state = remoteStateText(link);
      return ScreenName(
        screen: screen,
        icon: LucideIcons.tv,
        name: link.tv.name,
        movable: screen.movable,
        isTV: isTV,
        caption: ScreenCaption(
          state.isNotEmpty
              ? state
              : link.starting != null
              ? ''
              : minutesLeft(
                  Duration(
                    seconds:
                        number(status['duration']) - number(status['position']),
                  ),
                ),
          color: link.live ? muted : warn,
        ),
      );
    },
  );
}

/// Sends [action] to the TV, and says so when it did not take it.
Future<void> steerTV(
  BuildContext context,
  RemoteLink link,
  String action, {
  Json args = const {},
}) async {
  try {
    await link.send(action, args: args);
  } catch (caught) {
    if (context.mounted) communityMessage(context, errorMessage(caught));
  }
}

/// What the TV does right now and what it can be asked for.
class TVControls extends StatelessWidget {
  const TVControls({super.key, required this.screen, this.isTV = false});
  final OnTV screen;
  final bool isTV;

  RemoteLink get link => screen.link;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: link,
    builder: (context, _) => ConstrainedBox(
      constraints: BoxConstraints(maxWidth: isDesktop ? 860 : double.infinity),
      child: link.starting == null
          ? controls(context, link.status)
          : ScreenBusy(tr('Starting on {name}', {'name': link.tv.name}), [
              more(context, false),
            ]),
    ),
  );

  Widget controls(BuildContext context, Json status) {
    Future<void> send(String action, {Json args = const {}}) =>
        steerTV(context, link, action, args: args);
    return ScreenControls(
      status: status,
      position: AlwaysStoppedAnimation(
        Duration(seconds: number(status['position'])),
      ),
      duration: number(status['duration']).toDouble(),
      spans: [
        for (final s in status['spans'] as List? ?? const [])
          if (s is Map) (number(s['start']), number(s['end'])),
      ],
      send: send,
      middle: status['loaded'] == false
          ? Text(tr('Loading'), style: uiStyle(context, size: 15, color: muted))
          : null,
      tools: (tight) => [
        [
          ...trackButtons(context, status, send, tight: tight, isTV: isTV),
          if (status['queue'] is List)
            AppButton(
              key: const Key('playing-queue'),
              label: tr('Queue'),
              icon: tight ? null : LucideIcons.listPlus,
              size: ButtonSize.sm,
              isTV: isTV,
              onPressed: () => unawaited(showQueue(context, link)),
            ),
        ],
        [
          if ((status['spans'] as List? ?? const []).isNotEmpty)
            skip(status, send, tight: tight),
          AppButton(
            key: const Key('playing-stop'),
            label: tr('Stop'),
            icon: tight ? null : LucideIcons.square,
            size: ButtonSize.sm,
            isTV: isTV,
            onPressed: () => unawaited(send('stop')),
          ),
          more(context, tight),
        ],
      ],
      note: link.error ?? '',
      isTV: isTV,
    );
  }

  /// The way past the opening or the ending, asleep outside of them.
  AppButton skip(Json status, SendControl send, {required bool tight}) {
    final label = status['skip'];
    return AppButton(
      key: const Key('remote-skip'),
      label: label is String ? trKnown(label) : tr('Skip Intro'),
      icon: tight ? null : LucideIcons.fastForward,
      size: ButtonSize.sm,
      isTV: isTV,
      onPressed: label is String ? () => unawaited(send('party_skip')) : null,
    );
  }

  AppButton more(BuildContext context, bool tight) => AppButton(
    key: const Key('playing-more'),
    label: tr('More'),
    icon: tight ? null : LucideIcons.ellipsis,
    size: ButtonSize.sm,
    isTV: isTV,
    onPressed: () => unawaited(openMore(context)),
  );

  Future<void> openMore(BuildContext context) async {
    final status = link.status;
    final qualities = [
      for (final q in status['qualities'] as List? ?? const []) '$q',
    ];
    // The page of a show has them on its shelf.
    final episodes = screen.key == null && screen.visible
        ? pickableEpisodes(status)
        : 0;
    final picked = await showScreenSheet<String>(context, tr('More'), [
      if (episodes > 0)
        (
          id: 'episodes',
          icon: LucideIcons.list,
          label: tr('Episodes'),
          caption: tr('Episode {episode} of {total}', {
            'episode': number(status['episode']),
            'total': episodes,
          }),
        ),
      if (qualities.length > 1)
        (
          id: 'quality',
          icon: LucideIcons.gauge,
          label: tr('Quality'),
          caption: '${status['quality'] ?? ''}',
        ),
      (
        id: 'leave',
        icon: LucideIcons.unplug,
        label: tr('Disconnect'),
        caption: tr('It keeps playing there'),
      ),
      (
        id: 'forget',
        icon: LucideIcons.trash2,
        label: tr('Forget {name}', {'name': link.tv.name}),
        caption: '',
      ),
    ]);
    if (picked == null || !context.mounted) return;
    switch (picked) {
      case 'episodes':
        final ep = await chooseValue(context, tr('Episode'), [
          for (var i = 1; i <= episodes; i++) '$i',
        ], selected: '${number(status['episode'])}');
        if (ep != null && context.mounted) {
          await steerTV(
            context,
            link,
            'episode',
            args: {'episode': int.parse(ep)},
          );
        }
      case 'quality':
        final chosen = await chooseQuality(
          (labels, selected) =>
              chooseValue(context, tr('Quality'), labels, selected: selected),
          qualities,
          '${status['quality'] ?? ''}',
        );
        if (chosen != null && context.mounted) {
          await steerTV(context, link, 'quality', args: {'value': chosen});
        }
      case 'forget':
        await forgetTV(screen.services, link.tv);
      default:
        await screen.services.leaveTV();
    }
  }
}

/// How many episodes there are to pick from on the TV, 0 for none.
int pickableEpisodes(Json status) {
  final count = number(status['episodes']);
  return status['room'] == true || count < 2 ? 0 : count.clamp(1, 10000);
}

/// This device no longer controls [tv], and asks it again before it may.
Future<void> forgetTV(AppServices services, TVDevice tv) async {
  await services.tvRemote.forget(tv.id);
  if (services.remoteLink.value?.tv.id == tv.id) await services.leaveTV();
}

/// A sheet of lying books to pick one from.
Future<T?> showScreenSheet<T>(
  BuildContext context,
  String title,
  List<({T id, IconData icon, String label, String caption})> rows,
) => showModalBottomSheet<T>(
  context: context,
  backgroundColor: panel,
  showDragHandle: true,
  isScrollControlled: true,
  builder: (sheet) => SafeArea(
    child: ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
      children: [
        Heading(
          child: Text(
            title,
            style: uiStyle(sheet, size: 20, weight: FontWeight.w700),
          ),
        ),
        const SizedBox(height: 12),
        for (final row in rows)
          Padding(
            padding: const EdgeInsets.only(bottom: 2),
            child: FrameOutdent(
              child: FocusBox(
                key: Key('playing-more-${row.id}'),
                isTV: isDesktop,
                radius: KageRadius.spine,
                onPressed: () => Navigator.pop(sheet, row.id),
                child: BookTile(
                  height: 56,
                  band: Icon(row.icon, size: 22, color: fg),
                  title: row.label,
                  caption: row.caption.isEmpty ? null : row.caption,
                ),
              ),
            ),
          ),
      ],
    ),
  ),
);

/// What waits on the TV, in order, each with a way off.
Future<void> showQueue(
  BuildContext context,
  RemoteLink link,
) => showModalBottomSheet<void>(
  context: context,
  backgroundColor: panel,
  showDragHandle: true,
  isScrollControlled: true,
  builder: (sheet) => SafeArea(
    child: ListenableBuilder(
      listenable: link,
      builder: (sheet, _) {
        final queue = [
          for (final q in link.status['queue'] as List? ?? const [])
            if (q is Map) q,
        ];
        return ListView(
          key: const Key('remote-queue'),
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          children: [
            Heading(
              child: Text(
                tr('Queue'),
                style: uiStyle(sheet, size: 20, weight: FontWeight.w700),
              ),
            ),
            const SizedBox(height: 8),
            if (queue.isEmpty)
              Text(
                tr(
                  'Nothing waits to play next. The button with the dots on '
                  'the page of another title adds it.',
                ),
                style: uiStyle(sheet, color: muted),
              ),
            for (final (i, q) in queue.indexed)
              Row(
                children: [
                  SizedBox(
                    width: 28,
                    child: Text('${i + 1}', style: mono.copyWith(color: muted)),
                  ),
                  Expanded(
                    child: Text(
                      '${q['label'] ?? ''}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: uiStyle(sheet, color: fgBright),
                    ),
                  ),
                  IconButton(
                    key: Key('remote-unqueue-$i'),
                    tooltip: tr('Remove from queue'),
                    icon: const Icon(LucideIcons.x, size: 18, color: muted),
                    onPressed: () => unawaited(
                      steerTV(sheet, link, 'unqueue', args: {'id': q['id']}),
                    ),
                  ),
                ],
              ),
          ],
        );
      },
    ),
  ),
);
