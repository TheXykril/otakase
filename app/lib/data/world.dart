import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui';

import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'account.dart' show AccountSession, accountHosts;
import 'app_log.dart';
import 'live_socket.dart';
import 'models.dart';
import 'search.dart' show SearchHit;
import 'trakt.dart' show MediaTitle;

// What the owner of Otakase does to every open app at once. Each app on
// screen keeps one connection to the account server for it
// (worker/account/src/world.js), without a sign-in and without saying who
// it is.

/// What the owner is called in the app, and the kanji on their gold seal.
const rulerName = 'Shihaisha', rulerKanji = '支';

/// The most letters of a message.
const rulerWords = 200;

/// Something drawn by hand. A stroke is a line of points in thousandths of
/// the board's width, and [brush] is how wide it is in the same.
class Drawing {
  const Drawing(this.strokes, {required this.brush});

  /// What one drawing holds.
  static const mostStrokes = 80, mostPoints = 3000;

  final List<List<Offset>> strokes;
  final double brush;

  /// Null for what can't be drawn.
  static Drawing? read(Object? json) {
    if (json case {'brush': final num brush, 'strokes': final List list}
        when brush > 0) {
      final strokes = [
        for (final line in list.whereType<List>())
          if (line.length >= 2 && line.every((n) => n is num))
            [
              for (var i = 0; i + 1 < line.length; i += 2)
                Offset(
                  (line[i] as num).toDouble(),
                  (line[i + 1] as num).toDouble(),
                ),
            ],
      ];
      if (strokes.isNotEmpty) {
        return Drawing(strokes, brush: brush.toDouble());
      }
    }
    return null;
  }

  Json toJson() => {
    'brush': brush.round(),
    'strokes': [
      for (final line in strokes)
        [
          for (final point in line) ...[point.dx.round(), point.dy.round()],
        ],
    ],
  };
}

/// What the ruler says to everybody.
class RulerMessage {
  const RulerMessage({
    required this.id,
    this.text = '',
    this.drawing,
    this.until = 0,
  });

  /// Null for one without words or a drawing.
  static RulerMessage? read(Object? json) {
    if (json is! Map || json['id'] is! String) return null;
    final message = RulerMessage(
      id: json['id'] as String,
      text: json['text'] as String? ?? '',
      drawing: Drawing.read(json['drawing']),
      until: number(json['until']),
    );
    return message.empty ? null : message;
  }

  final String id, text;
  final Drawing? drawing;

  /// When apps opened later stop getting it, in milliseconds.
  final int until;
  bool get empty => text.isEmpty && drawing == null;
}

/// A title the ruler put on top of every Home.
class Summoned {
  const Summoned(this.hit, {required this.id, this.until = 0});

  /// Null for one that Home can't show.
  static Summoned? read(Object? json) {
    if (json is! Map || json['id'] is! String) return null;
    final hit = switch (json) {
      {'anime': final Map anime} => SearchHit.anime(
        Anime.fromJson(anime.cast<String, dynamic>()),
      ),
      {'title': final Map title} => SearchHit.title(
        MediaTitle.fromJson(title.cast<String, dynamic>()),
      ),
      _ => null,
    };
    if (hit == null || hit.anime?.isAdult == true) return null;
    return Summoned(
      hit,
      id: json['id'] as String,
      until: number(json['until']),
    );
  }

  final SearchHit hit;
  final String id;

  /// When it leaves every Home, in milliseconds.
  final int until;
}

/// This app's place in the world: it hears what the ruler does.
class World extends ChangeNotifier {
  World(
    this.preferences, {
    this.connect = liveSocket,
    this.hosts = accountHosts,
  });
  final SharedPreferences preferences;
  final LiveConnect connect;
  final List<String> hosts;
  static const _seenKey = 'World.seen', _summonKey = 'World.summon';

  late final _socket = KeptSocket(
    open: _open,
    onText: hear,
    onChanged: () {},
    longestWait: const Duration(minutes: 30),
  );
  AppLifecycleListener? _life;
  int _host = 0;
  bool _closed = false;

  /// The message that stands, or null.
  RulerMessage? message;

  /// The one this device has not shown yet.
  RulerMessage? get unseen =>
      message?.id == preferences.getString(_seenKey) ? null : message;

  /// What the last frame summoned, kept for the next start so that Home does
  /// not change under a finger once the connection is there.
  late Summoned? _summoned = _kept();

  Summoned? _kept() {
    try {
      return Summoned.read(
        jsonDecode(preferences.getString(_summonKey) ?? 'null'),
      );
    } catch (caught) {
      logCaught('world', caught);
      return null;
    }
  }

  /// The title on top of every Home now, or null.
  Summoned? get summoned {
    final kept = _summoned;
    return kept != null && kept.until > DateTime.now().millisecondsSinceEpoch
        ? kept
        : null;
  }

  /// Listens while the app is on screen.
  void start() {
    if (_closed || _life != null) return;
    _life = AppLifecycleListener(onHide: _socket.stop, onShow: _socket.start);
    _socket.start();
  }

  Future<WebSocket> _open() async {
    final host = hosts[_host % hosts.length];
    try {
      return await connect(Uri.parse('$host/world'.replaceFirst('http', 'ws')));
    } catch (_) {
      // Some networks block one of the names.
      _host++;
      rethrow;
    }
  }

  /// Takes in what the server sent.
  @visibleForTesting
  void hear(String text) {
    if (_closed) return;
    try {
      if (jsonDecode(text) case {'t': 'world'} && final Map frame) {
        message = RulerMessage.read(frame['message']);
        final summon = frame['summon'], was = _summoned?.id;
        _summoned = Summoned.read(summon);
        if (_summoned?.id != was) {
          unawaited(
            _summoned == null
                ? preferences.remove(_summonKey)
                : preferences.setString(_summonKey, jsonEncode(summon)),
          );
        }
        notifyListeners();
      }
    } catch (caught) {
      logCaught('world', caught);
    }
  }

  Future<void> saw(RulerMessage message) =>
      preferences.setString(_seenKey, message.id);

  @override
  void dispose() {
    _closed = true;
    _life?.dispose();
    _socket.close();
    super.dispose();
  }
}

/// How the world stands: the apps open now, and what the ruler put in them.
typedef WorldState = ({int apps, RulerMessage? message, Summoned? summoned});

/// The ruler's hand on the world. The server takes it from the owner's
/// account only.
class Throne {
  const Throne(this.session);
  final AccountSession session;

  Future<WorldState> look() => _ask('GET');

  Future<WorldState> say({
    String text = '',
    Drawing? drawing,
    required int hours,
  }) => _ask('POST', {
    'text': text,
    'drawing': ?drawing?.toJson(),
    'hours': hours,
  });

  Future<WorldState> takeBack() => _ask('DELETE');

  Future<WorldState> summon(SearchHit hit, {required int hours}) =>
      _ask('POST', {
        if (hit.anime case final anime?)
          'anime': anime.toJson()
            ..remove('streamingEpisodes')
            ..remove('synonyms')
        else
          'title': hit.title!.toJson(),
        'hours': hours,
      }, _summon);

  Future<WorldState> release() => _ask('DELETE', null, _summon);

  static const _summon = '/owner/world/summon';

  Future<WorldState> _ask(
    String method, [
    Json? body,
    String path = '/owner/world',
  ]) async {
    final world = await session.request(method, path, body: body);
    return (
      apps: number(world['apps']),
      message: RulerMessage.read(world['message']),
      summoned: Summoned.read(world['summon']),
    );
  }
}
