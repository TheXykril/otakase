import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:otakase/data/app_updates.dart';
import 'package:otakase/ui/components.dart';
import 'package:otakase/ui/update_page.dart';

import 'app_updates_test.dart' show UpdateHost, asset, apkBytes;

void main() {
  for (final tv in [false, true]) {
    testWidgets(
      '${tv ? 'TV remote' : 'Phone'} checks, downloads and requests installation',
      (tester) async {
        final directory = (await tester.runAsync(
          () => Directory.systemTemp.createTemp('otakase-update-ui-'),
        ))!;
        final host = UpdateHost(directory);
        final updates = AppUpdates(
          platform: host,
          client: () => MockClient((request) async {
            if (request.url.path == '/download/latest.json') {
              return http.Response(
                jsonEncode({
                  'tag_name': 'v26.7.0',
                  'notes':
                      '### Fixed\n\n- **Subtitles stay in time.** They\n'
                      '  drifted after a skip.\n',
                  'assets': [asset(androidApk)],
                }),
                200,
              );
            }
            return http.Response.bytes(apkBytes, 200);
          }),
        );
        await tester.binding.setSurfaceSize(
          Size(tv ? 960 : 360, tv ? 640 : 800),
        );
        addTearDown(() => tester.binding.setSurfaceSize(null));
        await tester.pumpWidget(
          AppLayout(
            isTV: tv,
            child: MaterialApp(
              theme: ThemeData.dark(),
              home: Scaffold(
                body: Align(
                  alignment: Alignment.topRight,
                  child: SizedBox(
                    width: tv ? 432 : 360,
                    child: UpdateView(updates: updates, isTV: tv),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        Future<void> reach(UpdatePhase phase) async {
          for (var i = 0; i < 100 && updates.phase != phase; i++) {
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 10)),
            );
            await tester.pump();
          }
          expect(updates.phase, phase, reason: updates.error);
          await tester.pumpAndSettle();
        }

        // The page looks for the update itself.
        await reach(UpdatePhase.available);
        expect(find.text('Otakase 26.7.0'), findsOneWidget);
        expect(find.textContaining('You have 0.1.0'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.text('They drifted after a skip.'),
          100,
        );
        expect(find.text('Fixed'), findsOneWidget);
        expect(find.text('Subtitles stay in time.'), findsOneWidget);
        expect(find.text('They drifted after a skip.'), findsOneWidget);
        expect(host.installs, 0);
        await tester.drag(find.byType(ListView), const Offset(0, 1000));
        await tester.pumpAndSettle();
        // One press downloads and installs.
        if (tv) {
          await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        } else {
          await tester.tap(find.byKey(const Key('install-update')));
        }
        await reach(UpdatePhase.installer);
        expect(host.installs, 1);
        expect(
          find.text('Confirm the update in the Android installer.'),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
        updates.dispose();
        await tester.runAsync(() => directory.delete(recursive: true));
      },
    );
  }

  testWidgets('leaving the page keeps the download and does not install', (
    tester,
  ) async {
    final directory = (await tester.runAsync(
      () => Directory.systemTemp.createTemp('otakase-update-ui-'),
    ))!;
    final host = UpdateHost(directory);
    final updates = AppUpdates(
      platform: host,
      client: () => MockClient(
        (request) async => request.url.path == '/download/latest.json'
            ? http.Response(
                jsonEncode({
                  'tag_name': 'v26.7.0',
                  'assets': [asset(androidApk)],
                }),
                200,
              )
            : http.Response.bytes(apkBytes, 200),
      ),
    );
    await tester.runAsync(updates.check);
    await tester.runAsync(() => updates.updateNow(here: () => false));
    expect(updates.phase, UpdatePhase.ready, reason: updates.error);
    expect(host.installs, 0);
    expect(updateWord(updates), 'Install');
    await tester.runAsync(() => updates.updateNow(here: () => true));
    expect(host.installs, 1);
    updates.dispose();
    await tester.runAsync(() => directory.delete(recursive: true));
  });
}
