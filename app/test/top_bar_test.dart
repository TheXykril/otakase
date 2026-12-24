import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:otakase/desktop/window_frame.dart';
import 'package:otakase/main.dart';
import 'package:otakase/ui/app_shell.dart';
import 'package:otakase/ui/components.dart';
import 'package:otakase/ui/device_status.dart';

import 'site_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  readShows();
  setUpAll(loadArt);

  const device = MethodChannel('otakase/device');
  for (final (width, battery, use24, scale) in [
    (320.0, 100, false, 1.0),
    (360.0, 57, true, 1.0),
    (360.0, 100, false, 1.0),
    (360.0, 100, false, 1.5),
    (412.0, 100, false, 1.0),
  ]) {
    testWidgets('the phone top bar stays on one line at $width wide, '
        'battery $battery, 24 hours $use24, text $scale', (tester) async {
      setUpView(tester, Size(width, 780));
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        device,
        (call) async => call.method == 'status'
            ? {'battery': battery, 'charging': false, 'use24Hour': use24}
            : null,
      );
      addTearDown(() => messenger.setMockMethodCallHandler(device, null));
      final app = await services(shows.first);
      await tester.pumpWidget(art(OtakaseApp(services: app, isTV: false)));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      final parts = [
        find.byType(Brand),
        find.byKey(const Key('top-control-notices')),
        find.byKey(const Key('top-control-tv')),
        find.text('$battery%'),
      ].map((part) => tester.getRect(part.hitTestable())).toList();
      for (var i = 1; i < parts.length; i++) {
        expect(parts[i].center.dy, closeTo(parts.first.center.dy, 1));
        expect(parts[i].left, greaterThanOrEqualTo(parts[i - 1].right - .1));
      }
      expect(parts.last.right, closeTo(width - 20, .1));
      // The TV's screen fills 7 to 22 of the 24 units its icon is drawn in.
      final tv = tester.getRect(find.byIcon(LucideIcons.tv).hitTestable());
      expect(tv.top + tv.height * 14.5 / 24, closeTo(parts.last.center.dy, .5));
      await tester.pumpWidget(const SizedBox());
    });
  }

  for (final (desktop, scale) in [
    (false, 1.0),
    (false, 1.5),
    (true, 1.0),
    (true, 1.5),
  ]) {
    testWidgets('logo, tabs, bell and end controls are in line on a '
        '${desktop ? 'computer' : 'TV'}, text $scale', (tester) async {
      setUpView(tester, const Size(1280, 720), desktop: desktop);
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final app = await services(shows.first);
      await tester.pumpWidget(art(OtakaseApp(services: app, isTV: true)));
      await tester.pumpAndSettle();
      final line = tester.getCenter(find.byType(Brand)).dy;
      for (final part in [
        for (final tab in ['Home', 'Search', 'More'])
          find.descendant(
            of: find.byKey(ValueKey('nav-$tab')),
            matching: find.text(tab),
          ),
        find.byIcon(LucideIcons.bell).hitTestable(),
        find.byType(desktop ? WindowButtons : DeviceStatus).hitTestable(),
      ]) {
        expect(tester.getCenter(part).dy, closeTo(line, .5));
      }
      await tester.pumpWidget(const SizedBox());
    });
  }
}
