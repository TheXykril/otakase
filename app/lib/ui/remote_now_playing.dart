import 'dart:async';

import 'package:flutter/material.dart';

import '../core.dart';
import '../data/models.dart';
import '../data/tv_remote.dart';
import '../services.dart';
import 'components.dart';
import 'now_playing.dart';
import 'screen_orientation.dart';

/// Whether the phone may show what the TV plays: 18+ titles stay hidden
/// on a phone whose AniList has adult content off.
bool remoteVisible(AppServices services, Json status) =>
    status['adult'] != true || services.store.adultAllowed;

String remoteStateText(RemoteLink link) => switch (link.state) {
  LinkState.live || LinkState.polling => 'Connected',
  LinkState.away =>
    link.via.isEmpty ? 'Away from home' : 'Away, through ${link.via}',
  LinkState.lost => 'Reconnecting…',
  _ => 'Connecting…',
};

/// The phone's full remote for one TV: what plays there, a scrubber with
/// the opening and ending marked, skip, episodes, tracks, quality,
/// volume and stop.
class RemoteNowPlaying extends StatefulWidget {
  const RemoteNowPlaying({super.key, required this.services, this.starting});
  final AppServices services;

  /// What the phone just asked the TV to play, shown as starting until the
  /// TV's player opens.
  final String? starting;
  @override
  State<RemoteNowPlaying> createState() => _RemoteNowPlayingState();
}

class _RemoteNowPlayingState extends State<RemoteNowPlaying> {
  String? error;

  /// The title sent to the TV while its player has not opened yet.
  String? starting;
  Timer? startingTimer;

  RemoteLink? get link => widget.services.remoteLink.value;

  @override
  void initState() {
    super.initState();
    // The remote is held like a phone, never turned sideways.
    ScreenOrientation.lockUpright();
    starting = widget.starting;
    if (starting != null) {
      // A title the TV could not find leaves the TV showing why; the phone
      // stops saying it is starting after a while.
      startingTimer = Timer(const Duration(seconds: 60), () {
        if (mounted) setState(() => starting = null);
      });
    }
  }

  @override
  void dispose() {
    startingTimer?.cancel();
    ScreenOrientation.release();
    super.dispose();
  }

  Future<void> send(String action, {Json args = const {}}) async {
    final current = link;
    if (current == null) return;
    try {
      await current.send(action, args: args);
      if (mounted && error != null) setState(() => error = null);
    } catch (e) {
      if (mounted) setState(() => error = errorMessage(e));
    }
  }

  Future<void> menu(RemoteLink current) async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: panel,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              key: const Key('remote-disconnect'),
              leading: const Icon(LucideIcons.unplug),
              title: const Text('Disconnect'),
              onTap: () => Navigator.pop(sheet, 'leave'),
            ),
            ListTile(
              key: const Key('remote-forget'),
              leading: const Icon(LucideIcons.trash2),
              title: Text('Forget ${current.tv.name}'),
              onTap: () => Navigator.pop(sheet, 'forget'),
            ),
          ],
        ),
      ),
    );
    if (choice == null || !mounted) return;
    if (choice == 'forget') {
      await widget.services.tvRemote.forget(current.tv.id);
    }
    await widget.services.leaveTV();
    if (mounted) Navigator.maybePop(context);
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: widget.services.remoteLink,
    builder: (context, current, _) {
      if (current == null) {
        return Scaffold(
          appBar: AppBar(),
          body: Center(
            child: Text('Not controlling a TV', style: uiStyle(context)),
          ),
        );
      }
      return ListenableBuilder(
        listenable: current,
        builder: (context, _) => page(current, current.status),
      );
    },
  );

  Widget page(RemoteLink current, Json status) {
    final visible = remoteVisible(widget.services, status),
        playing = status['has_player'] == true;
    if (playing && starting != null) {
      starting = null;
      startingTimer?.cancel();
    }
    return NowPlaying(
      status: status,
      device: current.tv.name,
      visible: visible,
      problem: error ?? current.error,
      idle: playing ? null : idle(current),
      send: send,
      header: NowPlayingBar(
        leading: IconButton(
          tooltip: 'Close',
          icon: const Icon(LucideIcons.chevronDown, color: fgBright),
          onPressed: () => Navigator.maybePop(context),
        ),
        icon: LucideIcons.monitorPlay,
        device: current.tv.name,
        state: remoteStateText(current),
        good: current.live && !current.away,
        onMore: () => menu(current),
      ),
    );
  }

  Widget idle(RemoteLink current) {
    final sent = current.live ? starting : null;
    return Padding(
      padding: const EdgeInsets.only(top: 120),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Icon(
            current.live ? LucideIcons.monitorPlay : LucideIcons.wifiOff,
            size: 48,
            color: muted,
          ),
          const SizedBox(height: 16),
          Text(
            sent != null
                ? 'Starting on ${current.tv.name}'
                : current.live
                ? 'Nothing is playing on ${current.tv.name}'
                : remoteStateText(current),
            key: const Key('remote-idle'),
            textAlign: TextAlign.center,
            style: uiStyle(context, size: 20, weight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          if (sent != null) ...[
            Text(
              sent,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: uiStyle(context, color: muted),
            ),
            const SizedBox(height: 16),
            WorkingLine(label: 'Starting on ${current.tv.name}'),
          ] else
            Text(
              'Pick something on this phone and choose Play on, or start '
              'it on ${current.tv.name}. Its controls show up here.',
              textAlign: TextAlign.center,
              style: uiStyle(context, color: muted),
            ),
        ],
      ),
    );
  }
}

/// The bar above the phone's tabs while a TV this phone controls plays
/// something: art, title, connection and play/pause. Tap opens the full
/// remote.
class RemoteMiniBar extends StatelessWidget {
  const RemoteMiniBar({super.key, required this.services, required this.link});
  final AppServices services;
  final RemoteLink link;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: link,
    builder: (context, _) {
      final status = link.status,
          visible = remoteVisible(services, status),
          cover = visible ? '${status['cover'] ?? ''}' : '',
          duration = number(status['duration']),
          playing = status['playing'] == true;
      final title = visible
          ? [
              '${status['title'] ?? ''}',
              if (remoteEpisode(status) > 0) 'Ep ${remoteEpisode(status)}',
            ].where((s) => s.isNotEmpty).join(' · ')
          : 'Playing on ${link.tv.name}';
      return Material(
        key: const Key('remote-mini-bar'),
        color: panelRaised,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(KageRadius.panel),
          side: const BorderSide(color: line),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => Navigator.push(
            context,
            OtakaseRoute<void>(
              builder: (_) => RemoteNowPlaying(services: services),
            ),
          ),
          child: Stack(
            children: [
              Padding(
                padding: const EdgeInsets.all(8),
                child: Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(KageRadius.thumb),
                      child: SizedBox(
                        width: 36,
                        height: 50,
                        child: cover.isEmpty
                            ? const ColoredBox(
                                color: panel,
                                child: Icon(LucideIcons.tv, color: muted),
                              )
                            : CoverImage(cover, width: 36, height: 50),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: uiStyle(
                              context,
                              size: 15,
                              weight: FontWeight.w600,
                              color: fgBright,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            link.live && !link.away
                                ? link.tv.name
                                : '${link.tv.name} · ${remoteStateText(link)}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: uiStyle(
                              context,
                              size: 12,
                              color: link.live && !link.away ? muted : warn,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton.filled(
                      key: const Key('remote-mini-play'),
                      style: IconButton.styleFrom(
                        backgroundColor: context.accent,
                        foregroundColor: bgDeep,
                      ),
                      tooltip: playing ? 'Pause' : 'Play',
                      icon: Icon(
                        playing ? LucideIcons.pause : LucideIcons.play,
                      ),
                      onPressed: () => unawaited(
                        link
                            .send(playing ? 'pause' : 'play')
                            .catchError((Object _) {}),
                      ),
                    ),
                  ],
                ),
              ),
              if (duration > 0)
                Positioned(
                  left: 12,
                  right: 12,
                  bottom: 0,
                  height: 2,
                  child: LinearProgressIndicator(
                    value: (number(status['position']) / duration).clamp(0, 1),
                    color: context.accent,
                    backgroundColor: trackRest,
                  ),
                ),
            ],
          ),
        ),
      );
    },
  );
}
