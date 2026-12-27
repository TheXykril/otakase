import 'availability.dart' show upcomingTitle;
import 'movies.dart' show ContentMode;
import 'trakt.dart' show MediaTitle;
import '../words/words.dart';

/// One category of Search. Each is a genre or tag of the anime catalog and
/// the genres or subgenres that mean the same for films and series, so one
/// pick finds all three.
class SearchCategory {
  const SearchCategory(
    this.name,
    this.kanji, {
    this.genre,
    this.tag,
    this.titles = const [],
    this.subgenres = const [],
  });

  /// What filters know it by.
  final String name;
  String get label => tr(name);

  /// Drawn on its door. NotoSerifJP.ttf holds only the kanji in use, so a new
  /// one has to be added there.
  final String kanji;

  /// What AniList calls it. Neither is set for Animation, which every anime is.
  final String? genre, tag;

  /// What Trakt calls it: genres, or the subgenres where it has no genre.
  final List<String> titles, subgenres;

  bool holds(MediaTitle t) =>
      titles.any(t.genres.contains) || subgenres.any(t.subgenres.contains);
}

/// The categories Search offers, by name.
const searchCategories = [
  SearchCategory('Action', '闘', genre: 'Action', titles: ['action']),
  SearchCategory('Adventure', '冒', genre: 'Adventure', titles: ['adventure']),
  SearchCategory('Animation', '画', titles: ['animation', 'anime', 'donghua']),
  SearchCategory('Comedy', '笑', genre: 'Comedy', titles: ['comedy']),
  SearchCategory('Crime', '罪', tag: 'Crime', titles: ['crime']),
  SearchCategory(
    'Documentary',
    '実',
    tag: 'Non-fiction',
    titles: ['documentary'],
  ),
  SearchCategory('Drama', '劇', genre: 'Drama', titles: ['drama']),
  SearchCategory(
    'Family',
    '家',
    tag: 'Family Life',
    titles: ['family', 'children'],
  ),
  SearchCategory('Fantasy', '幻', genre: 'Fantasy', titles: ['fantasy']),
  SearchCategory('History', '史', tag: 'Historical', titles: ['history']),
  SearchCategory('Horror', '怖', genre: 'Horror', titles: ['horror']),
  SearchCategory('Isekai', '異', tag: 'Isekai', subgenres: ['isekai']),
  SearchCategory(
    'Magic',
    '魔',
    tag: 'Magic',
    subgenres: ['magic', 'witch', 'high-fantasy', 'sword-and-sorcery'],
  ),
  SearchCategory(
    'Martial arts',
    '武',
    tag: 'Martial Arts',
    subgenres: ['martial-arts', 'kung-fu', 'wuxia'],
  ),
  SearchCategory(
    'Mecha',
    '機',
    genre: 'Mecha',
    subgenres: ['mecha', 'giant-robot', 'real-robot', 'super-robot'],
  ),
  SearchCategory('Music', '音', genre: 'Music', titles: ['music', 'musical']),
  SearchCategory('Mystery', '謎', genre: 'Mystery', titles: ['mystery']),
  SearchCategory(
    'Psychological',
    '心',
    genre: 'Psychological',
    subgenres: [
      'psychological-drama',
      'psychological-thriller',
      'psychological-horror',
    ],
  ),
  SearchCategory('Romance', '恋', genre: 'Romance', titles: ['romance']),
  SearchCategory(
    'Samurai',
    '侍',
    tag: 'Samurai',
    subgenres: ['samurai', 'jidaigeki'],
  ),
  SearchCategory(
    'School',
    '学',
    tag: 'School',
    subgenres: ['school-life', 'teen-drama', 'teen-comedy', 'teen-movie'],
  ),
  SearchCategory('Sci-Fi', '宙', genre: 'Sci-Fi', titles: ['science-fiction']),
  SearchCategory(
    'Slice of life',
    '日',
    genre: 'Slice of Life',
    subgenres: ['slice-of-life', 'dramedy', 'family-drama', 'coming-of-age'],
  ),
  SearchCategory(
    'Space',
    '星',
    tag: 'Space',
    subgenres: ['space-travel', 'space-opera'],
  ),
  SearchCategory(
    'Sports',
    '競',
    genre: 'Sports',
    subgenres: ['sports', 'sports-drama', 'sports-documentary'],
  ),
  SearchCategory('Superhero', '英', tag: 'Superhero', titles: ['superhero']),
  SearchCategory(
    'Supernatural',
    '霊',
    genre: 'Supernatural',
    subgenres: ['supernatural', 'supernatural-horror', 'paranormal'],
  ),
  SearchCategory(
    'Thriller',
    '緊',
    genre: 'Thriller',
    titles: ['thriller', 'suspense'],
  ),
  SearchCategory('Vampires', '血', tag: 'Vampire', subgenres: ['vampire']),
  SearchCategory('War', '戦', tag: 'War', titles: ['war']),
  SearchCategory('Western', '西', tag: 'Cowboys', titles: ['western']),
  SearchCategory('Zombies', '屍', tag: 'Zombie', subgenres: ['zombie']),
];

/// Only for a profile that allows 18+ titles.
const adultCategories = [
  SearchCategory(
    'Ecchi',
    '艶',
    genre: 'Ecchi',
    subgenres: ['ecchi', 'sex-comedy'],
  ),
  SearchCategory('18+', '禁', genre: 'Hentai'),
];

/// The categories the first start and Home know as [genres].
List<SearchCategory> categoriesOf(List<String> genres) => [
  for (final c in searchCategories)
    if (genres.contains(c.genre ?? c.name)) c,
];

/// The categories a profile can pick. Where everything is anime, Animation
/// is no choice and Documentary holds six titles.
List<SearchCategory> categoriesFor(ContentMode mode, {required bool adult}) => [
  for (final c in searchCategories)
    if (mode != ContentMode.anime ||
        c.name != 'Animation' && c.name != 'Documentary')
      c,
  if (adult)
    for (final c in adultCategories)
      if (mode != ContentMode.movies || c.subgenres.isNotEmpty) c,
];

/// The widest categories, widest first. Trakt takes one genre and one
/// subgenre at a time, so it is asked for the narrowest pick and the rest is
/// checked here, which finds far more per page.
const _widest = <String>[
  'Drama',
  'Comedy',
  'Action',
  'Thriller',
  'Documentary',
  'Crime',
  'Romance',
  'Sci-Fi',
  'Adventure',
  'Mystery',
  'Family',
  'Horror',
  'Fantasy',
  'Animation',
  'Psychological',
  'Slice of life',
  'Supernatural',
];

Map<String, String> get searchKinds => {
  'ANIME': tr('Anime'),
  'MOVIE': tr('Movies'),
  'SERIES': tr('Series'),
};
Map<String, String> get searchSorts => {
  'POPULAR': tr('Popular'),
  'TRENDING': tr('Trending'),
  'SCORE': tr('Top rated'),
  'NEWEST': tr('Newest'),
};
Map<String, String> get searchSeasons => {
  'WINTER': tr('Winter'),
  'SPRING': tr('Spring'),
  'SUMMER': tr('Summer'),
  'FALL': tr('Fall'),
};
Map<String, String> get searchStatuses => {
  'RELEASING': tr('Airing now'),
  'FINISHED': tr('Finished'),
  'NOT_YET_RELEASED': tr('Coming soon'),
  'CANCELLED': tr('Cancelled'),
};
const searchScores = {'60': '6+', '70': '7+', '80': '8+'};
Map<String, String> get searchLanguages => {
  'en': tr('English'),
  'ja': tr('Japanese'),
  'ko': tr('Korean'),
  'zh': tr('Chinese'),
  'lt': tr('Lithuanian'),
  'fr': tr('French'),
  'es': tr('Spanish'),
  'de': tr('German'),
  'it': tr('Italian'),
  'ru': tr('Russian'),
  'hi': tr('Hindi'),
};

/// The languages anime is made in, as the country AniList files it under.
const _animeCountries = {'ja': 'JP', 'ko': 'KR', 'zh': 'CN'};

/// Age ratings as "suitable up to": each holds the ones before it.
Map<String, String> get searchAges => {
  'KIDS': tr('Kids'),
  'FAMILY': tr('Family'),
  'TEENS': tr('Teens'),
};
const _certifications = {
  'KIDS': ['g', 'tv-y', 'tv-y7', 'tv-g'],
  'FAMILY': ['g', 'pg', 'tv-y', 'tv-y7', 'tv-g', 'tv-pg'],
  'TEENS': ['g', 'pg', 'pg-13', 'tv-y', 'tv-y7', 'tv-g', 'tv-pg', 'tv-14'],
};

/// A film's running time, or the length of one episode.
Map<String, String> get searchLengths => {
  'SHORT': tr('Short'),
  'MEDIUM': tr('Medium'),
  'LONG': tr('Long'),
};
const _movieMinutes = {
  'SHORT': (1, 89),
  'MEDIUM': (90, 120),
  'LONG': (121, 999),
};
const _episodeMinutes = {
  'SHORT': (1, 29),
  'MEDIUM': (30, 60),
  'LONG': (61, 999),
};

/// What Search is narrowed to. Every filter works for anime, films and
/// series alike, except [age]: anime has no age rating, so it drops out.
class SearchFilters {
  const SearchFilters({
    this.categories = const {},
    this.without = const {},
    this.kind,
    this.sort,
    this.year,
    this.decade,
    this.season,
    this.minScore,
    this.status,
    this.language,
    this.age,
    this.length,
    this.hideSeen = true,
  });

  /// Names from [searchCategories]. A title has to be in all of them.
  final Set<String> categories;

  /// Names of categories a title must not be in.
  final Set<String> without;

  /// A key of [searchKinds], [searchSorts] and so on.
  final String? kind, sort, season, status, language, age, length;

  /// First year of a decade (2010 for the 2010s), used when no [year] is set.
  final int? year, decade;

  /// Lowest score out of 100, like 70 for 7+.
  final int? minScore;

  /// Leaves out what the profile has finished, while nothing is typed.
  final bool hideSeen;

  /// How many are set. The order and [hideSeen] do not count.
  int get count =>
      categories.length +
      without.length +
      [
        kind,
        year,
        decade,
        season,
        minScore,
        status,
        language,
        age,
        length,
      ].nonNulls.length;

  SearchFilters copyWith({
    Set<String>? categories,
    Set<String>? without,
    String? Function()? kind,
    String? Function()? sort,
    int? Function()? year,
    int? Function()? decade,
    String? Function()? season,
    int? Function()? minScore,
    String? Function()? status,
    String? Function()? language,
    String? Function()? age,
    String? Function()? length,
    bool? hideSeen,
  }) => SearchFilters(
    categories: categories ?? this.categories,
    without: without ?? this.without,
    kind: kind == null ? this.kind : kind(),
    sort: sort == null ? this.sort : sort(),
    year: year == null ? this.year : year(),
    decade: decade == null ? this.decade : decade(),
    season: season == null ? this.season : season(),
    minScore: minScore == null ? this.minScore : minScore(),
    status: status == null ? this.status : status(),
    language: language == null ? this.language : language(),
    age: age == null ? this.age : age(),
    length: length == null ? this.length : length(),
    hideSeen: hideSeen ?? this.hideSeen,
  );

  /// The next state of [name]: picked, then left out, then neither.
  SearchFilters toggle(String name) => copyWith(
    categories: categories.contains(name) || without.contains(name)
        ? ({...categories}..remove(name))
        : {...categories, name},
    without: categories.contains(name)
        ? {...without, name}
        : ({...without}..remove(name)),
  );

  static List<SearchCategory> _named(Set<String> names) => [
    for (final c in [...searchCategories, ...adultCategories])
      if (names.contains(c.name)) c,
  ];

  List<SearchCategory> get picked => _named(categories);
  List<SearchCategory> get leftOut => _named(without);

  /// Whether any anime can match.
  bool get anime =>
      age == null &&
      !without.contains('Animation') &&
      (language == null || _animeCountries.containsKey(language));

  /// Whether any film or series can match.
  bool get titles =>
      kind != 'ANIME' &&
      picked.every((c) => c.titles.isNotEmpty || c.subgenres.isNotEmpty);

  (int, int)? _minutes({required bool film}) =>
      length == null ? null : (film ? _movieMinutes : _episodeMinutes)[length];

  /// Whether something [minutes] long is as long as asked. One without a
  /// known length only shows when length does not matter.
  bool fits(int minutes, {required bool film}) =>
      switch (_minutes(film: film)) {
        null => true,
        (final low, final high) => minutes >= low && minutes <= high,
      };

  /// The shortest and longest that can match, films and episodes together.
  (int, int)? get minutes {
    if (length == null) return null;
    final film = _minutes(film: true)!, episode = _minutes(film: false)!;
    return switch (kind) {
      'MOVIE' => film,
      'SERIES' => episode,
      _ => (
        film.$1 < episode.$1 ? film.$1 : episode.$1,
        film.$2 > episode.$2 ? film.$2 : episode.$2,
      ),
    };
  }

  /// AniList's variables for these filters. It cannot tell a film's length
  /// from an episode's, so that is checked again with [fits].
  Map<String, Object> get animeQuery {
    final genres = [for (final c in picked) ?c.genre];
    final tags = [for (final c in picked) ?c.tag];
    final notGenres = [for (final c in leftOut) ?c.genre];
    final notTags = [for (final c in leftOut) ?c.tag];
    final span = minutes;
    return {
      if (genres.isNotEmpty) 'genres': genres,
      if (tags.isNotEmpty) 'tags': tags,
      if (notGenres.isNotEmpty) 'notGenres': notGenres,
      if (notTags.isNotEmpty) 'notTags': notTags,
      // A tag most viewers of the title do not agree on says little.
      if (tags.isNotEmpty || notTags.isNotEmpty) 'rank': 50,
      ...switch (kind) {
        'MOVIE' => {
          'formats': ['MOVIE'],
        },
        'SERIES' => {
          'formats': ['TV', 'TV_SHORT', 'ONA'],
        },
        // Music videos only crowd out shows.
        _ => {
          'skip': ['MUSIC'],
        },
      },
      'season': ?season,
      'year': ?year,
      // A decade runs from its first day to the last of its tenth year.
      if (year == null && decade != null) ...{
        'from': decade! * 10000,
        'to': (decade! + 10) * 10000,
      },
      // AniList's greater-than and less-than leave out the number itself.
      if (minScore != null) 'score': minScore! - 1,
      if (span != null) ...{'longer': span.$1 - 1, 'shorter': span.$2 + 1},
      'status': ?status,
      // Titles without a date yet would come before the newest ones.
      if (sort == 'NEWEST' && status == null) 'not': 'NOT_YET_RELEASED',
      'country': ?_animeCountries[language],
    };
  }

  /// Trakt's filters: the narrowest genre and subgenre picked, and what else
  /// it can narrow by. It reads some loosely (a language means any spoken in
  /// it) and has none for others, so [holds] checks every title again.
  /// [anime] is false when anime comes from its own catalog.
  Map<String, String> titleQuery({required bool anime}) {
    int width(SearchCategory c) {
      final i = _widest.indexOf(c.name);
      return i < 0 ? _widest.length : i;
    }

    final byWidth = [...picked]..sort((a, b) => width(b) - width(a));
    final genre = byWidth.where((c) => c.titles.isNotEmpty).firstOrNull;
    final subgenre = byWidth.where((c) => c.titles.isEmpty).firstOrNull;
    final genres = [
      for (final g in genre?.titles ?? const <String>[])
        if (anime || !_animeGenres.contains(g)) g,
      for (final g in {
        if (!anime) ..._animeGenres,
        for (final c in leftOut) ...c.titles,
      })
        '-$g',
    ];
    final subgenres = [
      ...?subgenre?.subgenres,
      for (final c in leftOut)
        for (final g in c.subgenres) '-$g',
    ];
    final span = minutes;
    return {
      if (genres.isNotEmpty) 'genres': genres.join(','),
      if (subgenres.isNotEmpty) 'subgenres': subgenres.join(','),
      if (year != null)
        'years': '$year'
      else if (decade != null)
        'years': '$decade-${decade! + 9}',
      if (minScore != null) 'ratings': '$minScore-100',
      'languages': ?language,
      if (age != null) 'certifications': _certifications[age]!.join(','),
      if (span != null) 'runtimes': '${span.$1}-${span.$2}',
    };
  }

  static const _animeGenres = ['anime', 'donghua'];

  /// Whether a film or series matches every filter.
  bool holds(MediaTitle t) {
    final month = t.released?.month;
    return (kind == null || kind == (t.isShow ? 'SERIES' : 'MOVIE')) &&
        picked.every((c) => c.holds(t)) &&
        !leftOut.any((c) => c.holds(t)) &&
        (year == null || t.year == year) &&
        (decade == null || t.year >= decade! && t.year < decade! + 10) &&
        (season == null ||
            month != null &&
                searchSeasons.keys.elementAt((month - 1) ~/ 3) == season) &&
        (minScore == null || (t.rating * 10).round() >= minScore!) &&
        (language == null || t.language == language) &&
        (age == null ||
            _certifications[age]!.contains(t.certification.toLowerCase())) &&
        fits(t.runtime, film: !t.isShow) &&
        switch (status) {
          null => true,
          'NOT_YET_RELEASED' => upcomingTitle(t),
          'RELEASING' =>
            t.isShow &&
                const {'returning series', 'continuing'}.contains(t.status),
          // A film that is out is finished; it never airs.
          'FINISHED' => t.status == (t.isShow ? 'ended' : 'released'),
          _ => t.status == 'canceled',
        };
  }
}
