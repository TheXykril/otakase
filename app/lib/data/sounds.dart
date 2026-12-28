import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The app's sounds: a koto, a singing bowl, a wood block and a big drum. Each
/// is a file in assets/sounds, and [note] and [tear] are several.
enum Sound {
  /// A press that only does something small. A little different each time.
  tap(3),

  /// Another of the main tabs, higher the further to the right it lies.
  tab(3),

  /// A page opens over this one, and leaves again.
  into,
  back,

  /// A menu or a question comes up.
  sheet,

  /// A switch. [on] is also the internet coming back.
  on,
  off,

  /// A video is asked for.
  start,

  /// Something goes on a list.
  keep,

  /// Something did not work.
  fail,

  /// The next card in the pile above the tabs.
  card,

  /// One step of something that turns or counts.
  tick,

  /// A score, higher for a better one. See [Sounds.note].
  note(10),

  /// An arrow of a profile's code. See [Sounds.tear].
  tear(3),

  /// The paper seal melting, without and with the book opening behind it.
  melt,
  open,
  wrong,

  /// Gold running through something.
  gold,
  stamp,

  /// Gold mends a finished show's cover, and 完 lands on it.
  finish,
  page,

  /// Something swiped away.
  away,

  /// Something new to read.
  news,

  /// The ruler's big seal.
  seal,
  gate,
  knot,

  /// The app puts on another look.
  season,
  curtain,
  water,
  slip,
  hit,
  boom,
  thunder;

  const Sound([this.takes = 1]);

  /// How many files it has.
  final int takes;

  String file(int take) => takes == 1 ? name : '${name}_${take + 1}';

  /// How much of its file's loudness is played, so that all of them stay in
  /// the background.
  double get volume => switch (this) {
    tick || tear || page => .5,
    melt ||
    open ||
    wrong ||
    stamp ||
    finish ||
    seal ||
    gate ||
    knot ||
    season ||
    hit ||
    boom ||
    thunder => .2,
    _ => .3,
  };
}

/// Plays the app's sounds, never while a video has the room.
class Sounds extends ChangeNotifier {
  Sounds({this.output});

  static final instance = Sounds();
  static const _key = 'Sounds', _levelKey = 'SoundLevel';

  /// Plays a file of assets/sounds at a volume from 0 to 1. Without one, as in
  /// tests and on the website, everything is silent.
  Future<void> Function(String file, double volume)? output;

  SharedPreferences? _preferences;
  bool _on = true;
  int _level = 40;
  int _taps = 0;
  bool _pressing = false, _answered = false;
  final Map<Object, bool Function()> _hushed = {};

  /// Off or on for everybody on this device, as a locked profile already has
  /// sounds before it is open.
  bool get on => _on;
  set on(bool value) {
    if (value == _on) return;
    _on = value;
    unawaited(_preferences?.setBool(_key, value));
    notifyListeners();
  }

  /// How loud they are, from 0 to 100. Ears hear half the number as about half
  /// as loud.
  int get level => _level;
  set level(int value) {
    value = value.clamp(0, 100);
    if (value == _level) return;
    _level = value;
    unawaited(_preferences?.setInt(_levelKey, value));
    notifyListeners();
  }

  void remember(SharedPreferences preferences) {
    _preferences = preferences;
    _on = preferences.getBool(_key) ?? true;
    _level = (preferences.getInt(_levelKey) ?? 40).clamp(0, 100);
  }

  /// Nothing sounds while [when] says so, until [unhush].
  void hush(Object owner, bool Function() when) => _hushed[owner] = when;
  void unhush(Object owner) => _hushed.remove(owner);

  bool get _quiet =>
      !_on ||
      switch (WidgetsBinding.instance.lifecycleState) {
        AppLifecycleState.hidden ||
        AppLifecycleState.paused ||
        AppLifecycleState.detached => true,
        _ => false,
      } ||
      _hushed.values.any((quiet) => quiet());

  void play(Sound sound, [int take = 0]) {
    _answered = true;
    final output = this.output;
    if (output == null || _level == 0 || _quiet) return;
    // A device without a working speaker is no reason to stop anything.
    unawaited(
      output(
        sound.file(take % sound.takes),
        sound.volume * _level * _level / 10000,
      ).catchError((Object _) {}),
    );
  }

  /// Runs what a button does, then [sound] unless that has its own.
  void press(VoidCallback action, [Sound sound = Sound.tap]) {
    _pressing = true;
    _answered = false;
    try {
      action();
    } finally {
      _pressing = false;
    }
    if (!_answered) play(sound, sound == Sound.tap ? _taps++ : 0);
  }

  /// A score from 1 to 10.
  void note(int score) => play(Sound.note, score - 1);

  /// Arrow number [count] of a code: the paper tears and the string goes up a
  /// step, the same for every arrow, so the room can't hear which one.
  void tear(int count) {
    play(Sound.tear, count - 1);
    play(Sound.note, count - 1);
  }
}

/// Lets pages and menus sound as they come and go. What opens without a press
/// stays silent or has a sound of its own.
class PageSounds extends NavigatorObserver {
  final _sounds = Sounds.instance;

  bool get _awaited => _sounds._pressing && !_sounds._answered;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (previousRoute == null || !_awaited) return;
    _sounds.play(route is PageRoute ? Sound.into : Sound.sheet);
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is! PageRoute || _sounds._pressing && !_awaited) return;
    _sounds.play(Sound.back);
  }
}

/// Plays [sound] once, when [child] first shows.
class WithSound extends StatefulWidget {
  const WithSound(this.sound, {super.key, required this.child});
  final Sound sound;
  final Widget child;
  @override
  State<WithSound> createState() => _WithSoundState();
}

class _WithSoundState extends State<WithSound> {
  @override
  void initState() {
    super.initState();
    Sounds.instance.play(widget.sound);
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Android's own player for short sounds. They follow the volume of the
/// ringer, so a phone on silent stays silent.
Future<void> playOnAndroid(String file, double volume) async {
  await const MethodChannel('otakase/device').invokeMethod<void>('sound', {
    'asset': 'assets/sounds/$file.ogg',
    'volume': volume,
  });
}
