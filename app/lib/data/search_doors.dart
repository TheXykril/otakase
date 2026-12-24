import 'dart:math';

import 'movies.dart';
import 'search.dart';
import 'search_filters.dart';
import 'store.dart';
import 'tracking.dart';

/// What a profile has finished and which categories it watches most, from its
/// lists, Trakt and the genres it picked.
class ViewingTaste {
  ViewingTaste(AppStore store, TrackingService tracking, this._movies)
    : _liked = categoriesOf(store.strings('Genres')) {
    for (final e in tracking.listed.map(normalizeTrackerEntry)) {
      if (e.status == 'COMPLETED' || e.status == 'REPEATING') {
        _finished.addAll([if (e.anime.id > 0) e.anime.id]);
        _finishedMal.addAll([if (e.anime.malId > 0) e.anime.malId]);
      }
      if (e.progress > 0) _genres.add(e.anime.genres);
    }
    for (final a in store.localList('COMPLETED')) {
      if (a.id > 0) _finished.add(a.id);
      if (a.malId > 0) _finishedMal.add(a.malId);
      _genres.add(a.genres);
    }
  }
  final MovieService _movies;
  final _finished = <int>{}, _finishedMal = <int>{};
  final _genres = <List<String>>[];

  /// What the profile said it likes. Each counts as one title watched, so a
  /// new profile has its own order from the start.
  final List<SearchCategory> _liked;

  bool finished(SearchHit hit) => switch (hit.anime) {
    null => _movies.completed(hit.title!),
    final a => _finished.contains(a.id) || _finishedMal.contains(a.malId),
  };

  /// The [count] categories most of what was watched is in. Lists carry no
  /// tags, so only a category that is a genre can be among them.
  List<String> favourites(int count) {
    final watched = {
      for (final c in searchCategories)
        c.name:
            (_liked.contains(c) ? 1 : 0) +
            _genres.where((g) => g.contains(c.genre)).length +
            _movies.started.where(c.holds).length,
    }..removeWhere((_, n) => n == 0);
    final names = watched.keys.toList()
      ..sort((a, b) => watched[b]!.compareTo(watched[a]!));
    return names.take(count).toList();
  }
}

/// The doors of the Search page: the categories that come first and the
/// picture behind each. Both are kept for a week, so a door is where it was
/// last time.
class SearchDoors {
  SearchDoors(this._store, this._mode, {DateTime? now})
    : _now = (now ?? DateTime.now()).millisecondsSinceEpoch {
    if (_store.cache(_key) case final Map saved) {
      first = _fresh(saved['firstAt'])
          ? [...(saved['first'] as List? ?? []).whereType<String>()]
          : [];
      art = {
        if (saved['art'] case final Map kept)
          for (final e in kept.entries) '${e.key}': '${e.value}',
      };
      _firstAt = first.isEmpty ? 0 : saved['firstAt'] as int;
      _artAt = _fresh(saved['artAt']) ? saved['artAt'] as int : 0;
    }
  }
  final AppStore _store;
  final ContentMode _mode;
  final int _now;
  int _firstAt = 0, _artAt = 0;
  List<String> first = [];
  Map<String, String> art = {};

  static const _week = Duration(days: 7);

  /// How many favourites come before the rest, which stays in order of name.
  static const favourites = 6;

  String get _key => 'SearchDoors.${_mode.name}';
  bool _fresh(Object? at) => at is int && _now - at < _week.inMilliseconds;
  bool get dressed => _artAt > 0;

  Future<void> _save() => _store.setCache(_key, {
    'first': first,
    'firstAt': _firstAt,
    'art': art,
    'artAt': _artAt,
  });

  List<SearchCategory> arrange(List<SearchCategory> all) => [
    for (final name in first) ...all.where((c) => c.name == name),
    for (final c in all)
      if (!first.contains(c.name)) c,
  ];

  /// Puts the favourites first, unless this week's are already.
  Future<void> favour(ViewingTaste taste) async {
    if (first.isNotEmpty) return;
    first = taste.favourites(favourites);
    if (first.isEmpty) return;
    _firstAt = _now;
    await _save();
  }

  /// Hangs a picture on every door that finds one: a different title each
  /// out of [pool], or else the most popular of [more], which is asked only
  /// for the categories the pool has nothing for.
  Future<void> dress(
    List<SearchCategory> all,
    Iterable<SearchHit> pool,
    Search Function(SearchCategory) more,
  ) async {
    final used = <String>{};
    bool hang(SearchCategory c, Iterable<SearchHit> from) {
      final hit = from
          .where((h) => h.art.isNotEmpty && !used.contains(h.key) && h.isIn(c))
          .firstOrNull;
      if (hit == null) return false;
      used.add(hit.key);
      art[c.name] = hit.art;
      return true;
    }

    // Rare categories choose first, or a wide one takes their only title.
    final rare = {
      for (final c in all) c.name: pool.where((h) => h.isIn(c)).length,
    };
    final bare = [
      for (final c in [...all]..sort((a, b) => rare[a.name]! - rare[b.name]!))
        if (!hang(c, pool)) c,
    ];
    for (final c in bare) {
      final search = more(c);
      final page = await search.next();
      hang(c, [...page, ...search.waiting]);
    }
    _artAt = _now;
    await _save();
  }
}

/// Picks one title at a time out of the well-liked ones [searches] find.
class Surprise {
  Surprise(this.searches, {Random? random}) : _random = random ?? Random();
  final List<Search> searches;
  final Random _random;
  final _seen = <String>{};
  final _pool = <SearchHit>[];

  /// [filters] with a floor under the score, so no pick is a dud. What is
  /// not out yet has no score.
  static SearchFilters liked(SearchFilters filters) =>
      filters.minScore != null || filters.status == 'NOT_YET_RELEASED'
      ? filters
      : filters.copyWith(minScore: () => 65);

  /// The next pick, or null when nothing is left.
  Future<SearchHit?> next() async {
    while (_pool.isEmpty) {
      final open = searches.where((s) => s.hasMore).toList();
      if (open.isEmpty) return null;
      final pages = await Future.wait(open.map((s) => s.next()));
      _pool
        ..addAll([
          for (final h in [
            ...pages.expand((p) => p),
            ...open.expand((s) => s.waiting),
          ])
            if (_seen.add(h.key)) h,
        ])
        ..shuffle(_random);
    }
    return _pool.removeLast();
  }
}
