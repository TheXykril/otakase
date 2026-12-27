// A core with one source and two screens, for tests of what plays on another
// screen. The test moves the time on the screen itself.
import 'package:otakase/cast/cast.dart';
import 'package:otakase/core.dart';
import 'package:otakase/data/models.dart';
import 'package:otakase/data/store.dart';
import 'package:otakase/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'site_fixture.dart' show SiteCatalog;

final tv = CastDevice.fromJson(const {
  'id': 'chromecast:abc',
  'name': 'Living room TV',
  'kind': 'Chromecast',
});
final kitchen = CastDevice.fromJson(const {
  'id': 'dlna:def',
  'name': 'Kitchen TV',
  'kind': 'DLNA',
});
final browser = CastDevice.fromJson(const {
  'id': 'browser:browser',
  'name': 'Browser',
  'kind': 'BROWSER',
});

class CastCore extends CoreClient {
  /// The screens on the network.
  List<CastDevice> found = [browser, tv, kitchen];

  String state = 'loading', note = '', link = '', error = '';
  bool active = false, blocked = false;
  double position = 0, length = 1440, volume = .45;
  int load = 0, viewers = 0;

  /// What the screens were asked, such as "start chromecast:abc 60" and
  /// "seek 90".
  final asked = <String>[];

  /// The last stream a screen got.
  Json sent = const {};

  /// How many copies the source has.
  int copies = 2;

  /// Answers a start with this error.
  String? refuses;

  void plays([double? at]) {
    state = 'playing';
    position = at ?? position;
  }

  @override
  Future<Json> request(
    Json input, {
    void Function(int)? onHandle,
    RequestScope? scope,
    Duration timeout = const Duration(seconds: 40),
  }) async {
    final cast = input['cast'] as Map? ?? const {};
    switch (input['operation']) {
      case 'providers':
        return {
          'providers': ['one'],
          'adult': <String>[],
        };
      case 'match':
        return {
          'show': {'id': 'x'},
        };
      case 'resolve':
        return {
          'streams': [
            for (var i = 0; i < copies; i++)
              {
                'url': 'https://cdn.invalid/$i/master.m3u8',
                'hls': true,
                'subtitles': [
                  for (final (code, label) in const [
                    ('en', 'English'),
                    ('lt', 'Lithuanian'),
                  ])
                    {
                      'url': 'https://cdn.invalid/$code.vtt',
                      'language': code,
                      'label': label,
                    },
                ],
              },
          ],
        };
      case 'movie_providers':
        return {
          'providers': [
            {'name': 'one', 'language': 'en', 'series': true},
          ],
        };
      case 'movie_match':
        return {
          'movie': {'id': 'm'},
        };
      case 'movie_resolve':
        return {
          'stream': {'url': 'https://cdn.invalid/m.mp4', 'server': 'a'},
        };
      case 'episodes':
        return {
          'episodes': [for (var i = 1; i < 13; i++) i],
        };
      case 'cast_devices':
        return {
          'devices': [for (final d in found) d.toJson()],
        };
      case 'cast_start':
        final start = (cast['start'] as num).round();
        asked.add('start ${cast['device']} $start');
        if (refuses case final reason?) {
          throw CoreFailure('cast_failed', reason);
        }
        sent = cast.cast<String, dynamic>();
        active = true;
        load++;
        error = '';
        state = 'loading';
        position = start.toDouble();
      case 'cast_status':
        return {
          'active': active,
          'device': 'Living room TV',
          'state': state,
          'position': position,
          'duration': state == 'loading' ? 0 : length,
          'volume': volume,
          'paused': state == 'paused',
          'load': load,
          'link': link,
          'viewers': viewers,
          'note': note,
          'error': error,
          'blocked': blocked,
          'can_allow': blocked,
        };
      case 'cast_control':
        final value = (cast['value'] as num? ?? 0).toDouble();
        final action = '${cast['action']}';
        asked.add(
          const {'seek', 'volume'}.contains(action)
              ? '$action ${action == 'seek' ? value.round() : value}'
              : action,
        );
        switch (action) {
          case 'pause':
            state = 'paused';
          case 'play':
            state = 'playing';
          case 'seek':
            position = value;
          case 'volume':
            volume = value;
          case 'stop':
            active = false;
        }
    }
    return const {};
  }
}

/// The app with [core] behind it and [main] in its catalog.
Future<AppServices> castServices(CastCore core, Anime main) async {
  SharedPreferences.setMockInitialValues({});
  return AppServices(
    catalog: SiteCatalog(main),
    store: AppStore(await SharedPreferences.getInstance()),
    core: core,
  );
}
