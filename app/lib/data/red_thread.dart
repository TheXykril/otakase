import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import 'models.dart';

/// A title the two can say yes or no to.
class ThreadCard {
  const ThreadCard({
    required this.key,
    required this.name,
    this.cover = '',
    this.facts = '',
    required this.start,
    this.by = const {},
  });
  final String key, name, cover;

  /// "2014, 2 h 49 min".
  final String facts;

  /// What a TV starts it from, as the phone remote sends it.
  final Json start;

  /// The people whose list it comes from; nobody's when it is just popular.
  final Set<String> by;

  ThreadCard of(Set<String> people) => ThreadCard(
    key: key,
    name: name,
    cover: cover,
    facts: facts,
    start: start,
    by: people,
  );

  Json toJson() => {
    'key': key,
    'name': name,
    'cover': cover,
    'facts': facts,
    'start': start,
    if (by.isNotEmpty) 'by': [...by],
  };

  static ThreadCard? fromJson(Object? json) {
    if (json is! Map) return null;
    final j = json.cast<String, dynamic>();
    final start = j['start'];
    String text(String field, int most) =>
        String.fromCharCodes('${j[field] ?? ''}'.trim().runes.take(most));
    final key = text('key', 80), name = text('name', 160);
    if (key.isEmpty || name.isEmpty || start is! Map) return null;
    final cover = text('cover', 400);
    return ThreadCard(
      key: key,
      name: name,
      cover: cover.startsWith('https://') ? cover : '',
      facts: text('facts', 80),
      start: start.cast<String, dynamic>(),
      by: {...(j['by'] as List? ?? const []).whereType<String>()},
    );
  }
}

/// One of the two, with a phone in hand.
class ThreadPerson {
  ThreadPerson(this.id, {this.name = '', this.mark = '', this.color = 0});
  String id, name, mark;
  int color;

  /// How many titles this person has answered.
  int at = 0;

  /// Whether the phone has sent all it had to offer.
  bool ready = false;
  final offered = <ThreadCard>[];

  /// The titles this person said yes to, the last one at the end.
  final yes = <ThreadCard>[];
}

enum ThreadState {
  /// For the second phone, or for what is on their lists.
  waiting,
  picking,

  /// Both said yes to the same title.
  tied,

  /// Both went through every title without one in common.
  over,
}

/// Two people pick one title: each answers alone on their own phone, and the
/// TV or computer between them holds the answers until two agree.
class RedThread extends ChangeNotifier {
  final people = <ThreadPerson>[];
  List<ThreadCard> _deck = const [], _popular = const [];

  /// What both said yes to last, until they keep looking.
  ThreadCard? get tied => _tied;
  ThreadCard? _tied;

  /// How many titles it took, with the rounds before this one.
  int get titles => _before + people.fold(0, (most, p) => math.max(most, p.at));
  int _before = 0;

  /// The most one person puts in, and the most popular ones after them.
  static const offers = 24, fill = 30;

  /// What a phone hears that would stop what plays there.
  static const busy = 'Something plays there right now.';

  bool get _full => people.length == 2 && people.every((p) => p.ready);

  /// Whether a third phone would be one too many.
  bool get taken => people.length == 2;

  ThreadState get state {
    if (_tied != null) return ThreadState.tied;
    if (!_full || _deck.isEmpty) return ThreadState.waiting;
    return people.every((p) => p.at >= _deck.length)
        ? ThreadState.over
        : ThreadState.picking;
  }

  /// A person comes in, or comes back. False when two others are at it.
  bool join(String id, {String name = '', String mark = '', int color = 0}) {
    bool same(ThreadPerson p) =>
        p.name == name && p.mark == mark && p.color == color;
    var person = people.where((p) => p.id == id).firstOrNull;
    // The app was closed in between and has a new id.
    if (person == null && people.length == 2) {
      person = people.where(same).firstOrNull;
      if (person == null) return false;
      for (final card in _deck) {
        if (card.by.remove(person.id)) card.by.add(id);
      }
    }
    if (person == null) people.add(person = ThreadPerson(id));
    person
      ..id = id
      ..name = name
      ..mark = mark
      ..color = color;
    notifyListeners();
    return true;
  }

  /// Titles from the list of [who], in one or more parts. The [last] one
  /// says that nothing more comes.
  void offer(String who, List<ThreadCard> cards, {required bool last}) {
    final person = _person(who);
    if (person == null || person.ready) return;
    final known = {for (final c in person.offered) c.key};
    for (final card in cards) {
      if (person.offered.length < offers && known.add(card.key)) {
        person.offered.add(card);
      }
    }
    person.ready = last;
    if (_full) _deal();
    notifyListeners();
  }

  /// What is popular now, for when their own lists are through.
  void addPopular(List<ThreadCard> cards) {
    _popular = cards;
    if (_full && _tied == null) {
      final known = {for (final c in _deck) c.key};
      _deck = [
        ..._deck,
        for (final c in cards.take(fill))
          if (known.add(c.key)) c.of({}),
      ];
    }
    notifyListeners();
  }

  /// First what both have on their lists, then theirs in turns, then what is
  /// popular.
  void _deal() {
    final [a, b] = people;
    final ofB = {for (final c in b.offered) c.key};
    final both = {
      for (final c in a.offered)
        if (ofB.contains(c.key)) c.key,
    };
    final mine = a.offered.where((c) => !both.contains(c.key)).toList();
    final yours = b.offered.where((c) => !both.contains(c.key)).toList();
    final known = <String>{};
    _deck = [
      for (final c in a.offered)
        if (both.contains(c.key)) c.of({a.id, b.id}),
      for (var i = 0; i < math.max(mine.length, yours.length); i++) ...[
        if (i < mine.length) mine[i].of({a.id}),
        if (i < yours.length) yours[i].of({b.id}),
      ],
      for (final c in _popular.take(fill)) c.of({}),
    ].where((c) => known.add(c.key)).toList();
    _before = 0;
    for (final p in people) {
      p.at = 0;
      p.yes.clear();
    }
  }

  /// [who] answers the title with [key], the next one for them.
  void answer(String who, String key, bool yes) {
    final person = _person(who);
    if (person == null || _tied != null || state != ThreadState.picking) return;
    final card = _deck.elementAtOrNull(person.at);
    // A phone that sent the same answer twice.
    if (card == null || card.key != key) return;
    person.at++;
    if (yes) {
      person.yes.add(card);
      final other = people.firstWhere((p) => p != person);
      if (other.yes.any((c) => c.key == key)) {
        _tied = card;
        _count = _before + person.at;
      }
    }
    notifyListeners();
  }

  int _count = 0;

  /// [who] takes the last answer back.
  void takeBack(String who) {
    final person = _person(who);
    if (person == null || _tied != null || person.at == 0) return;
    final card = _deck[--person.at];
    person.yes.removeWhere((c) => c.key == card.key);
    notifyListeners();
  }

  /// The TV looks for what was tied, to play it.
  bool get starting => _starting;
  bool _starting = false;
  set starting(bool now) {
    if (_starting == now) return;
    _starting = now;
    notifyListeners();
  }

  void keepLooking() {
    if (_tied == null) return;
    _tied = null;
    notifyListeners();
  }

  /// What just one of them liked, for another round.
  List<ThreadCard> get close {
    final [a, b] = people;
    final liked = {...a.yes.map((c) => c.key), ...b.yes.map((c) => c.key)};
    return [
      for (final c in _deck)
        if (liked.contains(c.key) &&
            !(a.yes.any((y) => y.key == c.key) &&
                b.yes.any((y) => y.key == c.key)))
          c,
    ];
  }

  void again() {
    if (state != ThreadState.over || close.isEmpty) return;
    final next = close;
    _before += _deck.length;
    _deck = next;
    for (final p in people) {
      p.at = 0;
      p.yes.clear();
    }
    notifyListeners();
  }

  void leave(String who) {
    final person = _person(who);
    if (person == null) return;
    people.remove(person);
    _deck = const [];
    _tied = null;
    for (final p in people) {
      p.at = 0;
      p.yes.clear();
    }
    notifyListeners();
  }

  ThreadPerson? _person(String id) =>
      people.where((p) => p.id == id).firstOrNull;

  /// How many cards past the one in hand a phone has ready.
  static const ahead = 6;

  /// What both phones get. Who said no to what is not in it, only how far
  /// each of them is.
  Json toJson() {
    final now = state;
    final first = people.fold(
      _deck.length,
      (least, p) => math.min(least, p.at),
    );
    final until = people.fold(0, (most, p) => math.max(most, p.at)) + ahead;
    return {
      'state': now.name,
      'people': [
        for (final p in people)
          {
            'id': p.id,
            'name': p.name,
            'mark': p.mark,
            'color': p.color,
            'at': p.at,
            'ready': p.ready,
          },
      ],
      'titles': _deck.length,
      if (now == ThreadState.picking) ...{
        'first': first,
        'cards': [for (final c in _deck.take(until).skip(first)) c.toJson()],
      },
      if (_tied case final card?) ...{
        'tied': card.toJson(),
        'count': _count,
        if (_starting) 'starting': true,
      },
      if (now == ThreadState.over) 'again': close.length,
    };
  }
}

/// What a phone reads of a [RedThread], from the side of [me].
class ThreadView {
  ThreadView(Json json, this.me)
    : state =
          ThreadState.values.asNameMap()[json['state']] ?? ThreadState.waiting,
      people = [
        for (final p in (json['people'] as List? ?? const []).whereType<Map>())
          ThreadPerson(
              '${p['id'] ?? ''}',
              name: '${p['name'] ?? ''}',
              mark: '${p['mark'] ?? ''}',
              color: number(p['color']),
            )
            ..at = number(p['at'])
            ..ready = p['ready'] == true,
      ],
      titles = number(json['titles']),
      first = number(json['first']),
      cards = [
        for (final c in json['cards'] as List? ?? const [])
          ?ThreadCard.fromJson(c),
      ],
      tied = ThreadCard.fromJson(json['tied']),
      count = number(json['count']),
      starting = json['starting'] == true,
      again = number(json['again']);

  /// The thread in what a TV tells, or null when it has none.
  static ThreadView? of(Json status, String me) => switch (status['thread']) {
    final Map thread => ThreadView(thread.cast<String, dynamic>(), me),
    _ => null,
  };

  /// How long a phone goes by its own count while an answer is on its way.
  static const settles = Duration(milliseconds: 2500);
  final String me;
  final ThreadState state;
  final List<ThreadPerson> people;
  final int titles, first, count, again;
  final List<ThreadCard> cards;
  final ThreadCard? tied;
  final bool starting;

  ThreadPerson? get mine => people.where((p) => p.id == me).firstOrNull;
  ThreadPerson? get other => people.where((p) => p.id != me).firstOrNull;

  /// The titles from number [at] on, as far as they are here.
  List<ThreadCard> from(int at) => cards.skip(math.max(0, at - first)).toList();
}

/// [cards] in parts that each fit in one control of the phone remote.
List<List<ThreadCard>> threadParts(List<ThreadCard> cards, {int most = 3200}) {
  final parts = <List<ThreadCard>>[[]];
  var size = 0;
  for (final card in cards) {
    final own = utf8.encode(jsonEncode(card.toJson())).length + 1;
    if (own > most) continue;
    if (size + own > most) {
      parts.add([]);
      size = 0;
    }
    parts.last.add(card);
    size += own;
  }
  return parts;
}
