import 'dart:collection';
import 'dart:math';

import 'app_log.dart';
import 'catalog.dart';
import 'models.dart';
import 'movies.dart' show ContentMode;
import 'search_filters.dart';
import 'trakt.dart';
import '../words/words.dart';

/// Something Search found: an anime, or a film or series.
class SearchHit {
  const SearchHit.anime(Anime this.anime) : title = null;
  const SearchHit.title(MediaTitle this.title) : anime = null;
  final Anime? anime;
  final MediaTitle? title;

  String get key => anime?.key ?? title!.key;

  /// Out of 10 on both sides.
  double get score => anime?.score ?? title!.rating;
  DateTime? get released => anime?.started ?? title?.released;
  String get art => anime?.banner ?? title!.fanart;
  String get poster => anime?.cover ?? title!.poster;
  int get year => anime?.year ?? title!.year;
  String get label => anime != null
      ? tr('Anime')
      : title!.isShow
      ? tr('Series')
      : tr('Movie');

  /// The name it goes by, and its others.
  List<String> get names => switch (anime) {
    null => [title!.title, title!.original],
    final a => [a.title, ...a.titles],
  };

  bool isIn(SearchCategory c) => switch (anime) {
    null => c.holds(title!),
    final a =>
      a.genres.contains(c.genre) ||
          a.tags.contains(c.tag) ||
          c.name == 'Animation',
  };
}

/// One search over the anime catalog and Trakt, as a single list a page at a
/// time. Neither knows the other, so the pages are mixed here: by how well
/// the name fits when something is typed, by score or date for those orders,
/// and otherwise by rank, one anime to every two films or series (Trakt
/// ranks those two together already).
class Search {
  Search({
    required Catalog catalog,
    required Trakt trakt,
    required ContentMode mode,
    required bool adult,
    String query = '',
    SearchFilters filters = const SearchFilters(),
    // Leaves out what the page does not show.
    bool Function(SearchHit)? shown,
    DateTime? now,
  }) : query = query.trim(),
       _order = filters.sort {
    bool keep(SearchHit hit) => shown?.call(hit) ?? true;
    if (mode != ContentMode.movies && filters.anime) {
      _anime = _Side((page) async {
        final found = await catalog.search(
          this.query,
          adult: adult,
          page: page,
          filters: filters,
        );
        return (
          [
            for (final a in found.items)
              if (filters.fits(a.duration, film: a.format == 'MOVIE'))
                SearchHit.anime(a),
          ].where(keep).toList(),
          found.hasMore,
        );
      }, _arrange);
    }
    if (mode != ContentMode.anime && filters.titles) {
      final withAnime = mode == ContentMode.movies;
      bool fits(MediaTitle t) =>
          filters.holds(t) &&
          (withAnime || !t.isAnime) &&
          (filters.sort != 'SCORE' || t.votes >= _TitleLists.fewVotes);
      final lists = _TitleLists(filters, withAnime, now ?? DateTime.now());
      _titles = _Side((_) async {
        // Trakt's search has a single page.
        final (found, more) = this.query.isEmpty
            ? await lists.next(trakt)
            : (await trakt.search(this.query, limit: 50), false);
        return (
          found.where(fits).map(SearchHit.title).where(keep).toList(),
          more,
        );
      }, _arrange);
    }
  }

  final String query;
  final String? _order;
  _Side? _anime, _titles;
  int _turn = 0;
  Iterable<_Side> get _sides => [?_anime, ?_titles];

  static const pageSize = 30;

  /// Whether another page may hold something.
  bool get hasMore => _sides.any((s) => s.queue.isNotEmpty || !s.done);

  /// Why a catalog is missing from the last page. The next page asks it
  /// again.
  Object? get error => _sides.map((s) => s.error).nonNulls.firstOrNull;

  /// The next page. Throws only when nothing at all could be fetched. A page
  /// can be empty with more to come, when few titles pass rare filters.
  Future<List<SearchHit>> next() async {
    for (var tries = 0; tries < 3; tries++) {
      await Future.wait(_sides.map((s) => s.fill(pageSize)));
      if (waiting.isNotEmpty || !hasMore || error != null) break;
    }
    final out = <SearchHit>[];
    while (out.length < pageSize) {
      final ready = _sides.where((s) => s.queue.isNotEmpty).toList();
      if (ready.isEmpty) break;
      final side = ready.length == 1
          ? ready.first
          : _before(ready.first.queue.first, ready.last.queue.first)
          ? ready.first
          : ready.last;
      out.add(side.queue.removeFirst());
      _turn++;
    }
    if (out.isEmpty) {
      if (error case final error?) throw error;
    }
    return out;
  }

  /// Everything fetched so far that is still waiting for its page.
  Iterable<SearchHit> get waiting => _sides.expand((s) => s.queue);

  bool _before(SearchHit anime, SearchHit title) {
    final by = _compare(anime, title);
    return by == 0 ? _turn % 3 == 0 : by < 0;
  }

  int _compare(SearchHit a, SearchHit b) => switch (_order) {
    'SCORE' => (b.score * 10).round().compareTo((a.score * 10).round()),
    'NEWEST' => (b.released ?? DateTime(0)).compareTo(
      a.released ?? DateTime(0),
    ),
    null when query.isNotEmpty => _distance(a).compareTo(_distance(b)),
    _ => 0,
  };

  /// A fetched page in the order it is shown in. Ties keep the catalog's.
  List<SearchHit> _arrange(List<SearchHit> page) {
    final indexed = page.indexed.toList()
      ..sort((a, b) {
        final by = _compare(a.$2, b.$2);
        return by == 0 ? a.$1.compareTo(b.$1) : by;
      });
    return [for (final (_, hit) in indexed) hit];
  }

  /// How far a title is from what was typed: the name itself, a name that
  /// starts with it, one that holds it, or only something like it.
  int _distance(SearchHit hit) => hit.names
      .map((name) {
        final n = _plain(name), q = _plain(query);
        return n == q
            ? 0
            : '$n '.startsWith('$q ')
            ? 1
            : n.contains(q)
            ? 2
            : 3;
      })
      .reduce(min);

  static String _plain(String s) => s
      .toLowerCase()
      .replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ')
      .trim();
}

/// One catalog's part of a [Search]: what it has sent and not shown yet.
class _Side {
  _Side(this.fetch, this.arrange);
  final Future<(List<SearchHit>, bool)> Function(int page) fetch;
  final List<SearchHit> Function(List<SearchHit>) arrange;
  final queue = Queue<SearchHit>();
  final _seen = <String>{};
  int _page = 1;
  bool done = false;
  Object? error;

  /// Pages asked for at most before showing what there is.
  static const _patience = 4;

  /// Asks for pages until [count] titles wait here or there are no more. Rare
  /// filters are partly checked in the app, so a page can come back short.
  Future<void> fill(int count) async {
    error = null;
    for (
      var asked = 0;
      asked < _patience && queue.length < count && !done;
      asked++
    ) {
      try {
        final (hits, more) = await fetch(_page);
        _page++;
        done = !more;
        // Lists move while they are read, so a title can come back.
        queue.addAll(arrange(hits.where((h) => _seen.add(h.key)).toList()));
      } catch (caught) {
        logCaught('search', caught);
        error = caught;
        return;
      }
    }
  }
}

/// The Trakt lists that together make one order, read one after the other.
class _TitleLists {
  _TitleLists(SearchFilters f, bool anime, DateTime now)
    : _kind = switch (f.kind) {
        'MOVIE' => 'movie',
        'SERIES' => 'show',
        _ => null,
      },
      _filters = f.titleQuery(anime: anime),
      _lists = [..._listsFor(f, now)];
  final String? _kind;
  final Map<String, String> _filters;
  final List<_TitleList> _lists;
  int _page = 1;

  /// Fewer votes than this say nothing about how good a title is.
  static const fewVotes = 1000;

  /// The all-time list. Trakt's own "popular" holds little but this year.
  static const _popular = 'watched/all';

  static List<_TitleList> _listsFor(SearchFilters f, DateTime now) {
    if (f.status == 'NOT_YET_RELEASED') {
      return [
        const _TitleList('anticipated'),
        if (f.year == null && f.decade == null)
          _TitleList(_popular, {'years': '${now.year}-${now.year + 5}'}),
      ];
    }
    return switch (f.sort) {
      // What is being watched right now runs out soon under a filter.
      'TRENDING' => const [_TitleList('trending'), _TitleList(_popular)],
      // Trakt cannot sort by rating or date, but it can narrow to a span of
      // either, so the best or newest span comes first.
      'SCORE' => [
        for (final (low, high) in const [
          (90, 100),
          (85, 89),
          (80, 84),
          (75, 79),
          (70, 74),
          (60, 69),
          (1, 59),
        ])
          if (high >= (f.minScore ?? 0))
            _TitleList(_popular, {'ratings': '$low-$high'}),
      ],
      'NEWEST' => [
        if (f.year != null)
          const _TitleList(_popular, {}, true)
        else
          for (final (low, high) in _spans(now.year))
            if (f.decade == null || low < f.decade! + 10 && high >= f.decade!)
              _TitleList(_popular, {
                'years':
                    '${max(low, f.decade ?? low)}-${min(high, (f.decade ?? high) + 9)}',
              }, true),
      ],
      _ => const [_TitleList(_popular)],
    };
  }

  /// Years from the newest back, wider as titles get fewer.
  static List<(int, int)> _spans(int year) => [
    (year, year),
    (year - 1, year - 1),
    (year - 3, year - 2),
    (year - 6, year - 4),
    (year - 11, year - 7),
    (year - 21, year - 12),
    (year - 41, year - 22),
    (1900, year - 42),
  ];

  Future<(List<MediaTitle>, bool)> next(Trakt trakt) async {
    if (_lists.isEmpty) return (const <MediaTitle>[], false);
    final list = _lists.first;
    final (found, more) = await trakt.browse(
      list.name,
      kind: _kind,
      page: _page,
      limit: list.whole ? 250 : 100,
      filters: {..._filters, ...list.filters},
    );
    if (more && !list.whole) {
      _page++;
    } else {
      _lists.removeAt(0);
      _page = 1;
    }
    return (found, _lists.isNotEmpty);
  }
}

class _TitleList {
  const _TitleList(this.name, [this.filters = const {}, this.whole = false]);
  final String name;
  final Map<String, String> filters;

  /// Only its first page, taken whole, so that it can be put in order.
  final bool whole;
}
