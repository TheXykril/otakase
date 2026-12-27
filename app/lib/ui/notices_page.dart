import 'dart:async';

import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../core.dart';
import '../data/episode_alerts.dart';
import '../data/models.dart';
import '../data/notices.dart';
import '../desktop/desktop_core.dart';
import '../services.dart';
import 'community_page.dart' show communityMessage;
import 'components.dart';
import 'device_status.dart';
import 'show_page.dart';
import 'update_page.dart';
import '../words/words.dart';

Future<void> openNotices(
  BuildContext context,
  AppServices services,
  bool isTV,
) => openSubPage<void>(
  context,
  NoticesPage(services: services, isTV: isTV),
  isTV: isTV,
  label: tr('Notifications'),
);

/// The bell with a dot while something in the inbox is unread.
class NoticeBell extends StatelessWidget {
  const NoticeBell({super.key, required this.services, this.color, this.size});
  final AppServices services;
  final Color? color;
  final double? size;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([services.notices, services.episodeAlerts]),
    builder: (context, _) {
      final unread = services.notices.unread + services.episodeAlerts.unread;
      return Stack(
        clipBehavior: Clip.none,
        children: [
          Icon(
            LucideIcons.bell,
            size: size,
            color: color,
            semanticLabel: unread == 0
                ? tr('Notifications')
                : tr('Notifications, {unread} new', {'unread': unread}),
          ),
          if (unread > 0)
            Positioned(
              key: const Key('notice-dot'),
              top: -2,
              right: -2,
              child: Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: context.accent,
                  shape: BoxShape.circle,
                ),
              ),
            ),
        ],
      );
    },
  );
}

/// The kanji a notification is told by.
String noticeKanji(Notice n) => switch (n.action['kind']) {
  'update' => '版',
  'show' => '続',
  _ => '報',
};

/// Does what the button of [n] says.
Future<void> actOnNotice(
  BuildContext context,
  AppServices services,
  Notice n, {
  required bool isTV,
}) async {
  try {
    switch (n.action['kind']) {
      case 'update':
        await openUpdate(context, services, isTV);
      case 'show' when number(n.action['anilist_id']) > 0:
        await _openShow(
          context,
          services,
          Anime(id: number(n.action['anilist_id']), title: n.title),
          isTV: isTV,
        );
      case 'link':
        final uri = Uri.tryParse(n.action['url'] as String? ?? '');
        if (uri == null || uri.scheme != 'https') return;
        // A TV has no browser to speak of: a phone opens the link.
        if (isTV && !isDesktop) {
          await showLinkCode(context, uri);
        } else {
          await services.auth.launch(uri);
        }
    }
  } catch (e) {
    if (context.mounted) communityMessage(context, errorMessage(e));
  }
}

Future<void> _openShow(
  BuildContext context,
  AppServices services,
  Anime anime, {
  required bool isTV,
}) => Navigator.push(
  context,
  OtakaseRoute<void>(
    builder: (_) => ShowPage(services: services, anime: anime, isTV: isTV),
  ),
);

/// Every notification still listed and every new episode nobody watched yet,
/// newest first. Opening it reads them all.
class NoticesPage extends StatefulWidget {
  const NoticesPage({super.key, required this.services, required this.isTV});
  final AppServices services;
  final bool isTV;
  @override
  State<NoticesPage> createState() => _NoticesPageState();
}

class _NoticesPageState extends State<NoticesPage> {
  Notices get notices => widget.services.notices;
  EpisodeAlerts get episodes => widget.services.episodeAlerts;
  late final inbox = Listenable.merge([notices, episodes]);

  /// What was new when the page opened keeps its mark while it is open.
  final fresh = <String>{};

  @override
  void initState() {
    super.initState();
    inbox.addListener(read);
    WidgetsBinding.instance.addPostFrameCallback((_) => read());
    if (noticesEnabled) unawaited(notices.refresh());
  }

  @override
  void dispose() {
    inbox.removeListener(read);
    super.dispose();
  }

  void read() {
    if (!mounted) return;
    final unread = [
      for (final n in notices.items)
        if (!notices.isRead(n)) n.id,
      for (final e in episodes.out)
        if (!e.read) e.id,
    ];
    if (unread.isEmpty) return;
    setState(() => fresh.addAll(unread));
    unawaited(notices.markAllRead());
    episodes.markRead();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: pageBar(isTV: widget.isTV),
    body: ListenableBuilder(
      listenable: inbox,
      builder: (context, _) {
        final items = [
          for (final n in notices.items)
            (n.sent, (bool first) => message(n, first: first)),
          for (final e in episodes.out)
            (e.aired, (bool first) => episode(e, first: first)),
        ]..sort((a, b) => b.$1.compareTo(a.$1));
        return ListView(
          padding: pagePadding(context),
          children: [
            PageHeading(tr('Notifications'), '鈴'),
            const SizedBox(height: 8),
            if (items.isEmpty)
              EmptyState(
                message: tr(
                  'New episodes, news about Otakase and new versions '
                  'appear here.',
                ),
              ),
            for (final (i, (_, tile)) in items.indexed) tile(i == 0),
          ],
        );
      },
    ),
  );

  Widget message(Notice n, {required bool first}) => card(
    n.id,
    band: (color) =>
        KanjiMark(noticeKanji(n), size: widget.isTV ? 34 : 30, color: color),
    title: n.title,
    text: n.text,
    at: n.sent,
    label: n.action['label'] as String? ?? '',
    first: first,
    onPressed: () =>
        unawaited(actOnNotice(context, widget.services, n, isTV: widget.isTV)),
  );

  Widget episode(EpisodeOut e, {required bool first}) => card(
    e.id,
    band: (_) => CoverImage(e.anime.cover, width: 64, height: 91),
    title: e.anime.title,
    text: tr('Episode {episode} is out', {'episode': e.episode}),
    at: e.aired,
    first: first,
    onPressed: () => unawaited(
      _openShow(context, widget.services, e.anime, isTV: widget.isTV),
    ),
  );

  /// One notification as a lying book, its band red while it is new.
  Widget card(
    String id, {
    required Widget Function(Color color) band,
    required String title,
    required String text,
    required DateTime at,
    required bool first,
    required VoidCallback onPressed,
    String label = '',
  }) {
    final isNew = fresh.contains(id);
    return Padding(
      padding: const EdgeInsets.only(bottom: 5),
      child: FrameOutdent(
        child: FocusBox(
          key: ValueKey('notice-$id'),
          isTV: widget.isTV,
          autofocus: first && widget.isTV,
          radius: KageRadius.spine,
          // Focusable without a button too, so a remote can scroll past it.
          onPressed: onPressed,
          child: BookTile(
            isTV: widget.isTV,
            lines: 12,
            bandColor: isNew ? context.accent : panelRaised,
            edge: isNew ? context.accent : lineStrong,
            band: band(isNew ? bgDeep : muted),
            title: title,
            caption: text,
            children: [
              const SizedBox(height: 6),
              Text(
                [
                  if (isNew) tr('New'),
                  MaterialLocalizations.of(context).formatMediumDate(at),
                  if (label.isNotEmpty) label,
                ].join(' · '),
                style: uiStyle(
                  context,
                  size: 15,
                  color: label.isEmpty ? muted : context.accentText,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A link as a code for the phone's camera.
Future<void> showLinkCode(BuildContext context, Uri uri) => showDialog<void>(
  context: context,
  builder: (c) => AlertDialog(
    title: Text(tr('Open on your phone')),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          color: Colors.white,
          width: 220,
          height: 220,
          child: QrImageView(data: uri.toString()),
        ),
        const SizedBox(height: 12),
        Text(uri.toString(), textAlign: TextAlign.center),
      ],
    ),
    actions: [
      TextButton(
        autofocus: true,
        onPressed: () => Navigator.pop(c),
        child: Text(tr('Close')),
      ),
    ],
  ),
);
