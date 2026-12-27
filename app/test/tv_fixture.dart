// A home with TVs and a computer that run Otakase, without a network.
import 'dart:async';

import 'package:otakase/data/auth.dart';
import 'package:otakase/data/models.dart';
import 'package:otakase/data/store.dart';
import 'package:otakase/data/tv_remote.dart';
import 'package:otakase/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'auth_test.dart' show MemoryTokens;
import 'cast_fixture.dart';
import 'site_fixture.dart' show SiteCatalog;

TVDevice screenAt(String id, String name, {int version = 3}) => TVDevice(
  id: id,
  name: name,
  host: '192.168.1.20',
  port: 8654,
  version: version,
);
final livingRoom = screenAt('tv1', 'Living room TV');
final desk = screenAt('tv2', 'Desk computer');
final bedroom = screenAt('tv3', 'Bedroom TV');

const idle = <String, dynamic>{
  'has_player': false,
  'volume': 30,
  'volume_max': 100,
};

/// What a TV says while it plays [episode] of [anime], [at] seconds in.
Json playingOf(Anime anime, int episode, {int at = 797}) => {
  'has_player': true,
  'playing': true,
  'title': anime.title,
  'anilist_id': anime.id,
  'episode': episode,
  'episodes': anime.episodes,
  'cover': anime.cover,
  'banner': anime.banner,
  'mode': 'sub',
  'position': at,
  'duration': 1440,
  'volume': 45,
  'volume_max': 100,
  'subtitles': [
    {'id': 'en', 'label': 'English'},
    {'id': 'no', 'label': 'Off'},
  ],
  'audio': [
    {'id': '1', 'label': 'Japanese'},
    {'id': '2', 'label': 'English'},
  ],
  'queue': <Json>[],
  'qualities': ['Auto', '1080p'],
  'quality': 'Auto',
  'spans': [
    {'type': 'opening', 'start': 90, 'end': 180},
  ],
};

/// The remote of a phone at [home], where each TV says what it does and null
/// is one that is off.
class HomeRemote extends TVRemote {
  HomeRemote(this.home, {Iterable<TVDevice>? paired})
    : mine = [...paired ?? home.keys],
      super(storage: MemoryTokens(), name: 'Pixel');
  final Map<TVDevice, Json?> home;
  final List<TVDevice> mine;

  /// What was asked of the TVs, such as "tv1 play {episode: 3}".
  final asked = <String>[];

  /// The number that a TV asked for control shows, and what it answers.
  String number = '47';
  var answer = Completer<void>();

  @override
  List<TVDevice> get paired => mine;
  @override
  Future<void> initialize() async {}
  @override
  Future<Json> send(TVDevice tv, {String? action, Json args = const {}}) async {
    if (action != null) asked.add('${tv.id} $action $args');
    return home[tv] ?? (throw StateError('Off'));
  }

  @override
  Future<void> requestControl(
    TVDevice tv, {
    String phoneName = 'Phone',
    void Function(String digits)? digits,
    bool Function()? cancelled,
    Duration every = const Duration(seconds: 1),
  }) async {
    asked.add('${tv.id} ask');
    digits?.call(number);
    await answer.future;
    mine.add(tv);
    notifyListeners();
  }
}

/// The phone's link to [tv] of [home].
class HomeLink extends RemoteLink {
  HomeLink(HomeRemote home, TVDevice tv) : super(home, tv, findTVs: _none) {
    state = LinkState.live;
    told(home.home[tv] ?? idle);
  }
  static Future<List<TVDevice>> _none() async => const [];
  final sent = <String>[];
  Json args = const {};
  bool refuses = false;

  /// The TV tells what it does now.
  void says(Json now) {
    told(now);
    notifyListeners();
  }

  @override
  void start() {}
  @override
  Future<void> send(String action, {Json args = const {}}) async {
    if (refuses) throw StateError('The TV is off.');
    sent.add(action);
    this.args = args;
  }
}

class HomeServices extends AppServices {
  HomeServices({
    required super.catalog,
    required super.store,
    required super.core,
    required this.remote,
  }) : super(
         remoteControl: remote,
         auth: AuthService(storage: MemoryTokens()),
       );
  final HomeRemote remote;

  @override
  RemoteLink controlTV(
    TVDevice tv, {
    Future<List<TVDevice>> Function()? findTVs,
  }) {
    if (remoteLink.value case final old? when old.tv.id == tv.id) return old;
    unawaited(remoteLink.value?.close());
    return remoteLink.value = HomeLink(remote, tv);
  }
}

/// A phone in the home of [remote]. [core] finds the cast devices there.
Future<HomeServices> homeServices(
  HomeRemote remote,
  Anime main, {
  CastCore? core,
}) async {
  SharedPreferences.setMockInitialValues({});
  return HomeServices(
    catalog: SiteCatalog(main),
    store: AppStore(await SharedPreferences.getInstance()),
    core: core ?? CastCore(),
    remote: remote,
  );
}
