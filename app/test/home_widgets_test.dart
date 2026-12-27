import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:otakase/data/continuation.dart';
import 'package:otakase/data/home_widgets.dart';
import 'package:otakase/data/models.dart';
import 'package:otakase/data/trakt.dart';
import 'package:otakase/words/words.dart';
import 'package:shared_preferences/shared_preferences.dart';

const channel = MethodChannel('otakase/device');
Future<void> settle(WidgetTester t) async {
  await t.pump(const Duration(seconds: 3));
  await t.pump();
}

const show = Anime(
  id: 7,
  title: 'Overgeared',
  cover: 'https://example.com/cover.jpg',
  banner: 'https://example.com/banner.jpg',
  episodes: 12,
);

void main() {
  late SharedPreferences preferences;
  final sent = <Map<Object?, Object?>>[];

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    preferences = await SharedPreferences.getInstance();
    sent.clear();
    HomeWidgets.debugPhone = true;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          if (call.method == 'widgets') {
            sent.add(call.arguments as Map<Object?, Object?>);
          }
          return null;
        });
  });
  tearDown(() {
    HomeWidgets.debugPhone = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  final entry = WatchEntry(
    anime: show,
    episode: 5,
    position: 600,
    duration: 1200,
  );
  const film = MediaTitle(kind: 'movie', trakt: 9, title: 'Interstellar');
  final filmEntry = WatchEntry(
    anime: const Anime(id: -28, title: 'Interstellar', format: 'MOVIE'),
    episode: 0,
    position: 7200,
    duration: 10140,
  );

  void offer({
    String profile = '1',
    List<WidgetShow>? shows,
    List<UpcomingEpisode> next = const [],
  }) => HomeWidgets.instance.offer(
    preferences: preferences,
    profile: profile,
    shows:
        shows ??
        [
          WidgetShow(entry, detail: WidgetShow.line(entry)),
          WidgetShow(
            filmEntry,
            title: film,
            detail: WidgetShow.line(filmEntry),
          ),
        ],
    next: next,
  );

  testWidgets('Home gives both widgets their rows once it settled', (t) async {
    offer(shows: const []);
    offer(next: const [UpcomingEpisode(show, 7, 1798500000)]);
    expect(sent, isEmpty);
    await settle(t);
    final row = sent.single['continue']! as List;
    expect(row.first, {
      'key': '${show.key}#5',
      'title': 'Overgeared',
      'detail': 'Episode 5',
      'wide': show.banner,
      'tall': show.cover,
      'progress': .5,
    });
    expect((row.last as Map)['detail'], '49 min left');
    expect(sent.single['next'], [
      {
        'id': 7,
        'title': 'Overgeared',
        'episode': 7,
        'at': 1798500000,
        'tall': show.cover,
      },
    ]);
    // Home is built again and again; the phone hears of changes only.
    offer(next: const [UpcomingEpisode(show, 7, 1798500000)]);
    await settle(t);
    expect(sent, hasLength(1));
    // Another language changes the words of the widgets themselves.
    addTearDown(() => appLanguage.value = AppLanguage.english);
    appLanguage.value = AppLanguage.lithuanian;
    offer(next: const [UpcomingEpisode(show, 7, 1798500000)]);
    await settle(t);
    expect(sent, hasLength(2));
  });

  testWidgets('a press finds its show again, in its own profile', (t) async {
    offer(profile: '2');
    await settle(t);
    WidgetShow? pressed(String page, {String profile = '2'}) => HomeWidgets
        .instance
        .pressed(page, preferences: preferences, profile: profile);
    final page = 'continue:${show.key}#5';
    expect(HomeWidgets.isPage(page), isTrue);
    expect(HomeWidgets.isPage('notices'), isFalse);
    final found = pressed(page)!;
    expect(found.entry.episode, 5);
    expect(found.entry.anime.title, 'Overgeared');
    expect(found.title, isNull);
    expect(
      pressed('continue:${filmEntry.anime.key}#0')!.title!.title,
      'Interstellar',
    );
    expect(pressed(page, profile: '1'), isNull);
    expect(pressed('continue:gone'), isNull);
    await preferences.setString('HomeWidgets.shows', 'damaged');
    expect(pressed(page), isNull);
  });

  testWidgets('nothing leaves other devices', (t) async {
    HomeWidgets.debugPhone = false;
    offer(profile: '3');
    await settle(t);
    expect(sent, isEmpty);
  });
}
