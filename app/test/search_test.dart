import 'dart:convert';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:otakase/data/catalog.dart';
import 'package:otakase/data/models.dart';
import 'package:otakase/data/movies.dart';
import 'package:otakase/data/search.dart';
import 'package:otakase/data/search_doors.dart';
import 'package:otakase/data/search_filters.dart';
import 'package:otakase/data/trakt.dart';

import 'auth_test.dart' show MemoryTokens;
import 'widget_test.dart' as fixture;

class AnimeCatalog extends Catalog {
  AnimeCatalog(this.pages);
  final List<List<Anime>> pages;
  int asked = 0;
  @override
  Future<CatalogPage> search(
    String query, {
    required bool adult,
    int page = 1,
    SearchFilters filters = const SearchFilters(),
  }) async {
    asked++;
    return CatalogPage(pages[page - 1], hasMore: page < pages.length);
  }
}

Map<String, Map<String, dynamic>> film(
  int id,
  String title, {
  double rating = 7,
  int votes = 5000,
  String released = '2020-05-01',
  List<String> genres = const ['drama'],
}) => {
  'movie': {
    'title': title,
    'year': int.parse(released.substring(0, 4)),
    'released': released,
    'rating': rating,
    'votes': votes,
    'genres': genres,
    'ids': {'trakt': id},
  },
};

/// Trakt answering every list with [rows], or failing while it holds null.
Trakt trakt(List<Object>? Function(Uri) rows) => Trakt(
  storage: MemoryTokens(),
  client: MockClient((request) async {
    final found = rows(request.url);
    return found == null
        ? http.Response('{}', 503)
        : http.Response.bytes(utf8.encode(jsonEncode(found)), 200);
  }),
);

Search mixed(
  Catalog catalog,
  Trakt trakt, {
  String query = '',
  SearchFilters filters = const SearchFilters(),
  bool Function(SearchHit)? shown,
}) => Search(
  catalog: catalog,
  trakt: trakt,
  mode: ContentMode.both,
  adult: false,
  query: query,
  filters: filters,
  shown: shown,
  now: DateTime(2026, 12, 24),
);

List<String> names(Iterable<SearchHit> hits) => [
  for (final h in hits) h.names.first,
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('categories', () {
    test('each finds anime as well as films and series', () {
      for (final c in searchCategories) {
        expect(
          c.genre != null || c.tag != null || c.name == 'Animation',
          isTrue,
          reason: c.name,
        );
        expect(c.titles.length + c.subgenres.length, isPositive);
      }
      final sorted = [for (final c in searchCategories) c.name]
        ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
      expect([for (final c in searchCategories) c.name], sorted);
    });

    test('18+ ones wait for the setting, and anime needs no Animation', () {
      List<String> of(ContentMode mode, {bool adult = false}) => [
        for (final c in categoriesFor(mode, adult: adult)) c.name,
      ];
      expect(of(ContentMode.both), hasLength(32));
      expect(of(ContentMode.both), isNot(contains('18+')));
      expect(of(ContentMode.both, adult: true), containsAll(['Ecchi', '18+']));
      expect(of(ContentMode.movies, adult: true), isNot(contains('18+')));
      expect(of(ContentMode.anime), isNot(contains('Animation')));
      expect(of(ContentMode.movies), contains('Animation'));
    });

    test('every kanji on a door is in the font that draws it', () async {
      final font = await rootBundle.load('assets/fonts/NotoSerifJP.ttf');
      final covered = codePoints(font);
      for (final c in [...searchCategories, ...adultCategories]) {
        expect(covered, contains(c.kanji.runes.single), reason: c.name);
      }
    });

    test('a press picks one, a second leaves it out, a third clears it', () {
      var f = const SearchFilters().toggle('Horror');
      expect(f.categories, {'Horror'});
      expect(f.without, isEmpty);
      f = f.toggle('Horror');
      expect(f.categories, isEmpty);
      expect(f.without, {'Horror'});
      expect(f.count, 1);
      f = f.toggle('Horror');
      expect(f.count, 0);
    });
  });

  group('filters', () {
    test('ask Trakt for the narrowest category and what it can narrow by', () {
      Map<String, String> q(SearchFilters f) => f.titleQuery(anime: false);
      expect(q(const SearchFilters()), {'genres': '-anime,-donghua'});
      expect(
        q(const SearchFilters(categories: {'Comedy', 'Horror', 'Vampires'})),
        {'genres': 'horror,-anime,-donghua', 'subgenres': 'vampire'},
      );
      expect(q(const SearchFilters(without: {'Horror', 'Zombies'})), {
        'genres': '-anime,-donghua,-horror',
        'subgenres': '-zombie',
      });
      expect(
        q(
          const SearchFilters(
            kind: 'MOVIE',
            decade: 2010,
            minScore: 70,
            language: 'lt',
            age: 'FAMILY',
            length: 'SHORT',
          ),
        ),
        {
          'genres': '-anime,-donghua',
          'years': '2010-2019',
          'ratings': '70-100',
          'languages': 'lt',
          'certifications': 'g,pg,tv-y,tv-y7,tv-g,tv-pg',
          'runtimes': '1-89',
        },
      );
      // A single year wins over the decade.
      expect(q(const SearchFilters(year: 2015, decade: 2010))['years'], '2015');
    });

    test('ask AniList with its own names', () {
      expect(
        const SearchFilters(
          categories: {'Horror', 'Vampires'},
          without: {'Romance', 'School'},
          kind: 'MOVIE',
          language: 'ko',
          length: 'LONG',
        ).animeQuery,
        {
          'genres': ['Horror'],
          'tags': ['Vampire'],
          'notGenres': ['Romance'],
          'notTags': ['School'],
          'rank': 50,
          'formats': ['MOVIE'],
          'longer': 120,
          'shorter': 1000,
          'country': 'KR',
        },
      );
      // Anime has no age rating and none is made in French.
      expect(const SearchFilters(age: 'KIDS').anime, isFalse);
      expect(const SearchFilters(language: 'fr').anime, isFalse);
      expect(const SearchFilters(kind: 'ANIME').titles, isFalse);
    });

    test('check a title for what Trakt reads loosely', () {
      final t = MediaTitle.fromTrakt({
        ...film(1, 'A', genres: ['horror', 'comedy'])['movie']!,
        'language': 'en',
        'runtime': 100,
        'status': 'released',
      }, 'movie');
      for (final (f, held) in [
        (const SearchFilters(categories: {'Horror', 'Comedy'}), true),
        (const SearchFilters(categories: {'Horror', 'War'}), false),
        (const SearchFilters(without: {'Comedy'}), false),
        (const SearchFilters(kind: 'SERIES'), false),
        (const SearchFilters(season: 'SPRING'), true),
        (const SearchFilters(season: 'FALL'), false),
        (const SearchFilters(language: 'ko'), false),
        (const SearchFilters(minScore: 70), true),
        (const SearchFilters(minScore: 80), false),
        (const SearchFilters(length: 'MEDIUM'), true),
        (const SearchFilters(length: 'LONG'), false),
        (const SearchFilters(status: 'FINISHED'), true),
        (const SearchFilters(status: 'RELEASING'), false),
      ]) {
        expect(f.holds(t), held, reason: '${f.animeQuery} ${f.count}');
      }
    });
  });

  group('search', () {
    test('mixes one anime to every two films or series', () async {
      final search = mixed(
        AnimeCatalog([
          [for (var i = 1; i <= 3; i++) Anime(id: i, title: 'A$i')],
        ]),
        trakt((_) => [for (var i = 1; i <= 4; i++) film(i, 'T$i')]),
      );
      expect(names(await search.next()), [
        'A1',
        'T1',
        'T2',
        'A2',
        'T3',
        'T4',
        'A3',
      ]);
      expect(search.hasMore, isFalse);
    });

    test('puts the closest names first when something is typed', () async {
      final search = mixed(
        AnimeCatalog([
          const [
            Anime(id: 1, title: 'Sand Planet'),
            Anime(id: 2, title: 'Dune!'),
          ],
        ]),
        trakt(
          (_) => [
            film(1, 'The Dune Bug'),
            film(2, 'Dune: Part Two'),
            film(3, 'Dune'),
          ],
        ),
        query: 'dune',
      );
      expect(names(await search.next()), [
        'Dune!',
        'Dune',
        'Dune: Part Two',
        'The Dune Bug',
        'Sand Planet',
      ]);
    });

    test('Top rated goes by score and skips what few have voted on', () async {
      final search = mixed(
        AnimeCatalog([
          const [
            Anime(id: 1, title: 'A', score: 9.1),
            Anime(id: 2, title: 'B', score: 8.5),
          ],
        ]),
        trakt(
          (url) => url.queryParameters['ratings'] == '90-100'
              ? [
                  film(1, 'Unknown', rating: 9.9, votes: 12),
                  film(2, 'C', rating: 9),
                  film(3, 'D', rating: 9.3),
                ]
              : [],
        ),
        filters: const SearchFilters(sort: 'SCORE'),
      );
      expect(names(await search.next()), ['D', 'A', 'C', 'B']);
    });

    test('Newest goes by date', () async {
      final search = mixed(
        AnimeCatalog([
          [Anime(id: 1, title: 'A', started: DateTime(2026, 7))],
        ]),
        trakt(
          (url) => url.queryParameters['years'] == '2026-2026'
              ? [
                  film(1, 'May', released: '2026-05-01'),
                  film(2, 'December', released: '2026-12-01'),
                ]
              : [],
        ),
        filters: const SearchFilters(sort: 'NEWEST'),
      );
      expect(names(await search.next()), ['December', 'A', 'May']);
    });

    test('one catalog failing still shows the other, then retries', () async {
      var failing = true;
      final catalog = AnimeCatalog([
        const [Anime(id: 1, title: 'A')],
      ]);
      final search = mixed(
        catalog,
        trakt((_) => failing ? null : [film(1, 'T')]),
      );
      expect(names(await search.next()), ['A']);
      expect(search.error, isNotNull);
      expect(search.hasMore, isTrue);
      failing = false;
      expect(names(await search.next()), ['T']);
      expect(search.error, isNull);
      expect(catalog.asked, 1);
    });

    test('throws when nothing at all came back', () async {
      final search = Search(
        catalog: AnimeCatalog([]),
        trakt: trakt((_) => null),
        mode: ContentMode.movies,
        adult: false,
      );
      await expectLater(search.next(), throwsA(anything));
    });

    test('keeps asking when most of a page is not shown', () async {
      final catalog = AnimeCatalog([
        for (var p = 0; p < 6; p++)
          [Anime(id: p + 1, title: p == 5 ? 'Shown' : 'Hidden')],
      ]);
      final search = Search(
        catalog: catalog,
        trakt: trakt((_) => []),
        mode: ContentMode.anime,
        adult: false,
        shown: (hit) => hit.names.first == 'Shown',
      );
      expect(names(await search.next()), ['Shown']);
    });
  });

  group('doors', () {
    setUp(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('otakase/tokens'),
            (_) async => null,
          ),
    );

    test('favourites come first and stay there for a week', () async {
      final app = await fixture.services();
      addTearDown(app.close);
      Future<void> watch(int id, List<String> genres) =>
          app.store.setLocalStatus(
            Anime(id: id, title: '$id', genres: genres),
            'COMPLETED',
          );
      await watch(1, ['Romance']);
      await watch(2, ['Romance', 'Sports']);
      ViewingTaste taste() => ViewingTaste(app.store, app.tracking, app.movies);
      final all = categoriesFor(ContentMode.both, adult: false);
      List<String> order(SearchDoors doors) => [
        for (final c in doors.arrange(all)) c.name,
      ];
      final now = DateTime(2026, 12, 24);
      final doors = SearchDoors(app.store, ContentMode.both, now: now);
      expect(order(doors).first, 'Action');
      await doors.favour(taste());
      expect(order(doors).take(3), ['Romance', 'Sports', 'Action']);
      expect(order(doors), hasLength(all.length));

      await watch(3, ['Sports']);
      await watch(4, ['Sports']);
      final later = SearchDoors(
        app.store,
        ContentMode.both,
        now: now.add(const Duration(days: 6)),
      );
      await later.favour(taste());
      expect(order(later).first, 'Romance');
      final next = SearchDoors(
        app.store,
        ContentMode.both,
        now: now.add(const Duration(days: 8)),
      );
      await next.favour(taste());
      expect(order(next).first, 'Sports');
    });

    test('a new profile starts with the genres it picked', () async {
      final app = await fixture.services();
      addTearDown(app.close);
      await app.store.set('Genres', ['Horror', 'Slice of Life', 'Crime']);
      final taste = ViewingTaste(app.store, app.tracking, app.movies);
      expect(taste.favourites(6), ['Crime', 'Horror', 'Slice of life']);
    });

    test('each gets its own picture, rare categories first', () async {
      final app = await fixture.services();
      addTearDown(app.close);
      final doors = SearchDoors(app.store, ContentMode.both);
      final asked = <String>[];
      await doors.dress(
        [
          for (final c in searchCategories)
            if (const {'Comedy', 'Horror', 'War'}.contains(c.name)) c,
        ],
        const [
          SearchHit.anime(
            Anime(
              id: 1,
              title: 'Both',
              banner: 'both.jpg',
              genres: ['Comedy', 'Horror'],
            ),
          ),
          SearchHit.anime(
            Anime(
              id: 2,
              title: 'Comedy',
              banner: 'comedy.jpg',
              genres: ['Comedy'],
            ),
          ),
        ],
        (c) {
          asked.add(c.name);
          return Search(
            catalog: AnimeCatalog([
              const [
                Anime(id: 3, title: 'War', banner: 'war.jpg', tags: ['War']),
              ],
            ]),
            trakt: trakt((_) => []),
            mode: ContentMode.anime,
            adult: false,
          );
        },
      );
      expect(asked, ['War']);
      expect(doors.art, {
        'Horror': 'both.jpg',
        'Comedy': 'comedy.jpg',
        'War': 'war.jpg',
      });
      expect(SearchDoors(app.store, ContentMode.both).dressed, isTrue);
      expect(SearchDoors(app.store, ContentMode.movies).dressed, isFalse);
    });
  });

  group('Surprise me', () {
    test('never picks the same title twice, and says when it is out', () async {
      final surprise = Surprise([
        mixed(
          AnimeCatalog([
            const [Anime(id: 1, title: 'A'), Anime(id: 2, title: 'B')],
          ]),
          trakt((_) => [film(1, 'T')]),
        ),
      ], random: Random(1));
      final picks = [for (var i = 0; i < 3; i++) (await surprise.next())!];
      expect(names(picks)..sort(), ['A', 'B', 'T']);
      expect(await surprise.next(), isNull);
    });

    test('keeps to liked titles unless told otherwise', () {
      expect(Surprise.liked(const SearchFilters()).minScore, 65);
      expect(Surprise.liked(const SearchFilters(minScore: 80)).minScore, 80);
      const soon = SearchFilters(status: 'NOT_YET_RELEASED');
      expect(Surprise.liked(soon).minScore, isNull);
    });
  });
}

/// The characters a TrueType font covers, from its format 4 character map.
Set<int> codePoints(ByteData font) {
  final tables = font.getUint16(4);
  for (var t = 0; t < tables; t++) {
    final entry = 12 + t * 16;
    final tag = String.fromCharCodes([
      for (var i = 0; i < 4; i++) font.getUint8(entry + i),
    ]);
    if (tag != 'cmap') continue;
    final cmap = font.getUint32(entry + 8);
    for (var i = 0; i < font.getUint16(cmap + 2); i++) {
      final map = cmap + font.getUint32(cmap + 8 + i * 8);
      if (font.getUint16(map) != 4) continue;
      final segments = font.getUint16(map + 6) ~/ 2;
      return {
        for (var s = 0; s < segments; s++)
          for (
            var c = font.getUint16(map + 16 + (segments + s) * 2);
            c <= font.getUint16(map + 14 + s * 2) && c != 0xffff;
            c++
          )
            c,
      };
    }
  }
  return const {};
}
