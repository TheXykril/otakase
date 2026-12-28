import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:otakase/desktop/window_frame.dart';
import 'package:otakase/main.dart';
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

      final logo = tester.getRect(find.byType(Brand).hitTestable());
      final level = tester.getRect(find.text('$battery%').hitTestable());
      expect(level.center.dy, closeTo(logo.center.dy, 1));
      expect(level.left, greaterThan(logo.right));
      expect(level.right, closeTo(width - 20, .1));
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
