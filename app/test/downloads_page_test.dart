import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:otakase/data/downloads.dart';
import 'package:otakase/data/models.dart';
import 'package:otakase/ui/components.dart';
import 'package:otakase/ui/downloads_page.dart';

import 'widget_test.dart' as fixture;

const show = Anime(id: 7, title: 'Frieren', episodes: 28);

DownloadItem episode(int n, {String state = 'done', bool old = false}) =>
    DownloadItem(
      id: 'anime:7:$n:sub',
      kind: 'anime',
      title: show.title,
      label: 'Episode $n',
      base: 'b$n',
      state: state,
      bytes: 200 << 20,
      total: 400 << 20,
      path: '/x/$n.mp4',
      error: state == 'failed' ? 'the server answered 503' : '',
      meta: old ? const {} : {'anime': show.toJson(), 'episode': n},
    );

Future<void> open(WidgetTester tester, List<DownloadItem> items) async {
  tester.view.physicalSize = const Size(412, 1400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final app = await fixture.services();
  app.downloads.items.addAll(items);
  await tester.pumpWidget(
    MaterialApp(home: DownloadsPage(services: app, isTV: false)),
  );
  await tester.pump(const Duration(seconds: 1));
  addTearDown(() => app.downloads.items.clear());
}

double top(WidgetTester tester, String text) =>
    tester.getTopLeft(find.text(text)).dy;

void main() {
  testWidgets('episodes stand under their show in order, a film alone', (
    tester,
  ) async {
    await open(tester, [
      episode(3),
      DownloadItem(
        id: 'title:movie:1:',
        kind: 'movie',
        title: 'Interstellar',
        label: '2014',
        base: 'f',
        state: 'done',
        bytes: 900 << 20,
        total: 900 << 20,
      ),
      episode(1),
    ]);
    expect(find.text('Frieren'), findsOneWidget);
    expect(find.text('Interstellar'), findsOneWidget);
    expect(top(tester, 'Frieren'), lessThan(top(tester, 'Episode 1')));
    expect(top(tester, 'Episode 1'), lessThan(top(tester, 'Episode 3')));
    expect(top(tester, 'Episode 3'), lessThan(top(tester, 'Interstellar')));
    // What the show takes up in all.
    expect(find.text('400.0 MB'), findsOneWidget);
    expect(find.byType(WatchedStamp), findsNWidgets(3));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a download from before episodes were kept stays with its show', (
    tester,
  ) async {
    await open(tester, [episode(1, old: true), episode(2, old: true)]);
    expect(find.text('Frieren'), findsOneWidget);
    expect(find.text('Episode 1'), findsOneWidget);
    expect(find.text('Episode 2'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a row says how far it is and what can be done', (tester) async {
    await open(tester, [
      episode(1, state: 'running'),
      episode(2, state: 'queued'),
      episode(3, state: 'failed'),
    ]);
    final part = tester.widget<Text>(find.text('50% of 400.0 MB'));
    expect(part.style!.color, sealGold);
    expect(find.text('Waiting'), findsOneWidget);
    expect(find.byTooltip('Cancel Episode 1'), findsOneWidget);
    expect(find.byTooltip('Pause Episode 1'), findsOneWidget);
    expect(find.byTooltip('Retry Episode 3'), findsOneWidget);
    expect(find.byTooltip('Delete Episode 3'), findsOneWidget);
    expect(find.byType(WatchedStamp), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a paused one shows how far it is, and goes on', (tester) async {
    await open(tester, [episode(1, state: 'paused')]);
    expect(find.textContaining('Paused'), findsOneWidget);
    expect(find.byTooltip('Resume Episode 1'), findsOneWidget);
    expect(find.byTooltip('Pause Episode 1'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
}
