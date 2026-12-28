import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:otakase/data/connection.dart';
import 'package:otakase/ui/components.dart';

void main() {
  testWidgets(
    'says offline after a missed request, and looks until it is back',
    (tester) async {
      var there = false, looks = 0;
      final connection = Connection(
        look: () async {
          looks++;
          return there;
        },
      )..watch();
      final said = <bool>[];
      connection.addListener(() => said.add(connection.offline));
      connection.missed();
      await tester.pump();
      expect(said, [true]);
      // Slower and slower, half a minute at most.
      await tester.pump(const Duration(minutes: 2));
      expect(looks, inInclusiveRange(5, 9));
      expect(said, [true]);
      there = true;
      await tester.pump(const Duration(seconds: 31));
      expect(said, [true, false]);
      final before = looks;
      await tester.pump(const Duration(minutes: 5));
      expect(looks, before);
      connection.dispose();
    },
  );

  testWidgets('one service that is down is not a missing connection', (
    tester,
  ) async {
    final connection = Connection(look: () async => true)..watch();
    connection.missed();
    await tester.pump();
    expect(connection.offline, isFalse);
  });

  testWidgets('an answer that arrives ends it at once', (tester) async {
    final connection = Connection(look: () async => false)..watch();
    connection.missed();
    await tester.pump();
    expect(connection.offline, isTrue);
    connection.reached();
    // A timer left behind would fail the test at its end.
    expect(connection.offline, isFalse);
  });

  group('what is said about the internet', () {
    late Connection connection;
    late ConnectionNews news;
    late List<String> said;
    var there = false;
    Future<void> start(WidgetTester tester) async {
      there = false;
      said = [];
      connection = Connection(look: () async => there)..watch();
      news = ConnectionNews(
        connection,
        (gone) => said.add(gone ? 'gone' : 'back'),
      );
    }

    void end() {
      news.dispose();
      connection.dispose();
    }

    testWidgets('both ways while the app is open', (tester) async {
      await start(tester);
      connection.missed();
      await tester.pump();
      expect(said, ['gone']);
      connection.reached();
      expect(said, ['gone', 'back']);
      end();
    });

    testWidgets('only that it is back after the background', (tester) async {
      await start(tester);
      news.left();
      connection.missed();
      await tester.pump();
      news.cameBack();
      expect(said, isEmpty);
      connection.reached();
      expect(said, ['back']);
      end();
    });

    testWidgets('only that it is back when the first request fails', (
      tester,
    ) async {
      await start(tester);
      news.left();
      news.cameBack();
      connection.missed();
      await tester.pump();
      expect(said, isEmpty);
      connection.reached();
      expect(said, ['back']);
      // From then on a loss is news again.
      await tester.pump(const Duration(seconds: 11));
      connection.missed();
      await tester.pump();
      expect(said, ['back', 'gone']);
      end();
    });

    testWidgets('it waits for the app when it is back before', (tester) async {
      await start(tester);
      news.left();
      connection.missed();
      await tester.pump();
      connection.reached();
      expect(said, isEmpty);
      news.cameBack();
      expect(said, ['back']);
      end();
    });
  });

  testWidgets('a page that failed loads again when the internet is back', (
    tester,
  ) async {
    var there = false, loads = 0;
    final connection = Connection(look: () async => there)..watch();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FailureView(
            message: 'The list could not be loaded.',
            onRetry: () => loads++,
            connection: connection,
          ),
        ),
      ),
    );
    expect(find.text('The list could not be loaded.'), findsOneWidget);
    connection.missed();
    await tester.pump();
    await tester.pump();
    expect(find.textContaining('No internet.'), findsOneWidget);
    expect(loads, 0);
    there = true;
    await tester.pump(const Duration(seconds: 3));
    await tester.pump();
    expect(find.text('The list could not be loaded.'), findsOneWidget);
    expect(loads, 1);
    connection.dispose();
  });
}
