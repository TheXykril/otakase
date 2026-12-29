import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'app_log.dart';
import 'account.dart';
import 'live_socket.dart';
import 'models.dart';
import 'remote_relay.dart';
import 'tv_remote.dart';
import '../words/words.dart';

// The live connection to the account: one WebSocket per device while the
// app is on screen. The server tells it when synced data or the vault
// changed and hands it inbox items; the phone remote, Play on and send to
// device travel over it between the account's devices on any network.

/// A device of the account that is online now.
class LiveDevice {
  const LiveDevice({
    required this.device,
    required this.name,
    this.host = false,
    this.remote = '',
  });
  final String device, name, remote;
  final bool host;
  factory LiveDevice.fromJson(Json j) => LiveDevice(
    device: j['device'] as String? ?? '',
    name: j['name'] as String? ?? 'Device',
    host: j['host'] == true,
    remote: j['remote'] as String? ?? '',
  );
}

/// A message from another device of the account.
class LiveMessage {
  const LiveMessage(this.from, this.fromName, this.body);
  final String from, fromName;
  final Json body;
}

class AccountLive extends ChangeNotifier {
  AccountLive({
    required this.session,
    this.connect = liveSocket,
    this.remoteId = '',
    this.hostsRemote = false,
    Duration pingEvery = const Duration(seconds: 30),
  }) {
    _socket = KeptSocket(
      open: _open,
      onText: _frame,
      onChanged: _changed,
      pingEvery: pingEvery,
      // Removed from the account: no point coming back.
      stays: (code) => code != 4001,
    );
  }
  final AccountSession session;
  final LiveConnect connect;

  /// This device's phone remote id, so phones can find it.
  String remoteId;

  /// Whether this device runs the phone remote host (TVs and computers).
  bool hostsRemote;
  late final KeptSocket _socket;
  bool closed = false;
  List<LiveDevice> online = const [];
  final _messages = StreamController<LiveMessage>.broadcast();
  final _offline = StreamController<String>.broadcast();
  final _windows = StreamController<Json>.broadcast();

  void Function(int version)? onSync;
  void Function()? onVault;
  void Function()? onDevices;

  /// A notification was sent to this account only.
  void Function()? onNotices;
  Future<void> Function(List<Json> items)? onInbox;

  bool get connected => _socket.connected;
  Stream<LiveMessage> get messages => _messages.stream;

  /// Devices that turned out to be offline when written to.
  Stream<String> get offline => _offline.stream;

  /// What the server says about Lit windows, starting with its hello, which
  /// is kept in [hello] while connected.
  Stream<Json> get windows => _windows.stream;
  Json? hello;

  @override
  void notifyListeners() {
    if (!closed) super.notifyListeners();
  }

  /// Keeps the connection up while the app is on screen.
  void start() => _socket.start();

  /// Drops the connection while the app is in the background.
  void stop() => _socket.stop();

  /// Reconnects with the current remote id and host role.
  void restart() => _socket.restart();

  Future<WebSocket>? _open() => session.signedOut
      ? null
      : session
            .liveUri({
              if (remoteId.isNotEmpty) 'remote': remoteId,
              if (hostsRemote) 'host': '1',
            })
            .then(connect);

  void _changed() {
    if (!connected) {
      online = const [];
      hello = null;
    }
    notifyListeners();
  }

  void _frame(String raw) {
    final Json j;
    try {
      j = (jsonDecode(raw) as Map).cast<String, dynamic>();
    } catch (caught) {
      logCaught('account_live', caught);
      return;
    }
    switch (j['t']) {
      case 'hello':
      case 'presence':
        online = [
          for (final d in j['online'] as List? ?? const [])
            if (d is Map) LiveDevice.fromJson(d.cast<String, dynamic>()),
        ];
        if (j['t'] == 'hello') _windows.add(hello = j);
        notifyListeners();
      case 'window' || 'windows' || 'guest' || 'knock' || 'wave':
        _windows.add(j);
      case 'sync':
        onSync?.call(number(j['v']));
      case 'vault':
        onVault?.call();
      case 'devices':
        onDevices?.call();
      case 'notices':
        onNotices?.call();
      case 'inbox':
        final items = [
          for (final i in j['items'] as List? ?? const [])
            if (i is Map) i.cast<String, dynamic>(),
        ];
        if (items.isNotEmpty) unawaited(_inbox(items));
      case 'msg':
        final body = j['m'];
        if (body is Map) {
          _messages.add(
            LiveMessage(
              j['from'] as String? ?? '',
              j['from_name'] as String? ?? '',
              body.cast<String, dynamic>(),
            ),
          );
        }
      case 'offline':
        _offline.add(j['to'] as String? ?? '');
    }
  }

  Future<void> _inbox(List<Json> items) async {
    try {
      await onInbox?.call(items);
      _send({
        't': 'ack',
        'ids': [for (final i in items) i['id']],
      });
    } catch (caught) {
      logCaught('account_live', caught);
      /* Kept on the server; delivered again on the next connect. */
    }
  }

  bool _send(Json message) => _socket.send(jsonEncode(message));

  /// Sends [body] to another device of the account.
  bool sendTo(String device, Json body) =>
      _send({'t': 'to', 'to': device, 'm': body});

  /// Tells the server something about Lit windows.
  bool tell(Json message) => _send(message);

  /// Passes a playback heartbeat to the Discord bot.
  bool heartbeat(Json body) => _send({'t': 'hb', 'body': body});

  /// The device running the phone remote with [remote] as its id.
  LiveDevice? hostFor(String remote) =>
      online.where((d) => d.host && d.remote == remote).firstOrNull;

  @override
  void dispose() {
    closed = true;
    _socket.close();
    unawaited(_messages.close());
    unawaited(_offline.close());
    unawaited(_windows.close());
    super.dispose();
  }
}

/// The phone side of the remote through the account.
class HubRoute implements AwayRoute {
  HubRoute(this.live);
  final AccountLive live;

  @override
  bool get available => live.connected;

  @override
  Future<List<TVDevice>> tvs() async => [
    for (final d in live.online)
      if (d.host && d.remote.isNotEmpty && d.remote != live.remoteId)
        TVDevice(
          id: d.remote,
          name: remoteName(d.name),
          host: '',
          port: 0,
          version: remoteVersion,
        ),
  ];

  @override
  Future<RemoteChannel> open(TVDevice tv, String phone) async {
    final host = live.hostFor(tv.id);
    if (host == null || !live.connected) {
      throw StateError(tr('{name} is not online.', {'name': tv.name}));
    }
    return HubChannel(live, host.device, phone);
  }

  @override
  Future<String> why(TVDevice tv) async {
    if (!live.connected) {
      return tr(
        'This phone is not connected to your Otakase account right now, so {name} can only be reached on the same Wi-Fi. Check its internet connection.',
        {'name': tv.name},
      );
    }
    if (live.hostFor(tv.id) != null) {
      return tr(
        'Could not connect to {name} through your Otakase account. Try again.',
        {'name': tv.name},
      );
    }
    // A TV from before it told the account its remote id is online but
    // can't be found by it.
    final old = live.online.any(
      (d) => d.host && d.remote.isEmpty && remoteName(d.name) == tv.name,
    );
    if (old) {
      return tr(
        'Update Otakase on {name} to control it from another network.',
        {'name': tv.name},
      );
    }
    return tr(
      '{name} is not online on your Otakase account. Keep Otakase open on {name} and sign in there to the same account as this phone.',
      {'name': tv.name},
    );
  }
}

/// Remote messages to one TV through the account, shaped like the
/// WebSocket the remote uses at home.
class HubChannel implements RemoteChannel {
  HubChannel(this.live, this.device, String phone) {
    _subs.add(
      live.messages
          .where((m) => m.from == device)
          .listen((m) => _data.add(jsonEncode(m.body))),
    );
    _subs.add(
      live.offline
          .where((d) => d == device)
          .listen((_) => _end(4404, tr('The TV went offline.'))),
    );
    live.addListener(_watch);
    live.sendTo(device, {'type': 'join', 'name': phone});
  }
  final AccountLive live;
  final String device;
  final _data = StreamController<dynamic>();
  final _subs = <StreamSubscription<dynamic>>[];
  bool _ended = false;
  @override
  String get via => tr('your Otakase account');
  @override
  int? closeCode;
  @override
  String? closeReason;

  void _watch() {
    if (!live.connected) _end(1001, null);
  }

  void _end(int code, String? reason) {
    if (_ended) return;
    _ended = true;
    closeCode = code;
    closeReason = reason;
    live.removeListener(_watch);
    for (final s in _subs) {
      unawaited(s.cancel());
    }
    unawaited(_data.close());
  }

  @override
  StreamSubscription<dynamic> listen(
    void Function(dynamic data) onData, {
    void Function()? onDone,
    Function? onError,
    bool? cancelOnError,
  }) => _data.stream.listen(
    onData,
    onDone: onDone,
    onError: onError,
    cancelOnError: cancelOnError,
  );

  @override
  void add(String data) {
    if (_ended) return;
    try {
      live.sendTo(device, (jsonDecode(data) as Map).cast<String, dynamic>());
    } catch (caught) {
      logCaught('account_live', caught);
      /* Only JSON objects travel. */
    }
  }

  @override
  Future<void> close() async {
    if (_ended) return;
    live.sendTo(device, {'type': 'leave'});
    _end(1000, null);
  }
}

/// The TV or computer side: answers the account's phones with what plays
/// and runs their controls.
class HubRemoteHost {
  HubRemoteHost(
    this.live,
    this.remote, {
    this.statusEvery = const Duration(seconds: 1),
  }) {
    _subs.add(live.messages.listen((m) => unawaited(_frame(m))));
    _subs.add(live.offline.listen(_gone));
  }

  /// What the TV knows [phone] by: one host per account, so a key per both.
  String _key(String phone) => '${identityHashCode(this)}:$phone';

  void _here(String phone) {
    _phones.add(phone);
    remote.phoneAway(_key(phone), true);
  }

  void _gone(String phone) {
    _phones.remove(phone);
    remote.phoneAway(_key(phone), false);
  }

  final AccountLive live;
  final TVRemote remote;
  final Duration statusEvery;
  final _phones = <String>{};
  final _subs = <StreamSubscription<dynamic>>[];
  Timer? _push;
  String? _last;

  bool get hasPhones => _phones.isNotEmpty;

  Future<void> _frame(LiveMessage m) async {
    final body = m.body;
    switch (body['type']) {
      case 'join':
        _here(m.from);
        _status(always: true);
        _push ??= Timer.periodic(statusEvery, (_) => _status());
        return;
      case 'leave':
        _gone(m.from);
        if (_phones.isEmpty) {
          _push?.cancel();
          _push = null;
        }
        return;
      case 'grant':
        // Same account: the phone gets a home network pairing without Allow.
        final grant = await remote.grant('${body['name'] ?? m.fromName}');
        live.sendTo(m.from, {'type': 'grant', ...grant});
        return;
    }
    if (body['action'] is! String) return;
    _here(m.from);
    final (code, reply) = remote.control(
      body['action'] as String,
      (body['args'] as Map? ?? {}).cast<String, dynamic>(),
    );
    live.sendTo(m.from, {
      'type': 'ack',
      'seq': body['seq'],
      if (code >= 300) 'error': reply['error'],
    });
  }

  void _status({bool always = false}) {
    if (_phones.isEmpty) return;
    final now = remote.liveStatus();
    final text = jsonEncode(now);
    if (!always && text == _last) return;
    _last = text;
    for (final p in _phones.toList()) {
      live.sendTo(p, now);
    }
  }

  Future<void> close() async {
    _push?.cancel();
    for (final p in _phones.toList()) {
      _gone(p);
    }
    for (final s in _subs) {
      await s.cancel();
    }
  }
}
