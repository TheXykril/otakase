import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

import '../core.dart';
import 'app_links.dart';
import 'app_log.dart';
import 'big_json.dart';
import '../desktop/desktop_core.dart';
import '../desktop/open_link.dart';
import 'login_page.dart';
import 'models.dart';
import 'oauth_config.dart';
import '../host.dart';
import '../words/words.dart';

abstract class TokenStore {
  Future<String?> read(String key);
  Future<void> write(String key, String? value);
}

class SecureTokenStore implements TokenStore {
  final storage = const FlutterSecureStorage();
  @override
  Future<String?> read(String key) => storage.read(key: key);
  @override
  Future<void> write(String key, String? value) => value == null
      ? storage.delete(key: key)
      : storage.write(key: key, value: value);
}

/// The token store for this platform. Linux keeps tokens in the desktop
/// keyring itself (linux/runner/token_store.cc); other systems use the
/// secure storage plugin.
TokenStore platformTokenStore() =>
    !kIsWeb && Host.linux ? LinuxTokenStore() : SecureTokenStore();

/// Tokens in the Linux desktop keyring, one keyring item per key, or in
/// private files when the desktop has no keyring service.
class LinuxTokenStore implements TokenStore {
  LinuxTokenStore({MethodChannel? channel})
    : channel = channel ?? const MethodChannel('otakase/tokens');
  final MethodChannel channel;
  Future<void>? _migrated;

  /// Moves sign-ins out of the single item the old keyring plugin kept, once.
  Future<void> _migrate() => _migrated ??= () async {
    try {
      final raw = await channel.invokeMethod<String>('legacy');
      if (raw == null) return;
      if (raw.isNotEmpty) {
        final old = jsonDecode(raw);
        if (old is Map) {
          for (final MapEntry(:key, :value) in old.entries) {
            if (key is! String || value is! String || value.isEmpty) continue;
            final current = await channel.invokeMethod<String>('read', {
              'key': key,
            });
            if (current == null) {
              await channel.invokeMethod<void>('write', {
                'key': key,
                'value': value,
              });
            }
          }
        }
      }
      await channel.invokeMethod<void>('clearLegacy');
    } on MissingPluginException {
      /* Tests have no Linux host. */
    } catch (caught) {
      logCaught('auth', caught);
      // A damaged or locked old item stays where it is; new sign-ins still
      // save normally.
    }
  }();

  @override
  Future<String?> read(String key) async {
    await _migrate();
    return channel.invokeMethod<String>('read', {'key': key});
  }

  @override
  Future<void> write(String key, String? value) async {
    await _migrate();
    await channel.invokeMethod<void>(value == null ? 'delete' : 'write', {
      'key': key,
      'value': ?value,
    });
  }
}

class LoginFailure implements Exception {
  const LoginFailure(this.message, {this.statusCode});
  final String message;
  final int? statusCode;
  @override
  String toString() => message;
}

class Account {
  const Account({
    required this.service,
    required this.token,
    required this.expires,
    required this.username,
    this.userId = 0,
    this.refresh = '',
    this.avatar = '',
    this.displayAdultContent = false,
  });
  final String service, token, refresh, username, avatar;
  final int userId;
  final bool displayAdultContent;
  final DateTime expires;
  bool get expired => !expires.isAfter(DateTime.now());
  Json toJson() => {
    'service': service,
    'token': token,
    'refresh': refresh,
    'expires': expires.millisecondsSinceEpoch,
    'username': username,
    'userId': userId,
    'avatar': avatar,
    'displayAdultContent': displayAdultContent,
  };
  factory Account.fromJson(Json j) => Account(
    service: j['service'] as String,
    token: j['token'] as String,
    refresh: j['refresh'] as String? ?? '',
    expires: DateTime.fromMillisecondsSinceEpoch(number(j['expires'])),
    username: j['username'] as String,
    userId: number(j['userId']),
    avatar: j['avatar'] as String? ?? '',
    displayAdultContent: j['displayAdultContent'] == true,
  );
}

/// Opens [uri] in the device's browser.
Future<void> openWebPage(Uri uri) async {
  if (isDesktop) {
    if (!await openInBrowser(uri)) {
      throw LoginFailure(tr("Couldn't open your browser."));
    }
    return;
  }
  try {
    await AuthService.platform.invokeMethod<void>('launchUri', uri.toString());
  } on PlatformException {
    throw LoginFailure(tr("Couldn't open your browser."));
  }
}

class AuthService extends ChangeNotifier {
  Future<void> Function(Uri)? remoteLink;

  /// Opens a page of the app a pressed notification names.
  void Function(String page)? openPage;
  AuthService({http.Client? client, TokenStore? storage, this.findLanAddress})
    : client = client ?? http.Client(),
      storage = storage ?? platformTokenStore();
  static const platform = MethodChannel('otakase/device');
  final Future<String?> Function()? findLanAddress;
  final http.Client client;
  final TokenStore storage;
  final Map<String, Account> accounts = {};
  final Map<String, Future<String>> _refreshing = {};
  final Map<String, Future<void>> _accountWrites = {};
  Json? _pending;
  HttpServer? _server;
  Timer? _expiry;
  bool _accepting = false;
  String? lastError;
  bool closed = false;
  @override
  void notifyListeners() {
    if (!closed) super.notifyListeners();
  }

  final _completed = StreamController<String>.broadcast();
  Stream<String> get completed => _completed.stream;
  bool signedIn(String service) => accounts.containsKey(service);
  bool get hasAccounts => accounts.isNotEmpty;
  Account? account(String service) => accounts[service];

  /// Gets otakase://account links (Otakase account sign-in) on Android.
  static Future<void> Function(Uri)? accountLink;

  /// Hears those links while no profile is open, and so no AuthService.
  static void hearAccountLinks(bool on) => platform.setMethodCallHandler(
    !on
        ? null
        : (call) async {
            final link = Uri.tryParse('${call.arguments}');
            if (call.method == 'login' && link?.host == 'account') {
              await accountLink?.call(link!);
            }
          },
  );

  /// Reads the saved logins again, after the account vault brought new ones.
  Future<void> reloadAccounts() async {
    for (final service in ['AniList', 'MAL']) {
      final raw = await storage.read('account.$service');
      if (closed) return;
      if (raw == null) continue;
      try {
        accounts[service] = Account.fromJson(
          (jsonDecode(raw) as Map).cast<String, dynamic>(),
        );
      } catch (caught) {
        logCaught('auth', caught);
        /* Keep the login this device had. */
      }
    }
    await refreshAniListOptions();
    notifyListeners();
  }

  Future<void> initialize({bool platformCallbacks = true}) async {
    for (final service in ['AniList', 'MAL']) {
      final raw = await storage.read('account.$service');
      if (closed) return;
      if (raw != null) {
        try {
          accounts[service] = Account.fromJson(
            (jsonDecode(raw) as Map).cast<String, dynamic>(),
          );
        } catch (caught) {
          logCaught('auth', caught);
          await _storeAccount(service, null);
        }
      }
    }
    final pending = await storage.read('login.pending');
    if (pending != null) {
      try {
        final p = (jsonDecode(pending) as Map).cast<String, dynamic>();
        if (number(p['expires']) > DateTime.now().millisecondsSinceEpoch) {
          _pending = p;
        }
      } catch (caught) {
        logCaught('auth', caught);
        /* Ignore expired or damaged login requests. */
      }
    }
    await refreshAniListOptions();
    if (closed) return;
    if (platformCallbacks) {
      platform.setMethodCallHandler((call) async {
        if (closed) return;
        if (call.method == 'link') {
          await AppLinks.instance.fetch(platform);
          return;
        }
        if (call.method == 'remote' && call.arguments is String) {
          await remoteLink?.call(Uri.parse(call.arguments as String));
          return;
        }
        if (call.method == 'open' && call.arguments is String) {
          // Android keeps the page until the shell is there to open it.
          final open = openPage;
          if (open == null) throw MissingPluginException();
          open(call.arguments as String);
          return;
        }
        if (call.method == 'login' &&
            call.arguments is String &&
            Uri.tryParse(call.arguments as String)?.host == 'account') {
          await accountLink?.call(Uri.parse(call.arguments as String));
          return;
        }
        if (call.method == 'login' && call.arguments is String) {
          try {
            await accept(Uri.parse(call.arguments as String));
          } catch (e) {
            logCaught('auth', e);
            lastError = errorMessage(e);
            notifyListeners();
          }
        }
      });
      try {
        final initial = await platform.invokeMethod<String>('initialLogin');
        if (initial != null && Uri.tryParse(initial)?.host == 'account') {
          await accountLink?.call(Uri.parse(initial));
        } else if (initial != null) {
          await accept(Uri.parse(initial));
        }
      } on MissingPluginException {
        /* Tests have no Android host. */
      } catch (e) {
        logCaught('auth', e);
        lastError = errorMessage(e);
      }
    }
    notifyListeners();
  }

  /// The one port the desktop app takes sign-ins on. The sign-in page only
  /// ever hands a desktop login to this port on 127.0.0.1, so a crafted
  /// sign-in link cannot send it anywhere else. Keep it in step with
  /// site/app-login/callback.js.
  static const desktopLoginPort = 47613;

  /// Short code a TV shows next to its QR code. The phone's sign-in page
  /// shows the same code, so the viewer can see the page belongs to their
  /// own TV before the login goes anywhere. Same rule as callback.js.
  static String checkCode(String nonce) => nonce
      .replaceAll(RegExp('[^A-Za-z0-9]'), '')
      .toUpperCase()
      .padRight(4, '0')
      .substring(0, 4);

  /// The check code of the TV sign-in in progress, if any.
  String? get loginCode => _pending?['code'] as String?;

  String _random() =>
      base64UrlEncode(List.generate(48, (_) => Random.secure().nextInt(256)))
          .replaceAll('=', '');

  /// Starts a login. A TV listens on the home network for the phone that
  /// signs in; the desktop app ([desktop]) listens on this computer only and
  /// the browser hands the login straight back.
  Future<Uri> begin(
    String service, {
    bool tv = false,
    bool desktop = false,
  }) async {
    await cancelLogin();
    if (!['AniList', 'MAL'].contains(service)) {
      throw LoginFailure(tr('Unknown account.'));
    }
    String? host;
    if (desktop) {
      try {
        _server = await HttpServer.bind(
          InternetAddress.loopbackIPv4,
          desktopLoginPort,
        );
      } on SocketException {
        throw LoginFailure(
          tr('Another sign-in is still open. Close it and try again.'),
        );
      }
      _server!.listen(_receive, onError: (_) {});
    } else if (tv) {
      host = await (findLanAddress?.call() ?? _findLanAddress());
      if (host == null || !privateIPv4(host)) {
        throw LoginFailure(
          tr('Connect your TV to the same home network as your phone.'),
        );
      }
      _server = await HttpServer.bind(InternetAddress.anyIPv4, 0);
      _server!.listen(_receive, onError: (_) {});
    }
    final nonce = _random();
    final stateData = {
      'nonce': nonce,
      'service': service,
      'host': ?host,
      if (host != null) 'port': _server!.port,
      if (desktop) 'desktop': true,
      if (tv && host != null) 'check': true,
    };
    final state = base64UrlEncode(utf8.encode(jsonEncode(stateData)))
        .replaceAll('=', '');
    final verifier = service == 'MAL' ? _random() : '';
    _pending = {
      'state': state,
      'service': service,
      'verifier': verifier,
      if (tv && host != null) 'code': checkCode(nonce),
      'expires': DateTime.now()
          .add(const Duration(minutes: 10))
          .millisecondsSinceEpoch,
    };
    await storage.write('login.pending', jsonEncode(_pending));
    _expiry = Timer(
      const Duration(minutes: 10),
      () => unawaited(cancelLogin()),
    );
    return Uri.https(
      service == 'MAL' ? 'myanimelist.net' : 'anilist.co',
      service == 'MAL' ? '/v1/oauth2/authorize' : '/api/v2/oauth/authorize',
      {
        'client_id': service == 'MAL' ? malId : anilistId,
        'response_type': service == 'MAL' ? 'code' : 'token',
        // AniList's token login only takes the redirect registered for the
        // client and turns the request down when one is sent.
        if (service == 'MAL') 'redirect_uri': loginRedirect,
        'state': state,
        if (service == 'MAL') 'code_challenge': verifier,
        if (service == 'MAL') 'code_challenge_method': 'plain',
      },
    );
  }

  Future<String?> _findLanAddress() async {
    final interfaces = await NetworkInterface.list(
      type: InternetAddressType.IPv4,
    );
    final addresses = interfaces
        .where((i) => !i.name.startsWith('tun'))
        .expand((i) => i.addresses)
        .where((a) => privateIPv4(a.address));
    return addresses.firstOrNull?.address;
  }

  static bool privateIPv4(String value) {
    final parts = value.split('.').map(int.tryParse).toList();
    if (parts.length != 4 || parts.any((p) => p == null || p < 0 || p > 255)) {
      return false;
    }
    return parts[0] == 10 ||
        (parts[0] == 192 && parts[1] == 168) ||
        (parts[0] == 172 && parts[1]! >= 16 && parts[1]! <= 31);
  }

  Future<void> _receive(HttpRequest request) async {
    request.response.headers.set('Cache-Control', 'no-store');
    request.response.headers.set('Referrer-Policy', 'no-referrer');
    request.response.headers.contentType = ContentType.html;
    var success = false;
    final service = _pending?['service'] as String?;
    final device = _server?.address.isLoopback == true
        ? 'Otakase'
        : tr('your TV');
    try {
      if (request.method != 'GET' || request.uri.path != '/login') {
        request.response.statusCode = HttpStatus.notFound;
      } else {
        await accept(
          Uri(
            scheme: 'otakase',
            host: 'login',
            queryParameters: request.uri.queryParameters,
          ),
          closeServer: false,
        );
        success = true;
        request.response.write(
          loginResultPage(
            ok: true,
            title: tr("You're signed in"),
            message: device == 'Otakase'
                ? tr('You can close this tab and go back to Otakase.')
                : tr('You can close this tab. Your TV is signed in.'),
          ),
        );
      }
    } catch (caught) {
      logCaught('auth', caught);
      request.response.statusCode = HttpStatus.badRequest;
      request.response.write(
        loginResultPage(
          ok: false,
          title: tr("Sign-in didn't finish"),
          message: tr(
            'It expired or was turned down. Start again in {device}.',
            {'device': device},
          ),
        ),
      );
    } finally {
      await request.response.close();
      if (success) {
        await _closeServer();
        if (service != null) _completed.add(service);
      }
    }
  }

  Future<void> launch(Uri uri) => openWebPage(uri);

  Future<void> accept(Uri uri, {bool closeServer = true}) async {
    final p = _pending;
    final q = uri.queryParameters;
    if (uri.scheme != 'otakase' ||
        uri.host != 'login' ||
        p == null ||
        q['state'] != p['state'] ||
        _accepting ||
        number(p['expires']) <= DateTime.now().millisecondsSinceEpoch) {
      throw LoginFailure(tr('Login expired. Start again from Accounts.'));
    }
    if (q.containsKey('error')) {
      throw LoginFailure(tr('Login was declined. Start again from Accounts.'));
    }
    _accepting = true;
    try {
      final service = p['service'] as String;
      late Json tokens;
      if (service == 'MAL') {
        if ((q['code'] ?? '').isEmpty) {
          throw LoginFailure(tr('Login code is missing.'));
        }
        tokens = await _token({
          'grant_type': 'authorization_code',
          'code': q['code']!,
          'code_verifier': p['verifier'] as String,
          'redirect_uri': loginRedirect,
        });
      } else {
        if ((q['access_token'] ?? '').isEmpty) {
          throw LoginFailure(tr('Login token is missing.'));
        }
        tokens = {
          'access_token': q['access_token'],
          'expires_in': int.tryParse(q['expires_in'] ?? '') ?? 31536000,
        };
      }
      final token = tokens['access_token'] as String;
      final user = service == 'MAL'
          ? await _json(
              await client
                  .get(
                    Uri.https('api.myanimelist.net', '/v2/users/@me'),
                    headers: {'Authorization': 'Bearer $token'},
                  )
                  .timeout(const Duration(seconds: 20)),
            )
          : (await _graph(
                  token,
                  'query { Viewer { id name avatar { medium } options { displayAdultContent } } }',
                  {},
                ))['Viewer']
                as Map;
      final account = Account(
        service: service,
        token: token,
        refresh: tokens['refresh_token'] as String? ?? '',
        expires: DateTime.now().add(
          Duration(seconds: number(tokens['expires_in'])),
        ),
        displayAdultContent:
            service == 'AniList' &&
            (user['options'] as Map?)?['displayAdultContent'] == true,
        username: user['name'] as String,
        userId: number(user['id']),
        avatar: service == 'MAL'
            ? user['picture'] as String? ?? ''
            : (user['avatar'] as Map?)?['medium'] as String? ?? '',
      );
      if (_pending != p) {
        throw LoginFailure(tr('Login cancelled. Start again from Accounts.'));
      }
      await _storeAccount(service, account);
      if (_pending != p) {
        throw LoginFailure(tr('Login cancelled. Start again from Accounts.'));
      }
      accounts[service] = account;
      _pending = null;
      await storage.write('login.pending', null);
      _expiry?.cancel();
      if (closeServer) await _closeServer();
      lastError = null;
      if (closeServer) _completed.add(service);
      notifyListeners();
    } finally {
      _accepting = false;
    }
  }

  Future<Json> _json(http.Response response) async {
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw LoginFailure(
        response.statusCode == 401
            ? tr('Login expired. Sign in again from Accounts.')
            : tr('Account request failed ({status}). Retry shortly.', {
                'status': response.statusCode,
              }),
        statusCode: response.statusCode,
      );
    }
    final j = (await readJson(response.bodyBytes) as Map)
        .cast<String, dynamic>();
    if ((j['errors'] as List? ?? []).isNotEmpty) {
      throw LoginFailure(
        tr('Account request failed. Check your login and retry.'),
        statusCode: number((j['errors'] as List).first['status']),
      );
    }
    return j;
  }

  Future<Json> _token(Map<String, String> form) async => _json(
    await client
        .post(
          Uri.https('myanimelist.net', '/v1/oauth2/token'),
          body: {'client_id': malId, ...form},
        )
        .timeout(const Duration(seconds: 20)),
  );

  Future<String> token(String service, {bool forceRefresh = false}) async {
    final a = accounts[service];
    if (a == null) throw LoginFailure(tr('Sign in from Accounts first.'));
    if (!forceRefresh &&
        a.expires.isAfter(DateTime.now().add(const Duration(seconds: 30)))) {
      return a.token;
    }
    if (service != 'MAL' || a.refresh.isEmpty) {
      // Callers may ask during a build; tell listeners after it.
      await Future<void>.value();
      notifyListeners();
      throw LoginFailure(tr('Login expired. Sign in again from Accounts.'));
    }
    return _refreshing[service] ??= _refresh(a).whenComplete(() {
      _refreshing.remove(service);
    });
  }

  Future<String> _refresh(Account a) async {
    final t = await _token({
      'grant_type': 'refresh_token',
      'refresh_token': a.refresh,
    });
    if (accounts[a.service] != a) {
      throw LoginFailure(tr('Account signed out.'));
    }
    final fresh = Account(
      service: a.service,
      token: t['access_token'] as String,
      refresh: t['refresh_token'] as String? ?? a.refresh,
      expires: DateTime.now().add(Duration(seconds: number(t['expires_in']))),
      username: a.username,
      userId: a.userId,
      avatar: a.avatar,
    );
    await _storeAccount(a.service, fresh);
    if (accounts[a.service] != a) {
      throw LoginFailure(tr('Account signed out.'));
    }
    accounts[a.service] = fresh;
    notifyListeners();
    return fresh.token;
  }

  Future<Json> _graph(String token, String query, Json variables) async {
    final j = await _json(
      await client
          .post(
            Uri.https('graphql.anilist.co'),
            headers: {
              'Authorization': 'Bearer $token',
              'Content-Type': 'application/json',
            },
            body: jsonEncode({
              'query': query,
              'variables': graphVariables(variables),
            }),
          )
          .timeout(const Duration(seconds: 20)),
    );
    return (j['data'] as Map).cast<String, dynamic>();
  }

  Future<Json> graph(String query, Json variables) async =>
      _graph(await token('AniList'), query, variables);

  Future<Json> mal(
    String method,
    String path, [
    Map<String, String> fields = const {},
  ]) async {
    Future<http.Response> send(String access) {
      final uri = Uri.https(
        'api.myanimelist.net',
        '/v2$path',
        method == 'GET' ? fields : null,
      );
      final headers = {'Authorization': 'Bearer $access'};
      return (method == 'GET'
              ? client.get(uri, headers: headers)
              : method == 'PATCH'
              ? client.patch(uri, headers: headers, body: fields)
              : client.put(uri, headers: headers, body: fields))
          .timeout(const Duration(seconds: 20));
    }

    var response = await send(await token('MAL'));
    if (response.statusCode == 401) {
      response = await send(await token('MAL', forceRefresh: true));
    }
    return _json(response);
  }

  Future<void> refreshAniListOptions() async {
    final old = accounts['AniList'];
    if (old == null) return;
    try {
      final data = await graph(
        'query { Viewer { options { displayAdultContent } } }',
        {},
      );
      final viewer = data['Viewer'] as Map?;
      if (viewer == null || viewer['options'] is! Map) return;
      if (accounts['AniList'] != old) return;
      final updated = Account(
        service: old.service,
        token: old.token,
        refresh: old.refresh,
        expires: old.expires,
        username: old.username,
        userId: old.userId,
        avatar: old.avatar,
        displayAdultContent:
            (viewer['options'] as Map)['displayAdultContent'] == true,
      );
      await _storeAccount('AniList', updated);
      if (accounts['AniList'] != old) return;
      accounts['AniList'] = updated;
      notifyListeners();
    } catch (caught) {
      logCaught('auth', caught);
      // Keep this account's cached preference when its viewer lookup fails.
    }
  }

  Future<void> _storeAccount(String service, Account? account) {
    final previous = _accountWrites[service] ?? Future.value();
    final next = previous
        .catchError((Object _) {})
        .then(
          (_) => storage.write(
            'account.$service',
            account == null ? null : jsonEncode(account.toJson()),
          ),
        );
    _accountWrites[service] = next;
    return next;
  }

  Future<void> logout(String service) async {
    accounts.remove(service);
    if (_pending?['service'] == service) await cancelLogin();
    await _storeAccount(service, null);
    notifyListeners();
  }

  Future<void> _closeServer() async {
    final server = _server;
    _server = null;
    await server?.close(force: true);
  }

  Future<void> cancelLogin() async {
    _expiry?.cancel();
    final service = _pending?['service'] as String?;
    _pending = null;
    if (_accepting && service != null) {
      await _storeAccount(service, accounts[service]);
    }
    await storage.write('login.pending', null);
    await _closeServer();
  }

  @override
  void dispose() {
    closed = true;
    _pending = null;
    accounts.clear();
    _expiry?.cancel();
    unawaited(_closeServer());
    unawaited(_completed.close());
    super.dispose();
  }
}
