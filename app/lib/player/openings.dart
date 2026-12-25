import '../data/models.dart';
import '../data/store.dart';

/// How well a show's opening song is known: from which episode, and whether
/// it was heard there or skipped by hand.
typedef KnownOpening = ({int episode, bool heard});

/// Which opening songs this profile knows, one per show or season, so the
/// player skips a song only once it was heard.
class KnownOpenings {
  const KnownOpenings(this.store);
  final AppStore store;

  static const key = 'Openings';

  /// A show usually has a new song after a season's worth of episodes, so
  /// from there on the opening plays once more.
  static const sameSong = 12;

  /// The shows that are kept, the last ones heard.
  static const most = 200;

  Map<String, dynamic> get _all =>
      (store.value(key) as Map?)?.cast<String, dynamic>() ?? {};

  /// How the opening of [episode] is known from an earlier one, or null when
  /// it plays.
  KnownOpening? before(String show, int episode) {
    final saved = _all[show];
    if (saved is! Map) return null;
    final first = number(saved['episode']);
    if (episode <= first || episode >= first + sameSong) return null;
    return (episode: first, heard: saved['heard'] == true);
  }

  /// The opening of [episode] was [heard], or skipped by hand. What was
  /// known of the same song stays, but hearing it counts over a skip.
  Future<void> learn(String show, int episode, {required bool heard}) async {
    final all = Map<String, dynamic>.of(_all), saved = all.remove(show);
    if (saved is Map && (saved['heard'] == true || !heard)) {
      final first = number(saved['episode']);
      if (episode >= first && episode < first + sameSong) return;
    }
    all[show] = {'episode': episode, 'heard': heard};
    while (all.length > most) {
      all.remove(all.keys.first);
    }
    await store.set(key, all);
  }
}
