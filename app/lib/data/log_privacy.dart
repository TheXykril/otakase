/// Takes anything private out of text on its way to the app log: logins,
/// tokens, email and network addresses, the home folder, and the parts of
/// web addresses that sign a request. Hosts, titles and error text stay,
/// since they say what went wrong.
library;

final _url = RegExp(
  r'\b(?:https?|wss?)://[^\s"<>\\\x27]+',
  caseSensitive: false,
);
final _email = RegExp(r'[\w.+-]+@[\w-]+(?:\.[\w-]+)+');
final _bearer = RegExp(
  r'\b(Bearer|Basic)\s+[\w.~+/=-]{6,}',
  caseSensitive: false,
);

/// name=value and "name": "value" pairs whose name marks a secret.
final _secret = RegExp(
  r'''(["']?\b[\w-]*(?:token|authorization|password|passwd|secret|api[_-]?key|cookie|client[_-]?id|verifier|signature|session[_-]?id)["']?\s*[:=]\s*)(?!\[removed\])(?:"[^"]*"|'[^']*'|[^\s,;&}\]]+)''',
  caseSensitive: false,
);
final _jwt = RegExp(r'\beyJ[\w-]{6,}(?:\.[\w-]*){0,2}');
final _home = RegExp(
  r'(?:/home/|/Users/|\b[A-Za-z]:\\+Users\\+)[^/\\\s:"\x27]+',
);
final _ipv4 = RegExp(r'(?<![\w.-])\d{1,3}(?:\.\d{1,3}){3}(?![\w-]|\.\d)');
final _ipv6 = RegExp(
  r'(?<![\w:.])(?:(?:[0-9a-f]{1,4}:){4,7}[0-9a-f]{1,4}|(?:[0-9a-f]{1,4}:){1,6}(?::[0-9a-f]{1,4}){1,6})(?![\w:])',
  caseSensitive: false,
);

/// Long runs of letters and digits with nothing readable in them. Build ids
/// and mangled function names in crash reports are kept: they find the bug.
final _random = RegExp(r'(?<!BuildId: )(?<![\w-])[A-Za-z0-9_-]{32,}(?![\w-])');

String scrubLog(String text) => text
    .replaceAllMapped(_url, (m) => shortAddress(m[0]!))
    .replaceAll(_jwt, '[token]')
    .replaceAllMapped(_bearer, (m) => '${m[1]} [removed]')
    .replaceAllMapped(_secret, (m) => '${m[1]}[removed]')
    .replaceAll(_email, '[email]')
    .replaceAll(_home, '~')
    .replaceAllMapped(
      _ipv4,
      (m) => m[0]!.startsWith('127.') || m[0] == '0.0.0.0' ? m[0]! : '[ip]',
    )
    .replaceAll(_ipv6, '[ip]')
    .replaceAllMapped(_random, (m) => _looksRandom(m[0]!) ? '[id]' : m[0]!);

bool _looksRandom(String s) {
  if (s.startsWith('_Z') || s.startsWith('Java_')) return false;
  if (RegExp(r'^[0-9a-fA-F-]+$').hasMatch(s)) return true;
  return s.contains(RegExp('[0-9]')) &&
      s.contains(RegExp('[a-z]')) &&
      s.contains(RegExp('[A-Z]'));
}

/// The scheme, host and shape of an address: "https://host/api/*/a.m3u8?*".
String shortAddress(String raw) {
  final end = RegExp(r'[.,;:)\]}]+$').firstMatch(raw)?[0] ?? '';
  final uri = Uri.tryParse(raw.substring(0, raw.length - end.length));
  if (uri == null || uri.host.isEmpty) return '[address]$end';
  final port = uri.hasPort ? ':${uri.port}' : '';
  final path = uri.path.split('/').map(_pathPart).join('/');
  return '${uri.scheme}://${uri.host}$port$path${uri.hasQuery ? '?*' : ''}$end';
}

String _pathPart(String part) {
  final dot = part.lastIndexOf('.');
  final ext = dot > 0 && part.length - dot <= 6 ? part.substring(dot) : '';
  final name = part.substring(0, part.length - ext.length);
  if (name == '*') return part;
  final digits = RegExp('[0-9]').allMatches(name).length;
  final letters = RegExp('[A-Za-z_-]').allMatches(name).length;
  final plain =
      digits + letters == name.length &&
      name.length <= 24 &&
      digits <= 6 &&
      (digits <= 1 || letters <= 2);
  return plain ? part : '*$ext';
}

/// Replaces the viewer's own names (accounts, profiles, this device) in
/// [text]. Names under three letters would match ordinary words.
String hideNames(String text, Iterable<String> names) {
  final list = {
    for (final n in names)
      if (n.trim().length >= 3) n.trim(),
  }.toList()..sort((a, b) => b.length.compareTo(a.length));
  if (list.isEmpty) return text;
  return text.replaceAll(
    RegExp(
      '(?<![\\w])(?:${list.map(RegExp.escape).join('|')})(?![\\w])',
      caseSensitive: false,
      unicode: true,
    ),
    '[name]',
  );
}
