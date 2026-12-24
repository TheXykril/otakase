import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:otakase/ui/components.dart';
import 'package:otakase/ui/rate_prompt.dart';

/// Opens the dialog and returns what it answers with, once it has.
Future<List<int?>> ask(
  WidgetTester tester, {
  int initial = 0,
  bool tv = false,
  bool finished = true,
}) async {
  final answers = <int?>[];
  await tester.pumpWidget(
    AppLayout(
      isTV: tv,
      child: MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => answers.add(
              await showDialog<int>(
                context: context,
                builder: (_) => RateDialog(
                  name: 'Frieren',
                  initial: initial,
                  isTV: tv,
                  finished: finished,
                ),
              ),
            ),
            child: const Text('Ask'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Ask'));
  await tester.pumpAndSettle();
  return answers;
}

int shown(WidgetTester tester) =>
    tester.widget<ScoreNumber>(find.byType(ScoreNumber)).score;

void main() {
  testWidgets('a phone changes the score with the buttons and saves it', (
    tester,
  ) async {
    final answers = await ask(tester, initial: 9);
    expect(find.text('How was Frieren?'), findsOneWidget);
    expect(shown(tester), 9);
    await tester.tap(find.byTooltip('Higher'));
    await tester.pumpAndSettle();
    expect(shown(tester), 10);
    // Ten is the most.
    await tester.tap(find.byTooltip('Higher'), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(shown(tester), 10);
    await tester.tap(find.byTooltip('Lower'));
    await tester.tap(find.byTooltip('Lower'));
    await tester.pumpAndSettle();
    expect(find.text(scoreWords[7]), findsOneWidget);
    await tester.tap(find.byKey(const Key('score-save')));
    await tester.pumpAndSettle();
    expect(answers, [8]);
  });

  testWidgets('a remote changes the score with Left and Right', (tester) async {
    final answers = await ask(tester, tv: true);
    expect(shown(tester), 7, reason: 'Without a score it starts at 7');
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    expect(shown(tester), 5);
    for (var i = 0; i < 6; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    }
    await tester.pumpAndSettle();
    expect(shown(tester), 1);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    // Select goes on to Save, and a second one saves.
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(answers, isEmpty);
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(answers, [2]);
  });

  testWidgets('a score can be skipped, and changed later', (tester) async {
    final answers = await ask(tester, initial: 4);
    await tester.tap(find.byKey(const Key('score-skip')));
    await tester.pumpAndSettle();
    expect(answers, [null]);
    await tester.pumpWidget(const SizedBox());
    await ask(tester, initial: 4, finished: false);
    expect(find.text('Rate Frieren'), findsOneWidget);
    expect(find.text('Cancel'), findsOneWidget);
  });

  testWidgets('a screen reader hears and changes the score', (tester) async {
    final semantics = tester.ensureSemantics();
    await ask(tester, initial: 8);
    expect(
      tester.getSemantics(find.bySemanticsLabel('Score')),
      isSemantics(
        label: 'Score',
        value: '8 of 10, ${scoreWords[7]}',
        hasIncreaseAction: true,
        hasDecreaseAction: true,
      ),
    );
    semantics.dispose();
  });
}
