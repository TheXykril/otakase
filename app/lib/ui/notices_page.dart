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
import 'settings.dart' show openSettings;
import 'show_page.dart';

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
              decoration: const BoxDecoration(
                color: shu,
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
          await openSettings(
            context,
            services,
            widget.isTV,
            section: 'About & updates',
          );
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
    appBar: AppBar(
      leading: const AppBackButton(),
      title: const Text('Notifications'),
      actions: [
        TopBarEnd(isTV: widget.isTV),
        const SizedBox(width: 16),
      ],
    ),
    body: ListenableBuilder(
      listenable: notices,
      builder: (context, _) {
        final items = notices.items;
        if (items.isEmpty) {
          return const EmptyState(
            message: 'News about Otakase and new versions appear here.',
          );
        }
        return ListView.separated(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 32),
          itemCount: items.length,
          separatorBuilder: (_, _) => const SizedBox(height: 12),
          itemBuilder: (context, i) => card(items[i], first: i == 0),
        );
      },
    ),
  );

  Widget card(Notice n, {required bool first}) {
    final label = n.action['label'] as String? ?? '';
    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Text(
                n.title,
                style: uiStyle(context, weight: FontWeight.w600),
              ),
            ),
            if (fresh.contains(n.id))
              Padding(
                padding: const EdgeInsets.only(left: 12, top: 2),
                child: Text(
                  'New',
                  style: uiStyle(context, size: 14, color: accentText),
                ),
              ),
          ],
        ),
        if (n.text.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(n.text, style: uiStyle(context, color: muted)),
        ],
        const SizedBox(height: 8),
        Text(
          [
            MaterialLocalizations.of(context).formatMediumDate(n.sent),
            if (label.isNotEmpty) label,
          ].join(' · '),
          style: uiStyle(
            context,
            size: 14,
            color: label.isEmpty ? muted : accentText,
          ),
        ),
      ],
    );
    return FocusBox(
      key: ValueKey('notice-${n.id}'),
      isTV: widget.isTV,
      autofocus: first && widget.isTV,
      radius: KageRadius.tile,
      // Focusable without a button too, so a remote can scroll past it.
      onPressed: () => unawaited(act(n)),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: panel,
          border: Border.all(color: line),
          borderRadius: BorderRadius.circular(KageRadius.tile),
        ),
        child: body,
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
