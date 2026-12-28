import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:otakase/data/continuation.dart';
import 'package:otakase/data/downloads.dart';
import 'package:otakase/data/models.dart';
import 'package:otakase/data/tv_remote.dart';
import 'package:otakase/desktop/popups.dart';
import 'package:otakase/main.dart';
import 'package:otakase/player/cast_session.dart';
import 'package:otakase/services.dart';
import 'package:otakase/ui/components.dart';
import 'package:otakase/ui/downloads_page.dart';
import 'package:otakase/ui/note_pile.dart';
import 'package:otakase/ui/notices_page.dart';
import 'package:otakase/ui/pile_notes.dart';
import 'package:otakase/ui/playing_card.dart';
import 'package:otakase/ui/show_page.dart';

import 'accessibility_test.dart' show check;
import 'auth_test.dart' show MemoryTokens;
import 'goldens/screens_golden_test.dart' show settle;
import 'notices_test.dart' show FakePopups;
import 'cast_fixture.dart' show tv;
import 'site_fixture.dart';

/// A TV that this phone controls, without a network.
class PretendTV extends RemoteLink {
  PretendTV([String name = 'Living room TV'])
    : super(
        TVRemote(storage: MemoryTokens()),
        TVDevice(id: 'tv1', name: name, host: '', port: 0),
        findTVs: () async => [],
      ) {
    state = LinkState.live;
  }
  final asked = <String>[];

  void play(Anime anime, int episode) => says({
    'has_player': true,
    'playing': true,
    'title': anime.title,
    'episode': episode,
    'episodes': 28,
    'cover': anime.cover,
    'position': 797,
    'duration': 1440,
  });

  void says(Json now) {
    status = now;
    notifyListeners();
  }

  @override
  Future<void> send(String action, {Json args = const {}}) async {
    asked.add(action);
    says({...status, 'playing': action != 'pause'});
  }
}

DownloadItem file(int episode, {double done = .41, String state = 'running'}) =>
    DownloadItem(
      id: 'show:$episode',
      kind: 'show',
      title: 'Severance',
      label: 'S1E$episode',
      base: '',
      state: state,
      parts: (done * 100).round(),
      partsTotal: 100,
    );

extension PileApp on AppServices {
  void tellDownloads(List<DownloadItem> items) {
    downloads.items
      ..clear()
      ..addAll(items);
    // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
    downloads.notifyListeners();
  }

  /// An episode of [anime] came out [ago].
  void airs(Anime anime, int episode, {Duration ago = Duration.zero}) =>
      episodeAlerts.watch([
        UpcomingEpisode(
          anime,
          episode,
          DateTime.now().subtract(ago).millisecondsSinceEpoch ~/ 1000,
        ),
      ], on: true);

  void tellNotices(List<Json> list) {
    notices.load(list);
    // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
    notices.notifyListeners();
  }
}

Json message(String id, {Json? action}) => {
  'id': id,
  'title': 'Title $id',
  'text': 'Text $id',
  'at': DateTime.now()
      .subtract(const Duration(hours: 5))
      .millisecondsSinceEpoch,
  'expires': DateTime.now().add(const Duration(days: 9)).millisecondsSinceEpoch,
  'action': ?action,
};

Future<AppServices> open(
  WidgetTester tester, {
  Size size = const Size(412, 915),
  double text = 1,
}) async {
  setUpView(tester, size);
  final popups = SystemPopups.instance;
  SystemPopups.instance = FakePopups();
  addTearDown(() => SystemPopups.instance = popups);
  tester.platformDispatcher.textScaleFactorTestValue = text;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  final app = await services(shows.first);
  await app.store.set('EpisodeAlerts', true);
  await tester.pumpWidget(art(OtakaseApp(services: app, isTV: false)));
  await settle(tester);
  return app;
}

/// The names of the cards from the front to the back.
List<String> pile(WidgetTester tester) {
  final cards = find.byType(PileCard).evaluate().toList()
    ..sort((a, b) => b.size!.width.compareTo(a.size!.width));
  return [for (final c in cards) (c.widget as PileCard).title];
}

Future<void> swipe(WidgetTester tester, Offset by) async {
  final box = tester.getRect(find.byType(NotePile));
  await tester.dragFrom(box.bottomCenter - const Offset(60, 38), by);
  await settle(tester);
}

const up = Offset(0, -80), aside = Offset(260, 0);

void main() {
  readShows();
  setUpAll(loadArt);
  final show = shows[1];

  testWidgets('everything new lies in one pile, what plays on top', (
    tester,
  ) async {
    final app = await open(tester);
    expect(find.byType(PileCard), findsNothing);
    app
      ..airs(show, 6)
      ..tellNotices([
        message('n1'),
        message('n2', action: {'kind': 'update'}),
      ])
      ..tellDownloads([file(4)]);
    await settle(tester);
    expect(pile(tester), [show.title, 'Title n1', 'Severance']);
    expect(find.text('Episode 6 is out'), findsOneWidget);

    final tv = PretendTV();
    addTearDown(tv.close);
    app.remoteLink.value = tv;
    await settle(tester);
    expect(find.byType(TVCard), findsNothing);
    tv.play(shows[2], 7);
    await settle(tester);
    expect(pile(tester).first, shows[2].title);
    expect(find.text('Living room TV'), findsOneWidget);
    await check(tester);
    await tester.tap(find.byKey(const Key('remote-mini-play')));
    expect(tv.asked, ['pause']);

    // It can't be cleared; a new one behind it can.
    await swipe(tester, aside);
    expect(pile(tester).first, shows[2].title);
    await swipe(tester, up);
    expect(pile(tester).first, show.title);
    await swipe(tester, aside);
    expect(pile(tester).first, 'Title n1');
    expect(find.text('Episode 6 is out'), findsNothing);
    tv.says({});
    await settle(tester);
    expect(pile(tester), ['Title n1', 'Severance']);

    // The bell still has it, and as new.
    expect(find.byKey(const Key('more-dot')), findsOneWidget);
    final hold = await tester.startGesture(tester.getCenter(find.text('MORE')));
    await tester.pump(const Duration(milliseconds: 600));
    await settle(tester);
    await hold.moveTo(
      tester.getCenter(find.byKey(const ValueKey('tab-book-notices'))),
    );
    await tester.pump();
    await hold.up();
    await settle(tester);
    expect(find.byType(NoticesPage), findsOneWidget);
    expect(find.text('Episode 6 is out'), findsOneWidget);
    expect(find.text('New'), findsOneWidget);
    expect(find.textContaining('Earlier'), findsNothing);
    await tester.binding.handlePopRoute();
    await settle(tester);
    // What was read there is no news any more.
    expect(find.byKey(const Key('notice-dot')), findsNothing);
    expect(pile(tester), ['Severance']);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('what is cast lies on top too, and stays', (tester) async {
    final app = await open(tester);
    app.airs(show, 6);
    final cast = CastSession(app, tv)
      ..anime = shows[2]
      ..episode = 7;
    app.casting.value = cast;
    await settle(tester);
    expect(pile(tester), [shows[2].title, show.title]);
    expect(find.text('Living room TV'), findsOneWidget);
    await swipe(tester, aside);
    expect(pile(tester).first, shows[2].title);
    unawaited(cast.close());
    await settle(tester);
    expect(pile(tester), [show.title]);
    await check(tester);
    // No core answers here, so closing gives up on it after a while.
    await tester.pump(const Duration(seconds: 6));
  });

  testWidgets('a cleared card stays away after a restart', (tester) async {
    final app = await open(tester);
    app.airs(show, 6);
    await settle(tester);
    await swipe(tester, aside);
    expect(find.byType(PileCard), findsNothing);
    final again = Pile(app, onUpdate: () {}, onStopTrying: () {});
    addTearDown(again.dispose);
    expect(again.notes, isEmpty);
    app.airs(show, 7);
    expect(again.notes.map((n) => n.headline), [
      'Episode 7 of ${show.title} is out',
    ]);
    // Watched on this phone: no news either.
    await app.store.markWatched(show, 7, true);
    expect(again.notes, isEmpty);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a new episode opens its show', (tester) async {
    final app = await open(tester);
    app.airs(show, 6);
    await settle(tester);
    await tester.tap(find.text('Episode 6 is out'));
    await settle(tester);
    expect(find.byType(ShowPage), findsOneWidget);
    await tester.binding.handlePopRoute();
    await settle(tester);
    expect(find.byType(PileCard), findsNothing);
    expect(app.episodeAlerts.unread, 0);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('downloads share one card until they are saved', (tester) async {
    final app = await open(tester);
    app.tellDownloads([file(4), file(5, state: 'queued', done: 0)]);
    await settle(tester);
    expect(find.text('Saving, 1 more'), findsOneWidget);
    expect(find.text('41%'), findsOneWidget);
    app.tellDownloads([file(4, state: 'done'), file(5, done: .2)]);
    await settle(tester);
    expect(find.text('Saving'), findsOneWidget);
    expect(find.text(', S1E5'), findsOneWidget);
    app.tellDownloads([file(4, state: 'done'), file(5, state: 'done')]);
    await settle(tester);
    expect(find.text('2 downloads'), findsOneWidget);
    expect(find.text('Saved for offline'), findsOneWidget);
    await tester.tap(find.byKey(const Key('pile-saves')));
    await settle(tester);
    expect(find.byType(DownloadsPage), findsOneWidget);
    await tester.binding.handlePopRoute();
    await settle(tester);
    expect(find.byType(PileCard), findsNothing);

    // Cleared while it runs, it goes on without the card.
    app.tellDownloads([file(6)]);
    await settle(tester);
    await swipe(tester, aside);
    expect(app.downloads.items.single.running, isTrue);
    app.tellDownloads([file(6, done: .8)]);
    await settle(tester);
    expect(find.byType(PileCard), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the end of a page stays clear of the pile', (tester) async {
    final app = await open(tester);
    double end() =>
        tester.widget<PageInsets>(find.byType(PageInsets).first).bottom;
    final before = end();
    app.tellDownloads([file(4)]);
    await settle(tester);
    expect(end(), before + 86);
    app.airs(show, 6);
    await settle(tester);
    expect(end(), before + 95);
    await tester.pumpWidget(const SizedBox());
  });

  for (final (text, size) in [
    (1.0, const Size(360, 740)),
    (2.0, const Size(360, 740)),
    (1.0, const Size(800, 360)),
  ]) {
    testWidgets('the cards fit $size at ${text}x text', (tester) async {
      final app = await open(tester, size: size, text: text);
      final tv = PretendTV('The big screen in the living room')
        ..play(
          Anime(id: 5, title: 'A very long name that no phone has room for'),
          112,
        );
      addTearDown(tv.close);
      app
        ..airs(show, 112)
        ..tellNotices([message('n1')])
        ..tellDownloads([file(4)])
        ..remoteLink.value = tv;
      await settle(tester);
      final tail = find.textContaining(
        text > 1
            ? 'Ep 112, '
            : size.width < 400
            ? 'ep 112'
            : 'episode 112',
      );
      expect(tail, findsOneWidget);
      for (var i = 0; i < 4; i++) {
        await swipe(tester, up);
        expect(tester.takeException(), isNull);
      }
      expect(tail, findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });
  }
}
