import 'dart:io' show WebSocket, WebSocketException;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:otakase/core.dart';
import 'package:otakase/data/auth.dart';
import 'package:otakase/data/evening.dart';
import 'package:otakase/data/models.dart';
import 'package:otakase/data/red_thread.dart';
import 'package:otakase/data/store.dart';
import 'package:otakase/data/tv_remote.dart';
import 'package:otakase/data/trakt.dart';
import 'package:otakase/services.dart';
import 'package:otakase/ui/components.dart';
import 'package:otakase/ui/red_line.dart';
import 'package:otakase/ui/red_thread_page.dart';
import 'package:otakase/ui/red_thread_titles.dart';
import 'package:otakase/ui/red_thread_tv.dart';
import 'package:otakase/ui/remote_now_playing.dart';
import 'package:otakase/ui/theme.dart';
import 'package:otakase/ui/tv_remote_page.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'auth_test.dart' show MemoryTokens;
import 'site_fixture.dart'
    show SiteCatalog, art, loadArt, readShows, setUpView, shows;

const phone = Size(412, 915), tv = Size(1280, 720);
const guest = 'guest-phone', mark = 0xff3f6ea8;

/// A TV that is right here, on an Otakase that phones ask for its status.
class NearTV extends LanTransport {
  NearTV(this.tv);
  final TVRemote tv;
  bool old = false;
  @override
  Future<WebSocket> live(TVDevice tv, Map<String, String> headers) =>
      Future.error(const WebSocketException('not upgraded'));
  @override
  Future<Json> post(
    TVDevice device,
    String path,
    Json body, {
    String token = '',
    Duration connectTimeout = const Duration(seconds: 3),
  }) async {
    if (path == '/pair') {
      return {
        'id': device.id,
        'name': device.name,
        'token': 'token',
        'client': 'client of ${device.id}',
      };
    }
    if (path != '/command') return tv.liveStatus();
    final (code, answer) = old
        ? (400, <String, dynamic>{'error': 'Unknown control.'})
        : tv.control(body['action'] as String, body['args'] as Json);
    if (code >= 400) throw StateError('${answer['error']}');
    return answer;
  }
}

/// Shows a pairing code without opening a port.
class PairingTV extends TVRemote {
  PairingTV() : super(storage: MemoryTokens());
  @override
  Future<RemotePairCode> beginPair() async {
    code = RemotePairCode(
      const TVDevice(id: 'tv', name: 'TV', host: '192.168.1.20', port: 8654),
      '123456',
      DateTime(2027),
    );
    notifyListeners();
    return code!;
  }
}

ThreadCard card(int i) => ThreadCard(
  key: 'al:${shows[i].id}',
  name: shows[i].title,
  cover: shows[i].cover,
  facts: '2024, 12 episodes',
  start: {'anilist_id': shows[i].id, 'episode': 1, 'mode': 'sub'},
);

Json offered(List<int> titles) => {
  'cards': [for (final i in titles) card(i).toJson()],
  'last': true,
};

Future<AppServices> someone(TVRemote remote) async => AppServices(
  catalog: SiteCatalog(shows.first),
  store: AppStore(await SharedPreferences.getInstance()),
  core: CoreClient(),
  auth: AuthService(storage: MemoryTokens()),
  remoteControl: remote,
);

Future<void> settle(WidgetTester t, [int times = 4]) async {
  for (var i = 0; i < times; i++) {
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await t.pump(const Duration(milliseconds: 60));
  }
}

Future<void> show(WidgetTester t, Widget page, {required bool isTV}) async {
  await t.pumpWidget(
    art(
      AppLayout(
        isTV: isTV,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: buildOtakaseTheme(isTV: isTV),
          home: const Scaffold(body: Text('Home')),
        ),
      ),
    ),
  );
  Navigator.push(
    t.element(find.text('Home')),
    OtakaseRoute<void>(builder: (_) => page),
  ).ignore();
  await settle(t);
}

/// The phone page in front of a TV that this phone knows.
class Room {
  Room(this.services, this.tv, this.lan);
  final AppServices services;
  final TVRemote tv;
  final NearTV lan;
  RedThread get thread => tv.thread!;

  /// The other phone.
  (int, Json) guest(String what, [Json args = const {}]) =>
      tv.control('thread', {'who': 'guest-phone', 'do': what, ...args});

  void guestJoins(List<int> titles) {
    guest('join', {'name': 'Guest', 'mark': '月', 'color': mark});
    guest('offer', offered(titles));
  }
}

Future<Room> room(
  WidgetTester t, {
  List<int> titles = const [0, 1, 2],
  List<ThreadCard>? cards,
  List<String> tvs = const ['Living room'],
  RemotePairCode? scanned,
  bool old = false,
  bool plays = false,
  Size size = phone,
  double text = 1,
}) async {
  setUpView(t, size);
  if (text != 1) {
    t.platformDispatcher.textScaleFactorTestValue = text;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
  }
  final host = TVRemote(storage: MemoryTokens())
    ..name = 'Living room'
    ..openThread = (() async {})
    ..status = (() => {'has_player': plays})
    ..start = ((_, _, _, _) async {});
  final lan = NearTV(host)..old = old;
  final remote = TVRemote(storage: MemoryTokens(), transport: lan);
  final services = (await t.runAsync(() async {
    for (final (i, name) in tvs.indexed) {
      await remote.pair(
        TVDevice(
          id: 'tv-$i',
          name: name,
          host: '192.168.1.${20 + i}',
          port: 8654,
        ),
        '123456',
      );
    }
    return someone(remote);
  }))!;
  here = services;
  await show(
    t,
    RedThreadPage(
      services: services,
      pairCode: scanned,
      titles: (_) async => cards ?? [for (final i in titles) card(i)],
    ),
    isTV: false,
  );
  return Room(services, host, lan);
}

Finder button(String key) =>
    find.descendant(of: find.byKey(Key(key)), matching: find.byType(FocusBox));

/// The TV's page, with nobody there yet.
Future<(AppServices, PairingTV)> screen(
  WidgetTester t, {
  Size size = tv,
  bool asked = false,
}) async {
  setUpView(t, size, desktop: size != tv);
  final remote = PairingTV()..start = ((_, _, _, _) async {});
  final services = (await t.runAsync(() => someone(remote)))!;
  if (asked) {
    remote
      ..openThread = (() async {})
      ..beginThread().join(guest, name: 'Guest', mark: '月', color: mark);
  }
  await show(t, ThreadTVPage(services: services, asked: asked), isTV: true);
  return (services, remote);
}

void bothIn(RedThread thread, List<int> xykrils, List<int> guests) => thread
  ..join('first-phone', name: 'Xykril', mark: '狐', color: 0xffb0443a)
  ..join(guest, name: 'Guest', mark: '月', color: mark)
  ..offer('first-phone', [for (final i in xykrils) card(i)], last: true)
  ..offer(guest, [for (final i in guests) card(i)], last: true);

AppServices? here;

/// Closes the page and its connection before the test looks for timers.
void testRoom(String name, Future<void> Function(WidgetTester t) body) =>
    testWidgets(name, (t) async {
      await body(t);
      await t.pumpWidget(const SizedBox());
      await here?.remoteLink.value?.close();
      here = null;
      await t.pump(const Duration(seconds: 10));
    });

void main() {
  readShows();
  setUpAll(loadArt);
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testRoom('goes to the only TV, waits for the second phone, then shows '
      'the titles of both', (t) async {
    final r = await room(t);
    expect(find.text('Pick together'), findsOneWidget);
    expect(find.text('Waiting for the second phone'), findsOneWidget);
    expect(find.text('On Living room'), findsOneWidget);
    expect(r.thread.people.single.ready, isTrue);
    r.guestJoins([3]);
    await t.pump(const Duration(seconds: 2));
    await settle(t);
    expect(find.text('With Guest, on Living room'), findsOneWidget);
    expect(find.text(shows[0].title), findsOneWidget);
    expect(find.text('2024, 12 episodes, on your list'), findsOneWidget);
    expect(
      find.text('Swipe works too. Guest never sees your No.'),
      findsOneWidget,
    );
    expect(button('thread-back'), findsNothing);
  });

  testRoom('answers go to the TV and the next title comes at once', (t) async {
    final r = await room(t);
    r.guestJoins([3]);
    await t.pump(const Duration(seconds: 2));
    await settle(t);
    await t.tap(button('thread-yes'));
    await t.pump();
    expect(find.text(shows[3].title), findsOneWidget);
    expect(find.text("2024, 12 episodes, on Guest's list"), findsOneWidget);
    await settle(t);
    final me = r.thread.people.first;
    expect((me.at, me.yes.single.name), (1, shows[0].title));

    await t.drag(find.byKey(const Key('thread-card')), const Offset(-260, 0));
    await settle(t);
    expect((me.at, me.yes.length), (2, 1));
    expect(find.text(shows[1].title), findsOneWidget);

    await t.tap(button('thread-back'));
    await settle(t);
    expect(me.at, 1);
    expect(find.text(shows[3].title), findsOneWidget);
  });

  testRoom('an answer the TV did not get comes back', (t) async {
    final r = await room(t);
    r.guestJoins([3]);
    await t.pump(const Duration(seconds: 2));
    await settle(t);
    r.lan.old = true;
    await t.tap(button('thread-yes'));
    await settle(t);
    expect(find.text(shows[0].title), findsOneWidget);
    expect(
      find.text('Update Otakase on Living room to pick together there.'),
      findsOneWidget,
    );
  });

  testRoom('both yes ties it, and Play makes this phone the remote', (t) async {
    final r = await room(t);
    r.guestJoins([3]);
    r.guest('answer', {'key': card(0).key, 'yes': true});
    await t.pump(const Duration(seconds: 2));
    await settle(t);
    await t.tap(button('thread-yes'));
    await settle(t);
    expect(find.text("It's tied"), findsOneWidget);
    expect(find.byType(TiedCover), findsOneWidget);
    expect(
      find.textContaining('the first title', findRichText: true),
      findsOneWidget,
    );

    await t.tap(button('thread-more'));
    await settle(t);
    expect(find.text(shows[3].title), findsOneWidget);

    r.guest('answer', {'key': card(3).key, 'yes': true});
    await t.tap(button('thread-yes'));
    await settle(t);
    await t.tap(button('thread-play'));
    await settle(t, 8);
    expect(find.byType(RemoteNowPlaying), findsOneWidget);
    expect(find.byType(RedThreadPage), findsNothing);
    // It is the remote now, so it did not leave.
    expect(r.thread.people.length, 2);
  });

  testRoom('after the last title the yeses of one go round again', (t) async {
    final r = await room(t, titles: [0]);
    r.guestJoins([]);
    await t.pump(const Duration(seconds: 2));
    await settle(t);
    await t.tap(button('thread-yes'));
    await settle(t);
    expect(find.text('That was every title'), findsOneWidget);
    r.guest('answer', {'key': card(0).key, 'yes': false});
    await t.pump(const Duration(seconds: 2));
    await settle(t);
    expect(find.text('Nothing you both want yet'), findsOneWidget);
    await t.tap(button('thread-again'));
    await settle(t);
    expect(find.text(shows[0].title), findsOneWidget);
  });

  testRoom('leaving tells the TV, and closing there tells the phone', (
    t,
  ) async {
    final r = await room(t);
    r.guestJoins([3]);
    r.tv.endThread();
    await t.pump(const Duration(seconds: 2));
    await settle(t);
    expect(find.text('It was closed on Living room'), findsOneWidget);
    await t.tap(button('thread-retry'));
    await settle(t);
    expect(r.thread.people.single.ready, isTrue);
    await t.binding.handlePopRoute();
    await settle(t, 8);
    expect(r.thread.people, isEmpty);
  });

  testRoom('what plays on the TV is stopped only after a tap', (t) async {
    final r = await room(t, plays: true);
    expect(find.text('Something plays on Living room'), findsOneWidget);
    expect(r.tv.thread, isNull);
    await t.tap(button('thread-stop'));
    await settle(t);
    expect(find.text('Waiting for the second phone'), findsOneWidget);
  });

  testRoom('a TV on an older Otakase says so', (t) async {
    await room(t, old: true);
    expect(
      find.text('Update Otakase on Living room to pick together there.'),
      findsOneWidget,
    );
  });

  testRoom('with more TVs the person picks one, with none the search opens', (
    t,
  ) async {
    final r = await room(t, tvs: ['Living room', 'Bedroom']);
    expect(find.text('Which screen is yours?'), findsOneWidget);
    expect(r.tv.thread, isNull);
    await t.tap(find.byKey(const Key('thread-on-tv-1')));
    await settle(t);
    expect(r.thread.people.length, 1);
  });

  testRoom('the code on the TV goes straight there once it is known', (
    t,
  ) async {
    final code = RemotePairCode.fromUri(
      RemotePairCode(
        const TVDevice(id: 'tv-1', name: '', host: '192.168.1.21', port: 8654),
        '123456',
        DateTime(2027),
      ).qrTo('thread'),
    );
    final r = await room(t, tvs: ['A', 'B'], scanned: code);
    expect(r.services.remoteLink.value!.tv.id, 'tv-1');
    expect(r.thread.people.length, 1);
  });

  testRoom('and pairs first with one it does not know', (t) async {
    final code = RemotePairCode(
      const TVDevice(id: 'new', name: 'TV', host: '192.168.1.30', port: 8654),
      '123456',
      DateTime(2027),
    );
    final r = await room(t, tvs: [], scanned: code);
    expect(find.byType(TVRemotePage), findsOneWidget);
    await t.tap(find.text('Pair').last);
    await settle(t, 10);
    expect(find.byType(TVRemotePage), findsNothing);
    expect(r.thread.people.length, 1);
  });

  for (final (size, text) in [
    (const Size(360, 640), 1.0),
    (const Size(360, 640), 2.0),
    (const Size(800, 400), 1.0),
  ]) {
    testRoom('fits on $size with text x$text', (t) async {
      final r = await room(t, size: size, text: text);
      expect(t.takeException(), isNull);
      r.guestJoins([3]);
      await t.pump(const Duration(seconds: 2));
      await settle(t);
      expect(t.takeException(), isNull);
      r.guest('answer', {'key': card(0).key, 'yes': true});
      await t.tap(button('thread-yes'));
      await settle(t);
      expect(t.takeException(), isNull);
      expect(find.text("It's tied"), findsOneWidget);
    });
  }

  testRoom('the TV shows a code until two phones are there', (t) async {
    final (services, remote) = await screen(t);
    expect(find.text('Pick a title together'), findsOneWidget);
    expect(find.byType(QrImageView), findsOneWidget);
    expect(remote.code!.qrTo('thread').queryParameters['page'], 'thread');
    expect(services.awake.screen, isTrue);
    bothIn(remote.thread!, [0, 1], [2]);
    await settle(t);
    expect(find.byType(QrImageView), findsNothing);
    expect(remote.code, isNull);
    expect(find.text('Xykril'), findsOneWidget);
    expect(find.text('Guest'), findsOneWidget);
    expect(find.text('Say yes or no on your phones'), findsOneWidget);
    await t.binding.handlePopRoute();
    await settle(t, 8);
    expect(remote.thread, isNull);
    expect(services.awake.screen, isFalse);
  });

  testRoom('what each said yes to hangs on their side, and Play it has '
      'the focus once it is tied', (t) async {
    final (_, remote) = await screen(t);
    final thread = remote.thread!;
    bothIn(thread, [0, 1], [2]);
    thread.answer('first-phone', card(0).key, true);
    await settle(t);
    expect(
      find.bySemanticsLabel('Xykril said yes to ${shows[0].title}'),
      findsOneWidget,
    );
    expect(find.textContaining('said no'), findsNothing);
    thread.answer(guest, card(0).key, true);
    await settle(t);
    expect(find.text('You both want ${shows[0].title}'), findsOneWidget);
    expect(find.byType(GoldBow), findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.select);
    await settle(t);
    expect(find.text('Starting'), findsOneWidget);
  });

  testRoom('a page a phone opened goes when the last phone does', (t) async {
    final (_, remote) = await screen(t, asked: true);
    expect(find.text('Waiting for the second phone'), findsOneWidget);
    remote.thread!.leave(guest);
    await settle(t, 8);
    expect(find.byType(ThreadTVPage), findsNothing);
  });

  testRoom('it fits in a small window', (t) async {
    final (_, remote) = await screen(t, size: const Size(960, 600));
    expect(t.takeException(), isNull);
    final thread = remote.thread!;
    bothIn(thread, [0], [2]);
    thread
      ..answer('first-phone', card(0).key, true)
      ..answer(guest, card(0).key, true);
    await settle(t);
    expect(t.takeException(), isNull);
    expect(find.text('Play it'), findsOneWidget);
  });

  test('a title says when it is from and how long it takes', () {
    const film = MediaTitle(
      kind: 'movie',
      trakt: 5,
      title: 'Interstellar',
      year: 2014,
      runtime: 169,
    );
    expect(threadFacts(Dish.ofTitle(film)), '2014, 2 h 49 min');
    final show = Anime.fromJson({
      'id': 1,
      'title': {'english': 'A'},
      'episodes': 24,
      'duration': 24,
      'startDate': {'year': 2023},
      'status': 'FINISHED',
    });
    expect(threadFacts(Dish.ofAnime(show, 1)), '2023, 24 episodes');
  });
}
