import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:otakase/core.dart';
import 'package:otakase/data/models.dart';
import 'package:otakase/data/notices.dart';
import 'package:otakase/data/question.dart';
import 'package:otakase/data/world.dart';
import 'package:otakase/main.dart';
import 'package:otakase/services.dart';
import 'package:otakase/ui/ask_side.dart';
import 'package:otakase/ui/components.dart';
import 'package:otakase/ui/gate.dart';
import 'package:otakase/ui/home_question.dart';
import 'package:otakase/ui/ruler_powers.dart';
import 'package:otakase/ui/vote_page.dart';
import 'package:otakase/ui/vote_watch.dart';
import 'package:otakase/ui/wishes_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'search_test.dart' show codePoints;
import 'site_fixture.dart';
import 'world_test.dart' show FakeSession, hold, nowhere, room, said, shut;

int days(int count) =>
    DateTime.now().add(Duration(days: count)).millisecondsSinceEpoch;

/// A question as the server sends it. The last of its answers is people's
/// own.
Json question({
  String id = 'q1',
  String text = 'What should I build next?',
  List<int> votes = const [0, 0, 0, 0],
  int? until,
  int? opened,
}) => {
  'id': id,
  'text': text,
  'answers': [
    for (final (kanji, name) in const [
      ('漫', 'Manga'),
      ('速', 'Faster downloads'),
      ('色', 'Other colours'),
      ('賞', 'Badges for finishing'),
      ('友', 'Watch with friends'),
    ].take(votes.length - 1))
      <String, Object>{'kanji': kanji, 'name': name},
    <String, Object>{'kanji': '他', 'name': 'Something else', 'own': true},
  ],
  'votes': votes,
  'until': until ?? days(2),
  'opened': ?opened,
};

Json gate({bool ready = false, int? until}) => {
  'id': 'q1',
  'answer': 0,
  'kanji': '漫',
  'name': 'Manga',
  'ready': ready,
  'at': 1,
  'until': until ?? days(7),
};

/// The app of somebody who gets [asked]. What they vote ends up in [votes],
/// and the server answers with [counted], or throws it.
Future<AppServices> open(
  WidgetTester tester, {
  Size size = const Size(412, 915),
  bool tv = false,
  bool desktop = false,
  Json? asked,
  List<Json>? votes,
  Object counted = const [102, 57, 36, 17],
}) async {
  setUpView(tester, size, desktop: desktop);
  noticesEnabled = true;
  addTearDown(() => noticesEnabled = false);
  final app = await services(shows.first);
  final question = asked ?? _question;
  app.world = World(
    app.store.preferences,
    connect: nowhere,
    cast: (vote) async {
      votes?.add(vote);
      if (counted is! List<int>) throw counted;
      return {
        'question': {...question, 'votes': counted},
      };
    },
  );
  app.discord.initialized = true;
  app.world.hear(said(null, question: question));
  await tester.pumpWidget(art(OtakaseApp(services: app, isTV: tv)));
  await tester.pumpAndSettle();
  return app;
}

final _question = question();

Finder keyed(String key) => find.byKey(Key(key));

Future<void> tap(WidgetTester tester, String key) async {
  // A field that was just typed in scrolls to its caret first.
  await tester.pumpAndSettle();
  if (keyed(key).hitTestable().evaluate().isEmpty) {
    await tester.ensureVisible(keyed(key));
    await tester.pumpAndSettle();
  }
  await tester.tap(keyed(key));
  await tester.pumpAndSettle();
}

Future<void> settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  readShows();
  setUpAll(loadArt);

  group('the data', () {
    late SharedPreferences preferences;
    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      preferences = await SharedPreferences.getInstance();
    });

    World world({String? account, List<Json>? votes}) {
      final world = World(
        preferences,
        connect: nowhere,
        account: () => account,
        cast: (vote) async {
          votes?.add(vote);
          return {
            'question': question(votes: const [3, 1, 0, 0]),
          };
        },
      );
      addTearDown(world.dispose);
      return world;
    }

    test('a question stays for the next start and until its time is over', () {
      world().hear(said(null, question: question()));
      expect(world().asked?.text, 'What should I build next?');
      expect(world().asked?.answers.last.own, isTrue);

      final late = world()
        ..hear(said(null, question: question(until: days(-1))));
      expect(late.asked, isNull);
      expect(late.question, isNotNull);
      late.hear(said(null, question: question(opened: 1)));
      expect(late.asked, isNull);
      late.hear(said(null));
      expect(late.question, isNull);
      expect(world().asked, isNull);
    });

    test('a question that this app cannot show is not there', () {
      for (final broken in [
        {...question(), 'answers': const []},
        {
          ...question(),
          'votes': const [1],
        },
        {
          ...question(),
          'answers': const [
            {'name': 'No gate'},
            {'name': 'No gate'},
          ],
        },
        'nonsense',
      ]) {
        expect((world()..hear(said(null, question: broken))).asked, isNull);
      }
    });

    test('a vote is kept with the counts that came back', () async {
      final votes = <Json>[];
      final here = world(votes: votes)..hear(said(null, question: question()));
      expect(here.pickedFor('q1'), isNull);
      await here.vote(3, wish: 'A sleep timer');
      expect(votes.single, containsPair('wish', 'A sleep timer'));
      expect(here.asked?.votes, [3, 1, 0, 0]);
      expect(here.pickedFor('q1'), 3);
      expect(world().pickedFor('q1'), 3);
      expect(here.pickedFor('q2'), isNull);

      here.hear(said(null, question: question(until: days(-1))));
      await expectLater(
        here.vote(0),
        throwsA(
          isA<StateError>().having(errorMessage, 'says', contains('over')),
        ),
      );
      expect(votes, hasLength(1));
    });

    test('an account has one name on all devices, and another one for every '
        'question', () async {
      final votes = <Json>[];
      for (final id in ['q1', 'q2']) {
        for (final account in [
          'mikan-4815',
          'mikan-4815',
          'yuzu',
          null,
          null,
        ]) {
          final here = world(account: account, votes: votes)
            ..hear(said(null, question: question(id: id)));
          await here.vote(0);
        }
      }
      final names = [for (final vote in votes) '${vote['voter']}'];
      final [mine, again, yours, guest, still, mineNext, _, _, guestNext, _] =
          names;
      expect(again, mine);
      expect({mine, yours, guest, mineNext}, hasLength(4));
      expect(still, guest);
      expect(guestNext, guest);
      for (final name in names) {
        // What the server takes.
        expect(name, matches(RegExp(r'^[\w-]{20,64}$')));
        // A short account name can turn up in a random one by chance.
        expect(name, isNot(contains('mikan-4815')));
      }
    });

    test('an opened gate is news once, and that it is ready only for those '
        'who voted for it', () async {
      final here = world()..hear(said(null, gates: [gate()]));
      expect(here.unseenGate?.name, 'Manga');
      await here.sawGate(here.unseenGate!);
      expect(here.unseenGate, isNull);
      here.hear(said(null, gates: [gate(ready: true)]));
      expect(here.unseenGate, isNull);

      here.hear(said(null, question: question()));
      await here.vote(0);
      here.hear(said(null, gates: [gate(ready: true, until: days(-1))]));
      expect(here.unseenGate, isNull);
      here.hear(said(null, gates: [gate(ready: true)]));
      expect(here.unseenGate?.ready, isTrue);
      await here.sawGate(here.unseenGate!);
      expect(here.unseenGate, isNull);
    });

    test('gates open as wide as their share of the most votes', () {
      final asked = Question.read(question(votes: const [100, 50, 0, 50]))!;
      expect(asked.voters, 200);
      expect(asked.percent(0), 50);
      expect(asked.wide(0), lessThan(1));
      expect(asked.wide(1), asked.wide(0) / 2);
      expect(asked.wide(2), 0);
      expect(Question.read(question())!.wide(0), 0);
    });

    test('a kanji follows the name of an answer', () {
      for (final (name, kanji) in [
        ('Manga', '漫'),
        ('TV remote', '電'),
        ('Other colours', '色'),
        ('More languages', '言'),
        ('More', '多'),
        ('Something else', '他'),
        ('Xyz', null),
        ('', null),
      ]) {
        expect(kanjiFor(name), kanji, reason: name);
      }
    });
  });

  test('every kanji of a gate is in the font that draws it', () async {
    final covered = codePoints(
      await rootBundle.load('assets/fonts/NotoSerifJP.ttf'),
    );
    for (final kanji in [
      ...gateKanji.keys,
      ...plainGates,
      ownGate,
      wishKanji,
    ]) {
      expect(covered, contains(kanji.runes.single), reason: kanji);
    }
    expect(covered, contains(Power.ask.kanji.runes.single));
  });

  group('everybody', () {
    for (final (name, size, tv, desktop) in const [
      ('a phone', Size(412, 915), false, false),
      ('a TV', Size(1280, 720), true, false),
      ('a computer', Size(1280, 800), true, true),
    ]) {
      testWidgets('$name shows the question on Home, takes a vote and shows '
          'how the gates stand', (tester) async {
        final votes = <Json>[];
        final app = await open(
          tester,
          size: size,
          tv: tv,
          desktop: desktop,
          votes: votes,
        );
        expect(find.text('What should I build next?'), findsOneWidget);
        expect(keyed('answered-question'), findsNothing);

        await tap(tester, 'answer-question');
        expect(find.byType(VotePage), findsOneWidget);
        expect(find.textContaining('%'), findsNothing);
        expect(find.textContaining('Nobody sees'), findsOneWidget);

        await tap(tester, 'gate-0');
        expect(votes.single['answer'], 0);
        expect(find.byType(VoteStamp), findsOneWidget);
        expect(find.text('48%'), findsOneWidget);
        expect(find.textContaining('212 people answered'), findsOneWidget);

        // Anybody can think again.
        await tap(tester, 'gate-1');
        expect(votes.last['answer'], 1);
        expect(votes.last['voter'], votes.first['voter']);

        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(keyed('answer-question'), findsNothing);
        expect(
          find.descendant(
            of: keyed('answered-question'),
            matching: find.textContaining('Faster downloads'),
          ),
          findsOneWidget,
        );
        await tap(tester, 'answered-question');
        expect(find.text('48%'), findsOneWidget);
        await shut(tester, app);
      });
    }

    testWidgets('a TV answers with nothing but the remote', (tester) async {
      final votes = <Json>[];
      final app = await open(
        tester,
        size: const Size(1280, 720),
        tv: true,
        votes: votes,
      );
      Future<void> press(LogicalKeyboardKey key) async {
        await tester.sendKeyEvent(key);
        await tester.pumpAndSettle();
      }

      await press(LogicalKeyboardKey.select);
      expect(find.byType(VotePage), findsOneWidget);
      await press(LogicalKeyboardKey.arrowRight);
      await press(LogicalKeyboardKey.arrowRight);
      await press(LogicalKeyboardKey.select);
      expect(votes.single['answer'], 2);
      await shut(tester, app);
    });

    testWidgets('what they want themselves is written down', (tester) async {
      final votes = <Json>[];
      final app = await open(tester, votes: votes);
      await tap(tester, 'answer-question');
      await tap(tester, 'gate-3');
      expect(votes, isEmpty);
      AppButton send() => tester.widget(keyed('send-wish'));
      expect(send().onPressed, isNull);

      // Back leads to the gates, with the words kept.
      await tester.enterText(keyed('wish'), '  A sleep timer ');
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(keyed('wish'), findsNothing);
      await tap(tester, 'gate-3');
      await tap(tester, 'send-wish');
      expect(votes.single['answer'], 3);
      expect(votes.single['wish'], 'A sleep timer');
      expect(find.byType(VoteStamp), findsOneWidget);
      await shut(tester, app);
    });

    testWidgets('a vote that did not get through takes its stamp off', (
      tester,
    ) async {
      final app = await open(
        tester,
        counted: const CoreFailure('409', 'This vote is over.'),
      );
      await tap(tester, 'answer-question');
      await tap(tester, 'gate-0');
      expect(find.byType(VoteStamp), findsNothing);
      expect(find.text('This vote is over.'), findsOneWidget);
      expect(find.textContaining('%'), findsNothing);
      expect(app.world.pickedFor('q1'), isNull);
      await shut(tester, app);
    });

    testWidgets('the page goes when the question is taken back', (
      tester,
    ) async {
      final app = await open(tester);
      await tap(tester, 'answer-question');
      app.world.hear(said(null));
      await tester.pumpAndSettle();
      expect(find.byType(VotePage), findsNothing);
      expect(find.byType(QuestionCard), findsNothing);
      await shut(tester, app);
    });

    testWidgets('new counts move the gates of those who voted', (tester) async {
      final app = await open(tester);
      await tap(tester, 'answer-question');
      Gate first() => tester.widget(
        find.descendant(of: keyed('gate-1'), matching: find.byType(Gate)),
      );
      app.world.hear(said(null, question: question(votes: const [4, 2, 0, 0])));
      await tester.pumpAndSettle();
      expect(first().open, 0);
      await tap(tester, 'gate-0');
      final before = first().open;
      app.world.hear(
        said(null, question: question(votes: const [100, 100, 0, 0])),
      );
      await tester.pumpAndSettle();
      expect(first().open, greaterThan(before));
      await shut(tester, app);
    });

    testWidgets('a gate that opens comes over every page, and once more when '
        'it is ready', (tester) async {
      final app = await open(tester);
      await tap(tester, 'answer-question');
      await tap(tester, 'gate-0');
      Future<void> close() async {
        await tester.pump(const Duration(seconds: 1));
        await tap(tester, 'ruler-close');
      }

      app.world.hear(
        said(null, question: question(opened: 0), gates: [gate()]),
      );
      await tester.pumpAndSettle();
      expect(find.text('Next up: Manga'), findsOneWidget);
      expect(find.byType(VotePage), findsNothing);
      await close();
      expect(find.text('Next up: Manga'), findsNothing);
      expect(keyed('answered-question'), findsNothing);

      app.world.hear(
        said(null, question: question(opened: 0), gates: [gate(ready: true)]),
      );
      await tester.pumpAndSettle();
      expect(find.text('Ready now: Manga'), findsOneWidget);
      expect(find.text('You voted for this.'), findsOneWidget);
      await close();
      app.world.hear(said(null, gates: [gate(ready: true)]));
      await tester.pumpAndSettle();
      expect(keyed('ruler-close'), findsNothing);
      await shut(tester, app);
    });

    testWidgets('the longest question with the most answers fits every '
        'screen, with large text too', (tester) async {
      final long = question(
        text:
            'Which of these should be in the app by the end of next summer, '
            'and what is wrong?',
        votes: const [0, 0, 0, 0, 0, 0],
      );
      for (final (size, tv, desktop, scale) in const [
        (Size(360, 640), false, false, 1.0),
        (Size(360, 640), false, false, 2.0),
        (Size(740, 360), false, false, 1.0),
        (Size(960, 540), true, false, 1.0),
        (Size(1280, 720), true, false, 1.3),
        (Size(960, 600), true, true, 1.0),
      ]) {
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        final app = await open(
          tester,
          size: size,
          tv: tv,
          desktop: desktop,
          asked: long,
          counted: const [102, 57, 36, 17, 9, 0],
        );
        final reason = '$size x$scale';
        expect(tester.takeException(), isNull, reason: reason);
        await tap(tester, 'answer-question');
        await tap(tester, 'gate-5');
        if (tv) await tap(tester, 'wish');
        await tester.enterText(keyed('wish'), 'W' * wishLetters);
        await tap(tester, 'send-wish');
        expect(find.byType(VoteStamp), findsOneWidget, reason: reason);
        expect(tester.takeException(), isNull, reason: reason);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: reason);
        app.world.hear(said(null, gates: [gate()]));
        await tester.pumpAndSettle();
        expect(find.text('Next up: Manga'), findsOneWidget, reason: reason);
        await shut(tester, app);
      }
      tester.platformDispatcher.clearTextScaleFactorTestValue();
    });
  });

  group('the ruler', () {
    /// Asks what to build, with three answers of which one has no name.
    Future<FakeSession> ask(WidgetTester tester) async {
      final owner = await room(tester);
      await tap(tester, 'power-ask');
      await tester.enterText(
        keyed('ask-question'),
        ' What should I build next? ',
      );
      await tester.enterText(keyed('ask-name-0'), 'Manga');
      await tester.enterText(keyed('ask-name-2'), 'Naps');
      await settle(tester);
      return owner;
    }

    testWidgets('asks with a gate for every answer that has a name', (
      tester,
    ) async {
      final owner = await ask(tester);
      expect(find.text('Gates without a name stay out.'), findsOneWidget);
      Finder on(int gate, String kanji) => find.descendant(
        of: keyed('ask-gate-$gate'),
        matching: find.byWidgetPredicate(
          (widget) => widget is Gate && widget.kanji == kanji,
        ),
      );
      expect(on(0, '漫'), findsOneWidget);
      expect(on(2, '三'), findsOneWidget);
      await tap(tester, 'ask-gate-2');
      await tap(tester, 'kanji-夜');
      expect(on(2, '夜'), findsOneWidget);

      await tester.ensureVisible(keyed('ask-hold'));
      await settle(tester);
      await hold(tester, keyed('ask-hold'), const Duration(seconds: 2));
      expect(owner.asked.last.$1, 'POST');
      expect(owner.asked.last.$2, '/owner/world/question');
      expect(owner.asked.last.$3, {
        'text': 'What should I build next?',
        'answers': [
          {'kanji': '漫', 'name': 'Manga'},
          {'kanji': '夜', 'name': 'Naps'},
          {'kanji': '他', 'name': 'Something else', 'own': true},
        ],
        'hours': 72,
      });
      await settle(tester);
      expect(find.byType(AskPage), findsNothing);
      expect(find.text('apps have your question'), findsOneWidget);
    });

    testWidgets('can only ask a question with two answers, and keeps a draft', (
      tester,
    ) async {
      final owner = await room(tester);
      await tap(tester, 'power-ask');
      Future<void> tryIt() async {
        // The translations are asked for once nobody types.
        await tester.pump(const Duration(seconds: 1));
        await tester.pump();
        await tester.ensureVisible(keyed('ask-hold'));
        await settle(tester);
        await hold(tester, keyed('ask-hold'), const Duration(seconds: 2));
      }

      await tester.enterText(keyed('ask-question'), 'Tea or coffee?');
      await tap(tester, 'ask-own');
      expect(find.text('Something else'), findsNothing);
      await tester.enterText(keyed('ask-name-0'), 'Tea');
      await tryIt();
      expect(find.byType(AskPage), findsOneWidget);

      await tester.binding.handlePopRoute();
      await settle(tester);
      await tap(tester, 'power-ask');
      expect(
        tester.widget<TextField>(keyed('ask-question')).controller!.text,
        'Tea or coffee?',
      );
      await tap(tester, 'ask-remove-2');
      expect(keyed('ask-remove-0'), findsNothing);
      for (var i = 0; i < 4; i++) {
        await tap(tester, 'ask-add');
      }
      expect(keyed('ask-gate-5'), findsOneWidget);
      expect(find.text('No more than 6 gates'), findsOneWidget);

      await tester.enterText(keyed('ask-name-5'), 'Coffee');
      owner.failure = const CoreFailure('500', 'Not now.');
      await tryIt();
      expect(find.text('Not now.'), findsOneWidget);
      owner.failure = null;
      await tryIt();
      expect(find.byType(AskPage), findsNothing);
      expect(
        (owner.question!['answers'] as List).map((a) => (a as Map)['name']),
        ['Tea', 'Coffee'],
      );
    });

    testWidgets('sends everything in the other language too, as corrected', (
      tester,
    ) async {
      final owner = FakeSession()
        ..lithuanian.addAll({
          'Tea or coffee?': 'Arbata ar kava?',
          'Tea': 'Arbata',
          'Coffee': 'Kava',
          'Something else': 'Kitkas',
        });
      await room(tester, owner: owner);
      await tap(tester, 'power-ask');
      await tester.enterText(keyed('ask-question'), 'Tea or coffee?');
      await tester.enterText(keyed('ask-name-0'), 'Tea');
      await tester.enterText(keyed('ask-name-1'), 'Coffee');
      await tester.pump(const Duration(seconds: 1));
      await settle(tester);
      expect(find.text('Arbata ar kava?'), findsOneWidget);
      final other = find.widgetWithText(TextField, 'Kitkas');
      await tester.ensureVisible(other);
      await tester.enterText(other, 'Kas nors kita');
      await tester.ensureVisible(keyed('ask-hold'));
      await settle(tester);
      await hold(tester, keyed('ask-hold'), const Duration(seconds: 2));
      expect(find.byType(AskPage), findsNothing);
      final sent = owner.asked.last.$3 as Map;
      expect(sent['said'], {'en': 'Tea or coffee?', 'lt': 'Arbata ar kava?'});
      expect(
        [for (final Map answer in sent['answers'] as List) answer['said']],
        [
          {'en': 'Tea', 'lt': 'Arbata'},
          {'en': 'Coffee', 'lt': 'Kava'},
          {'en': 'Something else', 'lt': 'Kas nors kita'},
        ],
      );
    });

    testWidgets('watches the votes come in and opens a gate for everybody', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      final world = World(
        await SharedPreferences.getInstance(),
        connect: nowhere,
      );
      addTearDown(world.dispose);
      final owner = FakeSession()..question = question();
      await room(tester, owner: owner, world: world);
      expect(find.textContaining('Until'), findsOneWidget);
      await tap(tester, 'power-ask');
      expect(find.byType(VoteWatch), findsOneWidget);
      expect(find.text('people answered'), findsOneWidget);
      expect(keyed('read-wishes'), findsNothing);

      owner.question = question(votes: const [5, 2, 0, 1]);
      world.hear(said(null, question: owner.question));
      await settle(tester);
      expect(
        find.descendant(of: find.byType(VoteWatch), matching: find.text('5')),
        findsOneWidget,
      );
      expect(find.text('Read 1 wish'), findsOneWidget);

      // A tap is not enough.
      await tap(tester, 'watch-gate-0');
      expect(owner.question!['opened'], isNull);
      await hold(tester, keyed('watch-gate-0'), const Duration(seconds: 2));
      expect(owner.asked.last.$2, '/owner/world/question/open');
      expect(owner.asked.last.$3, {'answer': 0});
      expect(find.text('Next up: Manga'), findsOneWidget);
      expect(keyed('take-back-question'), findsNothing);
      await hold(tester, keyed('watch-gate-1'), const Duration(seconds: 2));
      expect(owner.question!['opened'], 0);

      await tap(tester, 'watch-done');
      await tap(tester, 'power-ask');
      expect(find.byType(AskPage), findsOneWidget);
      expect(find.text('Opened 25 Dec'), findsOneWidget);
      await tap(tester, 'gate-ready-q1');
      await tester.tap(find.text('Not yet'));
      await tester.pumpAndSettle();
      expect(owner.gates.single['ready'], isFalse);
      await tap(tester, 'gate-ready-q1');
      await tester.tap(find.text('Tell them'));
      await tester.pumpAndSettle();
      expect(owner.gates.single['ready'], isTrue);
      expect(find.text('In the app'), findsOneWidget);
      await tap(tester, 'gate-forget-q1');
      expect(owner.gates, isEmpty);
      expect(find.text('In the app'), findsNothing);
    });

    testWidgets('takes a question back only when sure', (tester) async {
      final owner = FakeSession()..question = question();
      await room(tester, owner: owner);
      await tap(tester, 'power-ask');
      await tap(tester, 'take-back-question');
      await tester.tap(find.text('Keep it'));
      await tester.pumpAndSettle();
      expect(owner.question, isNotNull);
      await tap(tester, 'take-back-question');
      await tester.tap(find.text('Take it back').last);
      await tester.pumpAndSettle();
      expect(owner.question, isNull);
      expect(find.byType(VoteWatch), findsNothing);
      expect(find.byType(Powers), findsOneWidget);
    });

    testWidgets('reads the wishes, and can try again when they do not come', (
      tester,
    ) async {
      final owner = FakeSession()
        ..question = question(votes: const [0, 0, 0, 2])
        ..wishes.addAll(['A sleep timer', 'Bigger letters on TV']);
      await room(tester, owner: owner);
      await tap(tester, 'power-ask');
      owner.failure = const CoreFailure('500', 'Not now.');
      await tap(tester, 'read-wishes');
      expect(find.text('Not now.'), findsOneWidget);
      owner.failure = null;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(find.text('2 wishes'), findsOneWidget);
      expect(find.text('A sleep timer'), findsOneWidget);
    });

    testWidgets('all of it fits every screen, with large text too', (
      tester,
    ) async {
      for (final (size, desktop, scale) in const [
        (Size(360, 640), false, 1.0),
        (Size(360, 640), false, 2.0),
        (Size(740, 360), false, 1.0),
        (Size(960, 600), true, 1.0),
        (Size(960, 600), true, 1.3),
        (Size(1440, 900), true, 1.0),
      ]) {
        final reason = '$size x$scale';
        final owner = FakeSession()
          ..wishes.addAll(['W' * wishLetters, 'A sleep timer', 'i']);
        await room(
          tester,
          size: size,
          desktop: desktop,
          scale: scale,
          owner: owner,
        );
        await tap(tester, 'power-ask');
        await tester.enterText(keyed('ask-question'), 'W' * questionLetters);
        for (var i = 0; i < 2; i++) {
          await tap(tester, 'ask-add');
        }
        await tester.enterText(keyed('ask-name-0'), 'W' * answerLetters);
        await settle(tester);
        expect(tester.takeException(), isNull, reason: reason);
        await tap(tester, 'ask-gate-0');
        expect(tester.takeException(), isNull, reason: reason);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        // The translations are asked for once nobody types.
        await tester.pump(const Duration(seconds: 1));
        await tester.ensureVisible(keyed('ask-hold'));
        await settle(tester);
        await hold(tester, keyed('ask-hold'), const Duration(seconds: 2));
        expect(find.byType(AskPage), findsNothing, reason: reason);

        await tester.pumpWidget(const SizedBox());
        owner.question = question(
          text: 'W' * questionLetters,
          votes: const [1020, 570, 36, 17, 9, 3],
        );
        await room(
          tester,
          size: size,
          desktop: desktop,
          scale: scale,
          owner: owner,
        );
        await tap(tester, 'power-ask');
        expect(tester.takeException(), isNull, reason: reason);
        await tap(tester, 'read-wishes');
        expect(find.byType(WishesPage), findsOneWidget, reason: reason);
        expect(tester.takeException(), isNull, reason: reason);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        await tester.ensureVisible(keyed('watch-gate-1'));
        await settle(tester);
        await hold(tester, keyed('watch-gate-1'), const Duration(seconds: 2));
        expect(find.text('Next up: Faster downloads'), findsOneWidget);
        expect(tester.takeException(), isNull, reason: reason);
        await tester.pumpWidget(const SizedBox());
      }
    });
  });
}
