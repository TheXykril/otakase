import 'dart:async';

import 'package:flutter/material.dart';

import '../data/app_log.dart';
import '../core.dart';
import '../data/downloads.dart';
import '../data/episode_metadata.dart';
import '../data/models.dart';
import '../data/save.dart';
import '../data/trakt.dart';
import '../services.dart';
import 'bento_page.dart' show BentoStrip;
import 'components.dart';
import 'device_status.dart';
import 'gold.dart';
import '../data/play_request.dart';
import '../player.dart';
import 'movies_pages.dart';
import '../words/words.dart';

Future<void> openDownloads(
  BuildContext context,
  AppServices services,
  bool isTV,
) => Navigator.push(
  context,
  OtakaseRoute<void>(
    builder: (_) => DownloadsPage(services: services, isTV: isTV),
  ),
);

void _notice(BuildContext context, String text) {
  if (!context.mounted) return;
  ScaffoldMessenger.of(context)
      .showSnackBar(placeNote(context, SnackBar(content: Text(text))));
}

String _startedText(DownloadItem item, String what) => item.done
    ? tr('{what} is already downloaded.', {'what': what})
    : tr('Downloading {what}.', {'what': what});

/// Finds a copy of a film or episode and saves it.
Future<void> downloadTitle(
  BuildContext context,
  AppServices services,
  MediaTitle title, {
  TitleEpisode? episode,
  Json extra = const {},
}) async {
  _notice(context, tr('Finding a copy to download…'));
  try {
    final saved = await saveTitle(
      services,
      title,
      episode: episode,
      extra: extra,
    );
    final label = saved.label;
    if (context.mounted) {
      _notice(
        context,
        _startedText(saved, '${title.title}${label.isEmpty ? '' : ' $label'}'),
      );
    }
  } on CoreFailure catch (e) {
    if (context.mounted) _notice(context, errorMessage(e));
  } catch (caught) {
    logCaught('downloads_page', caught);
    if (context.mounted) _notice(context, tr('The download could not start.'));
  }
}

/// Asks which episode to save and saves it, from the same sources that play
/// it.
Future<void> downloadAnimeEpisode(
  BuildContext context,
  AppServices services,
  Anime anime,
  int suggested,
  String mode,
) async {
  final last = anime.airedEpisodes > 0 ? anime.airedEpisodes : suggested;
  final choices = {
    for (
      var ep = suggested.clamp(1, last);
      ep <= last && ep < suggested + 24;
      ep++
    )
      tr('Episode {n}', {'n': ep}): ep,
  };
  final picked = await chooseValue(
    context,
    tr('Download'),
    choices.keys.toList(),
    selected: choices.keys.firstOrNull ?? '',
  );
  final episode = choices[picked];
  if (episode == null || !context.mounted) return;
  await downloadEpisode(context, services, anime, episode, mode);
}

/// Finds a copy of an episode and saves it.
Future<void> downloadEpisode(
  BuildContext context,
  AppServices services,
  Anime anime,
  int episode,
  String mode, {
  Json extra = const {},
}) async {
  _notice(context, tr('Finding episode {episode}…', {'episode': episode}));
  try {
    final saved = await saveAnime(services, anime, episode, mode, extra: extra);
    if (context.mounted) {
      _notice(
        context,
        _startedText(
          saved,
          tr('{title} episode {episode}', {
            'title': anime.title,
            'episode': episode,
          }),
        ),
      );
    }
  } on CoreFailure catch (e) {
    if (context.mounted) _notice(context, errorMessage(e));
  } catch (caught) {
    logCaught('downloads_page', caught);
    if (context.mounted) _notice(context, tr('The download could not start.'));
  }
}

/// Starts a failed download again: finds a fresh copy the same way the
/// first try did, so a busy or vanished link is replaced, and keeps the
/// part already saved when the new copy is the same file.
Future<void> retryDownload(
  BuildContext context,
  AppServices services,
  DownloadItem d,
) async {
  final meta = d.meta;
  final episode = number(meta['episode']);
  final extra = {if (d.packed) ...packedMeta};
  if (meta['anime'] case final Map a when episode > 0) {
    final anime = Anime.fromJson(a.cast<String, dynamic>());
    final mode = meta['mode'] as String? ?? d.id.split(':').last;
    return downloadEpisode(
      context,
      services,
      anime,
      episode,
      mode,
      extra: extra,
    );
  }
  if (meta['title'] case final Map t) {
    final title = MediaTitle.fromJson(t.cast<String, dynamic>());
    final season = number(meta['season']);
    return downloadTitle(
      context,
      services,
      title,
      extra: extra,
      episode: episode > 0
          ? TitleEpisode(
              season: season,
              number: episode,
              runtime: number(meta['runtime']),
            )
          : null,
    );
  }
  _notice(
    context,
    tr('This download is too old to retry. Delete it and download it again.'),
  );
}

/// Goes on with every download that was paused.
Future<void> resumeDownloads(BuildContext context, AppServices services) async {
  for (final d in [...services.downloads.items]) {
    if (d.paused && context.mounted) await retryDownload(context, services, d);
  }
}

/// Whether [d] knows enough about what it saved to look for it again.
bool canRetryDownload(DownloadItem d) =>
    d.meta['title'] is Map ||
    (d.meta['anime'] is Map && number(d.meta['episode']) > 0);

String fileSize(int bytes) {
  if (bytes <= 0) return '';
  const units = ['B', 'KB', 'MB', 'GB'];
  var value = bytes.toDouble();
  var unit = 0;
  while (value >= 1024 && unit < units.length - 1) {
    value /= 1024;
    unit++;
  }
  return '${value.toStringAsFixed(unit > 1 ? 1 : 0)} ${units[unit]}';
}

class DownloadsPage extends StatelessWidget {
  const DownloadsPage({super.key, required this.services, required this.isTV});
  final AppServices services;
  final bool isTV;

  String status(DownloadItem d) => switch (d.state) {
    'done' => fileSize(d.bytes),
    'failed' => downloadErrorText(d.error),
    'cancelled' => tr('Cancelled'),
    'queued' => tr('Waiting'),
    'paused' => [
      tr('Paused'),
      if (d.progress > 0) '${(d.progress * 100).round()}%',
    ].join(' · '),
    _ => [
      if (d.progress > 0)
        '${(d.progress * 100).round()}%'
      else
        tr('Downloading'),
      if (d.partsTotal <= 0 && d.total > 0)
        tr('of {size}', {'size': fileSize(d.total)})
      else if (d.bytes > 0)
        '· ${fileSize(d.bytes)}',
    ].join(' '),
  };

  void play(BuildContext context, DownloadItem d) => Navigator.push(
    context,
    OtakaseRoute<void>(
      builder: (_) => PlayerPage.title(
        services: services,
        isTV: isTV,
        request: downloadPlay(services, d),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: pageBar(isTV: isTV, leading: const AppBackButton(autofocus: true)),
    body: ListenableBuilder(
      listenable: services.downloads,
      builder: (context, _) {
        final items = services.downloads.items;
        return ListView(
          padding: EdgeInsets.fromLTRB(
            isTV ? 48 : 20,
            8,
            isTV ? 48 : 20,
            contentBottom(context),
          ),
          children: [
            Align(
              alignment: Alignment.topLeft,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1100),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    PageHeading(tr('Downloads'), '蔵'),
                    BentoStrip(
                      services: services,
                      isTV: isTV,
                      always: true,
                      padding: const EdgeInsets.only(top: KageSpace.s3),
                    ),
                    if (items.isEmpty)
                      EmptyState(
                        message: tr(
                          'Nothing downloaded yet. Use Download on a show, '
                          'film or episode to watch it offline.',
                        ),
                      ),
                    for (final group in _groups(items)) ...show(context, group),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    ),
  );

  /// One film, or a show with everything saved from it.
  List<Widget> show(BuildContext context, List<DownloadItem> group) {
    final film = _alone(group.first);
    final total = group.fold(0, (n, d) => n + (d.done ? d.bytes : 0));
    return [
      SizedBox(height: isTV ? 28 : 24),
      if (!film)
        Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Wrap(
            spacing: 14,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SectionLabel(group.first.title),
              if (group.length > 1 && total > 0)
                Text(
                  fileSize(total),
                  style: uiStyle(context, size: 15, color: muted),
                ),
            ],
          ),
        ),
      for (final d in group) row(context, d, film ? d.title : d.label),
    ];
  }

  Widget row(BuildContext context, DownloadItem d, String name) {
    final width = isTV ? 200.0 : 112.0;
    return Row(
      children: [
        Expanded(
          child: FrameOutdent(
            child: FocusBox(
              key: ValueKey('download-${d.id}'),
              isTV: isTV,
              radius: KageRadius.tile,
              button: d.done,
              onPressed: d.done ? () => play(context, d) : null,
              child: Row(
                children: [
                  still(d, width),
                  SizedBox(width: isTV ? 20 : 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: uiStyle(
                            context,
                            weight: FontWeight.w600,
                            color: fgBright,
                            height: 1.3,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          status(d),
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: uiStyle(
                            context,
                            size: 15,
                            color: d.state == 'failed'
                                ? warn
                                : d.state == 'running'
                                ? sealGold
                                : muted,
                          ),
                        ),
                        if (d.state == 'running' || d.paused) ...[
                          const SizedBox(height: 8),
                          GoldBar(
                            d.progress,
                            round: KageRadius.mark,
                            burning: !d.paused,
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (d.done) ...[
                    const SizedBox(width: 10),
                    WatchedStamp(size: isTV ? 40 : 32, label: tr('Downloaded')),
                  ],
                ],
              ),
            ),
          ),
        ),
        if (d.running && canRetryDownload(d))
          IconButton(
            tooltip: tr('Pause {name}', {'name': name}),
            onPressed: () => services.downloads.pause(d),
            icon: const Icon(LucideIcons.pause, color: muted),
          ),
        if (d.paused && canRetryDownload(d))
          IconButton(
            tooltip: tr('Resume {name}', {'name': name}),
            onPressed: () => retryDownload(context, services, d),
            icon: Icon(LucideIcons.play, color: context.accentText),
          ),
        if ((d.state == 'failed' || d.state == 'cancelled') &&
            canRetryDownload(d))
          IconButton(
            tooltip: tr('Retry {name}', {'name': name}),
            onPressed: () => retryDownload(context, services, d),
            icon: Icon(LucideIcons.refreshCw, color: context.accentText),
          ),
        IconButton(
          tooltip: d.running
              ? tr('Cancel {name}', {'name': name})
              : tr('Delete {name}', {'name': name}),
          onPressed: () => d.running
              ? services.downloads.remove(d)
              : _confirmDelete(context, d),
          icon: Icon(
            d.running ? LucideIcons.x : LucideIcons.trash2,
            color: muted,
          ),
        ),
      ],
    );
  }

  /// The episode's own picture where it was saved with one, dark until the
  /// file is here.
  Widget still(DownloadItem d, double width) {
    final height = width * 9 / 16;
    final episode = number(d.meta['episode']);
    var picture = '';
    if (d.meta['anime'] case final Map a) {
      final anime = Anime.fromJson(a.cast<String, dynamic>());
      final art = anime.episodeArt
          .where((e) => episodeNumber(e) == episode)
          .firstOrNull;
      picture = art?['thumbnail'] as String? ?? '';
      if (picture.isEmpty) picture = anime.banner;
    } else if (d.meta['title'] case final Map t) {
      picture = MediaTitle.fromJson(t.cast<String, dynamic>()).fanart;
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(KageRadius.thumb),
      child: SizedBox(
        width: width,
        height: height,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (picture.isNotEmpty)
              CoverImage(picture, width: width, height: height, banner: true)
            else if (episode > 0)
              EpisodeArtFallback(
                d.poster,
                episode,
                width: width,
                height: height,
              )
            else
              CoverImage(d.poster, width: width, height: height),
            if (d.done)
              const Center(
                child: Icon(
                  LucideIcons.play,
                  color: fgBright,
                  shadows: [Shadow(color: scrim, blurRadius: 12)],
                ),
              )
            else
              const ColoredBox(color: bg60),
          ],
        ),
      ),
    );
  }

  Future<void> _confirmDelete(BuildContext context, DownloadItem d) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(
          tr('Delete {title}?', {
            'title': d.label.isEmpty ? d.title : '${d.title} ${d.label}',
          }),
        ),
        content: Text(tr('The file is removed from this device.')),
        actions: [
          TextButton(
            autofocus: true,
            onPressed: () => Navigator.pop(c, false),
            child: Text(tr('Keep')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text(tr('Delete')),
          ),
        ],
      ),
    );
    if (yes == true) await services.downloads.remove(d);
  }
}

/// Plays a saved file. A download that knows what it is counts on AniList,
/// MyAnimeList and Trakt and in Continue watching like a streamed one; the
/// spot is also kept with the file.
PlayRequest downloadPlay(AppServices services, DownloadItem d) {
  final file = filePlay(
    d.title,
    d.label,
    d.path,
    d.subtitles,
    store: services.store,
    id: d.id,
  );
  final meta = d.meta;
  final animeJson = meta['anime'];
  final episode = number(meta['episode']);
  if (d.kind == 'anime' && animeJson is Map && episode > 0) {
    final anime = Anime.fromJson(animeJson.cast<String, dynamic>());
    services.tracking.remember(anime);
    final pusher = services.tracking.pusher();
    final mode = meta['mode'] as String? ?? d.id.split(':').last;
    return PlayRequest(
      title: file.title,
      subtitle: file.subtitle,
      open: file.open,
      drawn: true,
      cover: d.poster,
      // Another Otakase streams the same episode.
      remote: anime.id > 0
          ? {
              'anilist_id': anime.id,
              'episode': episode,
              'mode': mode == 'dub' ? 'dub' : 'sub',
            }
          : null,
      // Where this file was left, else where the episode was left while
      // streaming it, as a streamed episode resumes.
      resumeAt: (duration) {
        final spot = file.resumeAt?.call(duration) ?? 0;
        if (spot > 0) return spot;
        final e = services.store.entry(anime);
        if (e == null || e.watched.contains(episode)) return 0;
        return e.resumeFor(episode);
      },
      length: anime.duration * 60 * 2 ~/ 3,
      next: () => _downloaded(services, d, 1),
      previous: () => _downloaded(services, d, -1),
      onProgress: (position, duration, completed) async {
        await file.onProgress?.call(position, duration, completed);
        await services.store.progress(
          anime,
          episode,
          position,
          duration,
          completed: completed,
          quiet: !completed,
        );
        if (completed) {
          await pusher.episodeDone(anime.key, episode, anime.episodes);
        } else {
          pusher.note(anime.key, episode, position);
        }
      },
      onClose: pusher.flush,
    );
  }
  final titleJson = meta['title'];
  if (titleJson is Map) {
    final title = MediaTitle.fromJson(titleJson.cast<String, dynamic>());
    final season = number(meta['season']);
    final movies = services.movies;
    return PlayRequest(
      title: file.title,
      subtitle: file.subtitle,
      open: file.open,
      drawn: title.isDrawn,
      cover: d.poster,
      // Another Otakase streams the same film or episode.
      remote: title.trakt > 0
          ? {'title': title.remote, 'season': season, 'episode': episode}
          : null,
      next: title.isShow ? () => _downloaded(services, d, 1) : null,
      previous: title.isShow ? () => _downloaded(services, d, -1) : null,
      length: number(meta['runtime']) * 60,
      resumeAt: (duration) {
        final spot = file.resumeAt?.call(duration) ?? 0;
        if (spot > 0) return spot;
        final e = movies.entry(title);
        if (e == null) return 0;
        if (title.isShow && (e.season != season || e.episode != episode)) {
          return 0;
        }
        return e.resumeAt(duration);
      },
      onProgress: (position, duration, completed) async {
        await file.onProgress?.call(position, duration, completed);
        await movies.progress(
          title,
          position,
          duration,
          season: season,
          episode: episode,
          completed: completed,
          quiet: !completed,
        );
      },
      onScrobble: (action, percent) => unawaited(
        movies.scrobble(
          action,
          title,
          percent,
          season: season,
          episode: episode,
        ),
      ),
    );
  }
  return file;
}

/// The finished download of the same show [step] episodes on from [d] (1
/// the next one saved, -1 the one before), so saved episodes play on one
/// after another like streamed ones.
PlayRequest? _downloaded(AppServices services, DownloadItem d, int step) {
  final from = _downloadOrder(d);
  if (from == null) return null;
  DownloadItem? best;
  (String, int)? bestAt;
  for (final other in services.downloads.items) {
    if (!other.done || other.id == d.id) continue;
    final at = _downloadOrder(other);
    if (at == null || at.$1 != from.$1) continue;
    final gap = (at.$2 - from.$2) * step;
    if (gap <= 0) continue;
    if (bestAt == null || gap < (bestAt.$2 - from.$2) * step) {
      best = other;
      bestAt = at;
    }
  }
  return best == null ? null : downloadPlay(services, best);
}

/// The downloads by show, in the order their first one stands, and each
/// show's episodes in theirs.
List<List<DownloadItem>> _groups(List<DownloadItem> items) {
  final groups = <String, List<DownloadItem>>{};
  for (final d in items) {
    final show = _alone(d) ? d.id : _downloadOrder(d)?.$1 ?? d.title;
    groups.putIfAbsent(show, () => []).add(d);
  }
  return [
    for (final group in groups.values)
      group..sort(
        (a, b) =>
            (_downloadOrder(a)?.$2 ?? 0).compareTo(_downloadOrder(b)?.$2 ?? 0),
      ),
  ];
}

/// A film, which has a row of its own instead of a place in a show.
bool _alone(DownloadItem d) => d.kind == 'movie' || d.label.isEmpty;

/// Which show a download belongs to and its place in it, or null for a
/// film or a download that doesn't know.
(String, int)? _downloadOrder(DownloadItem d) {
  final meta = d.meta;
  final episode = number(meta['episode']);
  if (episode <= 0) return null;
  if (meta['anime'] case final Map a) {
    final anime = Anime.fromJson(a.cast<String, dynamic>());
    return ('anime:${anime.key}', episode);
  }
  if (meta['title'] case final Map t) {
    final title = MediaTitle.fromJson(t.cast<String, dynamic>());
    if (!title.isShow) return null;
    return (title.key, number(meta['season']) * 100000 + episode);
  }
  return null;
}
