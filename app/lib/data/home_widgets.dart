import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../host.dart';
import '../words/words.dart';
import 'app_log.dart';
import 'continuation.dart';
import 'models.dart';
import 'trakt.dart';

/// Something to go on with, as the widget on the phone's home screen shows
/// it. A film or series has its own [title] beside its card.
class WidgetShow {
  const WidgetShow(this.entry, {this.title, required this.detail});
  final WatchEntry entry;
  final MediaTitle? title;

  /// The line under the name.
  final String detail;

  /// What the line says when only the episode or the time left matters.
  static String line(WatchEntry e, {String? code}) {
    if (code != null) return code;
    if (e.anime.airedEpisodes != 1 && e.anime.format != 'MOVIE') {
      return tr('Episode {episode}', {'episode': e.episode});
    }
    final left = ((e.duration - e.position) / 60).ceil();
    return e.position > 0 && left > 0
        ? tr('{left} min left', {'left': left})
        : tr('Movie');
  }

  String get key => '${entry.anime.key}#${entry.episode}';
}

/// Android's home screen widgets: Continue watching, and the countdown to
/// the next episode. Home hands its rows over, and a press on the first
/// comes back as a page to open.
class HomeWidgets {
  HomeWidgets._();
  static final instance = HomeWidgets._();

  static const _channel = MethodChannel('otakase/device');
  static const _page = 'continue:', _key = 'HomeWidgets.shows';

  /// Tests stand in for an Android phone.
  @visibleForTesting
  static bool? debugPhone;
  static bool get _phone => debugPhone ?? (Host.android && !Host.tv);

  Timer? _timer;
  String _sent = '';

  /// Hands over what [profile] has on Home. A profile that asks for its code
  /// gives nothing.
  void offer({
    required SharedPreferences preferences,
    required String profile,
    required Iterable<WidgetShow> shows,
    required Iterable<UpcomingEpisode> next,
  }) {
    if (!_phone) return;
    final row = shows.take(4).toList(), waits = next.take(5).toList();
    // The lists arrive one after another when the app starts.
    _timer?.cancel();
    _timer = Timer(const Duration(seconds: 2), () {
      unawaited(_send(preferences, profile, row, waits));
    });
  }

  Future<void> _send(
    SharedPreferences preferences,
    String profile,
    List<WidgetShow> shows,
    List<UpcomingEpisode> next,
  ) async {
    final data = {
      'continue': [
        for (final s in shows)
          {
            'key': s.key,
            'title': s.entry.anime.title,
            'detail': s.detail,
            'wide': _first([s.entry.anime.banner, ..._covers(s.entry.anime)]),
            'tall': _first([..._covers(s.entry.anime), s.entry.anime.banner]),
            'progress': s.entry.duration > 0
                ? s.entry.position / s.entry.duration
                : 0.0,
          },
      ],
      'next': [
        for (final e in next)
          {
            'id': e.anime.id,
            'title': e.anime.title,
            'episode': e.episode,
            'at': e.airingAt,
            'tall': _first([..._covers(e.anime), e.anime.banner]),
          },
      ],
    };
    // The widgets have words of their own, in the app's language.
    final text = jsonEncode([profile, appLanguage.value.code, data]);
    if (text == _sent) return;
    _sent = text;
    try {
      // A press can start the app, long before Home has its row again.
      await preferences.setString(
        _key,
        jsonEncode([
          for (final s in shows)
            {
              'profile': profile,
              'key': s.key,
              'detail': s.detail,
              'entry': s.entry.toJson(),
              'title': ?s.title?.toJson(),
            },
        ]),
      );
      await _channel.invokeMethod<void>('widgets', data);
    } on MissingPluginException {
      // Not on a phone.
    } on PlatformException catch (caught) {
      logCaught('widgets', caught);
    }
  }

  static List<String> _covers(Anime a) => [a.coverLarge, a.cover];
  static String _first(List<String> pictures) =>
      pictures.firstWhere((url) => url.isNotEmpty, orElse: () => '');

  static bool isPage(String page) => page.startsWith(_page);

  /// The show a press on the widget asked for. Null when it belongs to
  /// another profile or is gone.
  WidgetShow? pressed(
    String page, {
    required SharedPreferences preferences,
    required String profile,
  }) {
    try {
      for (final Object? saved
          in jsonDecode(preferences.getString(_key) ?? '[]') as List) {
        if (saved
            case {
              'profile': final String owner,
              'key': final String key,
              'detail': final String detail,
              'entry': final Map<String, dynamic> entry,
            }
            when owner == profile && '$_page$key' == page) {
          final title = (saved as Map)['title'];
          return WidgetShow(
            WatchEntry.fromJson(entry),
            title: title is Map<String, dynamic>
                ? MediaTitle.fromJson(title)
                : null,
            detail: detail,
          );
        }
      }
    } on FormatException catch (caught) {
      logCaught('widgets', caught);
    }
    return null;
  }
}
