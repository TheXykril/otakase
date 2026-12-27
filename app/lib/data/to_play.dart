import 'evening.dart';
import 'models.dart';
import 'play_request.dart';
import '../words/words.dart';

/// Something to play, on this screen or another: an anime episode, or a
/// film, series episode or download through its [request].
class ToPlay {
  const ToPlay(
    Anime this.anime,
    this.episode, {
    this.mode = 'sub',
    this.startAt = 0,
    this.evening,
  }) : request = null;

  const ToPlay.title(PlayRequest this.request, {this.startAt = 0, this.evening})
    : anime = null,
      episode = 0,
      mode = 'sub';

  final Anime? anime;
  final PlayRequest? request;
  final int episode;

  /// The number of its episode, 0 for a film.
  int get number => request?.number ?? episode;

  /// Whether the episode is wanted in the "sub" or the "dub".
  final String mode;

  /// Where to start, in seconds; 0 goes on from where it was left.
  final int startAt;

  /// The evening this is a course of: what comes after it is on its menu.
  final Evening? evening;

  /// Which show or film it is, null for a file that belongs to none.
  String? get key => anime?.key ?? request?.item?.key;

  /// What a line about it says: "Frieren · Episode 7".
  String get name {
    if (request case final request?) {
      return [
        request.title,
        request.subtitle,
      ].where((s) => s.isNotEmpty).join(' · ');
    }
    return anime!.airedEpisodes == 1
        ? anime!.title
        : tr('{title} · Episode {episode}', {
            'title': anime!.title,
            'episode': episode,
          });
  }

  /// What an Otakase TV is sent to start it, null for a file only this
  /// device has.
  Json? get forTV {
    final request = this.request;
    final what = request == null
        ? {'anilist_id': anime!.id, 'episode': episode, 'mode': mode}
        : request.remote;
    return what == null
        ? null
        : {...what, if (startAt > 0) 'position': startAt};
  }
}
