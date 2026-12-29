import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:ui';

import 'package:crypto/crypto.dart' show sha256;
import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../host.dart';
import 'account.dart' show AccountSession, accountHosts;
import 'app_log.dart';
import 'festival.dart';
import 'finish.dart';
import 'house.dart';
import 'live_socket.dart';
import 'models.dart';
import 'question.dart';
import 'search.dart' show SearchHit;
import 'sky.dart';
import '../words/words.dart';

// What the owner of Otakase does to every open app at once. Each app on
// screen keeps one connection to the account server for it
// (worker/account/src/world.js), without a sign-in and without saying who
// it is.

/// What the owner is called in the app, and the kanji on their gold seal.
const rulerName = 'Shihaisha', rulerKanji = '支';

/// The most letters of a message.
const rulerWords = 200;

/// Something drawn by hand. A stroke is a line of points in thousandths of
/// the board's width, and [brush] is how wide it is in the same.
class Drawing {
  const Drawing(this.strokes, {required this.brush});

  /// What one drawing holds.
  static const mostStrokes = 80, mostPoints = 3000;

  final List<List<Offset>> strokes;
  final double brush;

  /// Null for what can't be drawn.
  static Drawing? read(Object? json) {
    if (json case {'brush': final num brush, 'strokes': final List list}
        when brush > 0) {
      final strokes = [
        for (final line in list.whereType<List>())
          if (line.length >= 2 && line.every((n) => n is num))
            [
              for (var i = 0; i + 1 < line.length; i += 2)
                Offset(
                  (line[i] as num).toDouble(),
                  (line[i + 1] as num).toDouble(),
                ),
            ],
      ];
      if (strokes.isNotEmpty) {
        return Drawing(strokes, brush: brush.toDouble());
      }
    }
    return null;
  }

  Json toJson() => {
    'brush': brush.round(),
    'strokes': [
      for (final line in strokes)
        [
          for (final point in line) ...[point.dx.round(), point.dy.round()],
        ],
    ],
  };
}

/// What the ruler says to everybody.
class RulerMessage {
  const RulerMessage({
    required this.id,
    this.said = Said.none,
    this.drawing,
    this.until = 0,
    this.finish = Finish.plain,
  });

  /// Null for one without words or a drawing.
  static RulerMessage? read(Object? json) {
    if (json is! Map || json['id'] is! String) return null;
    final message = RulerMessage(
      id: json['id'] as String,
      said: Said.sent(json['text'], json['said']),
      drawing: Drawing.read(json['drawing']),
      until: number(json['until']),
      finish: Finish.read(json['finish']),
    );
    return message.empty ? null : message;
  }

  final String id;
  final Said said;
  String get text => said.now;
  final Drawing? drawing;
  final Finish finish;

  /// When apps opened later stop getting it, in milliseconds.
  final int until;
  bool get empty => text.isEmpty && drawing == null;
}

/// A title the ruler put on top of every Home.
class Summoned {
  const Summoned(this.hit, {required this.id, this.until = 0});

  /// Null for one that Home can't show.
  static Summoned? read(Object? json) {
    if (json is! Map || json['id'] is! String) return null;
    final hit = readShow(json);
    if (hit == null || hit.anime?.isAdult == true) return null;
    return Summoned(
      hit,
      id: json['id'] as String,
      until: number(json['until']),
    );
  }

  final SearchHit hit;
  final String id;

  /// When it leaves every Home, in milliseconds.
  final int until;
}

/// The days a look is on, in milliseconds. The app knows looks by name.
class LookDays {
  const LookDays(
    this.name, {
    required this.from,
    required this.until,
    this.finish = Finish.plain,
  });

  /// Null for what holds no days.
  static LookDays? read(Object? json) => switch (json) {
    {
      'name': final String name,
      'from': final num from,
      'until': final num until,
    }
        when until > from =>
      LookDays(
        name,
        from: from.toInt(),
        until: until.toInt(),
        finish: Finish.read(json['finish']),
      ),
    _ => null,
  };

  static List<LookDays> readAll(Object? json) => [
    if (json is List)
      for (final look in json) ?read(look),
  ];

  final String name;
  final int from, until;

  /// Only the night market and the fireworks have one.
  final Finish finish;
  bool onAt(int now) => from <= now && now < until;

  Json toJson() => {
    'name': name,
    'from': from,
    'until': until,
    if (!finish.empty) 'finish': finish.toJson(),
  };
}

/// The looks of the year apart from what belongs to the night market.
({List<LookDays> looks, List<LookDays> market}) _sorted(List<LookDays> all) => (
  looks: [
    for (final days in all)
      if (!marketNames.contains(days.name)) days,
  ],
  market: [
    for (final days in all)
      if (marketNames.contains(days.name)) days,
  ],
);

/// What stands of the night market at some moment.
extension Market on List<LookDays> {
  LookDays? _called(String name) =>
      where((days) => days.name == name).firstOrNull;

  /// The street while it stands, or null.
  LookDays? streetAt(int now) {
    final street = _called(festivalName);
    return street != null && street.onAt(now) ? street : null;
  }

  /// The stalls that are open on it.
  List<Stall> stallsAt(int now) => [
    for (final stall in Stall.values)
      if (_called(stall.name)?.onAt(now) ?? false) stall,
  ];

  /// The fireworks that are still to come or burning, or null.
  LookDays? fireworksAt(int now) {
    final fireworks = _called(fireworksName);
    return fireworks != null && now < fireworks.until ? fireworks : null;
  }
}

/// This app's place in the world: it hears what the ruler does.
class World extends ChangeNotifier {
  World(
    this.preferences, {
    this.connect = liveSocket,
    this.hosts = accountHosts,
    this.cast,
    this.account,
    this.onNews,
    bool? whileHidden,
  }) : whileHidden = whileHidden ?? !Host.smallDevice;
  final SharedPreferences preferences;
  final LiveConnect connect;
  final List<String> hosts;

  /// Sends a vote to the server and gives its answer back.
  final Future<Json> Function(Json vote)? cast;

  /// The Otakase account signed in here, so that one person with three
  /// devices has one vote.
  final String? Function()? account;

  /// Whether to listen on while nobody sees the app: a computer can show a
  /// pop-up all the same.
  final bool whileHidden;

  /// The notifications and versions that are out came along (notices.dart).
  final void Function(Json news)? onNews;

  /// Whether the connection that is open brings those by itself.
  bool get bringsNews => _socket.connected && _broughtNews;
  bool _broughtNews = false;
  static const _seenKey = 'World.seen',
      _summonKey = 'World.summon',
      _looksKey = 'World.looks',
      _questionKey = 'World.question',
      _votesKey = 'World.votes',
      _voterKey = 'World.voter',
      _gatesKey = 'World.gates',
      _skyKey = 'World.sky',
      _houseKey = 'World.house';

  late final _socket = KeptSocket(
    open: _open,
    onText: hear,
    // A new connection has to show that it brings them.
    onChanged: () => _broughtNews = false,
    longestWait: const Duration(minutes: 30),
  );
  AppLifecycleListener? _life;
  int _host = 0;
  bool _closed = false;

  /// The message that stands, or null.
  RulerMessage? message;

  /// The one this device has not shown yet.
  RulerMessage? get unseen =>
      message?.id == preferences.getString(_seenKey) ? null : message;

  /// What the last frame summoned, kept for the next start so that Home does
  /// not change under a finger once the connection is there.
  late Summoned? _summoned = Summoned.read(_kept(_summonKey));

  Object? _kept(String key) {
    try {
      return jsonDecode(preferences.getString(key) ?? 'null');
    } catch (caught) {
      logCaught('world', caught);
      return null;
    }
  }

  /// Everything planned for the year, kept too: a look starts and ends on its
  /// days without a connection.
  late var _planned = _sorted(LookDays.readAll(_kept(_looksKey)));
  List<LookDays> get looks => _planned.looks;

  /// The night market among it.
  List<LookDays> get market => _planned.market;

  /// The street on every Home now, or null, and its open stalls.
  LookDays? get street => market.streetAt(_now);
  List<Stall> get stalls => market.stallsAt(_now);

  /// The fireworks that are still to come or burning, or null.
  LookDays? get fireworks => market.fireworksAt(_now);

  /// The same once the apps count down to them.
  LookDays? get sky {
    final fireworks = this.fireworks;
    return fireworks != null &&
            _now >= fireworks.from - countdown.inMilliseconds
        ? fireworks
        : null;
  }

  late RuledSky? _ruled = RuledSky.read(_kept(_skyKey));

  /// The sky the ruler put over every app, or null for each its own.
  RuledSky? get ruled => _ruled?.onAt(_now) ?? false ? _ruled : null;

  /// How the ruler arranged the app.
  late House _house = House.read(_kept(_houseKey)) ?? House.plain;

  /// The arrangement only this app has, while the ruler works on it.
  House? _draft;
  House? get draft => _draft;
  set draft(House? house) {
    _draft = house;
    notifyListeners();
    _awaitTurn();
  }

  House get house => _draft ?? _house;

  /// When lightning last struck in every app, by the server's clock.
  final struck = ValueNotifier(0);

  /// A look only this app wears, while the ruler tries it.
  String? _trying;
  String? get trying => _trying;
  set trying(String? name) {
    if (name == _trying) return;
    _trying = name;
    notifyListeners();
  }

  /// The name of the look this app wears, or null.
  String? get look => _trying ?? lookOn?.name;

  /// The look that is on, or null. Of two at once it is the one that began
  /// last, so New Year goes over winter.
  LookDays? get lookOn {
    final now = _now;
    LookDays? on;
    for (final days in [...looks, ?street]) {
      if (days.onAt(now) && (on == null || days.from >= on.from)) on = days;
    }
    return on;
  }

  int get _now => DateTime.now().millisecondsSinceEpoch;

  Timer? _turn;

  /// Wakes up when the next look starts or ends, or a question is over.
  void _awaitTurn() {
    _turn?.cancel();
    _turn = null;
    final now = _now;
    final turns = [
      for (final days in [...looks, ...market]) ...[days.from, days.until],
      if (fireworks case final fireworks?)
        fireworks.from - countdown.inMilliseconds,
      ?question?.until,
      ?_ruled?.until,
      ?house.turn(now),
    ].where((turn) => turn > now);
    if (turns.isEmpty || _life == null) return;
    _turn = Timer(Duration(milliseconds: turns.reduce(min) - now + 1), () {
      notifyListeners();
      _awaitTurn();
    });
  }

  /// The title on top of every Home now, or null.
  Summoned? get summoned {
    final kept = _summoned;
    return kept != null && kept.until > _now ? kept : null;
  }

  /// The last question, kept for the next start like the summoned title. It
  /// may be over.
  late Question? question = Question.read(_kept(_questionKey));

  /// The question that can be answered now, or null.
  Question? get asked {
    final kept = question;
    return kept != null && kept.opened == null && kept.until > _now
        ? kept
        : null;
  }

  /// The code this person votes under on [question]: made from their account,
  /// another one for every question, or one for this device without an account.
  String _voter(String question) {
    if (account?.call() case final account?) {
      final mixed = sha256.convert(utf8.encode('$question $account'));
      return base64UrlEncode(mixed.bytes).replaceAll('=', '');
    }
    final kept = preferences.getString(_voterKey);
    if (kept != null) return kept;
    final chance = Random.secure();
    final made = base64UrlEncode([
      for (var i = 0; i < 24; i++) chance.nextInt(256),
    ]);
    unawaited(preferences.setString(_voterKey, made));
    return made;
  }

  /// What was picked on this device, by question and voter.
  late final Json _votes = switch (_kept(_votesKey)) {
    final Map kept => kept.cast<String, dynamic>(),
    _ => {},
  };

  /// Which answer this person picked for [question], or null.
  int? pickedFor(String question) =>
      _votes['$question ${_voter(question)}'] as int?;

  /// Votes, or changes the vote. The gates tell how many did.
  Future<void> vote(int answer, {String wish = ''}) async {
    final asked = this.asked;
    if (asked == null) throw StateError(tr('This vote is over.'));
    final voter = _voter(asked.id);
    final said = await cast!({
      'question': asked.id,
      'voter': voter,
      'answer': answer,
      if (wish.isNotEmpty) 'wish': wish,
    });
    if (_closed) return;
    _votes['${asked.id} $voter'] = answer;
    while (_votes.length > 40) {
      _votes.remove(_votes.keys.first);
    }
    unawaited(preferences.setString(_votesKey, jsonEncode(_votes)));
    if (Question.read(said['question']) case final counted?
        when counted.id == question?.id) {
      question = counted;
    }
    notifyListeners();
  }

  /// The gates that were opened lately.
  List<OpenedGate> gates = const [];

  static String _news(OpenedGate gate) => '${gate.id} ${gate.ready}';

  /// The gate this device has not shown yet. That one is ready is news only
  /// to those who voted for it.
  OpenedGate? get unseenGate {
    final seen = preferences.getStringList(_gatesKey) ?? const [];
    return gates
        .where(
          (gate) =>
              gate.until > _now &&
              !seen.contains(_news(gate)) &&
              (!gate.ready || pickedFor(gate.id) == gate.answer),
        )
        .firstOrNull;
  }

  Future<void> sawGate(OpenedGate gate) {
    final seen = preferences.getStringList(_gatesKey) ?? const [];
    return preferences.setStringList(_gatesKey, [
      ...seen.skip(max(0, seen.length - 30)),
      _news(gate),
    ]);
  }

  /// The window of a computer is hidden. News still pops up then, and the rest
  /// waits here until somebody sees it.
  bool _away = false;
  final _waiting = <String, String>{};

  /// Listens while the app is on screen, and on a computer while it runs.
  void start() {
    if (_closed || _life != null) return;
    _life = AppLifecycleListener(
      onHide: () => whileHidden ? _away = true : _socket.stop(),
      onShow: () {
        _away = false;
        _socket.start();
        final waited = [..._waiting.values];
        _waiting.clear();
        waited.forEach(hear);
        // A sleeping device doesn't keep time.
        notifyListeners();
        _awaitTurn();
      },
    );
    _socket.start();
    _awaitTurn();
  }

  Future<WebSocket> _open() async {
    final host = hosts[_host % hosts.length];
    try {
      return await connect(Uri.parse('$host/world'.replaceFirst('http', 'ws')));
    } catch (_) {
      // Some networks block one of the names.
      _host++;
      rethrow;
    }
  }

  /// Takes in what the server sent.
  @visibleForTesting
  void hear(String text) {
    if (_closed) return;
    try {
      final said = jsonDecode(text);
      if (said case {'t': 'notices'} && final Map news) {
        _broughtNews = true;
        onNews?.call(news.cast<String, dynamic>());
        return;
      }
      if (_away) {
        // Only the last of a kind counts, and lightning is over by then.
        if (said case {'t': final String kind} when kind != 'strike') {
          _waiting[kind] = text;
        }
        return;
      }
      if (said case {'t': 'strike', 'at': final num at}) {
        struck.value = at.toInt();
      }
      if (said case {'t': 'house'} && final Map frame) {
        _arrange(frame['house']);
      }
      if (said case {'t': 'world'} && final Map frame) {
        message = RulerMessage.read(frame['message']);
        final summon = frame['summon'], was = _summoned?.id;
        _summoned = Summoned.read(summon);
        if (_summoned?.id != was) {
          unawaited(
            _summoned == null
                ? preferences.remove(_summonKey)
                : preferences.setString(_summonKey, jsonEncode(summon)),
          );
        }
        final planned = jsonEncode(frame['looks'] ?? const []);
        if (planned != (preferences.getString(_looksKey) ?? '[]')) {
          _planned = _sorted(LookDays.readAll(frame['looks']));
          unawaited(preferences.setString(_looksKey, planned));
          _awaitTurn();
        }
        final before = question;
        question = Question.read(frame['question']);
        // Not for every vote, which would write all day.
        if (question?.id != before?.id || question?.opened != before?.opened) {
          unawaited(
            preferences.setString(_questionKey, jsonEncode(frame['question'])),
          );
          _awaitTurn();
        }
        gates = OpenedGate.readAll(frame['gates']);
        final sky = jsonEncode(frame['sky']);
        if (sky != (preferences.getString(_skyKey) ?? 'null')) {
          _ruled = RuledSky.read(frame['sky']);
          unawaited(preferences.setString(_skyKey, sky));
          _awaitTurn();
        }
        notifyListeners();
      }
    } catch (caught) {
      logCaught('world', caught);
    }
  }

  void _arrange(Object? json) {
    final house = jsonEncode(json);
    if (house == (preferences.getString(_houseKey) ?? 'null')) return;
    unawaited(preferences.setString(_houseKey, house));
    _house = House.read(json) ?? House.plain;
    _awaitTurn();
    notifyListeners();
  }

  /// The ruler sent [house] from here, so it need not be heard of first.
  void arranged(House house) => _arrange(house.toJson());

  Future<void> saw(RulerMessage message) =>
      preferences.setString(_seenKey, message.id);

  @override
  void dispose() {
    _closed = true;
    _turn?.cancel();
    _life?.dispose();
    _socket.close();
    struck.dispose();
    super.dispose();
  }
}

/// How the world stands: the apps open now, and what the ruler put in them.
typedef WorldState = ({
  int apps,
  RulerMessage? message,
  Summoned? summoned,
  List<LookDays> looks,
  List<LookDays> market,
  RuledSky? sky,
  Question? question,
  List<OpenedGate> gates,
});

/// The ruler's hand on the world. The server takes it from the owner's
/// account only.
class Throne {
  const Throne(this.session);
  final AccountSession session;

  Future<WorldState> look() => _ask('GET');

  /// [texts] in every language of the app, to be read before they are sent.
  Future<List<Said>> translate(List<String> texts) async {
    final answer = await session.request(
      'POST',
      '/owner/world/translate',
      body: {'texts': texts, 'from': appLanguage.value.code},
    );
    return [for (final said in answer['said'] as List) Said.read(said)];
  }

  Future<WorldState> say({
    Said said = Said.none,
    Drawing? drawing,
    Finish finish = Finish.plain,
    required int hours,
  }) => _ask('POST', {
    ...said.toSend('text'),
    'drawing': ?drawing?.toJson(),
    if (!finish.empty) 'finish': finish.toJson(),
    'hours': hours,
  });

  Future<WorldState> takeBack() => _ask('DELETE');

  Future<WorldState> summon(SearchHit hit, {required int hours}) =>
      _ask('POST', {...showJson(hit), 'hours': hours}, _summon);

  Future<WorldState> release() => _ask('DELETE', null, _summon);

  static const _summon = '/owner/world/summon';

  /// Gives a look its days in every app.
  Future<WorldState> dress(LookDays days) =>
      _ask('POST', days.toJson(), '$_looks/${days.name}');

  Future<WorldState> undress(String name) =>
      _ask('DELETE', null, '$_looks/$name');

  static const _looks = '/owner/world/looks';

  /// Opens the street in every app with these [stalls], or changes it. The
  /// street comes last, so that nobody finds it half built.
  Future<WorldState> openStreet(Set<Stall> stalls, LookDays street) async {
    for (final stall in Stall.values) {
      await (stalls.contains(stall)
          ? dress(LookDays(stall.name, from: street.from, until: street.until))
          : undress(stall.name));
    }
    return dress(street);
  }

  /// Takes the street away, and then its stalls.
  Future<WorldState> closeStreet() async {
    var world = await undress(festivalName);
    for (final stall in Stall.values) {
      if (world.market.any((days) => days.name == stall.name)) {
        world = await undress(stall.name);
      }
    }
    return world;
  }

  /// Puts a sky over every app.
  Future<WorldState> rule(RuledSky sky) => _ask('POST', sky.toJson(), _sky);

  /// Gives every app its own sky back.
  Future<WorldState> letGo() => _ask('DELETE', null, _sky);

  /// The arrangement of every app now, and the ones before it, the last one
  /// first.
  Future<({House house, List<(int, House)> before})> arrangement() async {
    final answer = await session.request('GET', _house);
    return (
      house: House.read(answer['house']) ?? House.plain,
      before: [
        for (final kept in answer['before'] as List? ?? const [])
          if (kept case {'at': final num at, 'house': final Object? house})
            (at.toInt(), House.read(house) ?? House.plain),
      ],
    );
  }

  /// Arranges every app like [house].
  Future<void> arrange(House house) =>
      session.request('POST', _house, body: house.toJson());

  static const _house = '/owner/world/house';

  /// Lightning in every app at once.
  Future<WorldState> strike() => _ask('POST', const {}, '$_sky/strike');

  static const _sky = '/owner/world/sky';

  /// Asks everybody.
  Future<WorldState> ask(
    Said question,
    List<Answer> answers, {
    Finish finish = Finish.plain,
    required int hours,
  }) => _ask('POST', {
    ...question.toSend('text'),
    'answers': [for (final answer in answers) answer.toJson()],
    if (!finish.empty) 'finish': finish.toJson(),
    'hours': hours,
  }, _question);

  /// Takes the question back, with every vote.
  Future<WorldState> unask() => _ask('DELETE', null, _question);

  /// Opens the gate of an answer in every app and ends the vote.
  Future<WorldState> openGate(int answer) =>
      _ask('POST', {'answer': answer}, '$_question/open');

  /// Tells everybody who voted for [gate] that it is in the app now.
  Future<WorldState> ready(OpenedGate gate) =>
      _ask('POST', const {}, '$_gates/${gate.id}');

  Future<WorldState> forget(OpenedGate gate) =>
      _ask('DELETE', null, '$_gates/${gate.id}');

  static const _question = '/owner/world/question',
      _gates = '/owner/world/gates';

  /// What people wrote themselves, the last one first.
  Future<List<String>> wishes() async {
    final answer = await session.request('GET', '/owner/world/wishes');
    return [...(answer['wishes'] as List).whereType<String>()];
  }

  Future<WorldState> _ask(
    String method, [
    Json? body,
    String path = '/owner/world',
  ]) async {
    final world = await session.request(method, path, body: body);
    final planned = _sorted(LookDays.readAll(world['looks']));
    return (
      apps: number(world['apps']),
      message: RulerMessage.read(world['message']),
      summoned: Summoned.read(world['summon']),
      looks: planned.looks,
      market: planned.market,
      sky: RuledSky.read(world['sky']),
      question: Question.read(world['question']),
      gates: OpenedGate.readAll(world['gates']),
    );
  }
}
