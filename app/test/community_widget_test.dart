import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:otakase/core.dart';
import 'package:otakase/data/app_updates.dart';
import 'package:otakase/data/auth.dart';
import 'package:otakase/data/catalog.dart';
import 'package:otakase/data/discord.dart';
import 'package:otakase/data/store.dart';
import 'package:otakase/main.dart';
import 'package:otakase/services.dart';
import 'package:otakase/ui/more_page.dart';
import 'package:otakase/ui/components.dart';
import 'package:otakase/ui/home_page.dart';
import 'package:otakase/ui/movie_page.dart';
import 'package:otakase/ui/notices_page.dart';
import 'package:otakase/ui/watch_party_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'auth_test.dart' show MemoryTokens, account, json;
import 'household.dart' show newcomer, withShows;
import 'site_fixture.dart' show readShows;
import 'widget_test.dart' as fixture;

class _Member implements DiscordBridge {
  @override
  bool get ready => true;
  @override
  String get name => 'Dana';
  @override
  String get base => 'https://account.otakase.com';
  @override
  Future<String> token() async => 'token';
  @override
  bool heartbeat(Map<String, dynamic> body) => true;
}

Future<AppServices> communityApp(
  WidgetTester tester, {
  bool tv = false,
  AppUpdates? updates,
}) async {
  await fixture.launch(tester, tv: tv);
  await tester.pumpWidget(const SizedBox());
  final client = MockClient((r) async {
    if (r.url.host == 'bot.xyverion.com') {
      return json({});
    }
    final query = jsonDecode(r.body)['query'] as String;
    if (query.contains('MediaListCollection')) {
      return json({
        'data': {
          'MediaListCollection': {
            'lists': [
              {
                'entries': [
                  {
                    'status': 'CURRENT',
                    'progress': 8,
                    'media': {
                      'id': 1,
                      'idMal': 1,
                      'title': {'romaji': 'Scheduled story'},
                      'status': 'RELEASING',
                      'episodes': 12,
                      'nextAiringEpisode': {
                        'episode': 9,
                        'airingAt':
                            DateTime.now()
                                .add(const Duration(days: 2, hours: 4))
                                .millisecondsSinceEpoch ~/
                            1000,
                      },
                    },
                  },
                ],
              },
            ],
          },
        },
      });
    }
    return json({
      'data': {
        'Viewer': {
          'statistics': {
            'anime': {
              'count': 2,
              'episodesWatched': 50,
              'minutesWatched': 1200,
              'statuses': [
                {'status': 'COMPLETED', 'count': 1},
              ],
            },
          },
          'favourites': {
            'anime': {'nodes': []},
          },
        },
      },
    });
  });
  final auth = AuthService(client: client, storage: MemoryTokens());
  auth.accounts['AniList'] = account('AniList');
  final store = AppStore(await SharedPreferences.getInstance());
  final s = AppServices(
    catalog: Catalog(client: client),
    store: store,
    core: CoreClient(),
    auth: auth,
    appUpdates: updates,
  );
  await tester.pumpWidget(OtakaseApp(services: s, isTV: tv));
  await tester.pumpAndSettle();
  return s;
}

void main() {
  for (final tv in [false, true]) {
    testWidgets(
      'caught-up airing story appears in Next episodes on ${tv ? 'TV' : 'phone'}',
      (tester) async {
        final s = await communityApp(tester, tv: tv);
        final row = find.byKey(const ValueKey('next-al:1'));
        await tester.ensureVisible(row);
        await tester.pumpAndSettle();
        expect(find.text('Next episodes'), findsOneWidget);
        expect(
          find.descendant(of: row, matching: find.text('Scheduled story')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: row, matching: find.text('Episode 9')),
          findsOneWidget,
        );
        expect(find.byType(ResumeCard), findsNothing);
        expect(s.store.history, isEmpty);
        await tester.pumpWidget(const SizedBox());
        await s.close();
      },
    );
  }
  for (final tv in [false, true]) {
    testWidgets('what Discord sends waits behind the bell (tv: $tv)', (
      tester,
    ) async {
      final s = await communityApp(tester, tv: tv);
      expect(s.newsUnread, 0);
      await s.discord.handleInbox([
        {
          'id': 'q1',
          'kind': 'queue',
          'anilist_id': 7,
          'title': 'Shared story',
          'text': 'You will like it',
          'from': 'Dana',
          'at': '2026-12-01T10:00:00Z',
        },
      ]);
      expect(
        s.discord.inbox.single['at'],
        DateTime.utc(2026, 12, 1, 10).millisecondsSinceEpoch,
      );
      expect(s.newsUnread, 1);
      await tester.pumpWidget(
        AppLayout(
          isTV: tv,
          child: MaterialApp(
            theme: ThemeData.dark(),
            home: NoticesPage(services: s, isTV: tv),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Shared story'), findsOneWidget);
      expect(find.text('Dana: You will like it'), findsOneWidget);
      expect(find.text('New'), findsOneWidget);
      expect(s.newsUnread, 0, reason: 'opening the page reads it');
      await tester.pumpWidget(const SizedBox());
      await s.close();
    });
  }
  testWidgets('the account page holds what is shared with Discord', (
    tester,
  ) async {
    readShows();
    final m = await newcomer(isTV: false);
    final s = withShows(m);
    await tester.pumpWidget(
      AppLayout(
        isTV: false,
        child: MaterialApp(
          theme: ThemeData.dark(),
          home: AccountsPage(services: s, isTV: false),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Sign in with Discord or Google'), findsOneWidget);
    expect(find.text('Share what I’m watching'), findsNothing);
    s.discord.bridge = _Member();
    await tester.pumpAndSettle();
    final share = find.text('Share what I’m watching');
    expect(share, findsOneWidget);
    expect(find.text('Ask to share finished scores'), findsOneWidget);
    expect(s.store.flag('DiscordShareWatching'), false);
    await tester.tap(share);
    await tester.pumpAndSettle();
    expect(s.store.flag('DiscordShareWatching'), true);
    await tester.pumpWidget(const SizedBox());
    await s.discord.close();
  });
  testWidgets('watch parties ask for the Discord sign-in, not a command', (
    tester,
  ) async {
    final s = await communityApp(tester);
    await tester.pumpWidget(
      AppLayout(
        isTV: false,
        child: MaterialApp(
          theme: ThemeData.dark(),
          home: WatchPartiesPage(services: s, isTV: false),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Sign in with Discord'), findsOneWidget);
    expect(find.textContaining('/link-app'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await s.close();
  });
  testWidgets('the film responds to D-pad and Back', (tester) async {
    final s = await communityApp(tester, tv: true);
    await tester.pumpWidget(
      AppLayout(
        isTV: true,
        child: MaterialApp(
          theme: ThemeData.dark(),
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                    builder: (_) =>
                        OtakaseMovie(services: s, isTV: true, milestone: 50),
                  ),
                ),
                child: const Text('Film'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Film'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Counting the Stars'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('The Voices'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('Memories That Never Fade'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Film'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await s.close();
  });
}
