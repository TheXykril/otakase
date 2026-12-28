// Putting Otakase on a TV: the phone keeps up with the core, brings it the
// app and the sign-in, and always shows the one thing to do next.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:otakase/core.dart';
import 'package:otakase/data/app_updates.dart';
import 'package:otakase/data/models.dart';
import 'package:otakase/data/stay_awake.dart';
import 'package:otakase/data/tv_install.dart';
import 'package:otakase/ui/components.dart';
import 'package:otakase/ui/theme.dart';
import 'package:otakase/ui/tv_install_art.dart';
import 'package:otakase/ui/tv_install_page.dart';

import 'site_fixture.dart';

const living = {
  'kind': 'samsung',
  'address': '192.168.1.60',
  'name': 'Living room',
  'year': 2025,
  'too_old': false,
};
const bedroom = {
  'kind': 'android',
  'address': '192.168.1.61',
  'name': 'Bedroom',
  'model': 'BRAVIA 4K VH2',
  'maker': 'Sony',
};

/// A core with TVs that stand where the test puts them.
class TVCore extends CoreClient {
  List<Json> tvs = [living];

  /// The one that is being set up.
  Json chosen = living;
  late Json status = at('look');
  CoreFailure? fails;
  final asked = <String>[];

  Json at(String step, [Json more = const {}]) => status = {
    'kind': chosen['kind'],
    'step': step,
    'tv': chosen,
    'own': '192.168.1.24',
    ...more,
  };

  @override
  Future<Json> request(
    Json input, {
    void Function(int)? onHandle,
    RequestScope? scope,
    Duration timeout = const Duration(seconds: 40),
  }) async {
    final operation = (input['operation'] as String).substring(11);
    final more = input['tv_install'] as Map? ?? {};
    if (operation != 'status') {
      asked.add([operation, ...more.values].join(' ').trim());
    }
    if (fails case final fails?) throw fails;
    return switch (operation) {
      'find' => {'tvs': tvs},
      'sign_in' => {'address': 'https://account.samsung.com/gate'},
      'stop' => {'stopped': true},
      _ => status,
    };
  }
}

/// The app for the TV as a release would bring it.
AppUpdates release(Directory folder, {bool published = true}) {
  final app = utf8.encode('the app for the TV');
  return AppUpdates(
    platform: _Package(folder),
    client: () => MockClient((request) async {
      if (request.url.path.endsWith('.tpk')) {
        return http.Response.bytes(app, 200);
      }
      return http.Response(
        jsonEncode({
          'tag_name': 'v27.2.0',
          'assets': [
            if (published)
              {
                'name': 'otakase-samsung-tv.tpk',
                'size': app.length,
                'digest': 'sha256:${sha256.convert(app)}',
                'browser_download_url': 'https://otakase.com/download/v27.2.0/otakase-samsung-tv.tpk',
              },
          ],
        }),
        200,
      );
    }),
  );
}

class _Package extends SamsungPackage {
  _Package(this.folder);
  final Directory folder;
  @override
  Future<File> createDownload() async => file = File('${folder.path}/app.tpk');
}

Future<void> settle(bool Function() done) async {
  for (var i = 0; i < 200 && !done(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
  expect(done(), isTrue);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  readShows();
  setUpAll(loadArt);
  final calls = <MethodCall>[];
  Object? answer;

  setUp(() {
    calls.clear();
    answer = null;
    final m = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    m.setMockMethodCallHandler(const MethodChannel('otakase/tv_install'), (
      call,
    ) async {
      calls.add(call);
      return switch (call.method) {
        'address' => '192.168.1.24',
        'app' => '/data/app/base.apk',
        _ => answer,
      };
    });
    m.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => '/data/otakase',
    );
  });

  group('the way to the TV', () {
    late Directory folder;
    late TVCore core;
    setUp(() {
      folder = Directory.systemTemp.createTempSync('samsung');
      core = TVCore();
    });
    tearDown(() => folder.deleteSync(recursive: true));

    test('finds the TV, brings it the app and keeps the phone awake', () async {
      String? busy;
      final install = TVInstall(
        core,
        package: release(folder),
        awake: StayAwake(apply: (_, work) async => busy = work?.title),
      );
      unawaited(install.package.check());
      await install.look();
      expect(install.found!.single.label, 'Living room');
      expect(install.file, isNull, reason: 'no TV to bring it to yet');
      expect(core.asked, ['find 192.168.1.24']);
      expect(busy, isNull);

      core.at('install', {'file': true});
      await install.choose('192.168.1.60');
      expect(
        core.asked.last,
        'start 192.168.1.60 /data/otakase /data/app/base.apk',
      );
      expect(busy, 'Putting Otakase on your TV');
      await settle(() => core.asked.last.startsWith('do'));
      expect(core.asked.last, 'do file ${folder.path}/app.tpk');
      expect(install.stuck, isFalse);

      core.at('install', {'progress': .5});
      await install.refresh();
      expect(install.progress, closeTo(.65, .001));
      core.at('done');
      await install.refresh();
      expect(busy, isNull);

      install.dispose();
      expect(core.asked.last, 'stop');
      await settle(() => !File('${folder.path}/app.tpk').existsSync());
    });

    test('a release without the app asks for a file', () async {
      final install = TVInstall(
        core,
        package: release(folder, published: false),
        awake: StayAwake(apply: (_, _) async {}),
      );
      await install.look();
      await install.fetch();
      expect(install.unpublished, isTrue);
      answer = '/cache/chosen.tpk';
      await install.chooseFile();
      expect(install.unpublished, isFalse);
      await install.choose('192.168.1.60');
      await settle(() => core.asked.last == 'do file /cache/chosen.tpk');
      install.dispose();
    });

    test('an Android TV takes the app of this phone', () async {
      final own = File('${folder.path}/base.apk')..writeAsStringSync('app');
      core
        ..tvs = [bedroom]
        ..chosen = bedroom;
      final install = TVInstall(
        core,
        package: release(folder, published: false),
        awake: StayAwake(apply: (_, _) async {}),
      );
      await install.package.check();
      await install.look();
      expect(install.unpublished, isFalse, reason: 'it needs no download');
      core.at('install', {'progress': .5});
      await install.choose('192.168.1.61');
      expect(
        core.asked.last,
        'start 192.168.1.61 /data/otakase /data/app/base.apk',
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(core.asked.last, startsWith('start'), reason: 'no file to bring');
      expect(install.progress, .5);
      install.dispose();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(own.existsSync(), isTrue);
    });

    test('a core that forgot the TV starts over', () async {
      final install = TVInstall(
        core,
        package: release(folder),
        awake: StayAwake(apply: (_, _) async {}),
      )..file = '/cache/chosen.tpk';
      await install.choose('192.168.1.60');
      core.fails = const CoreFailure('invalid_request', 'No TV.');
      await install.refresh();
      core.fails = null;
      await settle(() => install.found != null);
      expect(install.status, isNull);
      install.dispose();
    });
  });

  group('the pages', () {
    late TVCore core;

    Future<void> open(
      WidgetTester tester, {
      Size size = const Size(412, 915),
    }) async {
      setUpView(tester, size);
      final all = await services(shows.first);
      await tester.pumpWidget(
        art(
          AppLayout(
            isTV: false,
            child: MaterialApp(
              theme: buildOtakaseTheme(isTV: false),
              home: TVInstallPage(
                services: all,
                install: TVInstall(
                  core,
                  package: release(Directory.systemTemp),
                  awake: StayAwake(apply: (_, _) async {}),
                )..file = '/cache/chosen.tpk',
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }

    Future<void> goTo(
      WidgetTester tester,
      String step, [
      Json more = const {},
    ]) async {
      core.at(step, more);
      await tester.pump(TVInstall.every);
      await tester.pump(const Duration(milliseconds: 400));
    }

    Future<void> press(WidgetTester tester, String name) async {
      await tester.tap(find.text(name));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
    }

    setUp(() => core = TVCore());

    testWidgets('lead from finding the TV to Otakase on it', (tester) async {
      await open(tester);
      expect(find.text('Put Otakase on this TV?'), findsOneWidget);
      expect(find.text('Living room'), findsOneWidget);
      expect(find.textContaining('a Samsung account'), findsOneWidget);
      expect(core.asked, hasLength(1), reason: 'nothing goes on before Start');
      core.at('allow');
      await press(tester, 'Start');
      expect(find.text('Allow this phone'), findsOneWidget);

      // The phone cannot see whether the window opened, so it asks.
      await goTo(tester, 'window', {'fills': true});
      await press(tester, 'No, I do not see it');
      expect(core.asked.last, 'do missing');
      await goTo(tester, 'settings');
      expect(find.text('Press OK on App Settings.'), findsOneWidget);
      await press(tester, 'App Settings is open');
      expect(core.asked.last, 'do opened');
      await goTo(tester, 'window', {'fills': true});
      core.asked.clear();
      await press(tester, 'Yes, fill it in');
      expect(core.asked.last, 'do opened');
      await goTo(tester, 'fill');
      expect(find.text('Filling it in'), findsOneWidget);
      expect(find.byType(RemoteDrawing), findsNothing);

      // That did not work out, so the person does it.
      await goTo(tester, 'window');
      expect(find.textContaining('could not fill it in'), findsOneWidget);
      await press(tester, 'Yes, I see it');
      expect(core.asked.last, 'do opened');
      await goTo(tester, 'developer');
      expect(find.text('Make it look like this'), findsOneWidget);
      expect(find.bySemanticsLabel('The number is 192.168.1.24'), findsOne);
      await press(tester, 'The window is gone');
      expect(core.asked.last, 'do missing');

      await goTo(tester, 'address', {'typed': '192.168.1.42'});
      expect(find.text('The last number is wrong'), findsOneWidget);
      expect(find.text('Change 42 to 24.'), findsOneWidget);
      expect(find.textContaining('Type 1 2 3 4 5'), findsNothing);
      await goTo(tester, 'address', {'typed': '192.168.1.42', 'by_hand': true});
      expect(find.text('Type 1 2 3 4 5 in Apps.'), findsOneWidget);
      await goTo(tester, 'address', {'typed': '10.0.1.24'});
      expect(find.text('The number is not right yet'), findsOneWidget);

      await goTo(tester, 'restart');
      expect(find.text('Restart the TV'), findsOneWidget);
      await goTo(tester, 'restart', {'again': true});
      expect(find.text('Hold it longer'), findsOneWidget);

      await goTo(tester, 'starting', {'account': true});
      await press(tester, 'Open Samsung sign-in');
      expect(calls.last.method, 'signIn');
      expect(
        (calls.last.arguments as Map)['page'],
        'https://account.samsung.com/gate',
      );
      await goTo(tester, 'account', {'account': true, 'error': 'no_email'});
      expect(find.text('Use an email address'), findsOneWidget);

      await goTo(tester, 'install', {'progress': .5});
      expect(find.text('Putting Otakase on your TV'), findsOneWidget);
      expect(
        tester.getSemantics(find.bySemanticsLabel('On the TV')).value,
        '65 %',
      );
      await goTo(tester, 'done');
      expect(find.text('Otakase is on your TV'), findsOneWidget);
      await press(tester, 'Open it on the TV');
      expect(core.asked.last, 'do launch');
      await tester.pumpWidget(const SizedBox());
      expect(core.asked.last, 'stop');
    });

    testWidgets('lead an Android TV from its settings to the six digits', (
      tester,
    ) async {
      core
        ..tvs = [bedroom]
        ..chosen = bedroom;
      await open(tester);
      expect(find.text('Sony'), findsOneWidget);
      expect(find.textContaining('Samsung'), findsNothing);
      expect(find.bySemanticsLabel('Step 1 of 5'), findsOneWidget);
      core.at('settings');
      await press(tester, 'Start');
      expect(find.text('Go to the gear, then System.'), findsOneWidget);
      expect(find.bySemanticsLabel('Step 2 of 5'), findsOneWidget);
      await press(tester, 'My TV looks different');
      expect(core.asked.last, 'do missing');
      await goTo(tester, 'settings', {'older': true});
      expect(find.textContaining('then Device Preferences'), findsOneWidget);
      await goTo(tester, 'build');
      expect(find.text('Press OK 7 times'), findsOneWidget);
      await goTo(tester, 'wireless');
      await press(tester, 'I do not see it');
      expect(core.asked.last, 'do missing');

      await goTo(tester, 'pair', {'error': 'code'});
      expect(find.text('That was not right'), findsOneWidget);
      await goTo(tester, 'code');
      await tester.enterText(find.byType(TextField), '48215');
      await tester.pump();
      expect(core.asked.last, 'do missing', reason: 'one is still to come');
      core.at('check');
      await tester.enterText(find.byType(TextField), '482159');
      await tester.pump(const Duration(milliseconds: 400));
      expect(core.asked.last, 'do code 482159');
      expect(find.text('Connecting to your TV'), findsOneWidget);

      await goTo(tester, 'allow');
      await press(tester, 'Ask again');
      expect(core.asked.last, 'do again');
      await goTo(tester, 'install', {'progress': .5});
      expect(
        tester.getSemantics(find.bySemanticsLabel('On the TV')).value,
        '50 %',
      );
      await goTo(tester, 'done', {'newer': true});
      expect(find.textContaining('newer than the one'), findsOneWidget);
      expect(find.bySemanticsLabel('All steps done'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('keep the six boxes above the keyboard', (tester) async {
      core
        ..tvs = [bedroom]
        ..chosen = bedroom;
      await open(tester, size: const Size(360, 640));
      core.at('code');
      await press(tester, 'Start');
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      addTearDown(tester.view.resetViewInsets);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      final boxes = tester.getRect(find.byType(TextField));
      expect(boxes.top, greaterThanOrEqualTo(0));
      expect(boxes.bottom, lessThanOrEqualTo(340));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('number the buttons, and say that the remote is a picture', (
      tester,
    ) async {
      await open(tester);
      core.at('apps');
      await press(tester, 'Start');
      final remote = find.byType(RemoteDrawing);
      expect(tester.widget<RemoteDrawing>(remote).lit, {
        RemoteButton.home: 1,
        RemoteButton.arrows: 2,
        RemoteButton.ok: 3,
      });
      await tester.tap(find.descendant(of: remote, matching: find.text('OK')));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.textContaining('Use the remote of your TV'), findsOneWidget);
      await goTo(tester, 'restart');
      expect(tester.widget<RemoteDrawing>(remote).lit, {
        RemoteButton.power: null,
      }, reason: 'one thing to do needs no number');
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('ask before they stop halfway', (tester) async {
      await open(tester);
      core.at('allow');
      await press(tester, 'Start');
      await tester.tap(find.byType(AppBackButton));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Stop here?'), findsOneWidget);
      await press(tester, 'Go on');
      expect(find.text('Allow this phone'), findsOneWidget);

      await press(tester, 'Help');
      await press(tester, 'Go on without the question');
      expect(core.asked.last, 'do by_hand');
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('help when there is no TV, or more than one', (tester) async {
      core.tvs = [];
      await open(tester);
      expect(find.text('No TV found'), findsOneWidget);
      await press(tester, 'Type its address');
      await tester.enterText(find.byType(TextField), '192.168.1.');
      await tester.pump();
      await press(tester, 'Use it');
      expect(core.asked, hasLength(1), reason: 'that is no address');
      await tester.enterText(find.byType(TextField), '192.168.1.60');
      await tester.pump();
      await press(tester, 'Use it');
      expect(core.asked[1], startsWith('start 192.168.1.60'));
      await tester.pumpWidget(const SizedBox());

      core
        ..tvs = [
          living,
          {...living, 'name': 'Bedroom', 'address': '192.168.1.61'},
        ]
        ..asked.clear();
      await open(tester);
      await press(tester, 'Living room');
      await press(tester, 'Another TV');
      await press(tester, 'Bedroom');
      expect(core.asked, hasLength(1));
      await press(tester, 'Start');
      expect(core.asked[1], startsWith('start 192.168.1.61'));
      await tester.pumpWidget(const SizedBox());
    });

    for (final (size, scale) in const [
      (Size(360, 640), 1.0),
      (Size(360, 740), 1.0),
      (Size(412, 915), 1.3),
      (Size(360, 740), 2.0),
      (Size(800, 1280), 1.0),
    ]) {
      for (final tv in const [living, bedroom]) {
        testWidgets('of a ${tv['kind']} TV fit on $size with letters of '
            '$scale', (tester) async {
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
          core
            ..tvs = [tv]
            ..chosen = tv;
          await open(tester, size: size);
          core.at('look');

          void fits(String what) {
            expect(tester.takeException(), isNull, reason: what);
            // On any usual phone all of it is in sight.
            if (scale == 1 && size.height > 700) {
              final page = tester.state<ScrollableState>(
                find.byType(Scrollable).first,
              );
              expect(page.position.maxScrollExtent, 0, reason: what);
            }
          }

          fits('the start');
          await tester.ensureVisible(find.text('Start'));
          await press(tester, 'Start');
          for (final step in TVStep.values) {
            for (final older in [false, true]) {
              await goTo(tester, step.name, {
                'typed': step == TVStep.address ? '192.168.100.142' : '',
                'own': '192.168.100.124',
                'by_hand': true,
                'older': older,
                'error': switch (step) {
                  TVStep.failed => 'other',
                  TVStep.pair => 'code',
                  _ => '',
                },
                'detail': step == TVStep.failed
                    ? 'the TV refused the app (other): install failed[118, -4]'
                    : '',
              });
              fits(step.name);
            }
          }
          await tester.pumpWidget(const SizedBox());
        });
      }
    }
  });
}
