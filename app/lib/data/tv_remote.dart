import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'app_log.dart';
import '../core.dart';
import '../host.dart';
import '../playback/tizen.dart' show tizenDeviceName;
import 'auth.dart';
import 'lan_page.dart';
import 'models.dart';
import 'red_thread.dart';
import 'remote_relay.dart';
import 'to_play.dart';
import 'trakt.dart' show MediaTitle;
import '../words/words.dart';

const tvDiscoveryPort = 8654;

/// What a TV speaks: 2 adds asking on the TV instead of a code, and the
/// live connection.
const remoteVersion = 2;

/// What a TV answers a start it cannot read as an anime episode. TVs from
/// before films could be started from a phone answer a film with it too.
const oldTVStartError = 'Choose an episode.';

/// What the TV answers instead of doing what it was asked, in its own words.
class TVRefusal extends StateError {
  TVRefusal(this.answer) : super(trKnown(answer));

  /// As it came, to tell one answer from another.
  final String answer;
  bool get unknown => answer == 'Unknown control.';
}

class TVDevice {
  const TVDevice({
    required this.id,
    required this.name,
    required this.host,
    required this.port,
    this.version = 1,
  });
  final String id, name, host;
  final int port, version;
  Json toJson() => {
    'id': id,
    'name': name,
    'host': host,
    'port': port,
    'v': version,
  };
  factory TVDevice.fromJson(Json j) => TVDevice(
    id: j['id'] as String,
    name: j['name'] as String? ?? 'Otakase TV',
    host: j['host'] as String,
    port: number(j['port']),
    version: number(j['v']) < 1 ? 1 : number(j['v']),
  );
}

/// A phone asking to control this TV, shown on the TV until someone picks
/// Allow or Not now. [digits] show on both screens so people can tell
/// their phone apart from another one asking.
class RemoteAsk {
  RemoteAsk(this.id, this.phone, this.digits, this.expires);
  final String id, phone, digits;
  final DateTime expires;
  String state = 'waiting';
  Json? grant;
}

class RemotePairCode {
  const RemotePairCode(this.device, this.code, this.expires);
  final TVDevice device;
  final String code;
  final DateTime expires;
  Uri get qr => qrTo('');

  /// The same, with the [page] the phone opens once it is paired.
  Uri qrTo(String page) => Uri(
    scheme: 'otakase',
    host: 'remote',
    queryParameters: {
      'id': device.id,
      'host': device.host,
      'port': '${device.port}',
      'code': code,
      if (page.isNotEmpty) 'page': page,
    },
  );
  static RemotePairCode fromUri(Uri uri) {
    final q = uri.queryParameters,
        address = InternetAddress.tryParse(uri.queryParameters['host'] ?? '');
    final port = int.tryParse(q['port'] ?? '') ?? 0;
    if (uri.scheme != 'otakase' ||
        uri.host != 'remote' ||
        !RegExp(r'^\d{6}$').hasMatch(q['code'] ?? '') ||
        address == null ||
        !privateAddress(address) ||
        port < 1 ||
        port > 65535 ||
        (q['id'] ?? '').isEmpty) {
      throw FormatException(tr('Invalid TV pairing code.'));
    }
    return RemotePairCode(
      TVDevice(id: q['id']!, name: 'Otakase TV', host: q['host']!, port: port),
      q['code']!,
      DateTime.now().add(const Duration(minutes: 10)),
    );
  }
}

/// What the phone shows when the TV or computer at [host] never answered:
/// almost always a firewall on a computer, or the two on different networks.
String unreachableTVMessage(String host, int port) => tr(
  'Could not reach {host}. If it is a computer, open More > Phone remote there and tap Allow phone remote, or allow port {port} (TCP and UDP) in its firewall. Check that both are on the same Wi-Fi.',
  {'host': host, 'port': port},
);

class LanTransport {
  const LanTransport({this.allowLoopback = false});
  final bool allowLoopback;
  bool allowed(String host) {
    final a = InternetAddress.tryParse(host);
    return a != null && (privateAddress(a) || allowLoopback && a.isLoopback);
  }

  Future<Json> post(
    TVDevice tv,
    String path,
    Json body, {
    String token = '',
    Duration connectTimeout = const Duration(seconds: 3),
  }) async {
    if (!allowed(tv.host) || tv.port < 1 || tv.port > 65535) {
      throw StateError(tr('Choose a TV on your local network.'));
    }
    // LAN requests use a direct socket, with neither proxies nor redirects.
    final Socket socket;
    try {
      socket = await Socket.connect(tv.host, tv.port, timeout: connectTimeout);
    } on SocketException {
      throw StateError(unreachableTVMessage(tv.host, tv.port));
    }
    try {
      final payload = utf8.encode(jsonEncode(body));
      socket.add(
        utf8.encode(
          'POST $path HTTP/1.1\r\nHost: ${tv.host}:${tv.port}\r\nContent-Type: application/json\r\nContent-Length: ${payload.length}\r\nConnection: close\r\n${token.isEmpty ? '' : 'Authorization: Bearer $token\r\n'}\r\n',
        ),
      );
      socket.add(payload);
      await socket.flush();
      final bytes = <int>[];
      await for (final chunk in socket.timeout(const Duration(seconds: 5))) {
        if (bytes.length + chunk.length > 65536) {
          throw FormatException(tr('TV response too large'));
        }
        bytes.addAll(chunk);
      }
      final raw = utf8.decode(bytes), split = raw.indexOf('\r\n\r\n');
      if (split < 0) throw FormatException(tr('Unreadable TV response'));
      final status =
          int.tryParse(
            raw.split('\r\n').first.split(' ').elementAtOrNull(1) ?? '',
          ) ??
          0;
      final result = (jsonDecode(raw.substring(split + 4)) as Map)
          .cast<String, dynamic>();
      if (status < 200 || status >= 300) {
        throw TVRefusal(
          result['error'] as String? ??
              tr('TV request failed ({status})', {'status': status}),
        );
      }
      return result;
    } finally {
      socket.destroy();
    }
  }

  /// Opens the TV's live connection, also straight to it without proxies.
  Future<WebSocket> live(TVDevice tv, Map<String, String> headers) {
    final client = HttpClient()
      ..findProxy = ((_) => 'DIRECT')
      ..connectionTimeout = const Duration(seconds: 3);
    return WebSocket.connect(
      'ws://${tv.host}:${tv.port}/live',
      headers: headers,
      customClient: client,
    ).timeout(const Duration(seconds: 5));
  }
}

TVDevice? parseTVAdvertisement(
  String raw,
  String host, {
  bool allowLoopback = false,
}) {
  final a = InternetAddress.tryParse(host);
  if (a == null ||
      !(privateAddress(a) || allowLoopback && a.isLoopback) ||
      raw.length > 1024) {
    return null;
  }
  try {
    final j = jsonDecode(raw) as Map;
    if (j['otakase'] != 1 ||
        j['kind'] != 'tv' ||
        j['id'] is! String ||
        (j['id'] as String).isEmpty ||
        number(j['port']) < 1 ||
        number(j['port']) > 65535) {
      return null;
    }
    return TVDevice(
      id: j['id'] as String,
      name: j['name'] as String? ?? 'Otakase TV',
      host: host,
      port: number(j['port']),
      version: number(j['v']) < 1 ? 1 : number(j['v']),
    );
  } catch (caught) {
    logCaught('tv_remote', caught);
    return null;
  }
}

/// x.y.z.255 for each local address, so the ask reaches the Wi-Fi even when
/// 255.255.255.255 leaves through another link or the router drops it.
List<String> directedBroadcasts(List<String> addresses) => {
  for (final a in addresses)
    if (InternetAddress.tryParse(a) case final ip? when privateAddress(ip))
      '${ip.rawAddress[0]}.${ip.rawAddress[1]}.${ip.rawAddress[2]}.255',
}.toList();

/// Every other host on the same /24 as [addresses], for the direct check
/// when broadcasts never arrive.
List<String> neighbourHosts(List<String> addresses) {
  final own = addresses.toSet(), hosts = <String>{};
  for (final a in addresses) {
    final ip = InternetAddress.tryParse(a);
    if (ip == null || !privateAddress(ip)) continue;
    final b = ip.rawAddress;
    for (var last = 1; last < 255; last++) {
      final host = '${b[0]}.${b[1]}.${b[2]}.$last';
      if (!own.contains(host)) hosts.add(host);
    }
  }
  return hosts.toList();
}

/// Asks one address for the TV on [port], the fixed remote port.
Future<TVDevice?> helloTV(
  String host, {
  int port = tvDiscoveryPort,
  LanTransport transport = const LanTransport(),
  Duration connectTimeout = const Duration(seconds: 3),
}) async {
  try {
    final j = await transport.post(
      TVDevice(id: '', name: '', host: host, port: port),
      '/hello',
      {'otakase': 1},
      connectTimeout: connectTimeout,
    );
    return parseTVAdvertisement(
      jsonEncode(j),
      host,
      allowLoopback: transport.allowLoopback,
    );
  } catch (caught) {
    logCaught('tv_remote', caught);
    return null;
  }
}

Future<List<TVDevice>> discoverTVs({
  Duration wait = const Duration(seconds: 2),
  int port = tvDiscoveryPort,
  bool sweep = true,
  Future<List<String>> Function() addresses = lanAddresses,
}) async {
  final socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
  socket.broadcastEnabled = true;
  final found = <String, TVDevice>{};
  final subscription = socket.listen((event) {
    if (event != RawSocketEvent.read) return;
    Datagram? d;
    while ((d = socket.receive()) != null) {
      final packet = d!;
      try {
        final tv = parseTVAdvertisement(
          utf8.decode(packet.data),
          packet.address.address,
        );
        if (tv != null) found[tv.id] = tv;
      } catch (caught) {
        logCaught('tv_remote', caught);
        /* Ignore unrelated packets. */
      }
    }
  });
  try {
    final own = await addresses().catchError((Object _) => <String>[]);
    final ask = utf8.encode('{"otakase":1,"kind":"discover"}');
    for (final target in ['255.255.255.255', ...directedBroadcasts(own)]) {
      try {
        socket.send(ask, InternetAddress(target), port);
      } catch (caught) {
        logCaught('tv_remote', caught);
        /* Some links refuse broadcasts; the others still go out. */
      }
    }
    final checks = <Future<void>>[Future<void>.delayed(wait)];
    if (sweep) {
      // Routers and firewalls often drop broadcasts, so also knock on the
      // fixed remote port of every neighbour, a few at a time.
      final hosts = neighbourHosts(own);
      Future<void> worker() async {
        while (hosts.isNotEmpty) {
          final host = hosts.removeLast();
          final tv = await helloTV(
            host,
            port: port,
            connectTimeout: const Duration(milliseconds: 700),
          );
          if (tv != null) found.putIfAbsent(tv.id, () => tv);
        }
      }

      checks.addAll([for (var i = 0; i < 48; i++) worker()]);
    }
    await Future.wait(checks);
  } finally {
    await subscription.cancel();
    socket.close();
  }
  return found.values.toList();
}

/// Reads "192.168.1.20" or "192.168.1.20:8654" typed from the TV screen.
(String, int)? parseTVAddress(String raw) {
  final value = raw.trim();
  final match = RegExp(r'^(\d{1,3}(?:\.\d{1,3}){3})(?::(\d{1,5}))?$')
      .firstMatch(value);
  if (match == null) return null;
  final ip = InternetAddress.tryParse(match[1]!);
  final port = int.tryParse(match[2] ?? '') ?? tvDiscoveryPort;
  if (ip == null || !privateAddress(ip) || port < 1 || port > 65535) {
    return null;
  }
  return (ip.address, port);
}

String remoteName(String value) =>
    String.fromCharCodes(value.trim().runes.take(40));

/// This device's own name for the phone remote: the name set in Android's
/// settings (else its maker and model), or the computer's host name.
Future<String?> localDeviceName() async {
  if (Host.android) {
    return const MethodChannel('otakase/device')
        .invokeMethod<String>('deviceName');
  }
  if (Host.tizen) return tizenDeviceName();
  if (Host.linux || Host.macOS || Host.windows) {
    return hostDeviceName(Platform.localHostname);
  }
  return null;
}

/// A host name as people read it: "hyperion.local" is "hyperion".
String hostDeviceName(String host) {
  final name = host.trim();
  return name.toLowerCase().endsWith('.local')
      ? name.substring(0, name.length - 6)
      : name;
}

class TVRemote extends ChangeNotifier {
  TVRemote({
    required this.storage,
    this.name = 'Otakase TV',
    this.lookupName,
    this.findAddress = lanAddress,
    this.transport = const LanTransport(),
    DateTime Function()? now,
  }) : now = now ?? DateTime.now;
  final TokenStore storage;

  /// What phones and TVs see this device as: its own device name once
  /// [initialize] looked it up, never the profile's name.
  String name;

  /// Finds this device's name, such as the TV's name in its settings or
  /// the computer's host name; null keeps [name].
  final Future<String?> Function()? lookupName;
  final Future<String?> Function() findAddress;
  final LanTransport transport;
  final DateTime Function() now;
  HttpServer? _server;
  RawDatagramSocket? _discovery;
  bool closed = false, serverStarted = false;
  String id = '', address = '';
  String? error;
  RemotePairCode? code;
  Json _paired = {}, _phones = {};
  Future<void>? _writes, _initializing, _commands;
  int _wrong = 0, _pendingCommands = 0, _denied = 0;
  DateTime? _waitUntil;
  final _asks = <String, RemoteAsk>{};
  final _live = <WebSocket, String>{};
  RemoteAsk? _ask;

  /// The phone waiting for Allow on this TV, if any.
  RemoteAsk? get ask {
    final a = _ask;
    return a != null && a.state == 'waiting' && now().isBefore(a.expires)
        ? a
        : null;
  }

  final _connected = <String, DateTime>{};
  Future<void> Function(String, Json)? command;

  /// Starts an episode on this TV for a phone, even with nothing open:
  /// AniList id, episode, where to start in seconds, and sub or dub.
  Future<void> Function(int id, int episode, int position, String mode)? start;

  /// Starts a film or a series episode for a phone: the title as
  /// [remoteTitle] sends it, season and episode (0 for a film), and where
  /// to start in seconds.
  Future<void> Function(Json title, int season, int episode, int position)?
  startTitle;

  /// Serves an evening for a phone, as `Menu.toJson` sends it.
  Future<void> Function(Json menu)? startMenu;
  Json Function()? status;

  /// Shows [thread] on this TV when a phone asked for it.
  Future<void> Function()? openThread;

  /// Two people picking a title together here.
  RedThread? get thread => _thread;
  RedThread? _thread;

  RedThread beginThread() {
    endThread();
    final next = _thread = RedThread();
    notifyListeners();
    return next;
  }

  void endThread() {
    final old = _thread;
    if (old == null) return;
    _thread = null;
    old.dispose();
    notifyListeners();
  }

  /// Plays what the two agreed on. False when it can't be read.
  bool playThread() {
    final thread = _thread, args = thread?.tied?.start;
    if (thread == null || args == null) return false;
    if (thread.starting) return true;
    final (code, _) = args['title'] is Map ? _startTitle(args) : _start(args);
    if (code >= 300) return false;
    thread.starting = true;
    // The page is still there when nothing could be started.
    unawaited(
      _commands!.then((_) => Future<void>.delayed(_goes)).then((_) {
        if (_thread == thread) thread.starting = false;
      }),
    );
    return true;
  }

  static const _goes = Duration(seconds: 2);

  /// What every phone sees: the player's [status], the score asked for, what
  /// waits in the queue and the titles two people pick from.
  Json _state() => {
    ...?status?.call(),
    if (_thread case final t?) 'thread': t.toJson(),
    if (_rating case final r?)
      'rate': {
        'id': r.id,
        'name': r.name,
        'score': r.initial,
        'seconds': r.wait.inSeconds,
      },
    'queue': [
      for (final q in _queue) {'id': q.id, 'label': q.label},
    ],
  };

  /// Phones reaching this TV through the Otakase account, by who and from
  /// where (see [phoneAway]).
  final _away = <String>{};

  /// Marks a phone reaching this TV away from home as joined or gone.
  void phoneAway(String key, bool here) {
    final changed = here ? _away.add(key) : _away.remove(key);
    if (changed) notifyListeners();
  }

  /// Whether a paired phone is controlling this TV right now, on the home
  /// network or through the account.
  bool get phoneConnected => _live.isNotEmpty || _away.isNotEmpty;

  _RemoteRating? _rating;

  /// Asks the phone controlling this TV for a score from 1 to 10 for
  /// [name]: null when it skips or nobody answers within [wait].
  Future<int?> askScore(
    String name,
    int initial, {
    Duration wait = const Duration(seconds: 10),
  }) {
    _rating?.finish(null);
    final r = _RemoteRating(
      randomSecret(),
      String.fromCharCodes(name.trim().runes.take(120)),
      initial,
      wait,
    );
    _rating = r;
    r.timer = Timer(wait, () => r.finish(null));
    notifyListeners();
    return r.done.future.whenComplete(() {
      if (_rating == r) {
        _rating = null;
        notifyListeners();
      }
    });
  }

  /// The score a phone asked for, if it is still waiting.
  bool get scoreAsked => _rating != null;

  final _queue = <_Queued>[];

  /// What a phone queued to play after what plays now, in order.
  List<String> get queued => [for (final q in _queue) q.label];
  bool get hasQueued => _queue.isNotEmpty;

  /// Starts the first thing in the queue, as a phone's start would; false
  /// when the queue is empty or nothing can start it.
  bool playQueued() {
    if (_queue.isEmpty) return false;
    final next = _queue.removeAt(0);
    notifyListeners();
    final (code, _) = next.args['title'] is Map
        ? _startTitle(next.args)
        : _start(next.args);
    return code < 300;
  }

  final _events = StreamController<String>.broadcast();
  Stream<String> get events => _events.stream;
  bool get hasPhones => (_phones['clients'] as Map? ?? {}).isNotEmpty;

  /// The paired phones by the names they last gave.
  List<String> get phoneNames => [
    for (final c in (_phones['clients'] as Map? ?? {}).values)
      if (c is Map) '${c['name'] ?? 'Phone'}',
  ];
  int get port => _server?.port ?? 0;
  List<TVDevice> get paired => _paired.values
      .whereType<Map>()
      .map((m) => TVDevice.fromJson(m.cast<String, dynamic>()))
      .toList();
  @override
  void notifyListeners() {
    if (!closed) super.notifyListeners();
  }

  Future<void> initialize() => _initializing ??= _initialize();
  Future<void> _initialize() async {
    try {
      _paired = (jsonDecode(await storage.read('lan.remote') ?? '{}') as Map)
          .cast<String, dynamic>();
    } catch (caught) {
      logCaught('tv_remote', caught);
      _paired = {};
    }
    try {
      _phones = (jsonDecode(await storage.read('lan.tv') ?? '{}') as Map)
          .cast<String, dynamic>();
    } catch (caught) {
      logCaught('tv_remote', caught);
      _phones = {};
    }
    id = _phones['id'] as String? ?? randomSecret();
    try {
      final found = remoteName(await lookupName?.call() ?? '');
      if (found.isNotEmpty) name = found;
    } catch (caught) {
      logCaught('tv_remote', caught);
      /* The default name still works. */
    }
  }

  Future<void> _persist(String key, Json value) {
    final encoded = jsonEncode(value);
    return _writes = (_writes ?? Future<void>.value())
        .catchError((Object _) {})
        .then((_) async {
          if (!closed) await storage.write(key, encoded);
        });
  }

  Future<void> startTV({
    int discoveryPort = tvDiscoveryPort,
    int serverPort = tvDiscoveryPort,
  }) async {
    if (closed || serverStarted) return;
    await initialize();
    if (closed || serverStarted) return;
    serverStarted = true;
    try {
      final ip = await findAddress();
      if (ip == null || !transport.allowed(ip)) {
        throw StateError(
          tr('Connect this device to your home network to use a phone remote.'),
        );
      }
      address = ip;
      try {
        // A fixed port lets phones find the TV without broadcasts and lets
        // people open one port in a desktop firewall.
        _server = await HttpServer.bind(InternetAddress.anyIPv4, serverPort);
      } on SocketException {
        _server = await HttpServer.bind(InternetAddress.anyIPv4, 0);
      }
      if (closed) {
        await _server?.close(force: true);
        return;
      }
      _server!.listen(_receive);
      _phones = {..._phones, 'id': id};
      await _persist('lan.tv', _phones);
      try {
        _discovery = await RawDatagramSocket.bind(
          InternetAddress.anyIPv4,
          discoveryPort,
          reuseAddress: true,
        );
        _discovery!.listen((event) {
          if (event != RawSocketEvent.read || closed) return;
          Datagram? d;
          while ((d = _discovery?.receive()) != null) {
            final packet = d!;
            if (!privateAddress(packet.address) || packet.data.length > 128) {
              continue;
            }
            try {
              final j = jsonDecode(utf8.decode(packet.data));
              if (j is Map && j['otakase'] == 1 && j['kind'] == 'discover') {
                _discovery?.send(
                  utf8.encode(
                    jsonEncode({
                      'otakase': 1,
                      'kind': 'tv',
                      'id': id,
                      'name': name,
                      'port': _server!.port,
                      'v': remoteVersion,
                    }),
                  ),
                  packet.address,
                  packet.port,
                );
              }
            } catch (caught) {
              logCaught('tv_remote', caught);
              /* Ignore unrelated packets. */
            }
          }
        });
        try {
          await const MethodChannel('otakase/device')
              .invokeMethod<void>('localDiscovery', true);
        } catch (caught) {
          logCaught('tv_remote', caught);
          /* Ethernet needs no Wi-Fi lock. */
        }
      } catch (caught) {
        logCaught('tv_remote', caught);
        error = tr('Use the TV QR code if the phone does not find this TV.');
      }
    } catch (e) {
      serverStarted = false;
      error = errorMessage(e);
    }
    notifyListeners();
  }

  Future<RemotePairCode> beginPair() async {
    if (_server == null) await startTV();
    if (_server == null) throw StateError(error ?? tr('TV is unavailable.'));
    code = RemotePairCode(
      TVDevice(id: id, name: name, host: address, port: _server!.port),
      Random.secure().nextInt(1000000).toString().padLeft(6, '0'),
      now().add(const Duration(minutes: 10)),
    );
    _wrong = 0;
    _waitUntil = null;
    notifyListeners();
    return code!;
  }

  void endPair() {
    code = null;
    notifyListeners();
  }

  Future<void> _reply(HttpRequest r, int code, Json value) async {
    final bytes = utf8.encode(jsonEncode(value));
    r.response.persistentConnection = false;
    r.response.statusCode = code;
    r.response.headers.contentType = ContentType.json;
    r.response.headers.set('Cache-Control', 'no-store');
    r.response.contentLength = bytes.length;
    r.response.add(bytes);
    await r.response.close();
  }

  Future<void> _receive(HttpRequest r) async {
    final peer = r.connectionInfo?.remoteAddress;
    if (closed ||
        peer == null ||
        !transport.allowed(peer.address) ||
        r.headers.value('origin') != null) {
      await _reply(r, 403, {'error': 'Local app connections only.'});
      return;
    }
    if (r.uri.path == '/live' && r.method == 'GET') {
      await _openLive(r);
      return;
    }
    if (r.method != 'POST') {
      await _reply(r, 403, {'error': 'Local app connections only.'});
      return;
    }
    try {
      if (r.contentLength < 0 ||
          r.contentLength > 4096 ||
          r.headers.contentType?.mimeType != 'application/json') {
        await _reply(r, 400, {'error': 'Invalid request.'});
        return;
      }
      final body = (jsonDecode(
        await utf8.decoder.bind(r).join().timeout(const Duration(seconds: 3)),
      ) as Map).cast<String, dynamic>();
      if (r.uri.path == '/hello') {
        await _reply(r, 200, {
          'otakase': 1,
          'kind': 'tv',
          'id': id,
          'name': name,
          'port': _server!.port,
          'v': remoteVersion,
        });
        return;
      }
      if (r.uri.path == '/pair') {
        if (_waitUntil != null && now().isBefore(_waitUntil!)) {
          await _reply(r, 429, {
            'error': 'Wait 30 seconds before pairing again.',
          });
          return;
        }
        if (code == null || !now().isBefore(code!.expires)) {
          await _reply(r, 410, {'error': 'Open a new pairing code on the TV.'});
          return;
        }
        if (body['code'] != code!.code || body['id'] != id) {
          _wrong++;
          if (_wrong >= 5) {
            _wrong = 0;
            _waitUntil = now().add(const Duration(seconds: 30));
          }
          await _reply(r, 403, {'error': 'The code does not match.'});
          return;
        }
        final grant = await _addClient(body['name']?.toString() ?? 'Phone');
        code = null;
        await _reply(r, 200, grant);
        notifyListeners();
        return;
      }
      if (r.uri.path == '/ask') {
        final (status, reply) = _newAsk(body);
        await _reply(r, status, reply);
        return;
      }
      if (r.uri.path == '/ask/wait') {
        final (status, reply) = _waitAsk(body['request']?.toString() ?? '');
        await _reply(r, status, reply);
        return;
      }
      final key = body['client'] as String? ?? '';
      final saved = _client(key, r.headers.value('authorization'));
      if (saved == null) {
        await _reply(r, 401, {'error': 'Pair this phone with the TV again.'});
        return;
      }
      if (r.uri.path != '/status' && r.uri.path != '/command') {
        await _reply(r, 404, {'error': 'Unknown control.'});
        return;
      }
      _seen(key, saved);
      if (r.uri.path == '/command') {
        final (code, reply) = _command(
          body['action'] as String? ?? '',
          (body['args'] as Map? ?? {}).cast<String, dynamic>(),
        );
        await _reply(r, code, reply);
        return;
      }
      await _reply(r, 200, {'id': id, 'name': name, ..._state()});
    } catch (caught) {
      logCaught('tv_remote', caught);
      try {
        await _reply(r, 400, {'error': 'TV control failed. Try again.'});
      } catch (caught) {
        logCaught('tv_remote', caught);
        /* The phone disconnected. */
      }
    }
  }

  /// The saved phone for [key] when [auth] carries its token.
  Map? _client(String key, String? auth) {
    final saved = (_phones['clients'] as Map? ?? {})[key] as Map?;
    final bearer = auth ?? '';
    if (saved == null ||
        !bearer.startsWith('Bearer ') ||
        sha256.convert(utf8.encode(bearer.substring(7))).toString() !=
            saved['hash']) {
      return null;
    }
    return saved;
  }

  void _seen(String key, Map saved) {
    final seen = _connected[key];
    if (seen == null || now().difference(seen) > const Duration(seconds: 30)) {
      _events.add(tr('{name} connected', {'name': saved['name']}));
    }
    _connected[key] = now();
  }

  /// A paired phone tells its device name as it connects, so phones paired
  /// under a profile's name show their own name from then on.
  void _renamePhone(String key, String phone) {
    final next = remoteName(phone);
    final clients = Map<String, dynamic>.from(_phones['clients'] as Map? ?? {});
    final saved = clients[key];
    if (next.isEmpty || saved is! Map || saved['name'] == next) return;
    clients[key] = {...saved, 'name': next};
    _phones = {..._phones, 'clients': clients};
    unawaited(_persist('lan.tv', _phones));
    notifyListeners();
  }

  Future<Json> _addClient(String phone) async {
    final token = randomSecret(), key = randomSecret();
    final clients = Map<String, dynamic>.from(_phones['clients'] as Map? ?? {});
    clients[key] = {
      'hash': sha256.convert(utf8.encode(token)).toString(),
      'name': remoteName(phone),
    };
    if (clients.length > 12) clients.remove(clients.keys.first);
    _phones = {..._phones, 'clients': clients};
    await _persist('lan.tv', _phones);
    return {'id': id, 'client': key, 'token': token, 'name': name};
  }

  (int, Json) _newAsk(Json body) {
    final at = now();
    _asks.removeWhere((_, a) => !at.isBefore(a.expires));
    if (_waitUntil != null && at.isBefore(_waitUntil!)) {
      return (429, {'error': 'Wait 30 seconds before asking the TV again.'});
    }
    if (body['id'] != id) {
      return (403, {'error': 'This is a different TV. Find TVs again.'});
    }
    if (ask != null) {
      return (
        429,
        {'error': 'The TV is answering another phone. Try again in a minute.'},
      );
    }
    final request = RemoteAsk(
      randomSecret(),
      remoteName(body['name']?.toString() ?? 'Phone'),
      '${Random.secure().nextInt(90) + 10}',
      at.add(const Duration(minutes: 1)),
    );
    _asks[request.id] = _ask = request;
    notifyListeners();
    return (202, {'request': request.id, 'digits': request.digits});
  }

  /// Puts a phone's question on screen without the network, for tests.
  @visibleForTesting
  RemoteAsk? debugAsk(String phone) {
    _newAsk({'id': id, 'name': phone});
    return ask;
  }

  (int, Json) _waitAsk(String request) {
    final a = _asks[request];
    if (a == null || a.state == 'waiting' && !now().isBefore(a.expires)) {
      _asks.remove(request);
      return (410, {'error': 'Nobody answered on the TV. Ask again.'});
    }
    if (a.state == 'denied') {
      _asks.remove(request);
      return (403, {'error': 'The TV said not now.'});
    }
    if (a.state == 'allowed') {
      _asks.remove(request);
      return (200, {'state': 'allowed', ...?a.grant});
    }
    return (200, {'state': 'waiting'});
  }

  /// Allow on the TV: the asking phone becomes a remote.
  Future<void> allowAsk() async {
    final a = ask;
    if (a == null) return;
    a.grant = await _addClient(a.phone);
    a.state = 'allowed';
    _ask = null;
    _denied = 0;
    _events.add(tr('{phone} can control this TV', {'phone': a.phone}));
    notifyListeners();
  }

  /// Not now on the TV. Three in a row make phones wait 30 seconds, so
  /// nobody on the network can keep the question on screen.
  void denyAsk() {
    final a = _ask;
    if (a == null) return;
    a.state = 'denied';
    _ask = null;
    if (++_denied >= 3) {
      _denied = 0;
      _waitUntil = now().add(const Duration(seconds: 30));
    }
    notifyListeners();
  }

  static const remoteActions = [
    'play',
    'pause',
    'toggle',
    'seek',
    'seek_to',
    'party_skip',
    'next',
    'previous',
    'episode',
    'volume',
    'subtitle',
    'audio',
    'quality',
    'stop',
    'start',
    'rate',
    'queue',
    'unqueue',
    'menu',
    'thread',
  ];

  /// Checks one control from a phone and queues it for the player.
  (int, Json) _command(String action, Json args) {
    if (!remoteActions.contains(action)) {
      return (400, {'error': 'Unknown control.'});
    }
    if (action == 'start') {
      return args['title'] is Map ? _startTitle(args) : _start(args);
    }
    if (action == 'rate') return _rate(args);
    if (action == 'menu') return _serve(args);
    if (action == 'thread') return _pick(args);
    if (action == 'queue') return _enqueue(args);
    if (action == 'unqueue') {
      final before = _queue.length;
      _queue.removeWhere((q) => q.id == args['id']);
      if (_queue.length != before) notifyListeners();
      return (202, {'id': id, 'name': name, ..._state()});
    }
    final now = status?.call();
    // A TV that plays nothing can still be made louder.
    final idle = action == 'volume' && now?['volume'] is num;
    if (command == null || now?['has_player'] != true && !idle) {
      return (409, {'error': 'Open an episode on the TV first.'});
    }
    if (action == 'seek' && number(args['seconds']).abs() != 10) {
      return (400, {'error': 'Seek by 10 seconds.'});
    }
    if (action == 'seek_to' &&
        (args['position'] is! num || (args['position'] as num) < 0)) {
      return (400, {'error': 'Choose a place in the episode.'});
    }
    if ((action == 'subtitle' || action == 'audio') &&
        (args['id'] is! String || (args['id'] as String).length > 64)) {
      return (400, {'error': 'Choose a track.'});
    }
    if (action == 'quality' &&
        !RegExp(r'^(best|worst|\d{3,4})$').hasMatch('${args['value']}')) {
      return (400, {'error': 'Choose a quality.'});
    }
    return _queueRun(
      () async => command?.call(action, args),
      tr('TV control failed. Try again.'),
    );
  }

  /// Runs [job] after the controls before it; [failed] is what the TV says
  /// when it does not work.
  (int, Json) _queueRun(Future<void> Function() job, String failed) {
    if (_pendingCommands >= 10) {
      return (429, {'error': 'Wait for the TV to finish this action.'});
    }
    _pendingCommands++;
    _commands = (_commands ?? Future<void>.value())
        .then((_) async {
          if (closed) return;
          try {
            await job();
          } catch (caught) {
            logCaught('tv_remote', caught);
            if (!closed) _events.add(failed);
          }
        })
        .whenComplete(() => _pendingCommands--);
    return (202, {'id': id, 'name': name, ..._state()});
  }

  /// Why a phone's start can't be read, or null when it can.
  (int, Json)? _badStart(Json args) {
    if (args['title'] is Map) return _badTitle(args);
    final show = args['anilist_id'], episode = args['episode'];
    final position = args['position'] ?? 0, mode = args['mode'] ?? 'sub';
    if (show is! int ||
        show <= 0 ||
        episode is! int ||
        episode < 1 ||
        episode > 100000 ||
        position is! int ||
        position < 0 ||
        (mode != 'sub' && mode != 'dub')) {
      return (400, {'error': oldTVStartError});
    }
    return null;
  }

  (int, Json)? _badTitle(Json args) {
    final title = (args['title'] as Map).cast<String, dynamic>();
    final season = args['season'] ?? 0, episode = args['episode'] ?? 0;
    final position = args['position'] ?? 0;
    final kind = title['kind'], trakt = title['trakt'];
    if ((kind != 'movie' && kind != 'show') ||
        trakt is! int ||
        trakt <= 0 ||
        title['title'] is! String ||
        season is! int ||
        episode is! int ||
        season < 0 ||
        season > 1000 ||
        episode < 0 ||
        episode > 100000 ||
        (kind == 'show') != (episode > 0) ||
        position is! int ||
        position < 0) {
      return (400, {'error': 'Choose a film or an episode.'});
    }
    return null;
  }

  (int, Json) _start(Json args) {
    if (_badStart(args) case final bad?) return bad;
    final show = args['anilist_id'] as int, episode = args['episode'] as int;
    final position = args['position'] ?? 0, mode = args['mode'] ?? 'sub';
    final begin = start;
    if (begin == null) {
      return (409, {'error': 'Open Otakase on the TV first.'});
    }
    return _queueRun(
      () => begin(show, episode, position, mode as String),
      tr('Could not start what the phone sent.'),
    );
  }

  (int, Json) _startTitle(Json args) {
    if (_badTitle(args) case final bad?) return bad;
    final title = (args['title'] as Map).cast<String, dynamic>();
    final season = args['season'] as int? ?? 0;
    final episode = args['episode'] as int? ?? 0;
    final position = args['position'] as int? ?? 0;
    final begin = startTitle;
    if (begin == null) {
      return (409, {'error': 'Update Otakase on the TV to play films there.'});
    }
    return _queueRun(
      () => begin(title, season, episode, position),
      tr('Could not start what the phone sent.'),
    );
  }

  /// Serves an evening a phone put together.
  (int, Json) _serve(Json args) {
    final courses = args['courses'], bed = args['bed'];
    if (bed is! int ||
        courses is! List ||
        courses.isEmpty ||
        courses.length > 6 ||
        courses.any(
          (c) =>
              c is! Map ||
              c['count'] is! int ||
              c['count'] < 1 ||
              c['count'] > 12 ||
              _badStart(c.cast<String, dynamic>()) != null,
        )) {
      return (400, {'error': 'Choose what to serve.'});
    }
    final begin = startMenu;
    if (begin == null) {
      return (409, {'error': 'Open Otakase on the TV first.'});
    }
    return _queueRun(
      () => begin(args),
      tr('Could not serve what the phone sent.'),
    );
  }

  /// One of two phones picking a title together.
  (int, Json) _pick(Json args) {
    final who = args['who'], what = args['do'];
    if (who is! String || who.length < 8 || who.length > 64) {
      return (400, {'error': 'Unknown control.'});
    }
    var thread = _thread;
    if (what == 'join') {
      final mark = '${args['mark'] ?? ''}', color = args['color'];
      if (openThread == null) {
        return (409, {'error': 'Open Otakase on the TV first.'});
      }
      if (thread == null) {
        if (args['stop'] != true && status?.call()['has_player'] == true) {
          return (409, {'error': RedThread.busy});
        }
        thread = beginThread();
        _queueRun(
          () async => openThread?.call(),
          tr('Could not open Pick together.'),
        );
      }
      if (!thread.join(
        who,
        name: remoteName('${args['name'] ?? ''}'),
        mark: mark.length > 2 ? '' : mark,
        color: color is int ? color : 0,
      )) {
        return (409, {'error': 'Two people are picking here already.'});
      }
      return (202, {'id': id, 'name': name, ..._state()});
    }
    if (thread == null) {
      return (409, {'error': 'Pick together was closed on the TV.'});
    }
    switch (what) {
      case 'offer':
        thread.offer(who, [
          for (final c in args['cards'] as List? ?? const [])
            if (ThreadCard.fromJson(c) case final card?
                when _badStart(card.start) == null)
              card,
        ], last: args['last'] == true);
      case 'answer':
        thread.answer(who, '${args['key'] ?? ''}', args['yes'] == true);
      case 'back':
        thread.takeBack(who);
      case 'more':
        thread.keepLooking();
      case 'again':
        thread.again();
      case 'leave':
        thread.leave(who);
      case 'play':
        if (!playThread()) {
          return (409, {'error': 'Keep looking, nothing is tied yet.'});
        }
      default:
        return (400, {'error': 'Unknown control.'});
    }
    return (202, {'id': id, 'name': name, ..._state()});
  }

  /// A phone's answer to [askScore]: a score from 1 to 10, or 0 to skip.
  (int, Json) _rate(Json args) {
    final r = _rating, score = args['score'];
    if (r == null || args['id'] != r.id) {
      return (409, {'error': 'The TV stopped waiting for a score.'});
    }
    if (score is! int || score < 0 || score > 10) {
      return (400, {'error': 'Choose a score from 1 to 10.'});
    }
    r.finish(score == 0 ? null : score);
    return (202, {'id': id, 'name': name, ..._state()});
  }

  /// Queues a start from a phone to play once what plays now ends; with
  /// nothing playing it starts right away.
  (int, Json) _enqueue(Json args) {
    final label = '${args['label'] ?? ''}'.trim();
    final sent = {...args}..remove('label');
    if (status?.call()['has_player'] != true) {
      return sent['title'] is Map ? _startTitle(sent) : _start(sent);
    }
    if (label.isEmpty || label.length > 200) {
      return (400, {'error': 'Choose what to queue.'});
    }
    if (_queue.length >= 20) {
      return (429, {'error': 'The queue is full.'});
    }
    if (_badStart(sent) case final bad?) return bad;
    _queue.add(_Queued(randomSecret(), label, sent));
    notifyListeners();
    return (202, {'id': id, 'name': name, ..._state()});
  }

  /// A control that came another way than this TV's own port, such as
  /// through the Otakase account from a phone away from home.
  (int, Json) control(String action, Json args) => _command(action, args);

  /// What a phone can show for this TV, as the live connection sends it.
  Json liveStatus() => {'type': 'status', 'id': id, 'name': name, ..._state()};

  /// Pairs a phone that proved it belongs to the same account (the
  /// account only lets its own devices reach each other): no Allow
  /// needed. The answer carries this TV's address so the phone can use the
  /// local network next time.
  Future<Json> grant(String phone) async => {
    ...await _addClient(phone),
    'host': address,
    'port': port,
    'v': remoteVersion,
  };

  /// Phone side of [grant]: keeps the pairing like one made by Allow.
  Future<TVDevice?> adopt(Json j) async {
    final host = '${j['host'] ?? ''}', port = number(j['port']);
    if (j['id'] is! String ||
        j['token'] is! String ||
        j['client'] is! String ||
        host.isNotEmpty && !transport.allowed(host)) {
      return null;
    }
    final tv = TVDevice(
      id: j['id'] as String,
      name: remoteName('${j['name'] ?? 'Otakase TV'}'),
      host: host,
      port: port,
      version: remoteVersion,
    );
    _paired[tv.id] = {
      ...tv.toJson(),
      'token': j['token'],
      'client': j['client'],
    };
    await _persist('lan.remote', _paired);
    notifyListeners();
    return tv;
  }

  /// The live connection: the TV pushes what is playing whenever it
  /// changes and takes controls back, so phones never poll.
  Future<void> _openLive(HttpRequest r) async {
    final key = r.headers.value('x-otakase-client') ?? '';
    final saved = _client(key, r.headers.value('authorization'));
    if (saved == null) {
      await _reply(r, 401, {'error': 'Pair this phone with the TV again.'});
      return;
    }
    if (!WebSocketTransformer.isUpgradeRequest(r) || _live.length >= 8) {
      await _reply(r, 400, {'error': 'Invalid request.'});
      return;
    }
    final WebSocket socket;
    try {
      socket = await WebSocketTransformer.upgrade(r);
    } catch (caught) {
      logCaught('tv_remote', caught);
      return;
    }
    if (closed) {
      await socket.close();
      return;
    }
    socket.pingInterval = const Duration(seconds: 5);
    _live[socket] = key;
    _seen(key, saved);
    String? last;
    void push() {
      if ((_phones['clients'] as Map? ?? {})[key] == null) {
        unawaited(socket.close(4401, 'Pair this phone with the TV again.'));
        return;
      }
      final fresh = jsonEncode({
        'type': 'status',
        'id': id,
        'name': name,
        ..._state(),
      });
      if (fresh != last) socket.add(last = fresh);
    }

    push();
    final timer = Timer.periodic(
      const Duration(milliseconds: 400),
      (_) => push(),
    );
    socket.listen(
      (data) {
        if (data is! String || data.length > 4096) return;
        try {
          final j = (jsonDecode(data) as Map).cast<String, dynamic>();
          if (j['type'] == 'name') {
            _renamePhone(key, '${j['name'] ?? ''}');
            return;
          }
          final (code, reply) = _command(
            j['action'] as String? ?? '',
            (j['args'] as Map? ?? {}).cast<String, dynamic>(),
          );
          _connected[key] = now();
          socket.add(
            jsonEncode({
              'type': 'ack',
              'seq': j['seq'],
              if (code >= 300) 'error': reply['error'],
            }),
          );
        } catch (caught) {
          logCaught('tv_remote', caught);
          /* Ignore what is not a control. */
        }
      },
      onDone: () {
        timer.cancel();
        _live.remove(socket);
      },
      cancelOnError: true,
    );
  }

  /// Opens the live connection to a paired [tv].
  Future<WebSocket> openLive(TVDevice tv) async {
    final saved = _paired[tv.id] as Map?;
    if (saved == null) throw StateError(tr('Pair this TV first.'));
    if (!transport.allowed(tv.host) || tv.port < 1 || tv.port > 65535) {
      throw StateError(tr('Choose a TV on your local network.'));
    }
    try {
      final socket = await transport.live(tv, {
        'authorization': 'Bearer ${saved['token']}',
        'x-otakase-client': '${saved['client']}',
      });
      socket.pingInterval = const Duration(seconds: 5);
      return socket;
    } on SocketException {
      throw StateError(unreachableTVMessage(tv.host, tv.port));
    } on TimeoutException {
      throw StateError(unreachableTVMessage(tv.host, tv.port));
    }
  }

  /// Asks [tv] to let this phone control it and waits for Allow there.
  /// [digits] receives the two numbers both screens show.
  Future<void> requestControl(
    TVDevice tv, {
    String phoneName = 'Phone',
    void Function(String digits)? digits,
    bool Function()? cancelled,
    Duration every = const Duration(seconds: 1),
  }) async {
    await initialize();
    final asked = await transport.post(tv, '/ask', {
      'id': tv.id,
      'name': phoneName,
    });
    final request = asked['request'];
    if (request is! String) {
      throw FormatException(tr('Invalid TV answer.'));
    }
    digits?.call('${asked['digits'] ?? ''}');
    while (!closed && !(cancelled?.call() ?? false)) {
      await Future<void>.delayed(every);
      if (closed || (cancelled?.call() ?? false)) return;
      final j = await transport.post(tv, '/ask/wait', {'request': request});
      if (j['state'] != 'allowed') continue;
      if (j['id'] != tv.id || j['token'] is! String || j['client'] is! String) {
        throw FormatException(tr('Invalid TV pairing response.'));
      }
      _paired[tv.id] = {
        ...tv.toJson(),
        'name': j['name'] ?? tv.name,
        'token': j['token'],
        'client': j['client'],
      };
      await _persist('lan.remote', _paired);
      notifyListeners();
      return;
    }
  }

  Future<void> pair(
    TVDevice tv,
    String digits, {
    String phoneName = 'Phone',
  }) async {
    await initialize();
    if (closed) return;
    final result = await transport.post(tv, '/pair', {
      'id': tv.id,
      'code': digits,
      'name': phoneName,
    });
    if (closed) return;
    if (result['id'] != tv.id ||
        result['token'] is! String ||
        result['client'] is! String) {
      throw FormatException(tr('Invalid TV pairing response.'));
    }
    _paired[tv.id] = {
      ...tv.toJson(),
      'name': result['name'] ?? tv.name,
      'token': result['token'],
      'client': result['client'],
    };
    await _persist('lan.remote', _paired);
    notifyListeners();
  }

  /// Pairs with the TV showing [digits]. [address] is what the TV shows
  /// under the code; when it is empty every TV found nearby is tried.
  Future<TVDevice> pairByCode(
    String digits, {
    String address = '',
    String phoneName = 'Phone',
    Future<List<TVDevice>> Function() findTVs = discoverTVs,
  }) async {
    final List<TVDevice> candidates;
    if (address.trim().isNotEmpty) {
      final parsed = parseTVAddress(address);
      if (parsed == null) {
        throw StateError(
          tr('Type the address shown on the TV, like 192.168.1.20.'),
        );
      }
      final tv = await helloTV(
        parsed.$1,
        port: parsed.$2,
        transport: transport,
      );
      if (tv == null) {
        throw StateError(
          tr(
            'No Otakase TV answered at {address}. Check that both are on the same Wi-Fi and the TV shows its pairing code.',
            {'address': address.trim()},
          ),
        );
      }
      candidates = [tv];
    } else {
      candidates = await findTVs();
      if (candidates.isEmpty) {
        throw StateError(
          tr('No TV found. Type the address shown under the code on the TV.'),
        );
      }
    }
    Object? last;
    for (final tv in candidates) {
      try {
        await pair(tv, digits, phoneName: phoneName);
        return tv;
      } catch (e) {
        last = e;
      }
    }
    throw last ?? StateError(tr('The code does not match.'));
  }

  /// Keeps a paired TV's name as the TV now tells it.
  void renamed(String id, String name) {
    final old = _paired[id];
    final next = remoteName(name);
    if (old is! Map || next.isEmpty || old['name'] == next) return;
    _paired[id] = {...old, 'name': next};
    unawaited(_persist('lan.remote', _paired));
    notifyListeners();
  }

  void found(TVDevice tv) {
    final old = _paired[tv.id];
    if (old is Map) {
      _paired[tv.id] = {...old, ...tv.toJson()};
      unawaited(_persist('lan.remote', _paired));
      notifyListeners();
    }
  }

  Future<Json> send(TVDevice tv, {String? action, Json args = const {}}) async {
    final saved = _paired[tv.id] as Map?;
    if (saved == null) throw StateError(tr('Pair this TV first.'));
    return transport.post(tv, action == null ? '/status' : '/command', {
      'client': saved['client'],
      'action': ?action,
      if (action != null) 'args': args,
    }, token: saved['token'] as String);
  }

  bool isPaired(String id) => _paired.containsKey(id);

  /// Who this phone is to the TV [id] when two pick a title there: the same
  /// after the app was closed, once they are paired.
  String phoneId(String id) {
    final client = (_paired[id] as Map?)?['client'];
    return client is String
        ? sha256.convert(utf8.encode(client)).toString().substring(0, 24)
        : randomSecret();
  }

  Future<void> forget(String id) async {
    _paired.remove(id);
    await _persist('lan.remote', _paired);
    notifyListeners();
  }

  Future<void> forgetPhones() async {
    _phones = {'id': id, 'clients': {}};
    _connected.clear();
    for (final socket in _live.keys.toList()) {
      unawaited(socket.close(4401, 'Pair this phone with the TV again.'));
    }
    await _persist('lan.tv', _phones);
    notifyListeners();
  }

  Future<void> close() async {
    if (closed) return;
    closed = true;
    code = null;
    _ask = null;
    _rating?.finish(null);
    endThread();
    _discovery?.close();
    for (final socket in _live.keys.toList()) {
      unawaited(socket.close());
    }
    _live.clear();
    await _server?.close(force: true);
    try {
      await const MethodChannel('otakase/device')
          .invokeMethod<void>('localDiscovery', false);
    } catch (caught) {
      logCaught('tv_remote', caught);
      /* No native lock is required in tests. */
    }
    if (_writes != null) await _writes;
    await _events.close();
    super.dispose();
  }
}

/// A score the TV asked the phone for.
class _RemoteRating {
  _RemoteRating(this.id, this.name, this.initial, this.wait);
  final String id, name;
  final int initial;
  final Duration wait;
  final done = Completer<int?>();
  Timer? timer;

  void finish(int? score) {
    timer?.cancel();
    if (!done.isCompleted) done.complete(score);
  }
}

/// Something a phone queued: a start, played once what plays ends.
class _Queued {
  _Queued(this.id, this.label, this.args);
  final String id, label;
  final Json args;
}

enum LinkState { connecting, live, polling, away, lost }

/// The phone's side of the live connection to one paired TV. It keeps
/// [status] current, reconnects on its own, finds the TV again by its id
/// when its address changed, and falls back to asking every two seconds
/// for TVs on an older Otakase.
class RemoteLink extends ChangeNotifier {
  RemoteLink(
    this.remote,
    this.tv, {
    this.findTVs = discoverTVs,
    this.pollEvery = const Duration(seconds: 2),
    this.relay,
    this.phoneName = 'Phone',
    this.homeEvery = const Duration(seconds: 30),
  });
  final TVRemote remote;
  final Future<List<TVDevice>> Function() findTVs;
  final Duration pollEvery, homeEvery;

  /// The way through the Otakase account when the local network can't
  /// reach the TV; null keeps the remote local only.
  final AwayRoute? relay;
  final String phoneName;
  TVDevice tv;
  Json status = {};
  LinkState state = LinkState.connecting;
  String? error;
  RemoteChannel? _socket;
  Timer? _retry, _poll, _home;
  int _fails = 0, _seq = 0;
  bool _closed = false, _finding = false;
  final _acks = <int, Completer<void>>{};

  /// How long the TV has to take a control.
  static const _answerIn = Duration(seconds: 5);

  /// What this phone sent to start there, until it plays: its name, and what
  /// it is when the phone knows more than that.
  ({String name, ToPlay? what})? starting;
  Timer? _starts;

  /// How long a TV may look for a copy before the phone stops saying that it
  /// starts. One that found none says so on its own screen.
  static const _startsWithin = Duration(seconds: 60);

  /// Says that [name] starts there, [what] when it is known.
  void expect(String name, [ToPlay? what]) {
    if (_closed) return;
    _starts?.cancel();
    _starts = Timer(_startsWithin, () {
      starting = null;
      if (!_closed) notifyListeners();
    });
    starting = (name: name, what: what);
    _started();
    notifyListeners();
  }

  /// Whether something plays there.
  bool get plays => status['has_player'] == true;

  /// The anime that plays there, or the film or series. Both null for a file,
  /// in a watch room, and on a TV too old to say.
  Anime? get anime => switch (status) {
    {'room': true} => null,
    {'has_player': true, 'anilist_id': final int id} when id > 0 => Anime(
      id: id,
      title: '${status['title'] ?? ''}',
      cover: '${status['cover'] ?? ''}',
      banner: '${status['banner'] ?? ''}',
      episodes: number(status['episodes']),
      isAdult: status['adult'] == true,
    ),
    _ => null,
  };
  MediaTitle? get title => switch (status) {
    {'has_player': true, 'start': {'title': final Map title}} =>
      MediaTitle.fromJson(title.cast<String, dynamic>()),
    _ => null,
  };

  /// What was sent there has started once it plays, or once anything does
  /// when the phone or the TV cannot tell what it is.
  void _started() {
    final wanted = starting?.what?.key, there = anime?.key ?? title?.key;
    if (starting == null || !plays) return;
    if (wanted != null && there != null) {
      final what = starting!.what!;
      if (wanted != there ||
          what.number > 0 && what.number != number(status['episode'])) {
        return;
      }
    }
    _starts?.cancel();
    starting = null;
  }

  /// Takes in what the TV says about itself.
  void told(Json next) {
    status = next;
    _started();
  }

  bool get live =>
      state == LinkState.live ||
      state == LinkState.polling ||
      state == LinkState.away;

  /// Reached through the Otakase account instead of the local network.
  bool get away => state == LinkState.away;

  /// How the phone reaches the TV while [away], such as "your Otakase
  /// account".
  String get via => _socket?.via ?? '';

  void start() => unawaited(_connect());

  void _set(LinkState next, [String? message]) {
    if (_closed) return;
    state = next;
    error = message;
    notifyListeners();
  }

  Future<void> _connect() async {
    if (_closed) return;
    _retry?.cancel();
    if (state != LinkState.lost) _set(LinkState.connecting);
    final RemoteChannel socket;
    try {
      socket = SocketChannel(await remote.openLive(tv));
    } on WebSocketException {
      // Not upgraded: an older TV, or this phone is no longer paired.
      try {
        told(await remote.send(tv));
        if (_closed) return;
        _fails = 0;
        _set(LinkState.polling);
        _poll?.cancel();
        _poll = Timer.periodic(pollEvery, (_) => unawaited(_refresh()));
      } catch (e) {
        _lost(e);
      }
      return;
    } catch (e) {
      final (away, why) = await _viaRelay();
      if (away == null) {
        _lost(why == null ? e : StateError(_awayProblem(e, why)));
      } else {
        _attach(away, LinkState.away);
      }
      return;
    }
    _attach(socket, LinkState.live);
  }

  /// A way to the TV away from home, or why there is none.
  Future<(RemoteChannel?, String?)> _viaRelay() async {
    final away = relay;
    if (away == null || _closed) return (null, null);
    try {
      return (await away.open(tv, phoneName), null);
    } on StateError catch (e) {
      return (null, e.message);
    } catch (caught) {
      logCaught('tv_remote', caught);
      try {
        return (null, await away.why(tv));
      } catch (caught) {
        logCaught('tv_remote', caught);
        return (null, null);
      }
    }
  }

  /// What the phone shows when neither the local network nor a way away
  /// from home reached the TV.
  String _awayProblem(Object local, String away) {
    // Not paired here: the local network was never an option.
    if (local is StateError && !remote.isPaired(tv.id)) return away;
    // No way away from home is set up: the local hints (firewall, same
    // Wi-Fi) still matter most.
    if (relay?.available != true && local is StateError) {
      return '${local.message} $away';
    }
    return tr('Could not reach {name} on this Wi-Fi. {away}', {
      'name': tv.name,
      'away': away,
    });
  }

  void _attach(RemoteChannel socket, LinkState as) {
    if (_closed) {
      unawaited(socket.close());
      return;
    }
    final old = _socket;
    _socket = socket;
    if (old != null) unawaited(_retire(old));
    _fails = 0;
    _set(as);
    socket.listen(
      _message,
      onDone: () {
        if (_socket != socket) return;
        _socket = null;
        _home?.cancel();
        _lost(
          socket.closeCode == 4401
              ? StateError(trKnown(socket.closeReason ?? 'Pair this TV again.'))
              : null,
        );
      },
      onError: (Object _) {},
      cancelOnError: true,
    );
    _home?.cancel();
    if (as == LinkState.live) {
      // TVs list paired phones by this name.
      socket.add(jsonEncode({'type': 'name', 'name': phoneName}));
    }
    if (as == LinkState.away) {
      // Not paired on the local network yet: the TV trusts this phone
      // because the account only connects its own devices.
      if (!remote.isPaired(tv.id)) {
        socket.add(jsonEncode({'type': 'grant', 'name': phoneName}));
      }
      _home = Timer.periodic(homeEvery, (_) => unawaited(_tryHome()));
    }
  }

  /// Closes a connection that was replaced, once the controls sent over it
  /// are answered.
  Future<void> _retire(RemoteChannel old) async {
    await Future.wait([
      for (final done in _acks.values)
        done.future.then((_) {}, onError: (Object _) {}),
    ]).timeout(_answerIn, onTimeout: () => const []);
    await old.close();
  }

  /// While away, moves back to the local network once it reaches the TV.
  Future<void> _tryHome() async {
    if (_closed || !away || !remote.isPaired(tv.id) || tv.host.isEmpty) {
      return;
    }
    try {
      final socket = await remote.openLive(tv);
      if (!away) {
        await socket.close();
        return;
      }
      _attach(SocketChannel(socket), LinkState.live);
    } catch (caught) {
      logCaught('tv_remote', caught);
      /* Still away. */
    }
  }

  Future<void> _refresh() async {
    if (_closed || state != LinkState.polling) return;
    try {
      told(await remote.send(tv));
      _set(LinkState.polling);
    } catch (e) {
      _poll?.cancel();
      _lost(e);
    }
  }

  void _message(dynamic data) {
    if (data is! String) return;
    try {
      final j = (jsonDecode(data) as Map).cast<String, dynamic>();
      if (j['type'] == 'status') {
        told(j);
        final name = j['name'];
        if (name is String && name.isNotEmpty && name != tv.name) {
          tv = TVDevice(
            id: tv.id,
            name: remoteName(name),
            host: tv.host,
            port: tv.port,
            version: tv.version,
          );
          remote.renamed(tv.id, name);
        }
        notifyListeners();
      } else if (j['type'] == 'grant') {
        unawaited(
          remote.adopt(j).then((paired) {
            if (paired != null && paired.id == tv.id && !_closed) tv = paired;
          }),
        );
      } else if (j['type'] == 'gone') {
        unawaited(_socket?.close());
      } else if (j['type'] == 'ack') {
        final done = _acks.remove(number(j['seq']));
        final problem = j['error'];
        if (problem is String) {
          done?.completeError(TVRefusal(problem));
        } else {
          done?.complete();
        }
      }
    } catch (caught) {
      logCaught('tv_remote', caught);
      /* Ignore what is not from Otakase. */
    }
  }

  void _lost(Object? e) {
    for (final done in _acks.values) {
      done.completeError(StateError(tr('Lost the TV. Reconnecting…')));
    }
    _acks.clear();
    if (_closed) return;
    _fails++;
    final message = e is StateError ? e.message : null;
    _set(LinkState.lost, message);
    // The TV may have a new address after a router restart.
    if (_fails >= 2) unawaited(_findAgain());
    _retry?.cancel();
    _retry = Timer(
      Duration(seconds: 1 << (_fails - 1).clamp(0, 3)),
      () => unawaited(_connect()),
    );
  }

  Future<void> _findAgain() async {
    if (_finding || _closed) return;
    _finding = true;
    try {
      for (final found in await findTVs()) {
        remote.found(found);
        if (found.id == tv.id &&
            (found.host != tv.host || found.port != tv.port)) {
          tv = found;
          _retry?.cancel();
          unawaited(_connect());
        }
      }
    } catch (caught) {
      logCaught('tv_remote', caught);
      /* Try again on the next miss. */
    } finally {
      _finding = false;
    }
  }

  /// Waits until the connection is up, or fails after [timeout].
  Future<void> ready({Duration timeout = const Duration(seconds: 8)}) async {
    if (live) return;
    final done = Completer<void>();
    void check() {
      if (live && !done.isCompleted) done.complete();
    }

    addListener(check);
    try {
      await done.future.timeout(
        timeout,
        onTimeout: () => throw StateError(
          error ?? tr('Could not reach {name}.', {'name': tv.name}),
        ),
      );
    } finally {
      if (!_closed) removeListener(check);
    }
  }

  /// Sends one control and completes when the TV took it.
  Future<void> send(String action, {Json args = const {}}) async {
    try {
      await _send(action, args);
    } on TVRefusal catch (e) {
      // A TV from before films could be started from a phone reads the
      // film as an anime episode without a number.
      if (action == 'start' &&
          args['title'] is Map &&
          e.answer == oldTVStartError) {
        throw StateError(
          tr('Update Otakase on {name} to play films there.', {
            'name': tv.name,
          }),
        );
      }
      rethrow;
    }
  }

  Future<void> _send(String action, Json args) async {
    final socket = _socket;
    if (socket == null) {
      if (state == LinkState.polling) {
        await remote.send(tv, action: action, args: args);
        unawaited(_refresh());
        return;
      }
      throw StateError(tr('Reconnecting to {name}…', {'name': tv.name}));
    }
    final seq = ++_seq, done = Completer<void>();
    _acks[seq] = done;
    socket.add(jsonEncode({'seq': seq, 'action': action, 'args': args}));
    return done.future.timeout(
      _answerIn,
      onTimeout: () {
        _acks.remove(seq);
        throw StateError(
          tr('{name} did not answer. Try again.', {'name': tv.name}),
        );
      },
    );
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _retry?.cancel();
    _poll?.cancel();
    _home?.cancel();
    _starts?.cancel();
    for (final done in _acks.values) {
      done.completeError(StateError(tr('Closed.')));
    }
    _acks.clear();
    await _socket?.close();
    _socket = null;
    super.dispose();
  }
}
