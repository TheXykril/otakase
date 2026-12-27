import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import '../words/words.dart';

bool privateAddress(InternetAddress a) {
  if (a.type != InternetAddressType.IPv4) return false;
  final b = a.rawAddress;
  return b[0] == 10 ||
      b[0] == 192 && b[1] == 168 ||
      b[0] == 172 && b[1] >= 16 && b[1] <= 31;
}

/// Virtual or mobile-data interfaces that phones on the same Wi-Fi cannot
/// reach: container and VM bridges, VPN tunnels and cellular links.
final _unreachableInterface = RegExp(
  r'^(docker|br-|virbr|veth|podman|cni|flannel|vmnet|vboxnet|lxc|lxd|incus|'
  r'tun|tap|wg|tailscale|zt|utun|ppp|rmnet|ccmni|clat|v4-rmnet|dummy|kube)',
  caseSensitive: false,
);

int lanInterfaceRank(String name) {
  final n = name.toLowerCase();
  if (_unreachableInterface.hasMatch(n)) return 9;
  if (n.startsWith('wl') || n.contains('wi-fi') || n.contains('wifi')) {
    return 0;
  }
  if (n.startsWith('en') || n.startsWith('eth') || n.contains('ethernet')) {
    return 1;
  }
  return 2;
}

/// Local IPv4 addresses that other devices on the home network can reach,
/// best first: Wi-Fi, then wired, then other links. Container bridges,
/// VPNs and mobile data come last, and only when [all] is set.
Future<List<String>> lanAddresses({bool all = false}) async {
  final found = <(int, String)>[];
  for (final interface in await NetworkInterface.list(
    type: InternetAddressType.IPv4,
  )) {
    final rank = lanInterfaceRank(interface.name);
    if (rank == 9 && !all) continue;
    for (final a in interface.addresses) {
      if (privateAddress(a)) found.add((rank, a.address));
    }
  }
  found.sort((a, b) => a.$1.compareTo(b.$1));
  return [for (final f in found) f.$2];
}

Future<String?> lanAddress() async {
  final ranked = await lanAddresses();
  if (ranked.isNotEmpty) return ranked.first;
  final any = await lanAddresses(all: true);
  return any.isEmpty ? null : any.first;
}

String randomSecret() =>
    base64UrlEncode(List.generate(32, (_) => Random.secure().nextInt(256)))
        .replaceAll('=', '');
String htmlText(String value) => const HtmlEscape().convert(value);

class LanPage {
  LanPage({this.findAddress = lanAddress, this.allowLoopback = false});
  final Future<String?> Function() findAddress;
  final bool allowLoopback;
  HttpServer? _server;
  Timer? _expiry;
  Uri? url;
  final _input = StreamController<String>.broadcast();
  Stream<String> get input => _input.stream;

  /// Opens a page on the home network. With a [picture] that is what it shows,
  /// drawn when a phone asks for it.
  Future<Uri> open({
    required String title,
    required String message,
    bool textInput = false,
    String initial = '',
    int maxLength = 500,
    Duration lifetime = const Duration(minutes: 10),
    Future<List<int>> Function()? picture,
  }) async {
    await closeServer();
    final address = await findAddress();
    if (address == null) {
      throw StateError(
        tr('Connect the TV and phone to the same Wi-Fi, then try again.'),
      );
    }
    final host = InternetAddress.tryParse(address);
    if (host == null ||
        !(privateAddress(host) || allowLoopback && host.isLoopback)) {
      throw StateError(tr('A local network address is required.'));
    }
    final server = await HttpServer.bind(InternetAddress.anyIPv4, 0);
    _server = server;
    final secret = randomSecret();
    final path = '/input/$secret';
    url = Uri(scheme: 'http', host: address, port: server.port, path: path);
    _expiry = Timer(lifetime, closeServer);
    server.listen((r) async {
      final peer = r.connectionInfo?.remoteAddress;
      final origin = r.headers.value('origin');
      if (peer == null ||
          !(privateAddress(peer) || allowLoopback && peer.isLoopback) ||
          r.uri.path != path &&
              (picture == null || r.uri.path != '$path.png') ||
          origin != null && origin != url?.origin) {
        r.response.statusCode = 403;
        await r.response.close();
        return;
      }
      r.response.headers.set('Cache-Control', 'no-store');
      r.response.headers.set('X-Content-Type-Options', 'nosniff');
      r.response.headers.set(
        'Content-Security-Policy',
        "default-src 'none'; img-src 'self'; style-src 'unsafe-inline'; form-action 'self'; frame-ancestors 'none'; base-uri 'none'",
      );
      if (picture != null && r.uri.path == '$path.png') {
        try {
          final png = await picture();
          r.response.headers.contentType = ContentType('image', 'png');
          r.response.add(png);
        } catch (_) {
          r.response.statusCode = 404;
        }
        await r.response.close();
        return;
      }
      String body;
      if (r.method == 'POST' && textInput) {
        if ((r.contentLength > maxLength * 16 + 1024) ||
            !(r.headers.contentType?.mimeType ==
                'application/x-www-form-urlencoded')) {
          r.response.statusCode = 413;
          await r.response.close();
          return;
        }
        try {
          var length = 0;
          final chunks = <int>[];
          await for (final chunk in r) {
            length += chunk.length;
            if (length > maxLength * 16 + 1024) {
              throw FormatException(tr('Input too long'));
            }
            chunks.addAll(chunk);
          }
          final value =
              Uri.splitQueryString(utf8.decode(chunks))['text']?.trim() ?? '';
          if (value.runes.length > maxLength) {
            throw FormatException(tr('Input too long'));
          }
          if (!_input.isClosed) _input.add(value);
          body =
              '<p>${htmlText(tr('Sent to your TV. You can return to Otakase.'))}</p>';
        } catch (_) {
          r.response.statusCode = 400;
          body = '<p>${htmlText(tr('Check your text and try again.'))}</p>';
        }
      } else if (r.method == 'GET' && picture != null) {
        body = '<img alt="" src="$path.png"><p>${htmlText(message)}</p>';
      } else if (r.method == 'GET') {
        body =
            '<p>${htmlText(message)}</p>${textInput ? '<form method="post"><textarea name="text" rows="9" maxlength="$maxLength" autofocus>${htmlText(initial)}</textarea><button>${htmlText(tr('Send to TV'))}</button></form>' : '<a href="https://otakase.com/discord/">${htmlText(tr('Open the Otakase Discord'))}</a>'}';
      } else {
        r.response.statusCode = 405;
        await r.response.close();
        return;
      }
      r.response.headers.contentType = ContentType.html;
      r.response.write(
        '<!doctype html><html lang="${appLanguage.value.code}"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>Otakase · ${htmlText(title)}</title><style>body{background:#151411;color:#e9e2d4;font:18px system-ui;margin:0;padding:7vh 7vw;max-width:620px}h1{font-family:serif}p{line-height:1.6;white-space:pre-wrap}img{width:100%;border-radius:12px}a{color:#e78b71}textarea{box-sizing:border-box;width:100%;padding:14px;background:#211e19;color:inherit;font:inherit;border:1px solid #5f5144;border-radius:8px}button{margin-top:18px;background:#d2492f;color:white;border:0;padding:14px 24px;border-radius:8px;font:inherit}</style><small>OTAKASE</small><h1>${htmlText(title)}</h1>$body</html>',
      );
      await r.response.close();
    });
    return url!;
  }

  Future<void> closeServer() async {
    _expiry?.cancel();
    _expiry = null;
    final s = _server;
    _server = null;
    url = null;
    await s?.close(force: true);
  }

  Future<void> close() async {
    await closeServer();
    await _input.close();
  }
}
