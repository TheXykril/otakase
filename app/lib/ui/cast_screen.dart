import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../cast/cast.dart';
import '../data/models.dart';
import 'components.dart';
import 'now_playing.dart';

/// The player of a phone while another screen shows the video: held upright,
/// with the controls of the phone remote.
class CastScreen extends StatelessWidget {
  const CastScreen({
    super.key,
    required this.status,
    required this.device,
    required this.cast,
    required this.send,
    required this.onBack,
    required this.onStop,
    required this.onDevices,
    this.onOtherCopy,
    this.onSkipTimes,
    this.company = '',
    this.onCompany,
    this.offer,
  });

  /// What plays, as the player tells it to a phone remote.
  final Json status;
  final CastDevice device;

  /// What the device last said about itself, null before it answered.
  final CastStatus? cast;
  final Future<void> Function(String action, {Json args}) send;
  final VoidCallback onBack, onStop, onDevices;

  /// Null when there is no other copy, and for a film, which has no opening
  /// to skip.
  final VoidCallback? onOtherCopy, onSkipTimes;

  /// Who watches along, such as "With Mio". Null [onCompany] for nobody.
  final String company;
  final VoidCallback? onCompany;

  /// The next episode, or an opening that was left out.
  final Widget? offer;

  Future<void> more(BuildContext context) async {
    final chosen = await showModalBottomSheet<VoidCallback>(
      context: context,
      backgroundColor: panel,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final (key, icon, label, onTap) in [
                (
                  'player-cast',
                  LucideIcons.cast,
                  'Play on another device',
                  onDevices,
                ),
                (
                  'cast-other-copy',
                  LucideIcons.refreshCw,
                  'Try another copy',
                  onOtherCopy,
                ),
                (
                  'cast-skip-times',
                  LucideIcons.chevronsRight,
                  'Skip times',
                  onSkipTimes,
                ),
                ('cast-company', LucideIcons.users, company, onCompany),
              ])
                if (onTap != null)
                  ListTile(
                    key: Key(key),
                    leading: Icon(icon),
                    title: Text(label),
                    onTap: () => Navigator.pop(sheet, onTap),
                  ),
            ],
          ),
        ),
      ),
    );
    if (context.mounted) chosen?.call();
  }

  /// What went wrong on the device, with the way out beside it.
  Widget trouble(BuildContext context, String error) => Semantics(
    container: true,
    liveRegion: true,
    child: Row(
      children: [
        Expanded(
          child: Text(
            error,
            key: const Key('cast-error'),
            maxLines: 6,
            overflow: TextOverflow.ellipsis,
            style: uiStyle(context, size: 14, color: warn),
          ),
        ),
        if (onOtherCopy case final onTap?) ...[
          const SizedBox(width: 12),
          AppButton(
            key: const Key('cast-retry-copy'),
            label: 'Try another copy',
            variant: ButtonVariant.secondary,
            size: ButtonSize.sm,
            onPressed: onTap,
          ),
        ],
      ],
    ),
  );

  /// The link of a browser cast, to open or scan on the other screen.
  Widget code(BuildContext context, String link, int viewers) => Column(
    children: [
      Container(
        color: qrPaper,
        padding: const EdgeInsets.all(10),
        child: QrImageView(data: link, size: 180, backgroundColor: qrPaper),
      ),
      const SizedBox(height: 12),
      SelectableText(
        link,
        key: const Key('cast-link'),
        textAlign: TextAlign.center,
        style: mono.copyWith(fontSize: 16, color: fgBright),
      ),
      const SizedBox(height: 6),
      Text(
        viewers == 0
            ? 'Open this link or scan the code on the other screen. '
                  'It must be on the same network.'
            : '$viewers ${viewers == 1 ? 'screen' : 'screens'} watching',
        textAlign: TextAlign.center,
        style: uiStyle(context, size: 14, color: muted),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final cast = this.cast, link = cast?.link ?? '', error = cast?.error ?? '';
    final going = const {'playing', 'paused'}.contains(cast?.state);
    final label = cast?.label ?? 'Connecting to ${device.name}';
    return NowPlaying(
      status: {
        ...status,
        // Not every device tells its volume.
        if (cast?.volume == null) 'volume': null,
        if (error.isNotEmpty) 'playing': false,
      },
      device: device.name,
      send: send,
      state: going ? cast!.note : label,
      art: link.isEmpty ? null : code(context, link, cast!.viewers),
      offer: error.isEmpty ? offer : trouble(context, error),
      stop: 'Stop casting',
      onStop: onStop,
      header: NowPlayingBar(
        leading: IconButton(
          key: const Key('cast-back'),
          tooltip: 'Back',
          icon: const Icon(LucideIcons.arrowLeft, color: fgBright),
          onPressed: onBack,
        ),
        icon: device.icon,
        device: device.name,
        state: label,
        good: going,
        onMore: () => more(context),
      ),
    );
  }
}
