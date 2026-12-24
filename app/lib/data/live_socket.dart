import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'app_log.dart';

typedef LiveConnect = Future<WebSocket> Function(Uri url);

Future<WebSocket> liveSocket(Uri url) =>
    WebSocket.connect(url.toString()).timeout(const Duration(seconds: 15));

/// A WebSocket that is made again whenever it drops, for as long as it is
/// wanted. The servers answer "ping" with "pong" without waking up.
class KeptSocket {
  KeptSocket({
    required this.open,
    required this.onText,
    required this.onChanged,
    this.stays,
    this.pingEvery = const Duration(seconds: 30),
    this.longestWait = const Duration(minutes: 5),
  });

  /// Connects, or null when there is nothing to connect to.
  final Future<WebSocket>? Function() open;
  final void Function(String text) onText;

  /// It connected, dropped or was stopped.
  final void Function() onChanged;

  /// Whether to come back after the server closed with this code.
  final bool Function(int? code)? stays;
  final Duration pingEvery, longestWait;

  WebSocket? _socket;
  Timer? _retry, _ping;
  int _fails = 0, _attempt = 0;
  bool _wanted = false, _heard = false, _closed = false;

  bool get connected => _socket != null;

  void start() {
    if (_closed) return;
    _wanted = true;
    if (_socket == null) unawaited(_connect());
  }

  void stop() {
    _end();
    onChanged();
  }

  void restart() {
    if (!_wanted) return;
    stop();
    start();
  }

  /// Stops for good.
  void close() {
    _closed = true;
    _end();
  }

  bool send(String text) {
    _socket?.add(text);
    return connected;
  }

  void _end() {
    _wanted = false;
    _attempt++;
    _retry?.cancel();
    _ping?.cancel();
    final s = _socket;
    _socket = null;
    unawaited(s?.close());
  }

  Future<void> _connect() async {
    _retry?.cancel();
    if (!_wanted) return;
    final opening = open();
    if (opening == null) return;
    // Only the newest try counts: a restart while one is still connecting
    // would otherwise leave two connections, each handing on every message.
    final attempt = ++_attempt;
    try {
      final ws = await opening;
      if (attempt != _attempt) {
        await ws.close();
        return;
      }
      _socket = ws;
      _fails = 0;
      ws.listen(
        (raw) {
          // Closing takes a moment, and messages can still arrive in it.
          if (_socket != ws) return;
          _heard = true;
          if (raw is String && raw != 'pong') onText(raw);
        },
        onDone: () => _lost(ws),
        onError: (Object _) {},
        cancelOnError: true,
      );
      _ping?.cancel();
      _heard = true;
      _ping = Timer.periodic(pingEvery, (_) => _beat(ws));
      onChanged();
    } catch (caught) {
      logCaught('live_socket', caught);
      if (attempt == _attempt) _again();
    }
  }

  /// Asks the server for a sign of life. With nothing heard since the last
  /// time, the connection died quietly, as when a phone changes networks, so
  /// it is made again.
  void _beat(WebSocket ws) {
    if (!_heard) {
      _lost(ws);
      unawaited(ws.close());
      return;
    }
    _heard = false;
    ws.add('ping');
  }

  void _lost(WebSocket ws) {
    if (_socket != ws) return;
    _socket = null;
    _ping?.cancel();
    onChanged();
    if (stays?.call(ws.closeCode) ?? true) _again();
  }

  void _again() {
    if (!_wanted) return;
    _fails++;
    _retry?.cancel();
    final wait = min(longestWait.inSeconds, 2 << min(_fails - 1, 10));
    _retry = Timer(
      // Everybody loses the server at once when it is updated: they come
      // back spread out.
      Duration(milliseconds: (wait * (750 + Random().nextInt(500)))),
      () => unawaited(_connect()),
    );
  }
}
