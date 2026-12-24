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
  static const _seenKey = 'World.seen';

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
      if (jsonDecode(text) case {'t': 'world', 'message': final said}) {
        message = RulerMessage.read(said);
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

/// How the world stands: the apps open now and the message in them.
typedef WorldState = ({int apps, RulerMessage? message});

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

  Future<WorldState> _ask(String method, [Json? body]) async {
    final world = await session.request(method, '/owner/world', body: body);
    return (
      apps: number(world['apps']),
      message: RulerMessage.read(world['message']),
    );
  }
}
