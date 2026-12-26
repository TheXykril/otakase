// What an evening can be made of, from the lists of the profile, and the
// player for each course of it.
import '../cast/cast.dart' show CastDevice;
import '../data/app_log.dart';
import '../data/availability.dart';
import '../data/continuation.dart';
import '../data/evening.dart';
import '../data/models.dart';
import '../data/movies.dart';
import '../data/trakt.dart' show MediaTitle, TitleEpisode;
import '../player.dart';
import '../services.dart';
import 'movies_pages.dart' show shelvesOf, titleCardsOf, titlePlay, titleUpNext;
import 'taste.dart' show pickedForYou;

/// So many series are asked for their episodes.
const _series = 6;

Future<T> _or<T>(T other, Future<T> Function() ask) async {
  try {
    return await ask();
  } catch (caught) {
    logCaught('evening', caught);
    return other;
  }
}

/// What goes on and what is saved, for anime and for films and series.
Future<((List<Dish>, List<Dish>), (List<Dish>, List<Dish>))> _lists(
  AppServices services,
) {
  final content = contentModeOf(services.store);
  return (
    content == ContentMode.movies
        ? Future.value((<Dish>[], <Dish>[]))
        : _or((<Dish>[], <Dish>[]), () => _animeDishes(services)),
    content == ContentMode.anime
        ? Future.value((<Dish>[], <Dish>[]))
        : _or((<Dish>[], <Dish>[]), () => _titleDishes(services)),
  ).wait;
}

/// What to serve, the first choice at the front: shows and films left in the
/// middle, then the saved ones. A profile with little of its own gets what is
/// popular now too. [ongoing] leaves only what is being watched.
Future<List<Dish>> eveningDishes(
  AppServices services, {
  bool ongoing = false,
}) async {
  final (anime, titles) = await _lists(services);
  if (ongoing) return _turns(anime.$1, titles.$1);
  final own = [..._turns(anime.$1, titles.$1), ..._turns(anime.$2, titles.$2)];
  if (own.length > 2) return own;
  final known = {for (final d in own) d.key};
  return [
    ...own,
    for (final d in await _popular(services, contentModeOf(services.store)))
      if (known.add(d.key)) d,
  ];
}

/// Everything the profile saved for one day, nothing that was begun.
Future<List<Dish>> savedDishes(AppServices services) async {
  final (anime, titles) = await _lists(services);
  return [...anime.$2, ...titles.$2];
}

/// What is popular now, anime and films in turns.
Future<List<Dish>> popularDishes(AppServices services) async {
  final all = await _popular(services, contentModeOf(services.store));
  return _turns(
    [
      for (final d in all)
        if (d.anime != null) d,
    ],
    [
      for (final d in all)
        if (d.title != null) d,
    ],
  );
}

List<Dish> _turns(List<Dish> a, List<Dish> b) => [
  for (var i = 0; i < a.length || i < b.length; i++) ...[
    if (i < a.length) a[i],
    if (i < b.length) b[i],
  ],
];

bool _plays(AppServices services, Anime a) =>
    !a.isAdult &&
    a.format != 'MUSIC' &&
    services.availability.of(a) != Playable.no;

/// Shows that go on, and planned ones.
Future<(List<Dish>, List<Dish>)> _animeDishes(AppServices services) async {
  final list = services.auth.accounts.isEmpty
      ? const <ListEntry>[]
      : (await services.tracking.combinedList(adult: false)).entries;
  final on = buildContinuation(
    list,
    services.store.history,
    adult: false,
    now: DateTime.now(),
  ).continueWatching;
  final begun = {for (final e in on) e.anime.key};
  final planned = [
    for (final e in list)
      if (e.status == 'PLANNING' && !begun.contains(e.anime.key)) e,
  ]..sort((a, b) => (b.updatedAt ?? _never).compareTo(a.updatedAt ?? _never));
  return (
    [
      for (final e in on)
        if (_plays(services, e.anime) &&
            !services.store.continueHidden(e.anime.key, e.episode, e.updated))
          Dish.ofAnime(
            e.anime,
            e.episode,
            position: e.position,
            length: e.duration,
          ),
    ],
    [
      for (final e in planned)
        if (_plays(services, e.anime) && e.anime.airedEpisodes > 0)
          Dish.ofAnime(e.anime, 1),
    ],
  );
}

final _never = DateTime(0);

bool _titlePlays(AppServices services, MediaTitle t) =>
    services.availability.of(titleCardsOf(services).card(t)) != Playable.no;

/// Films and series that go on, and those on the watchlist.
Future<(List<Dish>, List<Dish>)> _titleDishes(AppServices services) async {
  final movies = services.movies;
  final on = movies.continuing;
  final begun = {for (final e in on) e.title.key};
  final saved = [
    for (final t in movies.watchlist)
      if (!begun.contains(t.key) &&
          !upcomingTitle(t) &&
          (t.isShow || !movies.watched(t)))
        t,
  ];
  final shows = [
    for (final e in on)
      if (e.title.isShow) e.title,
    for (final t in saved)
      if (t.isShow) t,
  ].where((t) => _titlePlays(services, t)).take(_series);
  final episodes = Map.fromEntries(
    await Future.wait([
      for (final t in shows)
        _or(
          const <TitleEpisode>[],
          () => services.trakt.episodes(t),
        ).then((found) => MapEntry(t.key, found)),
    ]),
  );
  Dish? dish(MediaTitle t, [MovieEntry? e]) {
    if (!t.isShow) {
      if (!_titlePlays(services, t)) return null;
      final length = e != null && e.duration > 0 ? e.duration : t.runtime * 60;
      final position = e == null
          ? 0
          : e.position > 0
          ? e.position
          : (e.percent / 100 * length).round();
      return Dish.ofTitle(t, position: position, length: length);
    }
    final all = episodes[t.key] ?? const [];
    final next = titleUpNext(movies, t, all);
    if (next == null) return null;
    final here =
        e != null && e.season == next.season && e.episode == next.number;
    return Dish.ofTitle(
      t,
      episode: next,
      episodes: all,
      position: here && e.started ? e.position : 0,
      length: here ? e.duration : 0,
    );
  }

  return (
    [for (final e in on) ?dish(e.title, e)],
    [for (final t in saved) ?dish(t)],
  );
}

/// What is popular now, for a profile that watched and saved little.
Future<List<Dish>> _popular(AppServices services, ContentMode content) async {
  final (picked, anime, rows) = await (
    _or(const <Anime>[], () => pickedForYou(services)),
    content == ContentMode.movies
        ? Future.value(const <Anime>[])
        : _or(
            const <Anime>[],
            () async => (await services.catalog.home(adult: false)).trending,
          ),
    content == ContentMode.anime
        ? Future.value(const <String, List<MediaTitle>>{})
        : _or(
            const <String, List<MediaTitle>>{},
            () => shelvesOf(services).load(),
          ),
  ).wait;
  final cards = titleCardsOf(services);
  return [
    for (final a in [...picked, ...anime])
      if (cards.title(a) case final title?) ...[
        if (!title.isShow &&
            !upcomingTitle(title) &&
            _titlePlays(services, title))
          Dish.ofTitle(title),
      ] else if (_plays(services, a) && a.airedEpisodes > 0)
        Dish.ofAnime(a, 1),
    for (final t in [...?rows['Popular movies'], ...?rows['Trending movies']])
      if (!upcomingTitle(t) &&
          !services.movies.watched(t) &&
          _titlePlays(services, t))
        Dish.ofTitle(t),
  ];
}

/// A dish another device sent, with what has to be looked up for it. Null
/// when it cannot be served here.
Future<Dish?> dishFrom(AppServices services, Json sent) async {
  final adult = services.store.adultAllowed;
  final season = number(sent['season']), episode = number(sent['episode']);
  final position = number(sent['position']);
  final Dish dish;
  if (sent['title'] case final Map t) {
    var title = MediaTitle.fromJson(t.cast<String, dynamic>());
    title = await _or(title, () => services.trakt.details(title));
    final episodes = title.isShow
        ? await _or(
            const <TitleEpisode>[],
            () => services.trakt.episodes(title),
          )
        : const <TitleEpisode>[];
    dish = Dish.ofTitle(
      title,
      episode: title.isShow
          ? episodes.firstWhere(
              (e) => e.season == season && e.number == episode,
              orElse: () => TitleEpisode(season: season, number: episode),
            )
          : null,
      episodes: episodes,
      position: position,
    );
  } else {
    final anime = await services.catalog.detail(
      Anime(id: number(sent['anilist_id']), title: ''),
      adult: adult,
    );
    if (anime.isAdult && !adult) return null;
    dish = Dish.ofAnime(anime, episode, position: position);
  }
  return dish.take(number(sent['count']));
}

/// What another device sent, without what cannot be served here.
Future<List<Dish>> dishesFrom(AppServices services, List<Json> sent) async => [
  for (final dish in await Future.wait([
    for (final d in sent) _or(null, () => dishFrom(services, d)),
  ]))
    ?dish,
];

/// The evening a phone sent. Throws when nothing of it can be served.
Future<Menu> menuFromPhone(AppServices services, Json sent) async {
  Future<(Course, Dish)?> course(Json c) async {
    final kind = Course.values.asNameMap()[c['course']];
    if (kind == null) return null;
    final dish = await dishFrom(services, c);
    return dish == null ? null : (kind, dish);
  }

  final courses = await Future.wait([
    for (final c in (sent['courses'] as List).whereType<Map>())
      _or(null, () => course(c.cast<String, dynamic>())),
  ]);
  final served = courses.nonNulls.toList();
  if (served.isEmpty) throw StateError('Nothing on the menu could be found.');
  return Menu(
    served,
    bed: DateTime.fromMillisecondsSinceEpoch(number(sent['bed'])),
  );
}

/// The player for what [evening] has on the table.
PlayerPage eveningPlayer(
  AppServices services,
  Evening evening,
  bool isTV, {
  CastDevice? castTo,
}) {
  final dish = evening.dish, serving = evening.now;
  final title = dish.title;
  if (title == null) {
    return PlayerPage(
      services: services,
      anime: dish.anime!,
      episode: serving.episode,
      isTV: isTV,
      mode: services.store.text('SubOrDub'),
      startAt: serving.position,
      castTo: castTo,
      evening: evening,
    );
  }
  return PlayerPage.title(
    services: services,
    isTV: isTV,
    startAt: serving.position,
    castTo: castTo,
    evening: evening,
    request: titlePlay(
      services,
      title,
      episode: serving.episode == 0
          ? null
          : dish.episodes.firstWhere(
              (e) => e.season == serving.season && e.number == serving.episode,
              orElse: () =>
                  TitleEpisode(season: serving.season, number: serving.episode),
            ),
      episodes: dish.episodes,
    ),
  );
}
