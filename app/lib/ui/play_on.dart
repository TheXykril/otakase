import 'dart:async';

import 'package:flutter/material.dart';

import '../core.dart';
import '../data/app_log.dart';
import '../cast/cast.dart';
import '../cast/screens.dart';
import '../data/models.dart';
import '../data/tv_remote.dart';
import '../desktop/desktop_core.dart';
import '../services.dart';
import 'components.dart';
import 'tv_remote_page.dart';
import '../words/words.dart';

/// Whether the TV this phone controls plays something and keeps a queue
/// (older TVs have none).
bool remoteQueues(RemoteLink? link) =>
    link != null &&
    link.live &&
    link.status['has_player'] == true &&
    link.status['queue'] is List;

/// Queues [args], a start as the TV reads it, on [tv] to play once what
/// plays there now ends. [label] is how the queue lists it.
Future<void> queueOnTV(
  BuildContext context,
  AppServices services,
  TVDevice tv,
  Json args,
  String label,
) async {
  final messenger = ScaffoldMessenger.of(context);
  String text;
  try {
    final link = services.controlTV(tv);
    await link.ready();
    await link.send('queue', args: {...args, 'label': label});
    text = tr('Added to the queue on {name}', {'name': tv.name});
  } on StateError catch (e) {
    text = e is TVRefusal && e.unknown
        ? tr('Update Otakase on {name} to use the queue.', {'name': tv.name})
        : e.message;
  } catch (e) {
    text = errorMessage(e);
  }
  final note = SnackBar(content: Text(text));
  messenger.showSnackBar(context.mounted ? placeNote(context, note) : note);
}

/// One picker for every screen: paired Otakase TVs and computers first,
/// then Chromecast, DLNA, Kodi and browser casting. [here] adds this
/// device; [otakase] leaves out Otakase TVs where they cannot play it.
Future<PlayTarget?> pickPlayTarget(
  BuildContext context,
  AppServices services, {
  bool here = true,
  bool otakase = true,
  bool cast = true,
  CastClient? caster,
}) => showModalBottomSheet<PlayTarget>(
  context: context,
  backgroundColor: panel,
  showDragHandle: true,
  isScrollControlled: true,
  builder: (_) => _PlayOnSheet(
    services: services,
    here: here,
    otakase: otakase,
    cast: cast,
    caster: caster ?? CastClient(services.core),
  ),
);

class _PlayOnSheet extends StatefulWidget {
  const _PlayOnSheet({
    required this.services,
    required this.here,
    required this.otakase,
    required this.cast,
    required this.caster,
  });
  final AppServices services;

  /// [cast] off leaves out cast devices, for a file on this device that
  /// only another Otakase can find again.
  final bool here, otakase, cast;
  final CastClient caster;
  @override
  State<_PlayOnSheet> createState() => _PlayOnSheetState();
}

class _PlayOnSheetState extends State<_PlayOnSheet> {
  List<CastDevice> casts = [];
  List<TVDevice> account = [];
  bool searching = true;

  @override
  void initState() {
    super.initState();
    if (widget.cast) {
      unawaited(search());
    } else {
      searching = false;
    }
    if (widget.otakase && widget.services.store.flag('RemoteAnywhere')) {
      unawaited(
        widget.services.relay
            .tvs()
            .then((tvs) {
              if (mounted) setState(() => account = tvs);
            })
            .catchError((Object _) {}),
      );
    }
  }

  Future<void> search() async {
    try {
      final found = await widget.caster.devices();
      if (mounted) setState(() => casts = found);
    } catch (caught) {
      logCaught('play_on', caught);
      /* Otakase TVs and this screen still work. */
    } finally {
      if (mounted) setState(() => searching = false);
    }
  }

  Widget heading(String text) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 16, 4, 6),
    child: Heading(
      child: Text(
        text,
        style: uiStyle(
          context,
          size: 15,
          weight: FontWeight.w600,
          color: muted,
        ),
      ),
    ),
  );

  /// One place to play, as a lying book like the TVs on Control TV.
  Widget row({
    required Key key,
    required IconData icon,
    required String title,
    String? subtitle,
    bool linked = false,
    required VoidCallback onTap,
  }) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 0, 4, 2),
    child: FrameOutdent(
      child: FocusBox(
        key: key,
        radius: KageRadius.spine,
        onPressed: onTap,
        child: BookTile(
          height: 56,
          band: Icon(icon, size: 24, color: linked ? ok : fg),
          edge: linked ? ok : lineStrong,
          title: title,
          caption: subtitle,
          captionColor: linked ? ok : muted,
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final linked = widget.services.remoteLink.value?.tv.id;
    final tvs = widget.otakase
        ? {
            for (final tv in [...account, ...widget.services.tvRemote.paired])
              tv.id: tv,
          }.values.toList()
        : const <TVDevice>[];
    final mine = {for (final tv in account) tv.id};
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * .8,
        ),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Text(
                tr('Play on'),
                style: uiStyle(
                  context,
                  size: 20,
                  weight: FontWeight.w700,
                  color: fgBright,
                ),
              ),
            ),
            if (widget.otakase) ...[
              heading(tr('Otakase · full remote')),
              for (final tv in tvs)
                row(
                  key: Key('play-on-tv-${tv.id}'),
                  icon: LucideIcons.tv,
                  linked: tv.id == linked,
                  title: tv.name,
                  subtitle: tv.id == linked
                      ? tr('Connected')
                      : widget.services.tvRemote.isPaired(tv.id)
                      ? tr('Paired')
                      : mine.contains(tv.id)
                      ? tr('Your Otakase account')
                      : tr('Paired'),
                  onTap: () => Navigator.pop(context, PlayOnTV(tv)),
                ),
              row(
                key: const Key('play-on-pair'),
                icon: LucideIcons.plus,
                title: tvs.isEmpty
                    ? tr('Pair a TV or computer')
                    : tr('Pair another'),
                subtitle: tr('Otakase on the same Wi-Fi'),
                onTap: () {
                  final navigator = Navigator.of(context);
                  navigator.pop();
                  unawaited(
                    navigator.push(
                      OtakaseRoute<void>(
                        builder: (_) => TVRemotePage(
                          services: widget.services,
                          isTV: false,
                        ),
                      ),
                    ),
                  );
                },
              ),
            ],
            if (widget.here) ...[
              heading(tr('This device')),
              row(
                key: const Key('play-on-here'),
                icon: isDesktop ? LucideIcons.monitor : LucideIcons.smartphone,
                title: isDesktop ? tr('This computer') : tr('This phone'),
                onTap: () => Navigator.pop(context, const PlayHere()),
              ),
            ],
            if (widget.cast) heading(tr('Cast · basic controls')),
            if (!widget.cast)
              const SizedBox.shrink()
            else if (searching)
              Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // The line below says it to screen readers.
                    ExcludeSemantics(
                      child: Text(
                        tr('Looking for cast devices'),
                        style: uiStyle(context, color: muted),
                      ),
                    ),
                    const SizedBox(height: 10),
                    WorkingLine(label: tr('Looking for cast devices')),
                  ],
                ),
              )
            else if (casts.isEmpty)
              Padding(
                padding: const EdgeInsets.all(12),
                child: Text(
                  tr('No cast devices on this network.'),
                  style: uiStyle(context, color: muted),
                ),
              ),
            for (final device in casts)
              row(
                key: Key('play-on-cast-${device.id}'),
                icon: device.screenIcon,
                title: device.screenName,
                subtitle: device.screenKind,
                onTap: () => Navigator.pop(context, PlayOnCast(device)),
              ),
          ],
        ),
      ),
    );
  }
}
