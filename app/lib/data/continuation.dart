import 'dart:math';

import 'models.dart';
import 'synced_resume.dart';
import 'tracker_merge.dart';
import '../words/dates.dart';
import '../words/words.dart';

class UpcomingEpisode {
  const UpcomingEpisode(
    this.anime,
    this.episode,
    this.airingAt, {
    this.updated = 0,
  });
  final Anime anime;
  final int episode, airingAt;

  /// When it was last watched, in milliseconds since 1970, or 0.
  final int updated;

  DateTime get airsAt => DateTime.fromMillisecondsSinceEpoch(airingAt * 1000);

  /// The day it airs, as people say it: Tonight, Tomorrow, Monday, 24 Dec.
  String day(DateTime now) {
    final at = airsAt;
    final days = DateTime.utc(
      at.year,
      at.month,
      at.day,
    ).difference(DateTime.utc(now.year, now.month, now.day)).inDays;
    return switch (days) {
      <= 0 => at.hour < 18 ? tr('Today') : tr('Tonight'),
      1 => tr('Tomorrow'),
      < 7 => dayName(at.weekday),
      _ => shortDayAndMonth(at),
    };
  }
}

/// Where you are in an episode: "Ep 03 · 17 min left".
String episodeCaption(WatchEntry e) {
  final episode = tr('Ep {episode}', {
    'episode': e.episode.toString().padLeft(2, '0'),
  });
  if (e.position <= 0) {
    return e.anime.duration > 0
        ? tr('{episode} · {duration} min', {
            'episode': episode,
            'duration': e.anime.duration,
          })
        : episode;
  }
  final left = ((e.duration - e.position) / 60).ceil();
  return e.duration > 0 && left > 0
      ? tr('{episode} · {left} min left', {'episode': episode, 'left': left})
      : episode;
}

class Continuation {
  const Continuation(this.continueWatching, this.upNext);
  final List<WatchEntry> continueWatching;
  final List<UpcomingEpisode> upNext;
}

Continuation buildContinuation(
  List<ListEntry> list,
  List<WatchEntry> history, {
  required bool adult,
  required DateTime now,
}) {
  final remaining = {for (final h in history) h.anime.key: h};
  final rows = <WatchEntry>[], upNext = <UpcomingEpisode>[];
  void add(
    Anime anime,
    int progress,
    String notes,
    int updated,
    WatchEntry? local,
  ) {
    if (!adult && anime.isAdult ||
        anime.format == 'MUSIC' ||
        anime.status == 'NOT_YET_RELEASED') {
      return;
    }
    final next = progress + 1;
    final aired = anime.nextEpisode > 1
        ? anime.nextEpisode - 1
        : anime.episodes;
    if (aired > 0 && next > aired) {
      if (anime.status == 'RELEASING' &&
          anime.nextEpisode > 1 &&
          anime.nextAiringAt > now.millisecondsSinceEpoch ~/ 1000) {
        upNext.add(
          UpcomingEpisode(
            anime,
            anime.nextEpisode,
            anime.nextAiringAt,
            updated: updated,
          ),
        );
      }
      return;
    }
    final tag = parseSyncedResumeTag(notes);
    final remote = tag?.episode == next && (tag?.seconds ?? 0) >= 10
        ? tag!.seconds
        : 0;
    final seconds = max<int>(
      remote,
      local?.episode == next ? local!.position : 0,
    );
    rows.add(
      WatchEntry(
        anime: anime,
        episode: next,
        position: seconds,
        duration: local?.episode == next ? local!.duration : 0,
        watched: local?.watched ?? const [],
        updated: updated,
      ),
    );
  }

  // Where each show is in the history, see [sameShow].
  final byKey = <String, int>{}, byMal = <int, int>{};
  for (final (i, h) in history.indexed) {
    byKey.putIfAbsent(h.anime.key, () => i);
    if (h.anime.malId > 0) byMal.putIfAbsent(h.anime.malId, () => i);
  }
  for (final raw in list) {
    final e = normalizeTrackerEntry(raw), a = e.anime;
    final at = [?byKey[a.key], ?byMal[a.malId]];
    final local = at.isEmpty ? null : history[at.reduce(min)];
    if (local != null) remaining.remove(local.anime.key);
    if (e.status != 'CURRENT' && e.status != 'REPEATING') continue;
    final localProgress = local?.watched.fold<int>(0, max) ?? 0;
    final remoteAt = e.updatedAt?.millisecondsSinceEpoch ?? 0;
    final progress = local != null && local.updated > remoteAt
        ? max<int>(e.progress, localProgress)
        : e.progress;
    add(
      mergeAnimeMetadata(a, local?.anime ?? a),
      progress,
      e.notes,
      max<int>(remoteAt, local?.updated ?? 0),
      local,
    );
  }
  for (final h in remaining.values) {
    if (h.position <= 0 && h.watched.isEmpty) continue;
    final progress = h.watched.fold<int>(0, max);
    final next = h.position > 0 && !h.watched.contains(h.episode)
        ? h.episode
        : progress + 1;
    add(h.anime, next - 1, '', h.updated, h);
  }
  rows.sort((a, b) => b.updated.compareTo(a.updated));
  upNext.sort((a, b) => a.airingAt.compareTo(b.airingAt));
  return Continuation(rows, upNext);
}
