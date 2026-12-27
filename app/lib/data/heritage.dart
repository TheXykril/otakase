import 'dart:async';

import 'app_log.dart';
import 'auth.dart';
import 'models.dart';
import 'store.dart';

const episodeMilestones = [50, 100, 250, 500, 1000, 2500, 5000, 10000];
({int play, int record}) milestoneToCelebrate(
  int total,
  int celebrated,
  bool seen,
) {
  final reached = episodeMilestones.where((m) => m <= total).lastOrNull ?? 0;
  if (!seen) return (play: 0, record: reached);
  if (reached > celebrated) return (play: reached, record: reached);
  return (play: 0, record: celebrated);
}

class WatchStats {
  const WatchStats({
    this.anime = 0,
    this.episodes = 0,
    this.minutes = 0,
    this.completed = 0,
    this.meanScore = 0,
    this.topGenre = '',
  });
  final int anime, episodes, minutes, completed;
  final double meanScore;
  final String topGenre;
  factory WatchStats.fromJson(Json j) => WatchStats(
    anime: number(j['anime']),
    episodes: number(j['episodes']),
    minutes: number(j['minutes']),
    completed: number(j['completed']),
    meanScore: (j['mean_score'] as num? ?? 0).toDouble(),
    topGenre: j['top_genre'] as String? ?? '',
  );
  factory WatchStats.anilist(Json j) => WatchStats(
    anime: number(j['count']),
    episodes: number(j['episodesWatched']),
    minutes: number(j['minutesWatched']),
    completed:
        (j['statuses'] as List? ?? [])
            .whereType<Map>()
            .where((s) => s['status'] == 'COMPLETED')
            .map((s) => number(s['count']))
            .firstOrNull ??
        0,
    meanScore: (j['meanScore'] as num? ?? 0).toDouble(),
    topGenre:
        ((j['genres'] as List? ?? []).firstOrNull as Map?)?['genre']
            as String? ??
        '',
  );
  factory WatchStats.mal(Json j) => WatchStats(
    anime: number(j['num_items']),
    episodes: number(j['num_episodes']),
    minutes: ((j['num_days_watched'] as num? ?? 0) * 24 * 60).round(),
    completed: number(j['num_items_completed']),
    meanScore: (j['mean_score'] as num? ?? 0).toDouble(),
  );
}

class StatsRepository {
  StatsRepository(this.auth);
  final AuthService auth;
  Future<int> totalEpisodes() async {
    if (auth.signedIn('AniList')) {
      try {
        final r = await auth.graph(
          'query { Viewer { statistics { anime { episodesWatched } } } }',
          {},
        );
        return number(r['Viewer']?['statistics']?['anime']?['episodesWatched']);
      } catch (caught) {
        logCaught('heritage', caught);
        if (!auth.signedIn('MAL')) rethrow;
      }
    }
    final r = await auth.mal('GET', '/users/@me', {
      'fields': 'anime_statistics',
    });
    return number(r['anime_statistics']?['num_episodes']);
  }

  Future<WatchStats?> snapshot() async {
    if (!auth.hasAccounts) return null;
    try {
      return await _snapshot().timeout(const Duration(seconds: 8));
    } catch (caught) {
      logCaught('heritage', caught);
      return null;
    }
  }

  Future<WatchStats> _snapshot() async {
    if (auth.signedIn('AniList')) {
      try {
        final r = await auth.graph(
          'query { Viewer { statistics { anime { count episodesWatched minutesWatched meanScore genres(limit:3,sort:COUNT_DESC){genre count} statuses(sort:COUNT_DESC){status count} } } } }',
          {},
        );
        return WatchStats.anilist(
          (r['Viewer']['statistics']['anime'] as Map).cast<String, dynamic>(),
        );
      } catch (caught) {
        logCaught('heritage', caught);
        if (!auth.signedIn('MAL')) rethrow;
      }
    }
    final r = await auth.mal('GET', '/users/@me', {
      'fields': 'anime_statistics',
    });
    return WatchStats.mal(
      (r['anime_statistics'] as Map).cast<String, dynamic>(),
    );
  }
}

/// Watch milestones: the film plays on exit at 50, 100, 250… episodes.
class Heritage {
  Heritage(this.store, this.stats);
  final AppStore store;
  final StatsRepository stats;
  bool progressWritten = false, closed = false;

  Future<int>? _total;

  /// Asks for the number of episodes ahead of [milestoneOnExit].
  void prepareExit() {
    if (!progressWritten || !stats.auth.hasAccounts || closed) return;
    _total = stats.totalEpisodes().timeout(const Duration(seconds: 4))
      ..ignore();
  }

  /// The milestone to celebrate. Without an answer within a second there is
  /// none this time: leaving comes first, and the next exit catches up.
  Future<int> milestoneOnExit() async {
    if (!progressWritten || !stats.auth.hasAccounts || closed) return 0;
    if (_total == null) prepareExit();
    final asked = _total!;
    _total = null;
    try {
      final total = await asked.timeout(const Duration(seconds: 1));
      if (closed) return 0;
      final old = store.value('Milestone');
      final decision = milestoneToCelebrate(total, number(old), old is int);
      if (old == null || decision.record != old) {
        await store.set('Milestone', decision.record);
      }
      return decision.play;
    } catch (caught) {
      logCaught('heritage', caught);
      return 0;
    }
  }
}
