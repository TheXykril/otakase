import 'dart:async';

import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../core.dart';
import '../data/discord.dart' show DiscordService;
import '../data/episode_alerts.dart';
import '../data/models.dart';
import '../data/notices.dart';
import '../data/release_notes.dart';
import '../desktop/desktop_core.dart';
import '../services.dart';
import 'community_page.dart'
    show communityMessage, fromDiscordLink, openFromDiscord;
import 'components.dart';
import 'top_line.dart';
import 'episode_out.dart';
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
    listenable: services.news,
    builder: (context, _) {
      final unread = services.newsUnread;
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

/// Every notification still listed and every episode that came out lately:
/// what is new first, then the rest of the week, then what is older. Opening
/// it reads them all.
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
  DiscordService get discord => widget.services.discord;
  late final inbox = widget.services.news;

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

  /// The row that says this device has a new version.
  static const _updated = 'updated';

  void read() {
    if (!mounted) return;
    final unread = [
      for (final n in notices.items)
        if (!notices.isRead(n)) n.id,
      for (final e in episodes.fresh) e.id,
      if (notices.updatedUnread) _updated,
      for (final item in discord.fresh) _discordId(item),
    ];
    if (unread.isEmpty) return;
    setState(() => fresh.addAll(unread));
    unawaited(notices.markAllRead());
    episodes.markRead();
    unawaited(discord.markInboxRead());
  }

  static String _discordId(Json item) => 'discord ${item['id']}';

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: PageBar(isTV: widget.isTV),
    body: ListenableBuilder(
      listenable: inbox,
      builder: (context, _) {
        final items =
            [
              for (final n in notices.items)
                (id: n.id, at: n.sent, row: () => message(n)),
              for (final e in episodes.out)
                (id: e.id, at: e.aired, row: () => episode(e)),
              for (final item in discord.inbox)
                (
                  id: _discordId(item),
                  at: DateTime.fromMillisecondsSinceEpoch(number(item['at'])),
                  row: () => sent(item),
                ),
              if (notices.updated case final at?)
                (id: _updated, at: at, row: updated),
            ]..sort((a, b) {
              final one = fresh.contains(a.id), other = fresh.contains(b.id);
              return one == other ? b.at.compareTo(a.at) : (one ? -1 : 1);
            });
        final week = DateTime.now().subtract(const Duration(days: 7));
        final groups = [
          for (final i in items)
            fresh.contains(i.id)
                ? tr('New')
                : i.at.isAfter(week)
                ? tr('Earlier this week')
                : tr('Earlier'),
        ];
        return ListView(
          padding: pagePadding(context),
          children: [
            PageHeading(tr('Notifications'), '鈴'),
            if (items.isEmpty)
              EmptyState(
                message: tr(
                  'New episodes, news about Otakase and new versions '
                  'appear here.',
                ),
              ),
            for (final (i, item) in items.indexed) ...[
              if (i == 0 || groups[i - 1] != groups[i])
                Padding(
                  padding: const EdgeInsets.only(
                    top: KageSpace.s5,
                    bottom: KageSpace.s3,
                  ),
                  child: SectionLabel(groups[i]),
                ),
              Padding(
                padding: const EdgeInsets.only(bottom: 5),
                child: FrameOutdent(
                  child: row(item.id, item.row(), first: i == 0),
                ),
              ),
            ],
          ],
        );
      },
    ),
  );

  /// Focusable without a button too, so a remote can scroll past it.
  Widget row(String id, _Row row, {required bool first}) => FocusBox(
    key: ValueKey('notice-$id'),
    isTV: widget.isTV,
    autofocus: first && widget.isTV,
    radius: KageRadius.spine,
    onPressed: row.onPressed,
    child: row.book,
  );

  static Icon get _more =>
      Icon(LucideIcons.chevronRight, size: 22, color: muted);

  /// A lying book with a kanji on its band, which is red while it is new.
  _Row book(
    String id, {
    required String kanji,
    required String title,
    required String text,
    required VoidCallback onPressed,
    bool leads = true,
  }) {
    final isNew = fresh.contains(id);
    return (
      onPressed: onPressed,
      book: BookTile(
        isTV: widget.isTV,
        lines: 12,
        color: isNew ? selectedPanel : panel,
        bandColor: isNew ? context.accent : panelRaised,
        edge: isNew ? sealGold : lineStrong,
        band: KanjiMark(
          kanji,
          size: widget.isTV ? 34 : 30,
          color: isNew ? bgDeep : muted,
        ),
        title: title,
        caption: text,
        trailing: leads ? _more : null,
      ),
    );
  }

  _Row message(Notice n) => book(
    n.id,
    kanji: noticeKanji(n),
    title: trHeard(n.title),
    text: n.action['kind'] == 'update' ? tr('See what is new') : n.text,
    leads: n.action.isNotEmpty,
    onPressed: () =>
        unawaited(actOnNotice(context, widget.services, n, isTV: widget.isTV)),
  );

  _Row sent(Json item) {
    final title =
        (item['imdb'] as String? ?? '').isNotEmpty ||
        number(item['anilist_id']) > 0;
    return book(
      _discordId(item),
      kanji: '話',
      title: item['title'] as String? ?? tr('From Discord'),
      text: switch (DiscordService.words(item)) {
        '' => tr('From Discord'),
        final words => words,
      },
      leads: title || fromDiscordLink(item) != null,
      onPressed: () => unawaited(
        openFromDiscord(context, widget.services, item, isTV: widget.isTV),
      ),
    );
  }

  _Row updated() => book(
    _updated,
    kanji: '版',
    title: tr('New in Otakase {name}', {'name': notices.version}),
    text: [
      for (final group in releaseNotes(notices.changes))
        for (final note in group.notes)
          if (note.title.isNotEmpty) note.title,
    ].take(3).join(' '),
    onPressed: () => unawaited(
      openSubPage<void>(
        context,
        WhatsNewPage(
          version: notices.version,
          notes: notices.changes,
          isTV: widget.isTV,
        ),
        isTV: widget.isTV,
        label: tr("What's new"),
      ),
    ),
  );

  _Row episode(EpisodeOut e) {
    final isNew = fresh.contains(e.id), wide = e.wide.isNotEmpty;
    final height = isNew ? 92.0 : 72.0;
    final width = !wide
        ? height * .7
        : tightActions(context)
        ? 92.0
        : height * 1.54;
    return (
      onPressed: () => unawaited(
        openEpisodeOut(context, widget.services, e, isTV: widget.isTV),
      ),
      book: BookTile(
        isTV: widget.isTV,
        color: isNew ? selectedPanel : panel,
        edge: isNew ? sealGold : lineStrong,
        height: height,
        bandWidth: width,
        bandColor: bgDeep,
        // More words make the book taller, and the picture with it.
        band: SizedBox.expand(
          child: FittedBox(
            fit: BoxFit.cover,
            clipBehavior: Clip.hardEdge,
            child: CoverImage(
              wide ? e.wide : e.cover,
              width: width,
              height: height,
              banner: wide,
            ),
          ),
        ),
        title: e.title,
        caption: e.words,
        trailing: e.watched
            ? const WatchedStamp(size: 30)
            : widget.isTV && !isDesktop
            ? _more
            : IconButton(
                key: ValueKey('notice-play-${e.id}'),
                tooltip: tr('Play {title}', {'title': e.title}),
                icon: Icon(LucideIcons.play, color: context.accentText),
                onPressed: () => unawaited(
                  playEpisodeOut(
                    context,
                    widget.services,
                    e,
                    isTV: widget.isTV,
                  ),
                ),
              ),
      ),
    );
  }
}

typedef _Row = ({Widget book, VoidCallback onPressed});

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
