import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:otakase/data/models.dart';
import 'package:otakase/data/red_thread.dart';
import 'package:otakase/data/tv_remote.dart';

import 'auth_test.dart' show MemoryTokens;

const anna = 'anna-phone', ben = 'ben-phone';

ThreadCard card(int id) => ThreadCard(
  key: 'al:$id',
  name: 'Title $id',
  cover: 'https://example.com/$id.jpg',
  facts: '2014, 12 episodes',
  start: {'anilist_id': id, 'episode': 1, 'mode': 'sub'},
);

/// Both are in, each with their own titles.
RedThread two(List<int> annas, List<int> bens, {List<int> popular = const []}) {
  final thread = RedThread()
    ..addPopular([for (final id in popular) card(id)])
    ..join(anna, name: 'Anna')
    ..join(ben, name: 'Ben')
    ..offer(anna, [for (final id in annas) card(id)], last: true);
  expect(thread.state, ThreadState.waiting);
  return thread..offer(ben, [for (final id in bens) card(id)], last: true);
}

List<String> deck(RedThread thread) => [
  for (final c in ThreadView(sent(thread), anna).cards) c.name,
];

/// What a phone gets, after the way over the network.
Json sent(RedThread thread) =>
    (jsonDecode(jsonEncode(thread.toJson())) as Map).cast<String, dynamic>();

void yes(RedThread thread, String who, int id) =>
    thread.answer(who, 'al:$id', true);
void no(RedThread thread, String who, int id) =>
    thread.answer(who, 'al:$id', false);

void main() {
  test('what both want to see comes first, then theirs in turns, then what '
      'is popular', () {
    final thread = two([1, 2, 3], [4, 3], popular: [2, 9, 8]);
    expect(thread.state, ThreadState.picking);
    expect(deck(thread), [
      'Title 3',
      'Title 1',
      'Title 4',
      'Title 2',
      'Title 9',
      'Title 8',
    ]);
    final cards = ThreadView(sent(thread), anna).cards;
    expect(cards[0].by, {anna, ben});
    expect(cards[1].by, {anna});
    expect(cards[2].by, {ben});
    expect(cards[4].by, isEmpty);
  });

  test('popular titles that come late still go to the end', () {
    final thread = two([1], []);
    expect(deck(thread), ['Title 1']);
    thread.addPopular([card(1), card(7)]);
    expect(deck(thread), ['Title 1', 'Title 7']);
  });

  test('with nothing on any list it waits for what is popular', () {
    final thread = two([], []);
    expect(thread.state, ThreadState.waiting);
    thread.addPopular([card(7)]);
    expect(thread.state, ThreadState.picking);
  });

  test('the same yes from both ties the thread, whoever was first', () {
    final thread = two([1, 2], [3]);
    yes(thread, anna, 1);
    yes(thread, anna, 3);
    expect(thread.tied, isNull);
    no(thread, ben, 1);
    expect(thread.tied, isNull);
    yes(thread, ben, 3);
    expect(thread.state, ThreadState.tied);
    expect(thread.tied!.key, 'al:3');
    final view = ThreadView(sent(thread), ben);
    expect(view.tied!.name, 'Title 3');
    expect(view.tied!.start, card(3).start);
    expect(view.count, 2);
    // Nobody can answer while it is tied.
    no(thread, anna, 2);
    expect(thread.people.first.at, 2);

    thread.keepLooking();
    expect(thread.state, ThreadState.picking);
    yes(thread, anna, 2);
    yes(thread, ben, 2);
    expect(thread.tied!.key, 'al:2');
  });

  test('a phone never hears who said no', () {
    final thread = two([1, 2], [3]);
    no(thread, anna, 1);
    final view = ThreadView(sent(thread), ben);
    expect(view.other!.at, 1);
    expect(jsonEncode(sent(thread)), isNot(contains('"no"')));
    expect(sent(thread)['people'], everyElement(isNot(contains('yes'))));
  });

  test('an answer that came twice counts once, and one can be taken back', () {
    final thread = two([1, 2], [3]);
    yes(thread, anna, 1);
    yes(thread, anna, 1);
    expect(thread.people.first.at, 1);
    thread.takeBack(anna);
    expect(thread.people.first.at, 0);
    yes(thread, ben, 1);
    expect(thread.tied, isNull);
    no(thread, anna, 1);
    thread.takeBack(anna);
    yes(thread, anna, 1);
    expect(thread.tied!.key, 'al:1');
  });

  test('after the last title what just one liked goes round again', () {
    final thread = two([1, 2], [3]);
    yes(thread, anna, 1);
    no(thread, anna, 3);
    no(thread, anna, 2);
    no(thread, ben, 1);
    expect(thread.state, ThreadState.picking);
    yes(thread, ben, 3);
    no(thread, ben, 2);
    expect(thread.state, ThreadState.over);
    expect(ThreadView(sent(thread), anna).again, 2);

    thread.again();
    expect(deck(thread), ['Title 1', 'Title 3']);
    yes(thread, anna, 1);
    yes(thread, ben, 1);
    expect(thread.tied!.key, 'al:1');
    expect(ThreadView(sent(thread), anna).count, 4);
  });

  test('phones get the titles between them and a few more', () {
    final thread = two([for (var i = 1; i <= 24; i++) i], []);
    for (var i = 1; i <= 3; i++) {
      no(thread, anna, i);
    }
    no(thread, ben, 1);
    final view = ThreadView(sent(thread), ben);
    expect(view.first, 1);
    expect(view.cards.length, 3 + RedThread.ahead - 1);
    expect(view.from(1).first.key, 'al:2');
    expect(ThreadView(sent(thread), anna).from(3).first.key, 'al:4');
    expect(view.titles, 24);
  });

  test('two people are enough, but one may come back', () {
    final thread = two([1, 2], [3]);
    expect(thread.taken, isTrue);
    expect(thread.join('cara-phone', name: 'Cara'), isFalse);
    yes(thread, anna, 1);
    // The app was closed in between: a new id, the same person.
    expect(thread.join('anna-again', name: 'Anna'), isTrue);
    yes(thread, ben, 1);
    expect(thread.tied!.key, 'al:1');
    final view = ThreadView(sent(thread..keepLooking()), 'anna-again');
    expect(view.mine!.at, 1);
    expect(view.cards.last.by, {'anna-again'});
  });

  test('when one leaves the other waits for somebody new', () {
    final thread = two([1, 2], [3]);
    yes(thread, anna, 1);
    thread.leave(ben);
    expect(thread.state, ThreadState.waiting);
    expect(thread.people.single.yes, isEmpty);
    thread
      ..join('cara-phone', name: 'Cara')
      ..offer('cara-phone', [card(2)], last: true);
    expect(thread.state, ThreadState.picking);
    expect(deck(thread), ['Title 2', 'Title 1']);
  });

  test('a list goes over in parts that fit in one control', () {
    final cards = [for (var i = 0; i < 24; i++) card(i)];
    final parts = threadParts(cards);
    expect(parts.length, greaterThan(1));
    expect([for (final p in parts) ...p].length, 24);
    for (final part in parts) {
      final control = jsonEncode({
        'seq': 1000,
        'action': 'thread',
        'args': {
          'who': 'x' * 43,
          'do': 'offer',
          'cards': [for (final c in part) c.toJson()],
          'last': false,
        },
      });
      expect(utf8.encode(control).length, lessThan(4096));
    }
    expect(threadParts(const []), [isEmpty]);
  });

  test('covers only come over https and long names are cut', () {
    final read = ThreadCard.fromJson({
      ...card(1).toJson(),
      'cover': 'file:///etc/passwd',
      'name': 'A' * 900,
    })!;
    expect(read.cover, isEmpty);
    expect(read.name.length, 160);
    expect(ThreadCard.fromJson({'key': 'x', 'name': 'y'}), isNull);
    expect(ThreadCard.fromJson('nothing'), isNull);
  });

  group('on a TV', () {
    late TVRemote tv;
    late List<Json> started;
    var opened = 0, playing = false;
    setUp(() {
      opened = 0;
      playing = false;
      started = [];
      tv = TVRemote(storage: MemoryTokens())
        ..status = (() => {'has_player': playing})
        ..openThread = (() async => opened++)
        ..start = ((id, episode, position, mode) async =>
            started.add({'id': id, 'episode': episode, 'mode': mode}));
    });
    (int, Json) tell(String who, String what, [Json args = const {}]) =>
        tv.control('thread', {'who': who, 'do': what, ...args});
    Json offer(List<int> ids) => {
      'cards': [for (final id in ids) card(id).toJson()],
      'last': true,
    };

    test('the first phone opens the page, both answer, one plays it', () async {
      expect(tell(anna, 'join', {'name': 'Anna', 'color': 1}).$1, 202);
      await pumpEventQueue();
      expect(opened, 1);
      tell(ben, 'join', {'name': 'Ben'});
      await pumpEventQueue();
      expect(opened, 1);
      expect(tell('somebody-else', 'join', {'name': 'Cara'}).$1, 409);
      tell(anna, 'offer', offer([1]));
      tell(ben, 'offer', offer([2]));
      final view = ThreadView.of(tv.liveStatus(), anna)!;
      expect(view.state, ThreadState.picking);
      expect(view.mine!.name, 'Anna');
      expect(view.other!.name, 'Ben');

      expect(tell(anna, 'play').$1, 409);
      tell(anna, 'answer', {'key': 'al:1', 'yes': true});
      tell(ben, 'answer', {'key': 'al:1', 'yes': true});
      expect(ThreadView.of(tv.liveStatus(), anna)!.tied!.name, 'Title 1');
      expect(tell(ben, 'play').$1, 202);
      expect(ThreadView.of(tv.liveStatus(), anna)!.starting, isTrue);
      // Both pressed it.
      expect(tell(anna, 'play').$1, 202);
      await pumpEventQueue();
      expect(started, [
        {'id': 1, 'episode': 1, 'mode': 'sub'},
      ]);
      tv.endThread();
      expect(ThreadView.of(tv.liveStatus(), anna), isNull);
      expect(tell(anna, 'more').$1, 409);
    });

    test('what plays there is only stopped when the phone says so', () {
      playing = true;
      final (code, answer) = tell(anna, 'join', {'name': 'Anna'});
      expect(code, 409);
      expect(answer['error'], RedThread.busy);
      expect(tv.thread, isNull);
      expect(tell(anna, 'join', {'name': 'Anna', 'stop': true}).$1, 202);
    });

    test('strange requests change nothing', () {
      expect(tell('short', 'join').$1, 400);
      expect(tell(anna, 'answer').$1, 409);
      tell(anna, 'join', {'name': 'A' * 200, 'mark': 'long mark'});
      expect(tv.thread!.people.single.name.length, lessThan(60));
      expect(tv.thread!.people.single.mark, isEmpty);
      expect(tell(anna, 'dance').$1, 400);
      tell(anna, 'offer', {
        'cards': [
          {...card(1).toJson(), 'start': <String, dynamic>{}},
          card(2).toJson(),
        ],
        'last': true,
      });
      expect(tv.thread!.people.single.offered.map((c) => c.key), ['al:2']);
      tv.openThread = null;
      tv.endThread();
      expect(tell(anna, 'join').$1, 409);
    });
  });
}
