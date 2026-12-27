import 'package:flutter/material.dart';

import '../data/models.dart';
import '../data/movies.dart' show ContentMode;
import '../data/trakt.dart' show MediaTitle;
import '../services.dart';
import '../words/words.dart';
import 'components.dart';
import 'movies_pages.dart' show shelvesOf, titleCardsOf;

/// The end of Home for somebody without AniList or MyAnimeList: what there is
/// to find, and what to do when it did not come.
class DiscoveryHome extends StatelessWidget {
  const DiscoveryHome({
    super.key,
    required this.services,
    required this.content,
    required this.data,
    required this.titles,
    required this.error,
    required this.busy,
    required this.isTV,
    required this.onRetry,
    required this.onOpen,
    this.rows = true,
    this.known = const {},
  });
  final AppServices services;

  /// What the profile shows.
  final ContentMode content;
  final HomeData? data;

  /// The lists of films and series, by name.
  final Map<String, List<MediaTitle>> titles;
  final String? error;
  final bool busy, isTV;

  /// Whether there is more to find here than the rows above it.
  final bool rows;

  /// Keys of what Home has further up.
  final Set<String> known;
  final VoidCallback onRetry;
  final ValueChanged<Anime> onOpen;

  @override
  Widget build(BuildContext context) {
    final anime = content != ContentMode.movies;
    final films = content != ContentMode.anime;
    List<Anime> shown(Iterable<Anime> items) => services.availability.visible([
      for (final a in items)
        if (!a.isAdult && !known.contains(a.key)) a,
    ]);
    Widget row(
      String title,
      String kanji,
      Iterable<Anime> items, {
      String? Function(Anime)? captions,
    }) => PosterRow(
      title: title,
      kanji: kanji,
      items: shown(items),
      isTV: isTV,
      onOpen: onOpen,
      captions: captions,
    );
    final cards = titleCardsOf(services);
    Widget titleRow(String name, String kanji) =>
        row(tr(name), kanji, (titles[name] ?? const []).map(cards.card));
    final recent = <String, Airing>{};
    for (final airing in data?.recent ?? <Airing>[]) {
      recent.putIfAbsent(airing.anime.key, () => airing);
    }
    final nothing =
        !busy &&
        error == null &&
        titles.values.every((r) => r.isEmpty) &&
        (!anime ||
            (data?.trending ?? const []).isEmpty &&
                (data?.season ?? const []).isEmpty &&
                recent.isEmpty);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (error case final message?)
          FailureView(message: message, onRetry: onRetry, isTV: isTV)
        else if (!anime && shelvesOf(services).partialFailure)
          FailureView(
            message: tr(
              'Some movie and show lists could not be loaded. Available titles are still shown.',
            ),
            onRetry: onRetry,
            isTV: isTV,
          ),
        if (nothing)
          EmptyState(
            message: anime
                ? tr(
                    'No featured anime right now. Search for a title to start watching.',
                  )
                : tr('No movies or shows to display right now.'),
            action: AppButton(
              label: tr('Retry'),
              onPressed: onRetry,
              isTV: isTV,
            ),
          ),
        if (rows) ...[
          if (anime) ...[
            if (films) ...[
              titleRow('Trending movies', '映'),
              titleRow('Trending shows', '劇'),
            ],
            row(tr('Popular this season'), '季', data?.season ?? const []),
          ],
          if (films) ...[
            titleRow('Popular movies', '映'),
            titleRow('Popular shows', '劇'),
          ],
          if (!anime) titleRow('Most watched this week', '観'),
          if (anime)
            row(
              tr('Recently aired'),
              '新',
              recent.values.map((e) => e.anime),
              captions: (a) =>
                  tr('Episode {episode}', {'episode': recent[a.key]!.episode}),
            ),
        ],
      ],
    );
  }
}
