// Shared fixture for the website renders: the shows in
// test/fixtures/site/shows.json with their committed art, an app with a
// little watch history, and a test view sized like a real screen.
// Used by site_screens_test.dart and site_tour_test.dart.
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:otakase/core.dart';
import 'package:otakase/data/auth.dart';
import 'package:otakase/data/models.dart';
import 'package:otakase/data/profiles.dart';
import 'package:otakase/data/store.dart';
import 'package:otakase/desktop/desktop_core.dart';
import 'package:otakase/services.dart';
import 'package:otakase/ui/components.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../demo/catalog.dart';
import 'auth_test.dart' show MemoryTokens, account;

export '../demo/catalog.dart' show resumeAt;

const artwork = 'test/fixtures/site';

final images = <String, ui.Image>{};
final shows = <Anime>[];

String u(String f) => 'https://fixture.invalid/$f';

Anime fromJson(Map j) => showFromJson(j, u);

class SiteCatalog extends DemoCatalog {
  SiteCatalog(Anime main) : super(shows, main);
}

class DecodedImage extends ImageProvider<DecodedImage> {
  const DecodedImage(this.image);
  final ui.Image image;
  @override
  Future<DecodedImage> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);
  @override
  ImageStreamCompleter loadImage(
    DecodedImage key,
    ImageDecoderCallback decode,
  ) => OneFrameImageStreamCompleter(
    SynchronousFuture(ImageInfo(image: image.clone())),
  );
}

Future<void> fonts() async {
  final manifest =
      jsonDecode(await rootBundle.loadString('FontManifest.json')) as List;
  for (final item in manifest) {
    final loader = FontLoader(item['family'] as String);
    for (final font in item['fonts'] as List) {
      loader.addFont(rootBundle.load(font['asset'] as String));
    }
    await loader.load();
  }
}

/// With [signedIn] the viewer also has an AniList list, with something on each
/// part of Home.
Future<AppServices> services(
  Anime main, {
  bool signedIn = false,
  AuthService? auth,
  Future<ProfileManager> Function(SharedPreferences preferences)? profiles,
}) async {
  SharedPreferences.setMockInitialValues({});
  final store = AppStore(await SharedPreferences.getInstance());
  var n = 0;
  for (final a in shows.where((s) => s.id != main.id).take(4)) {
    n++;
    await store.progress(a, 1 + n, 200 + n * 180, 1440);
    sleep(const Duration(milliseconds: 5));
  }
  // the main show last, so it leads Home
  sleep(const Duration(milliseconds: 20));
  await store.progress(main, resumeAt, 426, 1440);
  return AppServices(
    catalog: SiteCatalog(main),
    store: store,
    core: CoreClient(),
    profiles: await profiles?.call(store.preferences),
    auth: signedIn
        ? (AuthService(
            storage: MemoryTokens(),
            client: MockClient((_) async => _list()),
          )..accounts['AniList'] = account('AniList'))
        : auth,
  );
}

http.Response _list() {
  final soon = DateTime.now().add(const Duration(days: 2));
  var id = 9000;
  final body = jsonEncode({
    'data': {
      'MediaListCollection': {
        'lists': [
          {
            'entries': [
              for (final (status, count) in [
                ('CURRENT', 3),
                ('PLANNING', 3),
                ('PAUSED', 1),
                ('COMPLETED', 12),
                ('DROPPED', 1),
              ])
                for (var i = 0; i < count; i++)
                  {
                    'status': status,
                    'progress': status == 'PLANNING' ? 0 : 12,
                    'media': {
                      ...shows[id % shows.length].toJson(),
                      'id': id++,
                      'idMal': 0,
                      'episodes': 24,
                      'status': status == 'CURRENT' && i < 2
                          ? 'RELEASING'
                          : 'FINISHED',
                      // Seen as far as it aired, so the next one is awaited.
                      'nextAiringEpisode': status == 'CURRENT'
                          ? {
                              'episode': 13,
                              'airingAt': soon.millisecondsSinceEpoch ~/ 1000,
                            }
                          : null,
                    },
                  },
            ],
          },
        ],
      },
    },
  });
  return http.Response(
    body,
    200,
    headers: {'content-type': 'application/json; charset=utf-8'},
  );
}

void setUpView(WidgetTester tester, Size size, {bool desktop = false}) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  tester.platformDispatcher.accessibilityFeaturesTestValue =
      FakeAccessibilityFeatures(disableAnimations: true);
  addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
  debugDesktopOverride = desktop;
  addTearDown(() => debugDesktopOverride = null);
  final m = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  m.setMockMethodCallHandler(
    const MethodChannel('window_manager'),
    (call) async => call.method == 'isMaximized' ? false : null,
  );
  m.setMockMethodCallHandler(
    const MethodChannel('otakase/status'),
    (_) async => null,
  );
  m.setMockMethodCallHandler(
    const MethodChannel('otakase/device'),
    // The status bar asks for a map; pairing links and the rest get nothing.
    (call) async => call.method == 'status' ? {'use24Hour': true} : null,
  );
}

Widget art(Widget child) => RepaintBoundary(
  key: const Key('site-render'),
  child: ImageSources(
    provider: (url) =>
        DecodedImage(images[Uri.parse(url).path] ?? images.values.first),
    child: child,
  ),
);

/// Reads shows.json and decodes every committed picture once.
void readShows() {
  if (shows.isNotEmpty) return;
  final list =
      jsonDecode(File('$artwork/shows.json').readAsStringSync()) as List;
  for (final j in list) {
    shows.add(fromJson(j as Map));
  }
}

Future<void> loadArt() async {
  await fonts();
  for (final f in Directory(artwork).listSync()) {
    final name = f.uri.pathSegments.last;
    if (!name.endsWith('.jpg')) continue;
    final codec = await ui.instantiateImageCodec(
      File(f.path).readAsBytesSync(),
    );
    images['/$name'] = (await codec.getNextFrame()).image;
    codec.dispose();
  }
}
