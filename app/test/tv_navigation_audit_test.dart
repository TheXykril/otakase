import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:otakase/data/auth.dart';
import 'package:otakase/data/profiles.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:otakase/main.dart';
import 'package:otakase/services.dart';
import 'package:otakase/ui/components.dart';
import 'package:otakase/ui/community_page.dart';

import 'auth_test.dart' show MemoryTokens, json;
import 'tv_focus_test.dart' show key, navigation;
import 'widget_test.dart' as fixture;
import 'profiles_test.dart' as profiles;

Future<AppServices> launchAudit(
  WidgetTester tester, {
  bool voice = false,
}) async {
  await fixture.launch(tester, tv: true);
  await tester.pumpWidget(const SizedBox());
  if (voice) {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('otakase/device'),
          (call) async => call.method == 'status'
              ? {'voiceAvailable': true, 'use24Hour': true}
              : null,
        );
  }
  final base = await fixture.services();
  final preferences = await SharedPreferences.getInstance();
  await preferences.setString(
    'profiles.v1',
    jsonEncode({
      'active': '1',
      'profiles': [
        const Profile(id: '1', name: 'Profile 1').toJson(),
        const Profile(id: '2', name: 'Profile 2').toJson(),
      ],
    }),
  );
  final manager = await profiles.manager(
    tv: true,
    clientFactory: () => MockClient((_) async => json({})),
  );
  final s = AppServices(
    catalog: base.catalog,
    store: base.store,
    core: base.core,
    profiles: manager,
    auth: AuthService(
      storage: MemoryTokens(),
      client: MockClient((_) async => json({})),
    ),
  );
  await tester.pumpWidget(OtakaseApp(services: s, isTV: true));
  await tester.pumpAndSettle();
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox());
    await s.close();
  });
  navigation(tester, 'Home').requestFocus();
  await tester.pumpAndSettle();
  return s;
}

bool focusedWithin(Finder finder) {
  final targets = finder.evaluate().toSet();
  if (targets.any((e) => Focus.maybeOf(e)?.hasPrimaryFocus == true)) {
    return true;
  }
  final focused = FocusManager.instance.primaryFocus?.context;
  var inside = targets.contains(focused);
  focused?.visitAncestorElements((element) {
    inside = inside || targets.contains(element);
    return !inside;
  });
  return inside;
}

Future<void> home(WidgetTester tester) async {
  for (var i = 0; i < 4 && !navigation(tester, 'Home').hasPrimaryFocus; i++) {
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
  }
  expect(navigation(tester, 'Home').hasPrimaryFocus, isTrue);
  await key(tester, LogicalKeyboardKey.arrowDown);
  expect(find.byKey(const Key('desktop-hero')), findsOneWidget);
}

Future<void> moreRow(WidgetTester tester, String title) async {
  navigation(tester, 'More').requestFocus();
  await tester.pumpAndSettle();
  await key(tester, LogicalKeyboardKey.arrowDown);
  final row = find.byKey(ValueKey('more-$title'));
  for (var i = 0; i < 24 && !focusedWithin(row); i++) {
    await key(tester, LogicalKeyboardKey.arrowDown);
  }
  expect(focusedWithin(row), isTrue);
  await key(tester, LogicalKeyboardKey.select);
}

/// From anywhere on a page with tabs to the one with [kanji].
Future<void> pageTab(WidgetTester tester, String kanji) async {
  final row = find.byType(PageTabRow);
  final tab = find.byKey(ValueKey('tab-$kanji'));
  for (var i = 0; i < 24 && !focusedWithin(row); i++) {
    await key(tester, LogicalKeyboardKey.arrowUp);
  }
  for (var i = 0; i < 4 && !focusedWithin(tab); i++) {
    await key(tester, LogicalKeyboardKey.arrowRight);
  }
  expect(focusedWithin(tab), isTrue, reason: 'Unreachable tab: $kanji');
  await key(tester, LogicalKeyboardKey.select);
}

void main() {
  testWidgets('TV Search voice control and filters sit beside the field', (
    tester,
  ) async {
    await launchAudit(tester, voice: true);
    await key(tester, LogicalKeyboardKey.arrowRight);
    await key(tester, LogicalKeyboardKey.arrowDown);
    final query = find.byKey(const Key('catalog-search'));
    expect(focusedWithin(query), isTrue);
    await key(tester, LogicalKeyboardKey.arrowRight);
    expect(focusedWithin(find.byTooltip('Voice search')), isTrue);
    await key(tester, LogicalKeyboardKey.arrowRight);
    final filters = find.byKey(const Key('search-filters'));
    final apply = find.byKey(const Key('filters-apply'));
    expect(focusedWithin(filters), isTrue);
    final count = find.byKey(const Key('search-filters-count'));
    await key(tester, LogicalKeyboardKey.select);
    expect(find.text('Year'), findsOneWidget);
    // TV applies each choice at once, so there is no Apply button.
    expect(apply, findsNothing);
    // A category takes its press in place: pick, leave out, clear.
    final action = find.byKey(const ValueKey('category-Action'));
    expect(focusedWithin(action), isTrue);
    await key(tester, LogicalKeyboardKey.select);
    await key(tester, LogicalKeyboardKey.select);
    expect(find.text('No Action'), findsOneWidget);
    expect(focusedWithin(action), isTrue);
    // Each single-choice filter is a row that opens a picker.
    final ratingRow = find.byKey(const ValueKey('filter-Rating'));
    for (var i = 0; i < 24 && !focusedWithin(ratingRow); i++) {
      await key(tester, LogicalKeyboardKey.arrowDown);
    }
    expect(focusedWithin(ratingRow), isTrue);
    await key(tester, LogicalKeyboardKey.select);
    expect(find.text('Any rating'), findsNWidgets(2));
    await key(tester, LogicalKeyboardKey.arrowDown);
    await key(tester, LogicalKeyboardKey.select);
    expect(find.text('Any rating'), findsNothing);
    expect(focusedWithin(ratingRow), isTrue);
    expect(
      find.descendant(of: count, matching: find.text('2')),
      findsOneWidget,
    );
    final reset = find.byKey(const Key('filters-reset'));
    for (var i = 0; i < 24 && !focusedWithin(reset); i++) {
      await key(tester, LogicalKeyboardKey.arrowUp);
    }
    expect(focusedWithin(reset), isTrue);
    await key(tester, LogicalKeyboardKey.select);
    expect(count, findsNothing);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Year'), findsNothing);
    expect(focusedWithin(filters), isTrue);
    await key(tester, LogicalKeyboardKey.arrowLeft);
    expect(focusedWithin(find.byTooltip('Voice search')), isTrue);
    await key(tester, LogicalKeyboardKey.arrowLeft);
    expect(focusedWithin(query), isTrue);
    await home(tester);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('TV header moves left from More through Search to Home', (
    tester,
  ) async {
    await launchAudit(tester);
    await key(tester, LogicalKeyboardKey.arrowRight);
    await key(tester, LogicalKeyboardKey.arrowRight);
    await key(tester, LogicalKeyboardKey.arrowDown);
    await key(tester, LogicalKeyboardKey.arrowUp);
    expect(navigation(tester, 'More').hasPrimaryFocus, isTrue);
    await key(tester, LogicalKeyboardKey.arrowLeft);
    expect(navigation(tester, 'Search').hasPrimaryFocus, isTrue);
    await key(tester, LogicalKeyboardKey.arrowLeft);
    expect(navigation(tester, 'Home').hasPrimaryFocus, isTrue);
    await key(tester, LogicalKeyboardKey.select);
    expect(find.byKey(const Key('desktop-hero')), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('TV long choice dialog focuses its selected offscreen value', (
    tester,
  ) async {
    await launchAudit(tester);
    final context = tester.element(find.byKey(const Key('desktop-hero')));
    final result = chooseValue(
      context,
      'Year',
      List.generate(50, (i) => '${2026 - i}'),
      selected: '1980',
    );
    await tester.pumpAndSettle();
    expect(focusedWithin(find.text('1980')), isTrue);
    final rect = tester.getRect(find.text('1980'));
    expect(rect.top, greaterThan(0));
    expect(rect.bottom, lessThan(tester.view.physicalSize.height));
    await key(tester, LogicalKeyboardKey.arrowDown);
    expect(focusedWithin(find.text('1979')), isTrue);
    await key(tester, LogicalKeyboardKey.select);
    expect(await result, '1979');
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('TV community text leaves editing when its keyboard is hidden', (
    tester,
  ) async {
    await launchAudit(tester);
    final context = tester.element(find.byKey(const Key('desktop-hero')));
    final result = communityText(context, title: 'Your letter', isTV: true);
    await tester.pumpAndSettle();
    final field = find.byKey(const Key('community-text'));
    await tester.showKeyboard(field);
    await tester.enterText(field, 'A letter\nwith two lines');
    tester.view.viewInsets = const FakeViewPadding(bottom: 240);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpAndSettle();
    await key(tester, LogicalKeyboardKey.arrowDown);
    expect(focusedWithin(field), isTrue);
    tester.view.viewInsets = const FakeViewPadding();
    await tester.pumpAndSettle();
    await key(tester, LogicalKeyboardKey.arrowDown);
    expect(focusedWithin(field), isFalse);
    expect(focusedWithin(find.text('Type on phone')), isTrue);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(await result, isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('TV settings text allows Down to Cancel and Back to Home', (
    tester,
  ) async {
    await launchAudit(tester);
    await moreRow(tester, 'Subtitles & languages');
    final setting = find.text('Audio languages');
    for (var i = 0; i < 24 && !focusedWithin(setting); i++) {
      await key(tester, LogicalKeyboardKey.arrowDown);
    }
    expect(focusedWithin(setting), isTrue);
    await key(tester, LogicalKeyboardKey.select);
    // Presets first; Custom types a list.
    final custom = find.text('Custom…');
    for (var i = 0; i < 8 && !focusedWithin(custom); i++) {
      await key(tester, LogicalKeyboardKey.arrowDown);
    }
    expect(focusedWithin(custom), isTrue);
    await key(tester, LogicalKeyboardKey.select);
    expect(focusedWithin(find.byType(TextField)), isTrue);
    await key(tester, LogicalKeyboardKey.arrowDown);
    expect(focusedWithin(find.text('Cancel')), isTrue);
    await key(tester, LogicalKeyboardKey.select);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await home(tester);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('TV profile name allows Down to colours without trapping input', (
    tester,
  ) async {
    await launchAudit(tester);
    await moreRow(tester, 'Accounts');
    await pageTab(tester, '人');
    final manage = find.byKey(const ValueKey('manage-profile-2'));
    for (var i = 0; i < 24 && !focusedWithin(manage); i++) {
      await key(tester, LogicalKeyboardKey.arrowDown);
    }
    await key(tester, LogicalKeyboardKey.select);
    final edit = find.byKey(const ValueKey('edit-profile-2'));
    for (var i = 0; i < 24 && !focusedWithin(edit); i++) {
      await key(tester, LogicalKeyboardKey.arrowDown);
    }
    expect(focusedWithin(edit), isTrue);
    await key(tester, LogicalKeyboardKey.select);
    final field = find.byType(TextField);
    for (var i = 0; i < 24 && !focusedWithin(field); i++) {
      await key(tester, LogicalKeyboardKey.arrowUp);
    }
    expect(focusedWithin(field), isTrue);
    await key(tester, LogicalKeyboardKey.arrowDown);
    expect(focusedWithin(field), isFalse);
    expect(find.byType(AlertDialog), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await home(tester);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('TV Search Down leaves text input for results', (tester) async {
    await launchAudit(tester);
    await key(tester, LogicalKeyboardKey.arrowRight);
    await key(tester, LogicalKeyboardKey.arrowDown);
    final query = find.byKey(const Key('catalog-search'));
    expect(focusedWithin(query), isTrue);
    await key(tester, LogicalKeyboardKey.select);
    expect(tester.testTextInput.isVisible, isTrue);
    await tester.enterText(query, 'Frieren');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    await key(tester, LogicalKeyboardKey.arrowDown);
    expect(focusedWithin(query), isFalse);
    expect(
      FocusManager.instance.primaryFocus?.context
          ?.findAncestorWidgetOfExactType<PosterCard>(),
      isNotNull,
    );
    await home(tester);
    await tester.pumpWidget(const SizedBox());
  });

  for (final title in [
    'Accounts',
    'Playback',
    'Subtitles & languages',
    'Schedule',
    'Together',
    'Report a problem',
    'Phone remote',
    'Look & sound',
    'About & updates',
    'Diagnostics',
  ]) {
    testWidgets('TV More $title opens and returns to Home with remote only', (
      tester,
    ) async {
      await launchAudit(tester);
      await key(tester, LogicalKeyboardKey.arrowRight);
      await key(tester, LogicalKeyboardKey.arrowRight);
      await key(tester, LogicalKeyboardKey.arrowDown);
      final row = find.byKey(ValueKey('more-$title'));
      for (var i = 0; i < 24 && !focusedWithin(row); i++) {
        await key(tester, LogicalKeyboardKey.arrowDown);
      }
      expect(
        focusedWithin(row),
        isTrue,
        reason: 'Unreachable More row: $title',
      );
      final moreNavigation = navigation(tester, 'More');
      await key(tester, LogicalKeyboardKey.select);
      expect(moreNavigation.hasFocus, isFalse);
      final pane = find.byKey(ValueKey('desktop-settings-$title'));
      if (pane.evaluate().isNotEmpty) {
        // Settings sections open beside the sidebar with the remote on
        // their first setting; Back returns to the section.
        expect(focusedWithin(pane), isTrue, reason: 'Pane for $title');
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(focusedWithin(row), isTrue, reason: 'Return focus for $title');
        await home(tester);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
        return;
      }
      // Every page and sheet must expose a remote-reachable Back control.
      expect(find.byTooltip('Back'), findsOneWidget);
      for (var i = 0; i < 24 && !focusedWithin(find.byTooltip('Back')); i++) {
        await key(tester, LogicalKeyboardKey.arrowUp);
      }
      expect(
        focusedWithin(find.byTooltip('Back')),
        isTrue,
        reason: 'Unreachable Back control: $title',
      );
      await key(tester, LogicalKeyboardKey.select);
      expect(focusedWithin(row), isTrue, reason: 'Return focus for $title');
      await home(tester);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }
}
