import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'profiles.dart' show profileMarks;

/// A page an otakase:// link names. The Play in Otakase and Join in Otakase
/// buttons in the Discord and a friend's code open these through
/// otakase.com/open.
sealed class AppLink {
  const AppLink();

  /// Reads otakase://play/anilist/ID?ep=N, otakase://party/ID and
  /// otakase://friend/fox-4827. Any web page can make a link, so everything
  /// else is null.
  static AppLink? parse(String input) {
    final uri = Uri.tryParse(input);
    if (uri == null || uri.scheme != 'otakase' || input.length > 200) {
      return null;
    }
    final path = uri.pathSegments.where((s) => s.isNotEmpty).toList();
    switch ((uri.host, path)) {
      case ('play', ['anilist', final id]) when _showId.hasMatch(id):
        final ep = uri.queryParameters['ep'] ?? '';
        return PlayLink(
          int.parse(id),
          episode: _episode.hasMatch(ep) ? int.parse(ep) : null,
        );
      case ('party', [final id]) when _partyId.hasMatch(id):
        return PartyLink(id);
      case ('friend', [final said]):
        final code = _codeOf(said);
        if (code != null) return FriendLink(code);
    }
    return null;
  }

  static final _showId = RegExp(r'^[1-9]\d{0,8}$');
  static final _episode = RegExp(r'^[1-9]\d{0,4}$');
  static final _partyId = RegExp(r'^[1-9]\d{15,19}$');
  static final _friend = RegExp(r'^([a-z]+(?:-[a-z]+)*)-(\d{4})$');

  static String? _codeOf(String said) {
    final match = _friend.firstMatch(said);
    if (match == null) return null;
    for (final MapEntry(:key, :value) in profileMarks.entries) {
      if (_plain(value) == match[1]) return '$key${match[2]}';
    }
    return null;
  }

  static String _plain(String name) => name.toLowerCase().replaceAll(' ', '-');
}

/// The page a friend gets for [code], which opens the app: links with a
/// kanji in them break in some chats.
Uri friendLink(String code) => Uri.https('otakase.com', '/open/', {
  'friend':
      '${AppLink._plain(profileMarks[code[0]] ?? '')}-'
      '${code.substring(1)}',
});

class PlayLink extends AppLink {
  const PlayLink(this.anilistId, {this.episode});
  final int anilistId;
  final int? episode;
}

/// The code of someone who wants to be found, such as 狐4827.
class FriendLink extends AppLink {
  const FriendLink(this.code);
  final String code;
}

class PartyLink extends AppLink {
  const PartyLink(this.id);
  final String id;
}

/// The link that opened the app, or came in while it runs, until a page can
/// show it: a profile may have to be picked first.
class AppLinks extends ChangeNotifier {
  static final instance = AppLinks();
  AppLink? _waiting;

  void add(String input) {
    final link = AppLink.parse(input);
    if (link == null) return;
    _waiting = link;
    notifyListeners();
  }

  AppLink? take() {
    final link = _waiting;
    _waiting = null;
    return link;
  }

  /// macOS gives links to the app that already runs, not to a new process.
  void listenOnMac() {
    const channel = MethodChannel('otakase/links');
    channel.setMethodCallHandler((_) => fetch(channel));
    unawaited(fetch(channel));
  }

  /// Fetches the link Android or macOS holds for the app.
  Future<void> fetch(MethodChannel channel) async {
    try {
      final link = await channel.invokeMethod<String>('takeLink');
      if (link != null) add(link);
    } on MissingPluginException {
      // Tests have no Android host.
    }
  }
}
