import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../data/app_log.dart';
import '../data/models.dart';
import '../data/tv_remote.dart';
import '../host.dart';
import '../services.dart';
import '../words/words.dart';
import 'cast_session.dart';
import 'phone_calls.dart';

/// The controls of what a TV or a cast device plays on the lock screen of an
/// Android phone, and among its notifications. PlayingOn.kt draws them.
class LockScreen {
  LockScreen(this.services) {
    if (!phone) return;
    _latest?.dispose();
    _latest = this;
    _channel.setMethodCallHandler(_pressed);
    services.casting.addListener(_follow);
    services.remoteLink.addListener(_follow);
    services.store.addListener(_followCalls);
    _lifecycle = AppLifecycleListener(onResume: _tell);
    _follow();
  }
  final AppServices services;

  /// The next profile's opens before the last one's closes, which must not
  /// take Android's buttons and calls from it.
  static LockScreen? _latest;

  static const _channel = MethodChannel('otakase/playing');

  /// Tests stand in for an Android phone.
  @visibleForTesting
  static bool? debugPhone;
  static bool get phone => debugPhone ?? (Host.android && !Host.tv);

  /// A TV that stands paused this long is no longer being watched.
  static const forgotten = Duration(minutes: 20);

  CastSession? _cast;
  RemoteLink? _link;
  AppLifecycleListener? _lifecycle;
  late final _calls = PhoneCalls((action) => _steer(action, const {}));
  Timer? _paused;

  /// The TV whose controls were closed here, until it plays nothing.
  RemoteLink? _closed;
  bool _forgotten = false;

  /// What Android shows, and when it was told.
  Json? _shown;
  final _since = Stopwatch();

  void _follow() {
    _cast?.removeListener(_tell);
    _link?.removeListener(_tell);
    _cast = services.casting.value?..addListener(_tell);
    _link = services.remoteLink.value?..addListener(_tell);
    _tell();
  }

  void _tell() {
    final now = _now();
    _watchPause(now);
    final next = _forgotten ? null : now;
    _held = next;
    _followCalls();
    if (ranOn(next, _shown, _since.elapsedMilliseconds)) return;
    _shown = next;
    _since
      ..reset()
      ..start();
    unawaited(_show(next));
  }

  /// What the controls hold, up to date.
  Json? _held;

  /// A phone that reaches the TV from another network is not beside it.
  void _followCalls() {
    final store = services.store, near = _cast != null || _link?.away != true;
    _calls.follow(
      near && store.flag('PauseOnCall') ? _held : null,
      silent: store.flag('PauseOnSilentCall'),
    );
  }

  Future<void> _show(Json? next) async {
    try {
      final took = await _channel.invokeMethod<bool>('show', next);
      // Android lets it start only while the app is in front, which tries
      // again.
      if (took == false && _shown == next) _shown = null;
    } catch (caught) {
      logCaught('lock_screen', caught);
    }
  }

  /// A cast needs this phone, so its controls stay.
  void _watchPause(Json? now) {
    if (now == null || now['playing'] == true || now['cast'] == true) {
      _paused?.cancel();
      _paused = null;
      _forgotten = false;
      return;
    }
    _paused ??= Timer(forgotten, () {
      _forgotten = true;
      _tell();
    });
  }

  Json? _now() {
    if (_cast case final cast? when !cast.gone) {
      if (cast.problem.isNotEmpty) return null;
      final status = cast.toJson();
      return {
        ...playingNote(status),
        'screen': cast.device.screenName,
        'loading': cast.busy || cast.castStatus?.state == 'buffering',
        'position': cast.position.inMilliseconds,
        'volume': cast.volume,
        'cast': true,
      };
    }
    final link = _link;
    if (link == null || link == services.autoLink) return null;
    if (!link.plays) {
      if (_closed == link && link.live) _closed = null;
      return null;
    }
    if (_closed == link || link.state == LinkState.lost) return null;
    final status = link.status, volume = number(status['volume']);
    return {
      ...playingNote(status),
      'screen': link.tv.name,
      'loading': status['loaded'] == false,
      'position': number(status['position']) * 1000,
      'volume': status['volume'] == null || volume < 0 ? null : volume,
      'cast': false,
    };
  }

  Future<void> _pressed(MethodCall call) async {
    if (call.method != 'pressed') return;
    final args = (call.arguments as Map).cast<String, dynamic>();
    final (name, with_) = pressedNote(args);
    try {
      await _steer(name, with_);
    } catch (caught) {
      logCaught('lock_screen', caught);
    }
  }

  Future<void> _steer(String name, Json with_) async {
    final cast = _cast, link = _link;
    if (cast != null) {
      await cast.control(name == 'close' ? 'stop' : name, with_);
    } else if (link != null && name == 'close') {
      _closed = link;
      _tell();
    } else {
      await link?.send(name, args: with_);
    }
  }

  void dispose() {
    if (!identical(_latest, this)) return;
    _latest = null;
    _paused?.cancel();
    _lifecycle?.dispose();
    services.casting.removeListener(_follow);
    services.remoteLink.removeListener(_follow);
    services.store.removeListener(_followCalls);
    _calls.dispose();
    _cast?.removeListener(_tell);
    _link?.removeListener(_tell);
    _channel.setMethodCallHandler(null);
    if (_shown != null) unawaited(_show(_shown = null));
  }
}

final _year = RegExp(r'^\d{4}$');

/// What Android is told of a [status]: "7. Like a Fairy Tale" of "Frieren",
/// or "Fatman" of 2020. Anyone can read it there, so what is for adults has no name.
Json playingNote(Json status) {
  final adult = status['adult'] == true;
  final (name, more) = playingWords(status);
  // A film has its year there, which says less than its name.
  final film = _year.hasMatch(more);
  final (title, text) = more.isEmpty || film ? (name, more) : (more, name);
  return {
    'title': adult ? tr('Playing') : title,
    'text': adult ? '' : text,
    'picture': adult
        ? ''
        : [
            for (final key in const ['still', 'banner', 'cover'])
              '${status[key] ?? ''}',
          ].firstWhere((url) => url.isNotEmpty, orElse: () => ''),
    'playing': status['playing'] == true,
    'duration': number(status['duration']) * 1000,
    'previous': status['can_previous'] == true,
    'next': status['can_next'] != false,
  };
}

/// Whether [now] is what [told] became by itself in the [passed]
/// milliseconds: the position runs on Android's side too.
bool ranOn(Json? now, Json? told, int passed) {
  if (now == null || told == null) return now == told;
  final ran = told['playing'] == true && told['loading'] != true ? passed : 0;
  if ((number(now['position']) - number(told['position']) - ran).abs() > 2500) {
    return false;
  }
  return mapEquals({...now}..remove('position'), {...told}..remove('position'));
}

/// The command of a button that was pressed there.
(String, Json) pressedNote(Json args) {
  final action = '${args['action']}', value = number(args['value']);
  return switch (action) {
    'back' => ('seek', {'seconds': -10}),
    'forward' => ('seek', {'seconds': 10}),
    'seek_to' => ('seek_to', {'position': value / 1000}),
    'volume' => ('volume', {'volume': value}),
    _ => (action, const {}),
  };
}

/// What plays by the [status] of a TV or a cast: the show or film, and its
/// episode as far as it is known, "7. Like a Fairy Tale", "Episode 7" or
/// "S2 E4". Of a film it is the year.
(String, String) playingWords(Json status) {
  final title = '${status['title'] ?? ''}';
  if (status['kind'] == 'movie') {
    final at = title.indexOf(' · ');
    return at < 0
        ? (title, '')
        : (title.substring(0, at), title.substring(at + 3));
  }
  final episode = number(status['episode']);
  if (episode <= 0 || number(status['episodes']) == 1) return (title, '');
  final name = '${status['episode_name'] ?? ''}';
  return (
    title,
    name.isEmpty ? tr('Episode {n}', {'n': episode}) : '$episode. $name',
  );
}
