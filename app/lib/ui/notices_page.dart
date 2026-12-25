import 'dart:async';

import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../core.dart';
import '../data/models.dart';
import '../data/notices.dart';
import '../desktop/desktop_core.dart';
import '../services.dart';
import 'community_page.dart' show communityMessage;
import 'components.dart';
import 'device_status.dart';
import 'show_page.dart';
import 'update_page.dart';

Future<void> openNotices(
  BuildContext context,
  AppServices services,
  bool isTV,
) => openSubPage<void>(
  context,
  NoticesPage(services: services, isTV: isTV),
  isTV: isTV,
  label: 'Notifications',
);

/// The bell with a dot while something in the inbox is unread.
class NoticeBell extends StatelessWidget {
  const NoticeBell({super.key, required this.notices, this.color, this.size});
  final Notices notices;
  final Color? color;
  final double? size;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: notices,
    builder: (context, _) => Stack(
      clipBehavior: Clip.none,
      children: [
        Icon(
          LucideIcons.bell,
          size: size,
          color: color,
          semanticLabel: notices.unread == 0
              ? 'Notifications'
              : 'Notifications, ${notices.unread} new',
        ),
        if (notices.unread > 0)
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
    ),
  );
}

/// Every notification still listed, newest first. Opening it reads them all.
class NoticesPage extends StatefulWidget {
  const NoticesPage({super.key, required this.services, required this.isTV});
  final AppServices services;
  final bool isTV;
  @override
  State<NoticesPage> createState() => _NoticesPageState();
}

class _NoticesPageState extends State<NoticesPage> {
  Notices get notices => widget.services.notices;

  /// What was new when the page opened keeps its mark while it is open.
  final fresh = <String>{};

  @override
  void initState() {
    super.initState();
    notices.addListener(read);
    WidgetsBinding.instance.addPostFrameCallback((_) => read());
    if (noticesEnabled) unawaited(notices.refresh());
  }

  @override
  void dispose() {
    notices.removeListener(read);
    super.dispose();
  }

  void read() {
    if (!mounted) return;
    final unread = [
      for (final n in notices.items)
        if (!notices.isRead(n)) n.id,
    ];
    if (unread.isEmpty) return;
    setState(() => fresh.addAll(unread));
    unawaited(notices.markAllRead());
  }

  Future<void> act(Notice n) async {
    final services = widget.services;
    try {
      switch (n.action['kind']) {
        case 'update':
          await openUpdate(context, services, widget.isTV);
        case 'show' when number(n.action['anilist_id']) > 0:
          await Navigator.push(
            context,
            OtakaseRoute<void>(
              builder: (_) => ShowPage(
                services: services,
                anime: Anime(
                  id: number(n.action['anilist_id']),
                  title: n.title,
                ),
                isTV: widget.isTV,
              ),
            ),
          );
        case 'link':
          final uri = Uri.tryParse(n.action['url'] as String? ?? '');
          if (uri == null || uri.scheme != 'https') return;
          // A TV has no browser to speak of: a phone opens the link.
          if (widget.isTV && !isDesktop) {
            await showLinkCode(context, uri);
          } else {
            await services.auth.launch(uri);
          }
      }
    } catch (e) {
      if (mounted) communityMessage(context, errorMessage(e));
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: pageBar(isTV: widget.isTV),
    body: ListenableBuilder(
      listenable: notices,
      builder: (context, _) {
        final items = notices.items;
        return ListView(
          padding: pagePadding(context),
          children: [
            const PageHeading('Notifications', '鈴'),
            const SizedBox(height: 8),
            if (items.isEmpty)
              const EmptyState(
                message: 'News about Otakase and new versions appear here.',
              ),
            for (final (i, n) in items.indexed) card(n, first: i == 0),
          ],
        );
      },
    ),
  );

  /// One notification as a lying book, its band red while it is new.
  Widget card(Notice n, {required bool first}) {
    final label = n.action['label'] as String? ?? '';
    final isNew = fresh.contains(n.id);
    return Padding(
      padding: const EdgeInsets.only(bottom: 5),
      child: FrameOutdent(
        child: FocusBox(
          key: ValueKey('notice-${n.id}'),
          isTV: widget.isTV,
          autofocus: first && widget.isTV,
          radius: KageRadius.spine,
          // Focusable without a button too, so a remote can scroll past it.
          onPressed: () => unawaited(act(n)),
          child: BookTile(
            isTV: widget.isTV,
            lines: 12,
            bandColor: isNew ? context.accent : panelRaised,
            edge: isNew ? context.accent : lineStrong,
            band: KanjiMark(
              switch (n.action['kind']) {
                'update' => '版',
                'show' => '続',
                _ => '報',
              },
              size: widget.isTV ? 34 : 30,
              color: isNew ? bgDeep : muted,
            ),
            title: n.title,
            caption: n.text,
            children: [
              const SizedBox(height: 6),
              Text(
                [
                  if (isNew) 'New',
                  MaterialLocalizations.of(context).formatMediumDate(n.sent),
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
    title: const Text('Open on your phone'),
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
        child: const Text('Close'),
      ),
    ],
  ),
);
