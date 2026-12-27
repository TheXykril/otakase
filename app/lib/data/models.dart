import 'package:html/parser.dart' as html;

import '../words/words.dart';
import 'app_log.dart';

typedef Json = Map<String, dynamic>;

/// The tags that AniList puts into descriptions.
final _plainTag = RegExp(
  r'</?(?:br|i|b|em|strong|p|u)\s*/?>',
  caseSensitive: false,
);
final _markup = RegExp('[<&\r\x00]');

/// The words of a description. A list has one for each of its hundreds of
/// shows, and a page parser for every one of them takes longer than all the
/// rest of reading it, so that is only for what needs one.
String plainText(String? value) {
  final text = (value ?? '').replaceAll(_plainTag, '');
  return text.contains(_markup)
      ? html.parse(value).body?.text.trim() ?? ''
      : text.trim();
}

int number(dynamic value) => value is num ? value.toInt() : 0;

/// Reads every row of [rows] that can be read. A damaged one is left out and
/// noted for [area], instead of taking the rows after it along.
List<T> readRows<T extends Object>(
  dynamic rows,
  T? Function(Json row) read, {
  required String area,
}) {
  final found = <T>[];
  for (final row in rows is List ? rows : const <dynamic>[]) {
    try {
      if (row is! Map) continue;
      final value = read(row.cast<String, dynamic>());
      if (value != null) found.add(value);
    } catch (caught) {
      logCaught(area, caught);
    }
  }
  return found;
}

class Anime {
  const Anime({
    required this.id,
    required this.title,
    this.malId = 0,
    this.nativeTitle = '',
    this.titles = const [],
    this.cover = '',
    this.banner = '',
    this.coverLarge = '',
    this.description = '',
    this.format = '',
    this.status = '',
    this.year = 0,
    this.episodes = 0,
    this.duration = 0,
    this.score = 0,
    this.isAdult = false,
    this.nextEpisode = 0,
    this.nextAiringAt = 0,
    this.genres = const [],
    this.tags = const [],
    this.started,
    this.studio = '',
    this.episodeArt = const [],
    this.related = const [],
    this.recommended = const [],
    this.sequel,
  });
  final int id, malId, year, episodes, duration, nextEpisode, nextAiringAt;

  /// The next season or part, when AniList names one among the relations.
  final Anime? sequel;
  final String nativeTitle;
  final String title,
      cover,
      coverLarge,
      banner,
      description,
      format,
      status,
      studio;
  final double score;
  final bool isAdult;
  final List<String> titles, genres;

  /// The tags most AniList users agree on and the day it started. Only a
  /// search asks for them.
  final List<String> tags;
  final DateTime? started;
  final List<Json> episodeArt;
  final List<Anime> related, recommended;
  String get key => id > 0 ? 'al:$id' : 'mal:$malId';
  int get airedEpisodes => nextEpisode > 0
      ? nextEpisode - 1
      : status == 'NOT_YET_RELEASED'
      ? 0
      : episodes;
  String get formatLabel => switch (format) {
    'MOVIE' => tr('Movie'),
    'SPECIAL' => tr('Special'),
    'MUSIC' => tr('Music'),
    'TV_SHORT' => tr('TV short'),
    'TV_SPECIAL' => tr('TV special'),
    _ => format.replaceAll('_', ' '),
  };
  factory Anime.fromJson(Json j) {
    final t = (j['title'] as Map?)?.cast<String, dynamic>() ?? {};
    final names = [
      t['english'],
      t['romaji'],
      t['native'],
      ...(j['synonyms'] as List? ?? []),
    ].whereType<String>().where((s) => s.trim().isNotEmpty).toSet().toList();
    final next = (j['nextAiringEpisode'] as Map?) ?? {};
    final cover = (j['coverImage'] as Map?) ?? {};
    List<Anime> nested(dynamic list) => (list as List? ?? [])
        .whereType<Map>()
        .map((v) => Anime.fromJson(v.cast<String, dynamic>()))
        .toList();
    final related = ((j['relations'] as Map?)?['edges'] as List? ?? [])
        .whereType<Map>()
        .map((e) => e['node'])
        .whereType<Map>()
        .where((m) => m['type'] == null || m['type'] == 'ANIME')
        .toList();
    final sequel = ((j['relations'] as Map?)?['edges'] as List? ?? [])
        .whereType<Map>()
        .where((e) => e['relationType'] == 'SEQUEL')
        .map((e) => e['node'])
        .whereType<Map>()
        .where((m) => m['type'] == null || m['type'] == 'ANIME')
        .firstOrNull;
    final recommended =
        ((j['recommendations'] as Map?)?['nodes'] as List? ?? [])
            .whereType<Map>()
            .map((e) => e['mediaRecommendation'])
            .whereType<Map>()
            .toList();
    final studios = ((j['studios'] as Map?)?['nodes'] as List? ?? [])
        .whereType<Map>();
    final start = (j['startDate'] as Map?) ?? {};
    return Anime(
      nativeTitle: t['native'] as String? ?? '',
      id: number(j['id']),
      malId: number(j['idMal']),
      title: names.isEmpty ? 'Untitled' : names.first,
      titles: names,
      cover: (cover['large'] ?? cover['extraLarge'] ?? '') as String,
      coverLarge: (cover['extraLarge'] ?? cover['large'] ?? '') as String,
      banner: (j['bannerImage'] ?? '') as String,
      description: plainText(j['description'] as String?),
      format: j['format'] as String? ?? '',
      status: j['status'] as String? ?? '',
      year: number(j['seasonYear'] ?? start['year']),
      episodes: number(j['episodes']),
      duration: number(j['duration']),
      score: number(j['averageScore']) / 10,
      isAdult: j['isAdult'] == true,
      nextEpisode: number(next['episode']),
      nextAiringAt: number(next['airingAt']),
      genres: (j['genres'] as List? ?? []).whereType<String>().toList(),
      tags: [
        for (final t in (j['tags'] as List? ?? []).whereType<Map>())
          if (number(t['rank']) >= 50) '${t['name']}',
      ],
      started: number(start['year']) == 0
          ? null
          : DateTime(
              number(start['year']),
              number(start['month']).clamp(1, 12),
              number(start['day']).clamp(1, 31),
            ),
      studio: studios.isEmpty ? '' : studios.first['name'] as String? ?? '',
      episodeArt: (j['streamingEpisodes'] as List? ?? [])
          .whereType<Map>()
          .map((e) => e.cast<String, dynamic>())
          .toList(),
      related: nested(related),
      recommended: nested(recommended),
      sequel: sequel == null
          ? null
          : Anime.fromJson(sequel.cast<String, dynamic>()),
    );
  }
  factory Anime.fromMal(Json j) {
    final alternative = (j['alternative_titles'] as Map?) ?? {};
    final names = [
      j['title'],
      alternative['en'],
      alternative['ja'],
      ...(alternative['synonyms'] as List? ?? []),
    ].whereType<String>().where((s) => s.isNotEmpty).toSet().toList();
    return Anime(
      nativeTitle: alternative['ja'] as String? ?? '',
      id: 0,
      malId: number(j['id']),
      title: names.isEmpty ? 'Untitled' : names.first,
      titles: names,
      cover:
          ((j['main_picture'] as Map?)?['large'] ??
                  (j['main_picture'] as Map?)?['medium'] ??
                  '')
              as String,
      description: plainText(j['synopsis'] as String?),
      format: (j['media_type'] as String? ?? '').toUpperCase(),
      status: switch (j['status']) {
        'currently_airing' => 'RELEASING',
        'not_yet_aired' => 'NOT_YET_RELEASED',
        _ => 'FINISHED',
      },
      year: number((j['start_season'] as Map?)?['year']),
      episodes: number(j['num_episodes']),
      duration: number(j['average_episode_duration']) ~/ 60,
      score: (j['mean'] as num? ?? 0).toDouble(),
      isAdult: j['nsfw'] == 'black' || j['rating'] == 'rx',
      genres: (j['genres'] as List? ?? [])
          .whereType<Map>()
          .map((g) => g['name'] as String)
          .toList(),
    );
  }
  Json toJson() => {
    'id': id,
    'idMal': malId,
    'title': {
      'native': nativeTitle,
      'english': title,
      'romaji': titles.length > 1 ? titles[1] : title,
    },
    'synonyms': titles,
    'coverImage': {'large': cover, 'extraLarge': coverLarge},
    'bannerImage': banner,
    'description': description,
    'format': format,
    'status': status,
    'seasonYear': year,
    'episodes': episodes,
    'duration': duration,
    'averageScore': (score * 10).round(),
    'isAdult': isAdult,
    'nextAiringEpisode': nextEpisode > 0
        ? {'episode': nextEpisode, 'airingAt': nextAiringAt}
        : null,
    'genres': genres,
    'studios': {
      'nodes': [
        {'name': studio},
      ],
    },
    'streamingEpisodes': episodeArt,
  };
}

class Airing {
  const Airing(this.anime, this.episode, this.at, {this.label = ''});
  final Anime anime;
  final int episode;
  final DateTime at;

  /// The episode line, such as S2E5 for a series; empty says Episode N.
  final String label;
  String get episodeLabel =>
      label.isNotEmpty ? label : tr('Episode {episode}', {'episode': episode});
}

class CatalogPage {
  const CatalogPage(this.items, {this.hasMore = false});
  final List<Anime> items;
  final bool hasMore;
}

class HomeData {
  const HomeData({
    this.trending = const [],
    this.season = const [],
    this.recent = const [],
  });
  final List<Anime> trending, season;
  final List<Airing> recent;
}

class ListEntry {
  const ListEntry(
    this.anime,
    this.status,
    this.progress, {
    this.notes = '',
    this.score = 0,
    this.isRepeating = false,
    this.updatedAt,
    this.isPrivate = false,
    this.repeat = 0,
    this.startedAt = const FuzzyDate(),
    this.completedAt = const FuzzyDate(),
  });
  final String notes;
  final double score;
  final bool isRepeating;
  final DateTime? updatedAt;
  final bool isPrivate;
  final int repeat;
  final FuzzyDate startedAt, completedAt;
  final Anime anime;
  final String status;
  final int progress;
  ListEntry copyWith({
    Anime? anime,
    String? status,
    int? progress,
    double? score,
    String? notes,
    bool? isPrivate,
    int? repeat,
    DateTime? updatedAt,
    FuzzyDate? startedAt,
    FuzzyDate? completedAt,
  }) => ListEntry(
    anime ?? this.anime,
    status ?? this.status,
    progress ?? this.progress,
    score: score ?? this.score,
    notes: notes ?? this.notes,
    isRepeating:
        (status ?? this.status) == 'REPEATING' || status == null && isRepeating,
    updatedAt: updatedAt ?? this.updatedAt,
    isPrivate: isPrivate ?? this.isPrivate,
    repeat: repeat ?? this.repeat,
    startedAt: startedAt ?? this.startedAt,
    completedAt: completedAt ?? this.completedAt,
  );
  Json toJson() => {
    'anime': anime.toJson(),
    'status': status,
    'progress': progress,
    'score': score,
    'notes': notes,
    'isRepeating': isRepeating,
    'updatedAt': updatedAt?.toIso8601String(),
    'private': isPrivate,
    'repeat': repeat,
    'startedAt': startedAt.toJson(),
    'completedAt': completedAt.toJson(),
  };
  factory ListEntry.fromJson(Json j) => ListEntry(
    Anime.fromJson((j['anime'] as Map).cast<String, dynamic>()),
    j['status'] as String,
    number(j['progress']),
    score: (j['score'] as num? ?? 0).toDouble(),
    notes: j['notes'] as String? ?? '',
    isRepeating: j['isRepeating'] == true,
    updatedAt: DateTime.tryParse(j['updatedAt'] as String? ?? ''),
    isPrivate: j['private'] == true,
    repeat: number(j['repeat']),
    startedAt: FuzzyDate.fromJson(j['startedAt']),
    completedAt: FuzzyDate.fromJson(j['completedAt']),
  );
}

class FuzzyDate {
  const FuzzyDate({this.year = 0, this.month = 0, this.day = 0});
  final int year, month, day;
  factory FuzzyDate.fromJson(dynamic value) => value is Map
      ? FuzzyDate(
          year: number(value['year']),
          month: number(value['month']),
          day: number(value['day']),
        )
      : const FuzzyDate();
  factory FuzzyDate.parse(String? value) {
    final parts = (value ?? '').split('-');
    return parts.length == 3
        ? FuzzyDate(
            year: int.tryParse(parts[0]) ?? 0,
            month: int.tryParse(parts[1]) ?? 0,
            day: int.tryParse(parts[2]) ?? 0,
          )
        : const FuzzyDate();
  }
  Json toJson() => {'year': year, 'month': month, 'day': day};
  String get mal => year == 0 || month == 0 || day == 0
      ? ''
      : '${year.toString().padLeft(4, '0')}-${month.toString().padLeft(2, '0')}-${day.toString().padLeft(2, '0')}';
  @override
  bool operator ==(Object other) =>
      other is FuzzyDate &&
      year == other.year &&
      month == other.month &&
      day == other.day;
  @override
  int get hashCode => Object.hash(year, month, day);
}

class AccountPage {
  const AccountPage(this.entries, {this.fromCache = false});
  final List<ListEntry> entries;
  final bool fromCache;
}

/// Whether both are the same show, also when one came from MAL alone.
bool sameShow(Anime a, Anime b) =>
    a.key == b.key || a.malId > 0 && a.malId == b.malId;

/// Episodes from [from] on were taken back as not watched, at [at] in
/// milliseconds since 1970.
typedef Unwatched = ({int from, int at});

class WatchEntry {
  WatchEntry({
    required this.anime,
    this.episode = 1,
    this.position = 0,
    this.duration = 0,
    this.watched = const [],
    this.resumes = const {},
    this.updated = 0,
    this.unwatched,
  });
  final Anime anime;
  final int episode, position, duration, updated;
  final List<int> watched;
  final Map<String, int> resumes;

  /// The last time episodes were taken back. Another device's copy from
  /// before that still has them, and must not bring them back.
  final Unwatched? unwatched;

  int resumeFor(int episode) =>
      resumes['$episode'] ?? (this.episode == episode ? position : 0);

  int contiguousAfter(int progress) {
    final episodes = watched.toSet();
    while (episodes.contains(progress + 1)) {
      progress++;
    }
    return progress;
  }

  factory WatchEntry.fromJson(Json j) => WatchEntry(
    anime: Anime.fromJson((j['anime'] as Map).cast<String, dynamic>()),
    episode: number(j['episode']),
    position: number(j['position']),
    duration: number(j['duration']),
    updated: number(j['updated']),
    watched: (j['watched'] as List? ?? []).map(number).toList(),
    resumes: {
      for (final entry in (j['resumes'] as Map? ?? {}).entries)
        if (entry.key is String) entry.key as String: number(entry.value),
    },
    unwatched: switch (j['unwatched']) {
      {'from': final Object from, 'at': final Object at} => (
        from: number(from),
        at: number(at),
      ),
      _ => null,
    },
  );
  Json toJson() => {
    'anime': anime.toJson(),
    'episode': episode,
    'position': position,
    'duration': duration,
    'updated': updated,
    'watched': watched,
    if (resumes.isNotEmpty) 'resumes': resumes,
    if (unwatched case final back?)
      'unwatched': {'from': back.from, 'at': back.at},
  };
}

class SkipSpan {
  const SkipSpan(
    this.type,
    this.start,
    this.end, {
    this.source = '',
    this.id = '',
  });
  final String type;
  final double start, end;

  /// Where the times came from: a skip time service, or empty for the
  /// source playing the episode.
  final String source;

  /// The AniSkip id a vote names; empty for other services.
  final String id;
  bool contains(double seconds) => seconds >= start && seconds < end;
  String get label => switch (type) {
    'op' => tr('Skip Intro'),
    'recap' => tr('Skip Recap'),
    _ => tr('Skip Ending'),
  };
}

/// One of each list, then the second of each, and so on.
List<T> dealt<T>(List<List<T>> lists) => [
  for (var i = 0; lists.any((list) => i < list.length); i++)
    for (final list in lists)
      if (i < list.length) list[i],
];

/// AniList reads an explicit null variable as a filter on null, so a search
/// with format: null finds nothing and Media(idMal: null) finds no show.
/// Unset variables are left out instead.
Json graphVariables(Json variables) =>
    Map.fromEntries(variables.entries.where((e) => e.value != null));
