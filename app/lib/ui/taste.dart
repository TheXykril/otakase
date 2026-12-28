import 'package:flutter/material.dart';

import '../data/app_log.dart';
import '../data/models.dart';
import '../data/movies.dart';
import '../data/search_filters.dart';
import '../data/trakt.dart';
import '../services.dart';
import 'components.dart';
import 'movies_pages.dart';
import '../words/words.dart';

/// Genres a new profile picks from. AniList and Trakt both know them, but
/// for Slice of Life.
const _genres = [
  'Action',
  'Adventure',
  'Fantasy',
  'Sci-Fi',
  'Romance',
  'Comedy',
  'Drama',
  'Mystery',
  'Horror',
  'Thriller',
];

/// The genres offered to someone who watches [content].
List<String> tasteGenres(ContentMode content) => [
  ..._genres,
  ...content == ContentMode.movies
      ? ['Crime', 'Family']
      : ['Slice of Life', 'Sports'],
];

String _cover(Anime a) => a.coverLarge.isNotEmpty ? a.coverLarge : a.cover;

Future<T> _or<T>(T otherwise, Future<T> Function() load) async {
  try {
    return await load();
  } catch (caught) {
    logCaught('taste', caught);
    return otherwise;
  }
}

Future<List<MediaTitle>> _films(AppServices services) => _or(
  const [],
  () async => dealt((await shelvesOf(services).load()).values.toList()),
);

/// Covers for the wall behind the first start: anime, films and series
/// people watch now. Empty while offline.
Future<List<String>> wallCovers(AppServices services) async {
  final (home, films) = await (
    _or(const HomeData(), () => services.catalog.home(adult: false)),
    _films(services),
  ).wait;
  return dealt([
    [...home.trending, ...home.season].map(_cover).toList(),
    [for (final t in films) t.poster],
  ]).where((url) => url.isNotEmpty).toSet().toList();
}

/// A well-known cover for each genre of [content], none of them twice.
Future<Map<String, String>> genreCovers(
  AppServices services,
  ContentMode content,
) async {
  final genres = tasteGenres(content);
  final (shows, films) = await (
    _or(
      const <String, List<Anime>>{},
      () async => content == ContentMode.movies
          ? const {}
          : await services.catalog.popularByGenre(genres),
    ),
    content == ContentMode.anime
        ? Future.value(const <MediaTitle>[])
        : _films(services),
  ).wait;
  final covers = <String, String>{};
  for (final (i, genre) in genres.indexed) {
    final anime = (shows[genre] ?? const <Anime>[]).map(_cover);
    final posters = films
        .where((t) => categoriesOf([genre]).any((c) => c.holds(t)))
        .map((t) => t.poster);
    // Both kinds take turns where both are wanted.
    final choice = i.isEven ? [...anime, ...posters] : [...posters, ...anime];
    covers[genre] = choice.firstWhere(
      (url) => url.isNotEmpty && !covers.containsValue(url),
      orElse: () => '',
    );
  }
  return covers;
}

/// What is trending in the genres the profile likes: anime, films and series
/// taking turns, as far as it shows them. Empty when it picked none.
Future<List<Anime>> pickedForYou(AppServices services) async {
  final genres = services.store.strings('Genres');
  if (genres.isEmpty) return const [];
  final content = contentModeOf(services.store);
  final (shows, films) = await (
    content == ContentMode.movies
        ? Future.value(const <Anime>[])
        : _or(const <Anime>[], () => services.catalog.picks(genres)),
    content == ContentMode.anime
        ? Future.value(const <MediaTitle>[])
        : _or(const <MediaTitle>[], () => shelvesOf(services).picks(genres)),
  ).wait;
  final cards = titleCardsOf(services);
  return dealt([
    [
      for (final a in shows)
        if (!a.isAdult) a,
    ],
    [for (final t in films) cards.card(t)],
  ]);
}

/// Home's row of them, less what is on Home already.
class PickedRow extends StatelessWidget {
  const PickedRow({
    super.key,
    required this.items,
    required this.isTV,
    required this.onOpen,
    this.known = const {},
  });
  final List<Anime> items;
  final bool isTV;
  final ValueChanged<Anime> onOpen;

  /// Keys of what the rows around it show.
  final Set<String> known;

  static List<Anime> fresh(List<Anime> items, Set<String> known) => [
    for (final a in items)
      if (!known.contains(a.key) && !known.contains('mal:${a.malId}')) a,
  ];

  @override
  Widget build(BuildContext context) => PosterRow(
    title: tr('Picked for you'),
    kanji: '選',
    items: fresh(items, known).take(20).toList(),
    isTV: isTV,
    onOpen: onOpen,
  );
}
