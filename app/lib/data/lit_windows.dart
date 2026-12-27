import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../core.dart' show errorMessage;
import 'account_live.dart';
import 'app_log.dart';
import 'models.dart';
import 'profiles.dart' show Profile, profileMarks;
import '../words/words.dart';

// Lit windows: friends see what plays at each other's place, sit down with
// them or knock. A window belongs to a profile and stays closed until its
// owner opens it. The account's server knows who is friends with whom; what
// plays travels over the live connection and is kept nowhere.

/// How far a guest may be from the friend they sit with before they are
/// moved, in seconds.
const seatDrift = 2.0;

/// How long a guest waits in the dark before they are on their own: a new
/// episode is found in less.
const darkWait = Duration(seconds: 45);

/// A code as someone says it: "Fox 4827".
String sayCode(String code) => code.isEmpty
    ? ''
    : '${tr(profileMarks[code[0]] ?? code[0])} ${code.substring(1)}';

/// Someone at a window.
@immutable
class Neighbour {
  const Neighbour({
    required this.id,
    required this.name,
    this.mark = '',
    this.color = 0,
  });
  factory Neighbour.fromJson(Json j) => Neighbour(
    id: j['id'] as String? ?? '',
    name: j['name'] as String? ?? '',
    mark: j['mark'] as String? ?? '',
    color: number(j['color']),
  );
  final String id, name, mark;
  final int color;
}

/// What a player plays, as a window shows it. [id] is AniList's for an anime
/// and Trakt's for a film or series.
@immutable
class Playing {
  const Playing({
    required this.kind,
    required this.id,
    required this.title,
    this.season = 0,
    this.episode = 0,
    this.art = '',
    this.year = 0,
    this.imdb = '',
    this.tmdb = 0,
    this.playing = true,
    this.speed = 1,
    this.position = 0,
    this.duration = 0,
    this.secret = false,
  });

  static Playing? fromJson(Object? sent) {
    if (sent is! Map) return null;
    final j = sent.cast<String, dynamic>();
    return Playing(
      kind: j['kind'] as String? ?? '',
      id: number(j['id']),
      title: j['title'] as String? ?? '',
      season: number(j['season']),
      episode: number(j['episode']),
      art: j['art'] as String? ?? '',
      year: number(j['year']),
      imdb: j['imdb'] as String? ?? '',
      tmdb: number(j['tmdb']),
      playing: j['playing'] == true,
      speed: (j['speed'] as num?)?.toDouble() ?? 1,
      position: (j['position'] as num?)?.toDouble() ?? 0,
      duration: (j['duration'] as num?)?.toDouble() ?? 0,
    );
  }

  /// anime, movie or show.
  final String kind;
  final String title, art, imdb;
  final int id, season, episode, year, tmdb;
  final bool playing;
  final double speed, position;

  /// 0 until it plays.
  final double duration;

  /// Never told: 18+, or kept private on the tracker.
  final bool secret;

  bool get loaded => duration > 0;

  bool same(Playing other) =>
      kind == other.kind &&
      id == other.id &&
      season == other.season &&
      episode == other.episode;

  Playing at(double position, {bool? playing}) => Playing(
    kind: kind,
    id: id,
    title: title,
    season: season,
    episode: episode,
    art: art,
    year: year,
    imdb: imdb,
    tmdb: tmdb,
    playing: playing ?? this.playing,
    speed: speed,
    position: position,
    duration: duration,
    secret: secret,
  );

  Json toJson() => {
    'kind': kind,
    'id': id,
    'title': title,
    if (season > 0) 'season': season,
    if (episode > 0) 'episode': episode,
    if (art.isNotEmpty) 'art': art,
    if (year > 0) 'year': year,
    if (imdb.isNotEmpty) 'imdb': imdb,
    if (tmdb > 0) 'tmdb': tmdb,
    'playing': playing,
    if (speed != 1) 'speed': speed,
    'position': position,
    'duration': duration,
  };
}

/// What shone in a window at [since], by this device's clock.
@immutable
class Light {
  const Light(this.playing, this.since);
  final Playing playing;
  final DateTime since;

  double positionAt(DateTime now) {
    if (!playing.playing) return playing.position;
    final gone = max(0, now.difference(since).inMilliseconds) / 1000;
    return min(playing.position + gone * playing.speed, playing.duration);
  }
}

/// Whether friends have to hear of [now], when they last heard of [told].
bool worthTelling(Light? told, Playing? now, DateTime at) {
  if (told == null || now == null) return (told == null) != (now == null);
  return !now.same(told.playing) ||
      now.playing != told.playing.playing ||
      now.speed != told.playing.speed ||
      (now.position - told.positionAt(at)).abs() > seatDrift;
}

/// The page of one profile, as the server knows it.
class Street {
  Street.fromJson(Json j, DateTime now)
    : me = Neighbour.fromJson(_map(j['me'])),
      code = _map(j['me'])['code'] as String? ?? '',
      open = _map(j['me'])['open'] == true,
      friends = _people(j['friends']),
      asks = _people(j['asks']),
      waiting = _people(j['waiting']),
      lights = {
        for (final f in j['friends'] as List? ?? const [])
          if (Playing.fromJson(_map(f)['playing']) case final playing?)
            '${_map(f)['id']}': Light(
              playing,
              now.subtract(
                Duration(
                  milliseconds: max(0, number(j['now']) - number(f['at'])),
                ),
              ),
            ),
      };
  final Neighbour me;
  final String code;
  final bool open;
  final List<Neighbour> friends, asks;

  /// Asked by this profile, with no answer yet.
  final List<Neighbour> waiting;

  /// By the id of the friend. What plays changes while the page is up.
  final Map<String, Light> lights;

  static Json _map(Object? j) =>
      j is Map ? j.cast<String, dynamic>() : const {};
  static List<Neighbour> _people(Object? list) => [
    for (final p in list as List? ?? const [])
      if (p is Map) Neighbour.fromJson(p.cast<String, dynamic>()),
  ];
}

enum WindowNews { knock, wave, sat, left, asked, friends, along, alone }

/// Something to tell the person: [who] did it.
class WindowNote {
  const WindowNote(this.news, this.who, {this.detail = ''});
  final WindowNews news;
  final Neighbour who;
  final String detail;

  String get text => switch (news) {
    WindowNews.knock => tr('{name} knocks on your window', {'name': who.name}),
    WindowNews.wave => tr('{name} waves back', {'name': who.name}),
    WindowNews.sat => tr('{name} sat down with you', {'name': who.name}),
    WindowNews.left => tr('{name} got up', {'name': who.name}),
    WindowNews.asked => tr('{name} wants to be your friend', {
      'name': who.name,
    }),
    WindowNews.friends => tr('{name} is on your street now', {
      'name': who.name,
    }),
    WindowNews.along => tr(
      'You watch with {name}. What they do happens here too',
      {'name': who.name},
    ),
    WindowNews.alone => detail,
  };
}

/// One profile's way to the account's server.
class WindowsLink {
  const WindowsLink({
    required this.profile,
    required this.live,
    required this.request,
  });
  final Profile profile;
  final AccountLive live;
  final Future<Json> Function(String path, Json body) request;

  bool same(WindowsLink? other) =>
      other != null &&
      identical(live, other.live) &&
      profile.syncId == other.profile.syncId &&
      profile.name == other.profile.name &&
      profile.mark == other.profile.mark &&
      profile.color == other.profile.color;
}

class LitWindows extends ChangeNotifier {
  LitWindows({
    required this.playing,
    required this.command,
    DateTime Function()? now,
    this.tickEvery = const Duration(seconds: 1),
  }) : now = now ?? DateTime.now;

  /// What the player on this device has, or null without a player.
  final Playing? Function() playing;

  /// Runs one of the player's own commands.
  final Future<void> Function(String action, Json args) command;
  final DateTime Function() now;
  final Duration tickEvery;

  /// Opens a player with what a friend watches, at their second. Set by the
  /// app shell.
  Future<void> Function(Playing playing, int position)? start;

  WindowsLink? _link;
  StreamSubscription<Json>? _frames;
  Timer? _ticker;
  bool _closed = false, _ticking = false;

  /// Null until the page asked for it.
  Street? street;

  /// Whether friends see what plays here, and how many people ask to be one.
  bool open = false;
  int asking = 0;
  String _id = '';

  /// Who sits with this profile now.
  final guests = <String, Neighbour>{};

  /// The friend this device watches along with.
  Seat? seat;

  /// Who watches the same as this device now: the friend it follows, or who
  /// sits with it.
  List<Neighbour> get company =>
      seat != null ? [seat!.host] : [...guests.values];

  final _notes = StreamController<WindowNote>.broadcast();
  Stream<WindowNote> get notes => _notes.stream;

  Light? _told;

  /// Whether this profile is on an account, which windows need.
  bool get available => _link != null;

  @override
  void notifyListeners() {
    if (!_closed) super.notifyListeners();
  }

  /// Follows the open profile. Called whenever profiles or accounts change.
  void connect(WindowsLink? link) {
    final old = _link;
    if (link == old || (link?.same(old) ?? false)) return;
    _link = link;
    final moved =
        !identical(link?.live, old?.live) ||
        link?.profile.syncId != old?.profile.syncId;
    if (!moved) {
      if (street != null || open) unawaited(refresh().catchError(_missed));
      return;
    }
    getUp();
    unawaited(_frames?.cancel());
    _frames = link?.live.windows.listen(_frame);
    street = null;
    open = false;
    asking = 0;
    _id = '';
    guests.clear();
    _told = null;
    _tick();
    // Said hello before this profile was open.
    if (link?.live.hello case final hello?) _hello(hello);
    notifyListeners();
  }

  void _missed(Object caught) => logCaught('lit_windows', caught);

  // ---- The page --------------------------------------------------------------

  Future<void> _ask(String path, [Json body = const {}]) async {
    final link = _link;
    if (link == null) {
      throw StateError(tr('Sign in to an Otakase account first.'));
    }
    final answer = await link.request(path, {
      'profile': link.profile.syncId,
      ...body,
    });
    if (!identical(link, _link)) return;
    final found = street = Street.fromJson(answer, now());
    open = found.open;
    asking = found.asks.length;
    _id = found.me.id;
    if (seat case final seat?) {
      if (!found.friends.any((f) => f.id == seat.host.id)) {
        getUp();
      } else {
        seat.light = found.lights[seat.host.id];
      }
    }
    _tick();
    notifyListeners();
  }

  /// Asks the server how things stand, and tells it how this profile looks.
  Future<void> refresh({bool? open}) => _ask('/windows', {
    'name': _link?.profile.name,
    'mark': _link?.profile.mark,
    'color': _link?.profile.color,
    'open': ?open,
  });

  /// Opens or closes the curtain.
  Future<void> setOpen(bool value) => refresh(open: value);
  Future<void> ask(String code) => _ask('/windows/ask', {'code': code});
  Future<void> answer(Neighbour who, bool yes) =>
      _ask('/windows/answer', {'id': who.id, 'yes': yes});

  /// Ends a friendship, or takes an ask back.
  Future<void> part(Neighbour who) => _ask('/windows/part', {'id': who.id});
  Future<void> newCode() => _ask('/windows/code');

  // ---- The live connection ----------------------------------------------------

  void _hello(Json hello) {
    final mine = [
      for (final w in hello['windows'] as List? ?? const [])
        if (w is Map && w['profile'] == _link?.profile.syncId) w,
    ].firstOrNull;
    open = mine?['open'] == true;
    asking = number(mine?['asks']);
    _id = mine?['id'] as String? ?? '';
    // The server kept what it heard last, which may be over by now.
    _told = null;
    if (open) _tell(always: true);
    if (seat case final seat?) _send('sit', seat.host.id);
    if (street != null || seat != null) {
      unawaited(refresh().catchError(_missed));
    }
    _tick();
    notifyListeners();
  }

  void _frame(Json j) {
    switch (j['t']) {
      case 'hello':
        _hello(j);
      case 'window':
        final id = j['id'] as String? ?? '', playing = j['playing'];
        final shown = Playing.fromJson(playing);
        final light = shown == null ? null : Light(shown, now());
        final friends = street?.friends ?? const [];
        if (friends.any((f) => f.id == id)) {
          light == null
              ? street!.lights.remove(id)
              : street!.lights[id] = light;
        }
        if (seat?.host.id == id) {
          seat!.light = light;
          _step();
        }
        notifyListeners();
      case 'windows' when j['profile'] == _link?.profile.syncId:
        for (final (key, news) in const [
          ('ask', WindowNews.asked),
          ('friend', WindowNews.friends),
        ]) {
          if (j[key] case final Map who) {
            _say(news, Neighbour.fromJson(who.cast<String, dynamic>()));
          }
        }
        unawaited(refresh().catchError(_missed));
      case 'guest' when j['id'] == _id:
        final who = Neighbour.fromJson((j['guest'] as Map).cast());
        if (j['here'] == true) {
          if (guests.containsKey(who.id)) return;
          guests[who.id] = who;
          _say(WindowNews.sat, who);
        } else if (guests.remove(who.id) != null) {
          _say(WindowNews.left, who);
        }
        notifyListeners();
      case 'knock' || 'wave' when j['id'] == _id:
        _say(
          j['t'] == 'knock' ? WindowNews.knock : WindowNews.wave,
          Neighbour.fromJson((j['from'] as Map).cast()),
        );
    }
  }

  void _say(WindowNews news, Neighbour who, [String detail = '']) =>
      _notes.add(WindowNote(news, who, detail: detail));

  bool _send(String t, String? id) =>
      _link?.live.tell({'t': t, 'profile': _link!.profile.syncId, 'id': id}) ??
      false;

  /// Knocks on a friend's window. False while offline.
  bool knock(Neighbour who) => _send('knock', who.id);
  bool wave(Neighbour who) => _send('wave', who.id);

  // ---- The own light ------------------------------------------------------------

  void _tick() {
    final needed = !_closed && _link != null && (open || seat != null);
    if (needed == (_ticker != null)) return;
    _ticker?.cancel();
    _ticker = needed ? Timer.periodic(tickEvery, (_) => _step()) : null;
  }

  void _step() {
    if (open) _tell();
    unawaited(_follow());
  }

  void _tell({bool always = false}) {
    final link = _link;
    if (link == null || !link.live.connected) return;
    var here = playing();
    if (here != null && here.secret) here = null;
    if (here != null && !here.loaded) {
      // It stalls or looks for another copy: stopped where it was. Something
      // new shows once it plays.
      final told = _told;
      here = told != null && told.playing.same(here)
          ? told.playing.at(told.positionAt(now()), playing: false)
          : null;
    }
    if (!always && !worthTelling(_told, here, now())) return;
    final sent = link.live.tell({
      't': 'window',
      'profile': link.profile.syncId,
      'playing': here?.toJson(),
    });
    if (sent) _told = here == null ? null : Light(here, now());
  }

  // ---- Sitting with a friend ------------------------------------------------------

  /// Watches along with [host]. Their light has to be on.
  Future<void> sitDown(Neighbour host) async {
    final light = street?.lights[host.id];
    if (light == null || start == null) return;
    getUp();
    seat = Seat(
      host,
      light,
      playing: playing,
      command: command,
      start: (p, at) => start!(p, at),
      now: now,
    );
    _send('sit', host.id);
    _tick();
    notifyListeners();
    await _follow();
  }

  /// Goes on alone.
  void getUp() {
    if (seat == null) return;
    if (seat!.speed != 1) unawaited(command('speed', {'speed': 1.0}));
    seat = null;
    _send('sit', null);
    _tick();
    notifyListeners();
  }

  Future<void> _follow() async {
    final here = seat;
    if (here == null || _ticking) return;
    _ticking = true;
    try {
      await here.follow();
    } finally {
      _ticking = false;
    }
    if (!here.over || !identical(seat, here)) return;
    getUp();
    if (here.why.isNotEmpty) _say(WindowNews.alone, here.host, here.why);
  }

  @override
  void dispose() {
    getUp();
    _closed = true;
    _ticker?.cancel();
    unawaited(_frames?.cancel());
    unawaited(_notes.close());
    super.dispose();
  }
}

/// Keeps the player here in step with a friend's. What the friend does
/// happens here too. A pause made here is this person's own: they catch up
/// when they go on.
class Seat {
  Seat(
    this.host,
    Light this.light, {
    required this.playing,
    required this.command,
    required this.start,
    required this.now,
  });
  final Neighbour host;
  final Playing? Function() playing;
  final Future<void> Function(String action, Json args) command;
  final Future<void> Function(Playing playing, int position) start;
  final DateTime Function() now;

  /// What the friend watches, or null while their window is dark.
  Light? light;

  /// Whether a player here already said that it follows a friend's.
  bool told = false;

  /// Why it ended, where the person has to hear it.
  String why = '';
  bool over = false;

  /// How fast the friend's player runs.
  double speed = 1;

  /// What both had on last, and what was asked of the player here since.
  Playing? _shared, _asked;
  DateTime? _darkSince, _waitUntil, _aheadSince, _askedAt;
  bool? _hostPlays;
  int _moves = 0;

  void _end([String why = '']) {
    over = true;
    this.why = why;
  }

  Future<void> follow() async {
    if (over) return;
    final at = now(), light = this.light, here = playing();
    if (_asked != null && here == null) {
      // Closed here.
      if (_waitUntil == null || at.isAfter(_waitUntil!)) _end();
      return;
    }
    if (light == null) {
      _darkSince ??= at;
      if (at.difference(_darkSince!) > darkWait) {
        _end(
          tr('{name} stopped watching. You are on your own now.', {
            'name': host.name,
          }),
        );
      }
      return;
    }
    _darkSince = null;
    if (here == null) return _open(light, at);
    if (!here.same(light.playing)) return _change(here, light, at);
    _shared = light.playing;
    _aheadSince = null;
    if (!here.loaded) {
      _hostPlays = null;
      return;
    }
    await _keepUp(here, light, at);
  }

  Future<void> _open(Light light, DateTime at) async {
    _asked = light.playing;
    _askedAt = at;
    _hostPlays = null;
    try {
      await start(light.playing, light.positionAt(at).round());
      _waitUntil = now().add(const Duration(seconds: 3));
    } catch (e) {
      logCaught('lit_windows', e);
      _end(errorMessage(e));
    }
  }

  /// The two players do not have the same on: the friend went on to
  /// something else, or this one did.
  Future<void> _change(Playing here, Light light, DateTime at) async {
    final next = light.playing;
    if (_shared case final shared? when next.same(shared)) {
      // The next episode starts a little earlier here now and then.
      final ahead =
          here.kind == next.kind &&
          here.id == next.id &&
          next.duration - light.positionAt(at) < 150;
      _aheadSince ??= at;
      if (!ahead || at.difference(_aheadSince!) > const Duration(minutes: 4)) {
        _end();
      }
      return;
    }
    _aheadSince = null;
    final onItsWay =
        (_asked?.same(next) ?? false) &&
        at.difference(_askedAt!) < const Duration(seconds: 20);
    if (onItsWay) return;
    final near =
        here.kind == next.kind &&
        here.id == next.id &&
        here.season == next.season;
    if (!near) return _open(light, at);
    _asked = next;
    _askedAt = at;
    _hostPlays = null;
    await command('episode', {'episode': next.episode});
    // A player that knows no other episodes stays on this one.
    if (!over && (playing()?.same(here) ?? false)) await _open(light, now());
  }

  Future<void> _keepUp(Playing here, Light light, DateTime at) async {
    final theirs = light.playing;
    if (_hostPlays != theirs.playing) {
      _hostPlays = theirs.playing;
      if (here.playing != theirs.playing) {
        await command(theirs.playing ? 'play' : 'pause', const {});
      }
    } else if (theirs.playing && !here.playing) {
      return;
    }
    if (theirs.speed != speed) {
      speed = theirs.speed;
      await command('speed', {'speed': speed});
    }
    final target = light.positionAt(at);
    if ((here.position - target).abs() <= seatDrift) {
      _moves = 0;
      return;
    }
    if (_waitUntil != null && at.isBefore(_waitUntil!)) return;
    // Behind again right after a move: the connection is slow, and moving
    // more often would only make it slower.
    _waitUntil = at.add(Duration(seconds: min(3 << _moves, 48)));
    _moves = min(_moves + 1, 4);
    await command('seek_to', {
      'position': min(target + (theirs.playing ? .3 : 0), here.duration),
    });
  }
}
