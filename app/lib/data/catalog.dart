import 'dart:convert';
import 'dart:developer' as developer;

import 'package:http/http.dart' as http;

import 'app_log.dart';
import 'big_json.dart';
import 'memory.dart';
import 'models.dart';
import 'episode_metadata.dart';
import 'in_season.dart';
import 'search_filters.dart';
import 'whole_story.dart';
import '../words/words.dart';

class CatalogFailure implements Exception {
  const CatalogFailure(this.message, {this.statusCode, this.detail});
  final String message;
  final int? statusCode;
  final String? detail;
  bool get retryable =>
      statusCode == 429 ||
      (statusCode != null && statusCode! >= 500 && statusCode! < 600);
  @override
  String toString() => message;
}

const mediaFields =
    '''id idMal type title { romaji english native } synonyms isAdult
  coverImage { large extraLarge } bannerImage description(asHtml:false) averageScore
  format status seasonYear episodes duration genres startDate { year }
  nextAiringEpisode { episode airingAt }''';

class Catalog {
  Catalog({
    http.Client? client,
    void Function(String)? log,
    Future<void> Function(Duration)? delay,
    DateTime Function()? now,
  }) : client = client ?? http.Client(),
       log = log ?? _log,
       delay = delay ?? Future<void>.delayed,
       now = now ?? DateTime.now;
  static void _log(String message) =>
      developer.log(message, name: 'otakase.catalog');
  final http.Client client;
  final void Function(String) log;
  final Future<void> Function(Duration) delay;
  final DateTime Function() now;
  final Map<String, ({DateTime expires, Json data})> _cache = {};
  final Map<String, Anime> _details = {};
  final Map<String, ({DateTime expires, WholeStory? story})> _stories = {};
  late final _episodes = EpisodeMetadata(client: client, log: log, now: now);
  void clear() {
    _cache.clear();
    _details.clear();
    _stories.clear();
    _episodes.clear();
  }

  Future<Json> graph(
    String query,
    Json variables, {
    Duration ttl = const Duration(minutes: 10),
  }) async {
    final key = jsonEncode([query, variables]);
    final cache = _cache[key];
    if (cache != null && cache.expires.isAfter(now())) {
      return cache.data;
    }
    final http.Response response;
    try {
      response = await client
          .post(
            Uri.https('graphql.anilist.co'),
            headers: {
              'Content-Type': 'application/json',
              'Accept': 'application/json',
            },
            body: jsonEncode({
              'query': query,
              'variables': graphVariables(variables),
            }),
          )
          .timeout(const Duration(seconds: 20));
    } catch (e) {
      throw CatalogFailure(
        tr('Unable to reach AniList. Check your connection and retry.'),
        detail: e.toString(),
      );
    }
    if (response.statusCode == 429) {
      throw CatalogFailure(
        tr('AniList is rate limiting requests. Try again shortly.'),
        statusCode: 429,
      );
    }
    if (response.statusCode != 200) {
      throw CatalogFailure(
        tr('AniList is unavailable ({status}). Retry in a moment.', {
          'status': response.statusCode,
        }),
        statusCode: response.statusCode,
      );
    }
    final Json body;
    try {
      body = (await readJson(response.bodyBytes) as Map)
          .cast<String, dynamic>();
    } catch (e) {
      throw CatalogFailure(
        tr('AniList returned an unreadable response.'),
        statusCode: response.statusCode,
        detail: e.toString(),
      );
    }
    final errors = (body['errors'] as List? ?? []).whereType<Map>().toList();
    if (errors.isNotEmpty || body['data'] == null) {
      throw CatalogFailure(
        tr('This AniList data is unavailable or private.'),
        statusCode: errors.isEmpty ? null : number(errors.first['status']),
        detail: errors.map((e) => e['message']).whereType<String>().join('; '),
      );
    }
    final data = (body['data'] as Map).cast<String, dynamic>();
    remember(_cache, key, (expires: now().add(ttl), data: data));
    return data;
  }

  List<Anime> _media(dynamic items, bool adult) => (items as List? ?? [])
      .whereType<Map>()
      .map((e) => Anime.fromJson(e.cast<String, dynamic>()))
      .where((m) => adult || !m.isAdult)
      .toList();
  List<Airing> _airing(dynamic items, bool adult) => (items as List? ?? [])
      .whereType<Map>()
      .where((e) => e['media'] is Map)
      .map(
        (e) => Airing(
          Anime.fromJson((e['media'] as Map).cast<String, dynamic>()),
          number(e['episode']),
          DateTime.fromMillisecondsSinceEpoch(number(e['airingAt']) * 1000),
        ),
      )
      .where((e) => adult || !e.anime.isAdult)
      .toList();
  Future<HomeData> home({required bool adult}) async {
    final now = DateTime.now();
    final season = ['WINTER', 'SPRING', 'SUMMER', 'FALL'][(now.month - 1) ~/ 3];
    final query =
        '''query(\$adult:Boolean,\$season:MediaSeason,\$year:Int,\$now:Int,\$week:Int){
      trending:Page(perPage:15){media(type:ANIME,isAdult:\$adult,sort:TRENDING_DESC){$mediaFields}}
      popular:Page(perPage:20){media(type:ANIME,isAdult:\$adult,season:\$season,seasonYear:\$year,sort:POPULARITY_DESC){$mediaFields}}
      recent:Page(perPage:40){airingSchedules(airingAt_lesser:\$now,airingAt_greater:\$week,sort:TIME_DESC){episode airingAt media{$mediaFields}}}
    }''';
    final data = await graph(query, {
      'adult': adult ? null : false,
      'season': season,
      'year': now.year,
      'now': now.millisecondsSinceEpoch ~/ 1000,
      'week':
          now.subtract(const Duration(days: 7)).millisecondsSinceEpoch ~/ 1000,
    });
    return HomeData(
      trending: _media((data['trending'] as Map?)?['media'], adult),
      season: _media((data['popular'] as Map?)?['media'], adult),
      recent: _airing((data['recent'] as Map?)?['airingSchedules'], adult),
    );
  }

  /// Anime by name, or the most popular when [query] is empty, a page at a
  /// time.
  Future<CatalogPage> search(
    String query, {
    required bool adult,
    int page = 1,
    SearchFilters filters = const SearchFilters(),
  }) async {
    final order = switch (filters.sort) {
      'POPULAR' => 'POPULARITY_DESC',
      'TRENDING' => 'TRENDING_DESC',
      'SCORE' => 'SCORE_DESC',
      'NEWEST' => 'START_DATE_DESC',
      _ => query.trim().isEmpty ? 'POPULARITY_DESC' : 'SEARCH_MATCH',
    };
    final data = await graph(
      '''query(\$q:String,\$adult:Boolean,\$page:Int,\$formats:[MediaFormat],\$skip:[MediaFormat],\$season:MediaSeason,\$year:Int,\$genres:[String],\$tags:[String],\$notGenres:[String],\$notTags:[String],\$rank:Int,\$status:MediaStatus,\$not:MediaStatus,\$from:FuzzyDateInt,\$to:FuzzyDateInt,\$score:Int,\$longer:Int,\$shorter:Int,\$country:CountryCode){Page(page:\$page,perPage:30){pageInfo{hasNextPage}media(search:\$q,type:ANIME,isAdult:\$adult,format_in:\$formats,format_not_in:\$skip,season:\$season,seasonYear:\$year,genre_in:\$genres,tag_in:\$tags,genre_not_in:\$notGenres,tag_not_in:\$notTags,minimumTagRank:\$rank,status:\$status,status_not:\$not,startDate_greater:\$from,startDate_lesser:\$to,averageScore_greater:\$score,duration_greater:\$longer,duration_lesser:\$shorter,countryOfOrigin:\$country,sort:$order){$mediaFields tags{name rank} startDate{month day}}}}''',
      {
        'q': query.trim().isEmpty ? null : query.trim(),
        'adult': adult ? null : false,
        'page': page,
        ...filters.animeQuery,
      },
    );
    final p = (data['Page'] as Map);
    return CatalogPage(
      _media(p['media'], adult),
      hasMore: (p['pageInfo'] as Map?)?['hasNextPage'] == true,
    );
  }

  /// The first shows of each of [genres] in [sort] order. AniList takes a
  /// list of genres to mean all of them at once, so each is its own lookup.
  Future<Map<String, List<Anime>>> _byGenre(
    List<String> genres,
    String sort, {
    required int each,
  }) async {
    final lookups = [
      for (final (i, genre) in genres.indexed)
        'g$i:Page(perPage:$each){media(type:ANIME,genre:${jsonEncode(genre)},isAdult:false,format_not_in:[MUSIC],sort:$sort){$mediaFields}}',
    ];
    final data = await graph(
      'query{${lookups.join()}}',
      {},
      ttl: const Duration(hours: 6),
    );
    return {
      for (final (i, genre) in genres.indexed)
        genre: _media((data['g$i'] as Map?)?['media'], false),
    };
  }

  /// Shows trending now in any of [genres], those in more of them first.
  Future<List<Anime>> picks(List<String> genres) async {
    final found = await _byGenre(genres, 'TRENDING_DESC', each: 10);
    final shows = {
      for (final a in found.values.expand((shows) => shows)) a.key: a,
    }.values;
    int shared(Anime a) => a.genres.where(genres.contains).length;
    return [
      for (var n = genres.length; n > 0; n--)
        ...shows.where((a) => shared(a) == n),
    ];
  }

  /// The best-known shows of each of [genres].
  Future<Map<String, List<Anime>>> popularByGenre(List<String> genres) =>
      _byGenre(genres, 'POPULARITY_DESC', each: genres.length);

  Future<Anime> detail(Anime anime, {required bool adult}) async {
    for (var attempt = 0; ; attempt++) {
      try {
        final d = await graph(
          '''query(\$id:Int,\$mal:Int,\$adult:Boolean){Media(id:\$id,idMal:\$mal,type:ANIME,isAdult:\$adult){$mediaFields
      studios(isMain:true){nodes{name}}
      streamingEpisodes{title thumbnail url site}
      relations{edges{relationType node{$mediaFields}}}
      recommendations(perPage:15,sort:RATING_DESC){nodes{mediaRecommendation{$mediaFields}}}
    }}''',
          {
            'id': anime.id > 0 ? anime.id : null,
            'mal': anime.id > 0 ? null : anime.malId,
            'adult': adult ? null : false,
          },
        );
        final raw = (d['Media'] as Map).cast<String, dynamic>();
        var result = Anime.fromJson(raw);
        if (!adult && result.isAdult) throw _unavailable;
        final episodes = await _episodes.load(
          result.id,
          result.episodeArt,
          result.airedEpisodes,
          malId: result.malId,
        );
        result = Anime.fromJson({...raw, 'streamingEpisodes': episodes});
        _details[anime.key] = result;
        _details[result.key] = result;
        if (result.malId > 0) _details['mal:${result.malId}'] = result;
        return result;
      } catch (e) {
        final failure = e is CatalogFailure ? e : null;
        log(
          'Show details ${anime.key}, attempt ${attempt + 1}: ${failure?.detail?.isNotEmpty == true ? failure!.detail : e}${failure?.statusCode != null ? ' (HTTP/status ${failure!.statusCode})' : ''}',
        );
        if (attempt == 0 && failure?.retryable == true) {
          await delay(const Duration(milliseconds: 600));
          continue;
        }
        final cached = _details[anime.key];
        if (failure?.statusCode != 403 &&
            cached != null &&
            (adult || !cached.isAdult)) {
          return cached;
        }
        // AniList also answers 404 for an 18+ title this profile hides.
        if (failure?.statusCode == 404) throw _unavailable;
        rethrow;
      }
    }
  }

  /// Everything new that [season] brings, most awaited first: series for TV
  /// and the web, without films and extras.
  Future<List<SeasonShow>> newAnime(Season season) async {
    final shows = <int, SeasonShow>{};
    for (var page = 1; page <= 4; page++) {
      final data = await graph(
        '''query(\$season:MediaSeason,\$year:Int,\$page:Int){Page(page:\$page,perPage:50){pageInfo{hasNextPage}media(type:ANIME,isAdult:false,season:\$season,seasonYear:\$year,format_in:[TV,TV_SHORT,ONA],sort:POPULARITY_DESC){$mediaFields startDate{month day}
      relations{edges{relationType node{id type format episodes title{romaji english native}}}}}}}''',
        {'season': season.code, 'year': season.year, 'page': page},
        ttl: const Duration(hours: 6),
      );
      final found = data['Page'] as Map? ?? const {};
      for (final m in (found['media'] as List? ?? []).whereType<Map>()) {
        final show = SeasonShow.fromJson(m.cast<String, dynamic>());
        if (!show.anime.isAdult) shows.putIfAbsent(show.anime.id, () => show);
      }
      if ((found['pageInfo'] as Map?)?['hasNextPage'] != true) break;
    }
    return shows.values.toList();
  }

  /// Every part of the story [anime] is one of, or null when it stands alone.
  Future<WholeStory?> wholeStory(Anime anime, {required bool adult}) async {
    if (anime.id <= 0) return null;
    String keyOf(int id) => '$adult:$id';
    final kept = _stories[keyOf(anime.id)];
    if (kept != null && kept.expires.isAfter(now())) return kept.story;
    const ttl = Duration(hours: 12);
    final walk = StoryWalk(anime.id);
    // The longest story there is takes seven requests.
    for (var i = 0; i < 10 && walk.next.isNotEmpty; i++) {
      final data = await graph(familyQuery, {'ids': walk.next}, ttl: ttl);
      walk.add(
        ((data['Page'] as Map?)?['media'] as List? ?? []).whereType<Map>().map(
          (m) => m.cast<String, dynamic>(),
        ),
      );
    }
    final story = walk.story(adult: adult);
    final entry = (expires: now().add(ttl), story: story);
    for (final id in {anime.id, ...?story?.parts.map((p) => p.anime.id)}) {
      remember(_stories, keyOf(id), entry, max: 400);
    }
    return story;
  }

  static CatalogFailure get _unavailable =>
      CatalogFailure(tr('This title is unavailable.'), statusCode: 403);

  Future<List<Airing>> schedule(
    DateTime day, {
    required bool adult,
    int page = 1,
  }) async {
    final start = DateTime(day.year, day.month, day.day);
    final end = DateTime(day.year, day.month, day.day + 1);
    final d = await graph(
      '''query(\$from:Int,\$to:Int,\$page:Int){Page(page:\$page,perPage:50){airingSchedules(airingAt_greater:\$from,airingAt_lesser:\$to,sort:TIME){episode airingAt media{$mediaFields}}}}''',
      {
        'from': start.millisecondsSinceEpoch ~/ 1000,
        'to': end.millisecondsSinceEpoch ~/ 1000,
        'page': page,
      },
    );
    return _airing((d['Page'] as Map?)?['airingSchedules'], adult);
  }

  Future<bool> isFiller(int malId, int episode) async {
    if (malId <= 0) return false;
    try {
      final r = await client
          .get(Uri.https('api.jikan.moe', '/v4/anime/$malId/episodes/$episode'))
          .timeout(const Duration(seconds: 5));
      return r.statusCode == 200 &&
          (jsonDecode(r.body)['data'] as Map?)?['filler'] == true;
    } catch (caught) {
      logCaught('catalog', caught);
      return false;
    }
  }
}
