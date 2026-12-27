import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:otakase/data/account_sync.dart';
import 'package:otakase/data/store.dart';
import 'package:otakase/desktop/desktop_core.dart';
import 'package:otakase/ui/home_page.dart';
import 'package:otakase/ui/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'widget_test.dart' as fixture;

void main() {
  test('every device decodes video its own way', () async {
    SharedPreferences.setMockInitialValues({});
    final store = AppStore(await SharedPreferences.getInstance());
    String on({bool tv = false, bool computer = false}) =>
        videoDecoder(store, tv: tv, computer: computer);

    expect(on(), 'mediacodec');
    expect(on(tv: true), 'mediacodec-copy');
    // Computers draw their pages with isTV on.
    expect(on(tv: true, computer: true), 'auto-safe');

    await store.set('VideoDecoding', 'copy');
    expect(on(), 'mediacodec-copy');
    expect(on(computer: true), 'auto-safe');

    await store.set('VideoDecoding', 'software');
    expect(on(), 'no');
    expect(on(tv: true, computer: true), 'no');
  });

  test('what one device needs is not sent to the others', () {
    expect(deviceOnlySettings, containsAll(['VideoDecoding', 'Renderer']));
  });

  testWidgets('a computer can switch the graphics card off for video', (
    tester,
  ) async {
    await fixture.launch(tester);
    final services = tester.widget<HomePage>(find.byType(HomePage)).services;
    debugDesktopOverride = true;
    addTearDown(() => debugDesktopOverride = null);
    await tester.pumpWidget(
      MaterialApp(
        home: SettingsPage(
          services: services,
          isTV: false,
          section: 'Playback',
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Video decoding'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(find.text('Video decoding'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Video decoding'));
    await tester.pumpAndSettle();
    expect(find.text('Hardware'), findsNothing);
    await tester.tap(find.text('Software').last);
    await tester.pumpAndSettle();
    expect(services.store.text('VideoDecoding'), 'software');
    await tester.pumpWidget(const SizedBox());
  });
}
