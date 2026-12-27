// The main screens where room is shortest: a 360 wide phone, a phone set to
// the largest text, and the smallest window on a computer with larger text.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:otakase/data/models.dart';
import 'package:otakase/main.dart';
import 'package:otakase/ui/first_start.dart';
import 'package:otakase/words/words.dart';

import 'goldens/screens_golden_test.dart' show Device, reach, screens, settle;
import 'household.dart';
import 'site_fixture.dart';

Future<void> show(
  WidgetTester tester,
  Anime main,
  Device device,
  String screen,
  Size size,
  double text,
) async {
  final desktop = device == Device.desktop;
  setUpView(tester, size, desktop: desktop);
  tester.platformDispatcher.textScaleFactorTestValue = text;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  final app = await services(main, signedIn: screen == 'lists');
  await tester.pumpWidget(art(OtakaseApp(services: app, isTV: desktop)));
  await settle(tester);
  await reach(tester, app, main, device, screen);
  await settle(tester);
}

/// Whether [text] is drawn whole on one line.
bool whole(WidgetTester tester, String text) {
  final shown = tester.renderObject<RenderBox>(
    find.descendant(of: find.text(text), matching: find.byType(RichText)),
  );
  return shown.size.width >= shown.getMaxIntrinsicWidth(double.infinity) &&
      shown.size.height <= shown.getMaxIntrinsicHeight(double.infinity);
}

void main() {
  readShows();
  final main = shows.first;
  setUpAll(loadArt);

  // Lithuanian words are longer than the English ones.
  for (final language in AppLanguage.values) {
    group(language.title, () => fits(main, language));
  }

  testWidgets('a narrow phone shows the show page words whole', (tester) async {
    // Past 12 episodes the heading shares its row with one more button.
    final long = shows.firstWhere((a) => a.airedEpisodes > 12);
    await show(tester, long, Device.phone, 'show', const Size(360, 740), 1);
    expect(find.byKey(const Key('episode-jump')), findsOneWidget);
    expect(whole(tester, 'Add to list'), isTrue);
    expect(whole(tester, 'Episodes'), isTrue);
    expect(find.byTooltip('This phone'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}

void fits(Anime main, AppLanguage language) {
  setUp(() => speak(language));

  for (final screen in screens) {
    testWidgets('phone $screen fits at the largest text', (tester) async {
      await show(tester, main, Device.phone, screen, const Size(360, 740), 2);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }

  for (final screen in ['home', 'lists', 'show']) {
    testWidgets('computer $screen fits its smallest window at 1.5x text', (
      tester,
    ) async {
      await show(
        tester,
        main,
        Device.desktop,
        screen,
        const Size(960, 600),
        1.5,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }

  for (final (name, size, text, desktop) in [
    ('phone', const Size(360, 640), 2.0, false),
    ('computer', const Size(960, 600), 1.5, true),
  ]) {
    for (final (step, adding) in [
      for (final step in SetupStep.values) (step, false),
      (SetupStep.signIn, true),
    ]) {
      testWidgets('$name first start fits: ${step.name}'
          '${adding ? ', one more profile' : ''}', (tester) async {
        setUpView(tester, size, desktop: desktop);
        tester.platformDispatcher.textScaleFactorTestValue = text;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final m = await showSetup(tester, step, isTV: desktop, adding: adding);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
        await m.close();
      });
    }
  }
}
