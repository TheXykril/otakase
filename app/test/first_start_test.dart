// The first start of the app, from its first page to Home, and the same
// questions for a profile added later.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:otakase/data/profiles.dart';
import 'package:otakase/main.dart';
import 'package:otakase/ui/components.dart';
import 'package:otakase/ui/first_start.dart';
import 'package:otakase/ui/tour.dart';

import 'account_test.dart' show FakeServer;
import 'household.dart';
import 'setup_test.dart' show fill;
import 'site_fixture.dart';
import 'tv_reachability_test.dart' show onTopPage, unreachable;

Future<ProfileManager> open(
  WidgetTester tester, {
  bool tv = false,
  SetupStep step = SetupStep.signIn,
  bool adding = false,
}) async {
  setUpView(tester, tv ? const Size(1280, 720) : const Size(412, 915));
  final m = await newcomer(isTV: tv, step: step, adding: adding);
  await tester.pumpWidget(ProfileHost(manager: m));
  await tester.pumpAndSettle();
  return m;
}

Future<void> close(WidgetTester tester, ProfileManager m) async {
  expect(tester.takeException(), isNull);
  await tester.pumpWidget(const SizedBox());
  await m.close();
}

Future<void> tap(WidgetTester tester, Key key) async {
  await tester.ensureVisible(find.byKey(key));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(key));
  await tester.pumpAndSettle();
}

/// The step on screen.
SetupStep stepOf(ProfileManager m) =>
    SetupStep.values[m.setupStep(m.activeId)!];

/// Goes to [wanted] with the arrows and presses OK on it.
Future<void> press(
  WidgetTester tester,
  Key wanted,
  List<LogicalKeyboardKey> arrows,
) async {
  bool there() {
    final focus = FocusManager.instance.primaryFocus?.context;
    return focus != null &&
        find
            .ancestor(
              of: find.byElementPredicate((e) => e == focus),
              matching: find.byKey(wanted),
            )
            .evaluate()
            .isNotEmpty;
  }

  for (final arrow in arrows) {
    if (there()) break;
    await tester.sendKeyEvent(arrow);
    await tester.pumpAndSettle();
  }
  expect(there(), isTrue, reason: 'the remote did not reach $wanted');
  await tester.sendKeyEvent(LogicalKeyboardKey.select);
  await tester.pumpAndSettle();
}

void main() {
  readShows();
  setUpAll(loadArt);

  testWidgets('a phone goes from the first page to Home without an account', (
    tester,
  ) async {
    final m = await open(tester);
    expect(find.text('Continue with Discord'), findsOneWidget);
    expect(find.text('Continue with Google'), findsOneWidget);
    expect(find.byKey(const Key('nav-Home')), findsNothing);
    await tap(tester, const Key('setup-guest'));

    expect(stepOf(m), SetupStep.who);
    await tester.enterText(find.byKey(const Key('setup-name')), 'Mika');
    await tap(tester, const ValueKey('mark-猫'));
    await tap(tester, const Key('setup-next'));
    expect(m.profile('1').name, 'Mika');
    expect(m.profile('1').mark, '猫');

    expect(stepOf(m), SetupStep.taste);
    await tap(tester, const ValueKey('setup-anime'));
    await tap(tester, const ValueKey('genre-Fantasy'));
    await tap(tester, const ValueKey('genre-Action'));
    await tap(tester, const Key('setup-next'));
    final store = m.session!.store;
    expect(store.text('Content'), 'anime');
    expect(store.strings('Genres'), ['Action', 'Fantasy']);

    expect(stepOf(m), SetupStep.lists);
    expect(find.byKey(const ValueKey('setup-AniList')), findsOneWidget);
    expect(find.byKey(const ValueKey('setup-MAL')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('setup-Trakt')),
      findsNothing,
      reason: 'Trakt is for movies and shows, which this profile left out',
    );
    await tap(tester, const Key('setup-next'));

    expect(stepOf(m), SetupStep.habits);
    await tester.tap(find.text('Dubbed'));
    await tester.pumpAndSettle();
    await tap(tester, const Key('setup-next'));
    expect(store.text('SubOrDub'), 'dub');

    expect(find.text('All set, Mika'), findsOneWidget);
    await tap(tester, const Key('setup-home'));
    expect(find.byKey(const Key('nav-Home')), findsOneWidget);
    expect(m.settingUp, isFalse);
    expect(store.flag('Tour'), isFalse);
    expect(store.noteWaits('player'), isTrue);
    await close(tester, m);
  });

  testWidgets('every question can be skipped and changes nothing', (
    tester,
  ) async {
    final m = await open(tester);
    await tap(tester, const Key('setup-guest'));
    final store = m.session!.store;
    final before = (store.text('SubOrDub'), store.text('Content'));
    for (final step in [
      SetupStep.who,
      SetupStep.taste,
      SetupStep.lists,
      SetupStep.habits,
    ]) {
      expect(stepOf(m), step);
      await tap(tester, const Key('setup-skip'));
    }
    expect(find.text('All set'), findsOneWidget);
    expect(find.text('Home is ready.'), findsOneWidget);
    expect(m.profile('1').name, 'Profile 1');
    expect((store.text('SubOrDub'), store.text('Content')), before);
    expect(store.strings('Genres'), isEmpty);
    await close(tester, m);
  });

  testWidgets('Back goes one question back, and closes the app on the first '
      'page only', (tester) async {
    final m = await open(tester, step: SetupStep.lists);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(stepOf(m), SetupStep.taste);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(stepOf(m), SetupStep.signIn);
    final page = find.descendant(
      of: find.byType(SetupPage),
      matching: find.byWidgetPredicate((w) => w is PopScope),
    );
    expect((tester.widget(page) as PopScope).canPop, isTrue);
    await close(tester, m);
  });

  testWidgets('a TV gets through with the remote alone', (tester) async {
    final m = await open(tester, tv: true);
    expect(find.text('Scan with your phone'), findsOneWidget);
    expect(find.text('Continue with Discord'), findsNothing);
    const down = LogicalKeyboardKey.arrowDown;
    await press(tester, const Key('setup-guest'), [down, down]);
    expect(stepOf(m), SetupStep.who);
    await press(tester, const Key('setup-next'), List.filled(5, down));
    expect(stepOf(m), SetupStep.taste);
    await press(tester, const ValueKey('genre-Action'), [down]);
    await press(tester, const Key('setup-next'), List.filled(3, down));
    expect(m.session!.store.strings('Genres'), ['Action']);
    expect(stepOf(m), SetupStep.lists);
    await press(tester, const Key('setup-next'), List.filled(5, down));
    expect(stepOf(m), SetupStep.habits);
    await press(tester, const Key('setup-next'), List.filled(7, down));
    await press(tester, const Key('setup-home'), [
      LogicalKeyboardKey.arrowRight,
    ]);
    expect(find.byKey(const Key('nav-Home')), findsOneWidget);
    await close(tester, m);
  });

  testWidgets('a sign-in in the browser brings its name along', (tester) async {
    final m = await open(tester);
    await tap(tester, const ValueKey('setup-discord'));
    expect(find.textContaining('Finish signing in'), findsOneWidget);
    await m.accounts!.manager.accept(Uri.parse('otakase://account?code=abc'));
    await tester.pumpAndSettle();
    expect(stepOf(m), SetupStep.who);
    expect(find.widgetWithText(TextField, 'Alice'), findsOneWidget);
    expect(m.profile('1').account, 'acc-1');
    // The live link of the account tries again a while later.
    await tester.pumpWidget(const SizedBox());
    await m.close();
    await tester.pump(const Duration(minutes: 1));
  });

  testWidgets('an account that has a profile goes straight in', (tester) async {
    final server = FakeServer();
    fill(server, {
      'far': {'name': 'Mika'},
    });
    setUpView(tester, const Size(412, 915));
    final m = await newcomer(isTV: false, server: server);
    await tester.pumpWidget(ProfileHost(manager: m));
    await tester.pumpAndSettle();
    await tap(tester, const ValueKey('setup-google'));
    await m.accounts!.manager.accept(Uri.parse('otakase://account?code=abc'));
    await tester.pumpAndSettle();
    expect(m.settingUp, isFalse);
    expect(m.profiles.map((p) => p.name), ['Mika']);
    expect(find.byKey(const Key('nav-Home')), findsOneWidget);
    expect(m.session!.store.strings('Notes'), isEmpty);
    await tester.pumpWidget(const SizedBox());
    await m.close();
    await tester.pump(const Duration(minutes: 1));
  });

  testWidgets('a TV goes on once a phone approved its code', (tester) async {
    final server = FakeServer();
    setUpView(tester, const Size(1280, 720));
    final m = await newcomer(isTV: true, server: server);
    await tester.pumpWidget(ProfileHost(manager: m));
    await tester.pumpAndSettle();
    server.paired = 'acc-1';
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(stepOf(m), SetupStep.who);
    expect(m.profile('1').account, 'acc-1');
    await tester.pumpWidget(const SizedBox());
    await m.close();
    await tester.pump(const Duration(minutes: 1));
  });

  for (final (step, adding) in [
    for (final step in SetupStep.values) (step, false),
    (SetupStep.signIn, true),
  ]) {
    testWidgets('a TV reaches every control: ${step.name}'
        '${adding ? ', one more profile' : ''}', (tester) async {
      setUpView(tester, const Size(1280, 720));
      final m = await showSetup(tester, step, isTV: true, adding: adding);
      expect(onTopPage(), isTrue, reason: 'nothing has focus');
      expect(await unreachable(tester), isEmpty);
      await close(tester, m);
    });
  }

  testWidgets('Add profile asks the same, and backing out leaves nothing', (
    tester,
  ) async {
    final m = await open(tester, adding: true);
    expect(find.text('Who is it for?'), findsOneWidget);
    expect(find.text('Only on this phone'), findsOneWidget);
    await tester.tap(find.byType(AppBackButton));
    await tester.pumpAndSettle();
    expect(m.profiles.map((p) => p.name), ['Mika']);
    expect(m.settingUp, isFalse);
    expect(find.byKey(const Key('nav-Home')), findsOneWidget);
    await close(tester, m);
  });
}
