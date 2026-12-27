import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:otakase/ui/page_builder.dart';
import 'package:otakase/ui/pick_builder.dart';

void main() {
  for (final waits in [true, false]) {
    testWidgets(
      waits
          ? 'news waits while another page lies over this one'
          : 'a page with work to do goes on under another',
      (tester) async {
        final news = ValueNotifier(0);
        final navigator = GlobalKey<NavigatorState>();
        var builds = 0;
        await tester.pumpWidget(
          MaterialApp(
            navigatorKey: navigator,
            home: PageBuilder(
              listenable: news,
              waits: waits,
              builder: (_) {
                builds++;
                return Text('news ${news.value}');
              },
            ),
          ),
        );
        expect(builds, 1);
        news.value++;
        await tester.pump();
        expect(builds, 2);

        navigator.currentState!.push(
          MaterialPageRoute<void>(builder: (_) => const Scaffold()),
        );
        await tester.pumpAndSettle();
        final before = builds;
        for (var i = 0; i < 5; i++) {
          news.value++;
          await tester.pump();
        }
        expect(builds, waits ? before : before + 5);

        navigator.currentState!.pop();
        await tester.pumpAndSettle();
        expect(builds, waits ? before + 1 : before + 5);
        expect(find.text('news 6'), findsOneWidget);
        news.value++;
        await tester.pump();
        expect(find.text('news 7'), findsOneWidget);
      },
    );
  }

  testWidgets('a dialog over the page does not hold its news back', (
    tester,
  ) async {
    final news = ValueNotifier(0);
    await tester.pumpWidget(
      MaterialApp(
        home: PageBuilder(
          listenable: news,
          builder: (_) => Text('news ${news.value}'),
        ),
      ),
    );
    showDialog<void>(
      context: tester.element(find.byType(PageBuilder)),
      builder: (_) => const SizedBox(),
    );
    await tester.pumpAndSettle();
    news.value++;
    await tester.pump();
    expect(find.text('news 1'), findsOneWidget);
  });

  testWidgets('one answer builds only what it is about', (tester) async {
    final answers = ValueNotifier(<int>{});
    final builds = [0, 0];
    await tester.pumpWidget(
      MaterialApp(
        home: Column(
          children: [
            for (var i = 0; i < 2; i++)
              PickBuilder(
                listenable: answers,
                pick: () => answers.value.contains(i),
                builder: (_, answered) {
                  builds[i]++;
                  return Text('$i $answered');
                },
              ),
          ],
        ),
      ),
    );
    answers.value = {1};
    await tester.pump();
    expect(builds, [1, 2]);
    expect(find.text('0 false'), findsOneWidget);
    expect(find.text('1 true'), findsOneWidget);
  });
}
