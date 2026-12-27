import 'dart:math';

import 'episode_metadata.dart' show episodeNumber;
import 'models.dart';
import 'trakt.dart' show MediaTitle, TitleEpisode;
import '../words/words.dart';

/// What time it is for an evening; tests and pictures set it.
DateTime Function() eveningClock = DateTime.now;

/// One film or episode of an evening. Times are in seconds.
class Serving {
  const Serving({
    this.season = 0,
    this.episode = 0,
    required this.length,
    this.position = 0,
  });

  /// Both 0 for a film.
  final int season, episode;
  final int length, position;
  int get left => max(0, length - position);
}

/// A film, or a show from the episode it goes on with.
class Dish {
  const Dish({
    this.anime,
    this.title,
    this.episodes = const [],
    required this.servings,
    this.rest = const [],
  }) : assert(anime != null || title != null);
  final Anime? anime;
  final MediaTitle? title;

  /// Every episode of the series [title] is.
  final List<TitleEpisode> episodes;

  /// The film, or the next episodes in order.
  final List<Serving> servings;

  /// What the show would go on with after them.
  final List<Serving> rest;

  /// A still of [serving], or a wide picture of the show or film.
  String picture(Serving serving) {
    final still = switch (anime) {
      final anime? =>
        anime.episodeArt
                .where((e) => episodeNumber(e) == serving.episode)
                .firstOrNull?['thumbnail']
            as String?,
      null =>
        episodes
            .where(
              (e) => e.season == serving.season && e.number == serving.episode,
            )
            .firstOrNull
            ?.thumbnail,
    };
    return still != null && still.isNotEmpty
        ? still
        : anime?.banner ?? title!.fanart;
  }

  /// [anime] from [episode] on, as far as it is out.
  factory Dish.ofAnime(
    Anime anime,
    int episode, {
    int position = 0,
    int length = 0,
  }) {
    final usual = (anime.duration > 0 ? anime.duration : 24) * 60;
    return Dish(
      anime: anime,
      servings: [
        Serving(
          episode: episode,
          length: length > position ? length : usual,
          position: position,
        ),
        for (
          var e = episode + 1;
          e <= min(anime.airedEpisodes, episode + _far);
          e++
        )
          Serving(episode: e, length: usual),
      ],
    );
  }

  /// The film [title], or that series from [episode] of [episodes] on.
  factory Dish.ofTitle(
    MediaTitle title, {
    TitleEpisode? episode,
    List<TitleEpisode> episodes = const [],
    int position = 0,
    int length = 0,
  }) {
    int usual(int runtime) =>
        (runtime > 0
            ? runtime
            : title.runtime > 0
            ? title.runtime
            : title.isShow
            ? 45
            : 110) *
        60;
    final from = episode == null
        ? -1
        : episodes.indexWhere(
            (e) => e.season == episode.season && e.number == episode.number,
          );
    return Dish(
      title: title,
      episodes: episodes,
      servings: [
        Serving(
          season: episode?.season ?? 0,
          episode: episode?.number ?? 0,
          length: length > position ? length : usual(episode?.runtime ?? 0),
          position: position,
        ),
        if (from >= 0)
          for (final e in episodes.skip(from + 1).take(_far))
            Serving(
              season: e.season,
              episode: e.number,
              length: usual(e.runtime),
            ),
      ],
    );
  }

  static const _far = 7;

  String get key => anime?.key ?? title!.key;
  String get name => anime?.title ?? title!.title;
  String get cover {
    final a = anime;
    if (a == null) return title!.poster;
    return a.coverLarge.isNotEmpty ? a.coverLarge : a.cover;
  }

  bool get film => servings.first.episode == 0 || anime?.format == 'MOVIE';

  /// Left in the middle.
  bool get begun => servings.first.position > 0;

  int get seconds => servings.fold(0, (sum, s) => sum + s.left);

  Dish take(int count) {
    final all = [...servings, ...rest];
    return Dish(
      anime: anime,
      title: title,
      episodes: episodes,
      servings: all.take(count).toList(),
      rest: all.skip(count).toList(),
    );
  }

  /// As another device gets it, which looks the rest up.
  Json toJson() => {
    if (anime case final a?) 'anilist_id': a.id,
    if (title case final t?) 'title': {...t.remote}..remove('poster'),
    if (servings.first.season > 0) 'season': servings.first.season,
    if (servings.first.episode > 0) 'episode': servings.first.episode,
    if (begun) 'position': servings.first.position,
    'count': servings.length,
  };

  /// One more of the same show, or null when nothing is left of it.
  Dish? get another => rest.isEmpty
      ? null
      : Dish(
          anime: anime,
          title: title,
          episodes: episodes,
          servings: [rest.first],
          rest: rest.skip(1).toList(),
        );

  /// What of it is served: "Episode 3, 16 min left".
  String get label {
    final first = servings.first, last = servings.last;
    final what = film
        ? tr('Film')
        : servings.length == 1
        ? _episode(first)
        : first.season != 0
        ? tr('{from} to {to}', {'from': _episode(first), 'to': _episode(last)})
        : servings.length == 2
        ? tr('Episodes {from} and {to}', {
            'from': first.episode,
            'to': last.episode,
          })
        : tr('Episodes {from} to {to}', {
            'from': first.episode,
            'to': last.episode,
          });
    final time = runningTime(seconds);
    return servings.length == 1 && begun
        ? tr('{what}, {time} left', {'what': what, 'time': time})
        : '$what, $time';
  }

  static String _episode(Serving s) => s.season == 0
      ? tr('Episode {n}', {'n': s.episode})
      : 'S${s.season}E${s.episode}';
}

/// "2 h 12 min", never less than a minute.
String runningTime(int seconds) {
  final minutes = max(1, (seconds / 60).round());
  final hours = minutes ~/ 60, rest = minutes % 60;
  return hours == 0
      ? tr('{minutes} min', {'minutes': minutes})
      : rest == 0
      ? tr('{hours} h', {'hours': hours})
      : tr('{hours} h {minutes} min', {'hours': hours, 'minutes': rest});
}

/// The courses of a menu, by the kanji and the name they go by.
enum Course {
  first('先', 'First bite'),
  main('主', 'Main course'),
  last('締', 'To finish'),
  extra('続', 'One more');

  const Course(this.kanji, this._label);
  final String kanji, _label;
  String get label => tr(_label);
}

/// What an evening serves until [bed].
class Menu {
  const Menu(this.courses, {required this.bed});
  final List<(Course, Dish)> courses;
  final DateTime bed;

  int get seconds => courses.fold(0, (sum, c) => sum + c.$2.seconds);

  /// When each course begins, and at last when the evening is over, when it
  /// starts at [now].
  List<DateTime> times(DateTime now) {
    final out = [now];
    for (final (_, dish) in courses) {
      out.add(out.last.add(Duration(seconds: dish.seconds)));
    }
    return out;
  }

  /// Says whether two menus serve the same.
  String get signature =>
      [for (final (_, d) in courses) '${d.key}x${d.servings.length}'].join(' ');

  /// As the phone remote sends it, which has room for little.
  Json toJson() => {
    'bed': bed.millisecondsSinceEpoch,
    'courses': [
      for (final (course, dish) in courses)
        {'course': course.name, ...dish.toJson()},
    ],
  };
}

/// Finding a copy, and getting up for a glass of water.
const _pause = Duration(minutes: 1);

/// The most of one show in a course.
const _most = {Course.first: 2, Course.main: 6, Course.last: 4};

/// Puts an evening together from [dishes], the ones to offer first at the
/// front, so that it is over by [bed]. Each [seed] picks differently, 0 the
/// most likely. Null when nothing fits any more.
Menu? planMenu(
  List<Dish> dishes, {
  required DateTime now,
  required DateTime bed,
  int seed = 0,
}) {
  final random = Random(seed);
  var room = bed.difference(now).inSeconds;
  int cost(Serving s) => s.left + _pause.inSeconds;
  bool fits(Dish d) => cost(d.servings.first) <= room;

  /// One of [from] that fits. Those at the front come up more often.
  Dish? pick(Iterable<Dish> from) {
    final fit = from.where(fits).toList();
    if (fit.isEmpty) return null;
    if (seed == 0) return fit.first;
    var ticket = random.nextDouble();
    for (final d in fit) {
      ticket -= .3;
      if (ticket <= 0) return d;
    }
    return fit[random.nextInt(fit.length)];
  }

  final films = dishes.where((d) => d.film),
      shows = dishes.where((d) => !d.film);
  final chosen = <Course, (Dish, int)>{};
  void serve(Course course, Dish? dish) {
    if (dish == null) return;
    chosen[course] = (dish, 1);
    room -= cost(dish.servings.first);
  }

  bool free(Dish d) => chosen.values.every((c) => c.$1.key != d.key);

  final film = seed == 0 || random.nextInt(3) > 0 ? pick(films) : null;
  serve(Course.main, film ?? pick(shows) ?? pick(films));
  if (chosen.isEmpty) return null;
  serve(
    Course.first,
    pick(shows.where((d) => free(d) && d.begun)) ?? pick(shows.where(free)),
  );
  serve(Course.last, pick(shows.where(free)));

  // More of the same until bedtime, taking turns.
  for (var grown = true; grown;) {
    grown = false;
    for (final course in const [Course.main, Course.last, Course.first]) {
      final (dish, count) = chosen[course] ?? (null, 0);
      if (dish == null ||
          count >= _most[course]! ||
          count >= dish.servings.length ||
          cost(dish.servings[count]) > room) {
        continue;
      }
      chosen[course] = (dish, count + 1);
      room -= cost(dish.servings[count]);
      grown = true;
    }
  }
  return Menu([
    for (final course in const [Course.first, Course.main, Course.last])
      if (chosen[course] case (final dish, final count)?)
        (course, dish.take(count)),
  ], bed: bed);
}

/// An evening being served: the player gets the course on the table and asks
/// for the next one as each episode ends.
class Evening {
  const Evening(
    this.menu, {
    this.course = 0,
    this.serving = 0,
    required this.began,
  });
  final Menu menu;

  /// The course on the table and which of its episodes plays.
  final int course, serving;
  final DateTime began;

  Dish get dish => menu.courses[course].$2;
  Course get kind => menu.courses[course].$1;
  Serving get now => dish.servings[serving];

  /// This long past bedtime is still on time.
  static const _late = Duration(minutes: 5);

  /// What comes once the episode on screen ends at [at], or null when the
  /// kitchen closes. An evening that was stopped for a while leaves out what
  /// would now run past bedtime.
  Evening? after({
    required int season,
    required int episode,
    required DateTime at,
  }) {
    bool fits(Serving s) =>
        !at.add(Duration(seconds: s.left)).isAfter(menu.bed.add(_late));
    // Someone may have picked another episode by hand.
    final on = dish.servings.indexWhere(
      (s) => s.season == season && s.episode == episode,
    );
    if (on >= 0 &&
        on + 1 < dish.servings.length &&
        fits(dish.servings[on + 1])) {
      return Evening(menu, course: course, serving: on + 1, began: began);
    }
    for (var c = course + 1; c < menu.courses.length; c++) {
      if (fits(menu.courses[c].$2.servings.first)) {
        return Evening(menu, course: c, began: began);
      }
    }
    return null;
  }

  /// The evening with [dish] on top, whatever the time.
  Evening more(Dish dish) => Evening(
    Menu([...menu.courses, (Course.extra, dish)], bed: menu.bed),
    course: menu.courses.length,
    began: began,
  );
}

/// The next bedtime at [minutes] past midnight, seen from [now]: one that
/// has just passed is tomorrow's.
DateTime bedtimeAt(int minutes, DateTime now) {
  DateTime on(int day) =>
      DateTime(now.year, now.month, day, minutes ~/ 60, minutes % 60);
  final today = on(now.day);
  return today.isAfter(now) ? today : on(now.day + 1);
}
