// What an episode that came out leads to, and how a TV tells about it.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:otakase/data/episode_alerts.dart';
import 'package:otakase/data/sounds.dart';
import 'package:otakase/data/trakt.dart';
import 'package:otakase/ui/components.dart';
import 'package:otakase/ui/episode_out.dart';
import 'package:otakase/ui/show_page.dart';
import 'package:otakase/ui/theme.dart';

import 'cast_fixture.dart' show CastCore;
import 'cast_page_test.dart' show settle;
import 'site_fixture.dart' show art, loadArt, readShows, setUpView, shows;
import 'tv_fixture.dart';

late HomeRemote remote;
late HomeServices app;

Future<BuildContext> open(WidgetTester tester, {bool tv = false}) async {
  setUpView(tester, tv ? const Size(1280, 720) : const Size(412, 915));
  remote = HomeRemote({livingRoom: idle});
  app = await homeServices(remote, shows.first, core: CastCore());
  await tester.pumpWidget(
    art(
      MaterialApp(
        theme: buildOtakaseTheme(isTV: tv),
        builder: (_, child) => AppLayout(isTV: tv, child: child!),
        home: const Scaffold(body: Text('First')),
      ),
    ),
  );
  await settle(tester);
  return tester.element(find.text('First'));
}

Future<void> end(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await app.casting.value?.close();
  await app.remoteLink.value?.close();
  await tester.pump(const Duration(seconds: 6));
}

void main() {
  readShows();
  setUpAll(loadArt);
  setUp(
    () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('otakase/device'),
          (_) async => null,
        ),
  );

  testWidgets('a TV shows a card for a while, and keeps its focus', (
    tester,
  ) async {
    final heard = <String>[];
    Sounds.instance.output = (file, _) async => heard.add(file);
    addTearDown(() => Sounds.instance.output = null);
    final context = await open(tester, tv: true);
    final out = EpisodeOut.series(
      MediaTitle.fromJson({'kind': 'show', 'trakt': 7, 'title': 'Severance'}),
      2,
      1,
      0,
    );
    tellEpisodeOut(Overlay.of(context), out);
    await settle(tester);
    expect(find.text('Severance'), findsOneWidget);
    expect(find.text('S2 E1 is out'), findsOneWidget);
    expect(heard, ['news']);
    // Words over the pages get no yellow lines.
    expect(
      DefaultTextStyle.of(tester.element(find.text('Severance')))
          .style
          .decoration,
      isNot(TextDecoration.underline),
    );
    final card = tester.getRect(find.byType(EpisodeOutCard).first);
    expect(card.right, lessThanOrEqualTo(1280));
    await tester.pump(KageMotion.told);
    await settle(tester);
    expect(find.text('Severance'), findsNothing);
    await end(tester);
  });

  testWidgets('Play on TV in the notification starts it there', (tester) async {
    final context = await open(tester);
    app.controlTV(livingRoom);
    await answerEpisodeOut(
      context,
      app,
      what: 'tv',
      id: shows.first.id,
      number: 6,
    );
    await settle(tester);
    final sent = link.sent.toList(), args = link.args;
    expect(sent, contains('start'));
    expect((args['anilist_id'], args['episode']), (shows.first.id, 6));
    await end(tester);
  });

  testWidgets('pressing the notification itself opens the show', (
    tester,
  ) async {
    final context = await open(tester);
    // It ends once that page is left.
    unawaited(
      answerEpisodeOut(
        context,
        app,
        what: 'show',
        id: shows.first.id,
        number: 6,
      ),
    );
    await settle(tester);
    expect(find.byType(ShowPage), findsOneWidget);
    await end(tester);
  });
}

HomeLink get link => app.remoteLink.value! as HomeLink;
