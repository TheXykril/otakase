import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:ui';

import 'package:crypto/crypto.dart' show sha256;
import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'account.dart' show AccountSession, accountHosts;
import 'app_log.dart';
import 'live_socket.dart';
import 'models.dart';
import 'question.dart';
import 'search.dart' show SearchHit;
import 'trakt.dart' show MediaTitle;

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
    this.text = '',
    this.drawing,
    this.until = 0,
  });

  /// Null for one without words or a drawing.
  static RulerMessage? read(Object? json) {
    if (json is! Map || json['id'] is! String) return null;
    final message = RulerMessage(
      id: json['id'] as String,
      text: json['text'] as String? ?? '',
      drawing: Drawing.read(json['drawing']),
      until: number(json['until']),
    );
    return message.empty ? null : message;
  }

  final String id, text;
  final Drawing? drawing;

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
    final hit = switch (json) {
      {'anime': final Map anime} => SearchHit.anime(
        Anime.fromJson(anime.cast<String, dynamic>()),
      ),
      {'title': final Map title} => SearchHit.title(
        MediaTitle.fromJson(title.cast<String, dynamic>()),
      ),
      _ => null,
    };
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
  const LookDays(this.name, {required this.from, required this.until});

  /// Null for what holds no days.
  static LookDays? read(Object? json) => switch (json) {
    {
      'name': final String name,
      'from': final num from,
      'until': final num until,
    }
        when until > from =>
      LookDays(name, from: from.toInt(), until: until.toInt()),
    _ => null,
  };

  static List<LookDays> readAll(Object? json) => [
    if (json is List)
      for (final look in json) ?read(look),
  ];

  final String name;
  final int from, until;

  Json toJson() => {'name': name, 'from': from, 'until': until};
}

/// This app's place in the world: it hears what the ruler does.
class World extends ChangeNotifier {
  World(
    this.preferences, {
    this.connect = liveSocket,
    this.hosts = accountHosts,
    this.cast,
    this.account,
  });
  final SharedPreferences preferences;
  final LiveConnect connect;
  final List<String> hosts;

  /// Sends a vote to the server and gives its answer back.
  final Future<Json> Function(Json vote)? cast;

  /// The Otakase account signed in here, so that one person with three
  /// devices has one vote.
  final String? Function()? account;
  static const _seenKey = 'World.seen',
      _summonKey = 'World.summon',
      _looksKey = 'World.looks',
      _questionKey = 'World.question',
      _votesKey = 'World.votes',
      _voterKey = 'World.voter',
      _gatesKey = 'World.gates';

  late final _socket = KeptSocket(
    open: _open,
    onText: hear,
    onChanged: () {},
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
  late List<LookDays> looks = LookDays.readAll(_kept(_looksKey));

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
    for (final days in looks) {
      if (days.from <= now &&
          now < days.until &&
          (on == null || days.from >= on.from)) {
        on = days;
      }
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
      for (final days in looks) ...[days.from, days.until],
      ?question?.until,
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
    if (asked == null) throw StateError('This vote is over.');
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

  /// Listens while the app is on screen.
  void start() {
    if (_closed || _life != null) return;
    _life = AppLifecycleListener(
      onHide: _socket.stop,
      onShow: () {
        _socket.start();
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
      if (jsonDecode(text) case {'t': 'world'} && final Map frame) {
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
          looks = LookDays.readAll(frame['looks']);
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
        notifyListeners();
      }
    } catch (caught) {
      logCaught('world', caught);
    }
  }

  Future<void> saw(RulerMessage message) =>
      preferences.setString(_seenKey, message.id);

  @override
  void dispose() {
    _closed = true;
    _turn?.cancel();
    _life?.dispose();
    _socket.close();
    super.dispose();
  }
}

/// How the world stands: the apps open now, and what the ruler put in them.
typedef WorldState = ({
  int apps,
  RulerMessage? message,
  Summoned? summoned,
  List<LookDays> looks,
  Question? question,
  List<OpenedGate> gates,
});

/// The ruler's hand on the world. The server takes it from the owner's
/// account only.
class Throne {
  const Throne(this.session);
  final AccountSession session;

  Future<WorldState> look() => _ask('GET');

  Future<WorldState> say({
    String text = '',
    Drawing? drawing,
    required int hours,
  }) => _ask('POST', {
    'text': text,
    'drawing': ?drawing?.toJson(),
    'hours': hours,
  });

  Future<WorldState> takeBack() => _ask('DELETE');

  Future<WorldState> summon(SearchHit hit, {required int hours}) =>
      _ask('POST', {
        if (hit.anime case final anime?)
          'anime': anime.toJson()
            ..remove('streamingEpisodes')
            ..remove('synonyms')
        else
          'title': hit.title!.toJson(),
        'hours': hours,
      }, _summon);

  Future<WorldState> release() => _ask('DELETE', null, _summon);

  static const _summon = '/owner/world/summon';

  /// Gives a look its days in every app.
  Future<WorldState> dress(LookDays days) =>
      _ask('POST', days.toJson(), '$_looks/${days.name}');

  Future<WorldState> undress(String name) =>
      _ask('DELETE', null, '$_looks/$name');

  static const _looks = '/owner/world/looks';

  /// Asks everybody.
  Future<WorldState> ask(
    String question,
    List<Answer> answers, {
    required int hours,
  }) => _ask('POST', {
    'text': question,
    'answers': [for (final answer in answers) answer.toJson()],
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
    return (
      apps: number(world['apps']),
      message: RulerMessage.read(world['message']),
      summoned: Summoned.read(world['summon']),
      looks: LookDays.readAll(world['looks']),
      question: Question.read(world['question']),
      gates: OpenedGate.readAll(world['gates']),
    );
  }
}
