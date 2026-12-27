import '../core.dart';
import '../services.dart';
import 'downloads.dart';
import 'models.dart';
import 'trakt.dart' show MediaTitle, TitleEpisode;
import '../words/words.dart';

/// The height to save in, 0 for the best there is.
int saveQuality(AppServices services) =>
    int.tryParse(services.store.text('Quality')) ?? 0;

/// Finds a copy of a film or an [episode] of a series and starts saving it.
/// [extra] is kept with the download.
Future<DownloadItem> saveTitle(
  AppServices services,
  MediaTitle title, {
  TitleEpisode? episode,
  RequestScope? scope,
  Json extra = const {},
}) async {
  final p = await services.movies.resolve(
    title,
    season: episode?.season ?? 0,
    episode: episode?.number ?? 0,
    scope: scope ?? RequestScope(),
    status: (_) {},
  );
  return services.downloads.start(
    id: 'title:${title.key}:${episode?.code ?? ''}',
    kind: title.kind,
    title: title.title,
    label: episode?.code ?? (title.year > 0 ? '${title.year}' : ''),
    stream: p.stream,
    poster: title.poster,
    quality: saveQuality(services),
    meta: {
      ...extra,
      'title': title.toJson(),
      'season': episode?.season ?? 0,
      'episode': episode?.number ?? 0,
      'runtime': episode != null && episode.runtime > 0
          ? episode.runtime
          : title.runtime,
    },
  );
}

/// Finds a copy of an episode, from the same sources that play it, and starts
/// saving it.
Future<DownloadItem> saveAnime(
  AppServices services,
  Anime anime,
  int episode,
  String mode, {
  RequestScope? scope,
  Json extra = const {},
}) async {
  final source = await services.resolver.resolve(
    anime,
    episode,
    scope: scope ?? RequestScope(),
    status: (_) {},
    mode: mode,
    exclude: torrentSources,
  );
  return services.downloads.start(
    id: 'anime:${anime.key}:$episode:${source.mode}',
    kind: 'anime',
    title: anime.title,
    label: tr('Episode {episode}', {'episode': episode}),
    stream: source.streams.first,
    poster: anime.cover,
    quality: saveQuality(services),
    meta: {
      ...extra,
      'anime': anime.toJson(),
      'episode': episode,
      'mode': source.mode,
    },
  );
}
