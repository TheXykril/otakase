import 'dart:async';

import 'package:flutter/material.dart';

import '../data/models.dart';
import '../data/trakt.dart';
import '../data/tv_remote.dart';
import '../services.dart';
import 'components.dart';
import 'movies_pages.dart';
import 'show_page.dart';
import '../words/words.dart';

/// On the phone: the TV this phone controls finished a show or film and
/// offers where to go next. The same picks show here; one opens on the
/// phone, where Play on sends it to the TV. The sheet closes once the TV
/// moves on.
Future<void> showTVEndPicks(
  BuildContext context,
  AppServices services,
  RemoteLink link,
  Map end,
) async {
  if (end['adult'] == true && !services.store.adultAllowed) return;
  final picks = [
    for (final p in end['picks'] as List? ?? const [])
      if (p is Map) p.cast<String, dynamic>(),
  ];
  if (picks.isEmpty) return;
  final chosen = await showModalBottomSheet<Json>(
    context: context,
    backgroundColor: panel,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (_) => RemoteEndPicks(link: link, end: end, picks: picks),
  );
  if (chosen == null || !context.mounted) return;
  final page = chosen['title'] is Map
      ? TitlePage(
          services: services,
          title: MediaTitle.fromJson(
            (chosen['title'] as Map).cast<String, dynamic>(),
          ),
          isTV: false,
        )
      : ShowPage(
          services: services,
          anime: Anime(
            id: number(chosen['anilist_id']),
            title: '${chosen['name'] ?? ''}',
            cover: '${chosen['cover'] ?? ''}',
          ),
          isTV: false,
        );
  unawaited(
    Navigator.of(context).push(OtakaseRoute<void>(builder: (_) => page)),
  );
}

class RemoteEndPicks extends StatefulWidget {
  const RemoteEndPicks({
    super.key,
    required this.link,
    required this.end,
    required this.picks,
  });
  final RemoteLink link;
  final Map end;
  final List<Json> picks;
  @override
  State<RemoteEndPicks> createState() => _RemoteEndPicksState();
}

class _RemoteEndPicksState extends State<RemoteEndPicks> {
  bool closed = false;

  @override
  void initState() {
    super.initState();
    widget.link.addListener(check);
  }

  /// The TV left its end screen: the picks go too.
  void check() {
    final end = widget.link.status['end'];
    if (end is Map && end['id'] == widget.end['id']) return;
    close();
  }

  void close([Json? pick]) {
    if (closed || !mounted || ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    closed = true;
    Navigator.of(context).pop(pick);
  }

  @override
  void dispose() {
    widget.link.removeListener(check);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    child: ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * .8,
      ),
      child: ListView(
        key: const Key('remote-end-picks'),
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text(
              '${widget.end['heading'] ?? tr('Where to next?')}',
              style: uiStyle(
                context,
                size: 20,
                weight: FontWeight.w700,
                color: fgBright,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 4, 4, 12),
            child: Text(
              tr(
                'You finished {title} on {name}. Open one here, then Play on.',
                {
                  'title': widget.end['title'] ?? '',
                  'name': widget.link.tv.name,
                },
              ),
              style: uiStyle(context, color: muted),
            ),
          ),
          for (final (i, p) in widget.picks.indexed)
            ListTile(
              key: Key('remote-end-pick-$i'),
              contentPadding: const EdgeInsets.symmetric(horizontal: 4),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(KageRadius.tile),
              ),
              leading: ClipRRect(
                borderRadius: BorderRadius.circular(KageRadius.sm),
                child: SizedBox(
                  width: 40,
                  height: 56,
                  child: '${p['cover'] ?? ''}'.isEmpty
                      ? const ColoredBox(color: panelRaised)
                      : CoverImage('${p['cover']}', width: 40, height: 56),
                ),
              ),
              title: Text(
                '${p['name'] ?? ''}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: uiStyle(
                  context,
                  weight: FontWeight.w600,
                  color: fgBright,
                ),
              ),
              subtitle: Text(
                '${p['note'] ?? ''}',
                style: uiStyle(context, size: 13, color: muted),
              ),
              onTap: () => close(p),
            ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  key: const Key('remote-end-done'),
                  onPressed: () {
                    unawaited(widget.link.send('stop').catchError((_) {}));
                    close();
                  },
                  child: Text(
                    tr('Close player on {name}', {'name': widget.link.tv.name}),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}
