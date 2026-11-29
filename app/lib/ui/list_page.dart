import 'package:flutter/material.dart';

import '../data/models.dart';
import '../data/movies.dart' show ContentMode;
import '../desktop/desktop_core.dart' show isDesktop;
import '../services.dart';
import 'components.dart';
import 'home_page.dart' show AccountBlock;
import 'movies_pages.dart' show titleCardsOf;

/// The List tab: everything on your lists, a category at a time, where Home
/// only shows a shelf of it.
class ListPage extends StatelessWidget {
  const ListPage({
    super.key,
    required this.services,
    required this.isTV,
    required this.content,
    required this.onOpen,
    required this.onAccounts,
  });
  final AppServices services;
  final bool isTV;
  final ContentMode content;
  final void Function(Anime) onOpen;
  final VoidCallback onAccounts;

  @override
  Widget build(BuildContext context) {
    final s = services;
    final side = isTV ? 48.0 : 20.0;
    final anime = content != ContentMode.movies;
    final titles = content != ContentMode.anime;
    final configured = ['AniList', 'MAL'].where(s.auth.signedIn).toList();
    final combined = s.auth.signedIn('AniList') && s.auth.signedIn('MAL');
    final lists = combined ? ['AniList'] : configured;
    final local = s.store.localList('PLANNING');
    final watchlist = titles && s.trakt.signedIn ? s.movies.watchlist : null;
    final cards = titleCardsOf(s);
    final nothing =
        (!anime || (lists.isEmpty && local.isEmpty)) &&
        (watchlist == null || watchlist.isEmpty);

    Widget grid(String key, List<Anime> items) => LayoutBuilder(
      builder: (context, box) {
        final gap = isTV ? 26.0 : 12.0;
        final inner = box.maxWidth - side * 2;
        final target = isTV || isDesktop ? 180.0 : 110.0;
        var columns = ((inner + gap) / (target + gap)).floor();
        if (columns < 3) columns = 3;
        final width = (inner - gap * (columns - 1)) / columns;
        return Padding(
          padding: EdgeInsets.fromLTRB(side, 15, side, 8),
          child: Wrap(
            spacing: gap,
            runSpacing: isTV ? 26 : 16,
            children: [
              for (final a in items)
                PosterCard(
                  key: ValueKey('$key-${a.key}'),
                  anime: a,
                  cropped: true,
                  width: width,
                  isTV: isTV,
                  onOpen: () => onOpen(a),
                ),
            ],
          ),
        );
      },
    );

    Widget heading(String text) => Padding(
      padding: EdgeInsets.fromLTRB(side, 28, side, 0),
      child: SectionLabel(text),
    );

    return ListView(
      key: const PageStorageKey('list-scroll'),
      padding: EdgeInsets.only(top: 12, bottom: contentBottom(context)),
      children: [
        Padding(
          padding: EdgeInsets.symmetric(horizontal: side),
          child: const PageHeading('Your list', '録'),
        ),
        if (anime)
          for (final service in lists)
            AccountBlock(
              key: ValueKey('list-$service-$combined'),
              service: service,
              combineTrackers: combined,
              services: s,
              isTV: isTV,
              onOpen: onOpen,
              grid: true,
            ),
        if (anime && lists.isEmpty && local.isNotEmpty) ...[
          heading('Plan to watch'),
          grid('list-local', local),
        ],
        if (watchlist != null && watchlist.isNotEmpty) ...[
          heading('Movies & shows watchlist'),
          grid('list-watchlist', [for (final t in watchlist) cards.card(t)]),
        ],
        if (nothing)
          Padding(
            padding: EdgeInsets.fromLTRB(side, 16, side, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  titles && !anime
                      ? 'Link Trakt to see your movies and shows watchlist here.'
                      : 'Link AniList or MAL to see everything you watch, plan, finished or dropped here. Shows you add to your list on this device show up here too.',
                  style: uiStyle(context, color: muted),
                ),
                const SizedBox(height: 16),
                AppButton(
                  key: const Key('list-accounts'),
                  label: 'Accounts',
                  isTV: isTV,
                  onPressed: onAccounts,
                ),
              ],
            ),
          ),
      ],
    );
  }
}
