import 'dart:async';

import 'package:flutter/foundation.dart';

import '../words/words.dart';
import 'app_log.dart';
import 'house.dart';

/// What the ruler writes, in the other languages of the app. The server
/// translates it once, and the ruler reads and corrects it before it goes out.
class Tongues extends ChangeNotifier {
  Tongues(this._translate, {this.pause = const Duration(milliseconds: 900)});
  final Future<List<Said>> Function(List<String> texts) _translate;

  /// How long the ruler has to stop typing.
  final Duration pause;

  /// The most texts the server takes at once.
  static const most = 40;

  final _known = <String, Said>{};
  final _asked = <String>{};
  Timer? _typing;
  bool _closed = false;

  /// Whether the last ask failed, so that only the original would go out.
  bool failed = false;

  /// The languages of the app beside the one it is used in.
  static Iterable<AppLanguage> get others =>
      AppLanguage.values.where((language) => language != appLanguage.value);

  static String _key(String text) => '${appLanguage.value.code} $text';

  /// [text] in every language it is known in, or only as it is written.
  Said of(String text) {
    final own = text.trim();
    return own.isEmpty ? Said.none : _known[_key(own)] ?? Said.own(own);
  }

  bool waits(String text) => _asked.contains(_key(text.trim()));

  /// Takes in what was translated before.
  void know(Said said) {
    final own = said.by[appLanguage.value.code];
    if (own != null && said.missing.isEmpty) _known[_key(own)] = said;
  }

  /// Asks for [texts] once the ruler stops typing.
  void typed(Iterable<String> texts) {
    _typing?.cancel();
    _typing = Timer(pause, () => unawaited(learn(texts)));
  }

  /// Whether every one of [texts] is known in every language now.
  Future<bool> learn(Iterable<String> texts) async {
    final missing = {
      for (final text in texts)
        if (text.trim() case final own
            when own.isNotEmpty && of(own).missing.isNotEmpty)
          own,
    }.toList();
    if (missing.isEmpty) return true;
    _asked.addAll(missing.map(_key));
    _tell();
    var done = true;
    try {
      for (var i = 0; i < missing.length; i += most) {
        final some = missing.skip(i).take(most).toList();
        final said = await _translate(some);
        for (final (i, own) in some.indexed) {
          if (i >= said.length) break;
          // What was corrected meanwhile stays.
          _known[_key(own)] = Said({
            ...said[i].by,
            ...of(own).by,
            appLanguage.value.code: own,
          });
        }
      }
    } catch (caught) {
      logCaught('tongues', caught);
      done = false;
    }
    _asked.removeAll(missing.map(_key));
    done = done && missing.every((text) => of(text).missing.isEmpty);
    failed = !done;
    _tell();
    return done;
  }

  /// The ruler's own [words] for [text] in another language.
  void mend(String text, String language, String words) {
    _known[_key(text.trim())] = of(text).also(language, words.trim());
    _tell();
  }

  void _tell() {
    if (!_closed) notifyListeners();
  }

  @override
  void dispose() {
    _closed = true;
    _typing?.cancel();
    super.dispose();
  }
}
