import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:otakase/data/app_links.dart';
import 'package:otakase/data/auth.dart';
import 'package:otakase/data/catalog.dart';
import 'package:otakase/data/models.dart';
import 'package:otakase/desktop/link_inbox.dart';
import 'package:otakase/main.dart';
import 'package:otakase/player.dart';
import 'package:otakase/services.dart';
import 'package:otakase/ui/app_shell.dart';
import 'package:otakase/ui/show_page.dart';
import 'package:otakase/ui/watch_party_page.dart';

import 'auth_test.dart' show MemoryTokens, json;
import 'widget_test.dart' as fixture;

const partyId = '1234567890123456';

class HidingCatalog extends fixture.TestCatalog {
  @override
  Future<Anime> detail(Anime a, {required bool adult}) async =>
      throw const CatalogFailure('This title is unavailable.', statusCode: 403);
}

void main() {
  test('a play link names a show and maybe an episode', () {
    final plain = AppLink.parse('otakase://play/anilist/52991') as PlayLink;
    expect((plain.anilistId, plain.episode), (52991, null));
    final fifth =
        AppLink.parse('otakase://play/anilist/52991?ep=5') as PlayLink;
    expect((fifth.anilistId, fifth.episode), (52991, 5));
    final odd = AppLink.parse('otakase://play/anilist/1?ep=-5') as PlayLink;
    expect(odd.episode, isNull);
  });

  test('a party link names a party', () {
    for (final id in [partyId, '12345678901234567890']) {
      expect((AppLink.parse('otakase://party/$id') as PartyLink).id, id);
    }
  });

  test('a friend link carries a code, and comes back from its web page', () {
    for (final code in ['狐4827', '桜0000', '母1903']) {
      final web = friendLink(code);
      final said = web.queryParameters['friend']!;
      expect(said, matches(r'^[a-z]{2,12}(-[a-z]{2,12}){0,2}-[0-9]{4}$'));
      expect(
        (AppLink.parse('otakase://friend/$said') as FriendLink).code,
        code,
      );
    }
    expect('${friendLink('桜0000')}', endsWith('?friend=cherry-blossom-0000'));
  });

  test('anything else is no link', () {
    for (final input in [
      'otakase://friend',
      'otakase://friend/fox-482',
      'otakase://friend/fox-48270',
      'otakase://friend/unicorn-4827',
      'otakase://friend/fox4827',
      'otakase://friend/fox-4827/x',
      'otakase://friend/Fox-4827?x=1',
      '',
      'otakase:',
      'otakase://play',
      'otakase://play/anilist',
      'otakase://play/anilist/0',
      'otakase://play/anilist/1234567890',
      'otakase://play/anilist/12/34',
      'otakase://play/anilist/12%2F34',
      'otakase://play/mal/12',
      'otakase://party/123',
      'otakase://party/123456789012345678901',
      'otakase://party/$partyId/..',
      'otakase://login?state=x',
      'https://play/anilist/12',
      '--launcher',
      'otakase://play/anilist/12?ep=1&x=${'a' * 300}',
      'otakase://%',
    ]) {
      expect(AppLink.parse(input), isNull, reason: input);
    }
  });

  group('link inbox', () {
    late Directory dir;
    setUp(() async => dir = await Directory.systemTemp.createTemp('links'));
    tearDown(() => dir.delete(recursive: true));

    test('gives its owner the links that come in', () async {
      final links = Directory('${dir.path}/links');
      await links.create();
      await File('${links.path}/link').writeAsString('left by a crash');
      final inbox = await LinkInbox.open(dir, link: 'the one it opens itself');
      final got = StreamController<String>();
      inbox!.listen(got.add);
      final next = got.stream.first;
      await File('${links.path}/link.1').writeAsString('otakase://party/1');
      await File('${links.path}/link.1').rename('${links.path}/link');
      expect(await next, 'otakase://party/1');
      await inbox.close();
      await got.close();
    });

    test('passes a link to the app that is already open', () async {
      // A lock only keeps other processes out, so one has to hold it.
      final links = Directory('${dir.path}/links');
      await links.create();
      final script = File('${dir.path}/hold.dart');
      await script.writeAsString('''
import 'dart:io';
Future<void> main(List<String> args) async {
  final lock = await File(args.single).open(mode: FileMode.append);
  await lock.lock();
  print('held');
  await stdin.first;
}
''');
      final sdk = '${Platform.environment['FLUTTER_ROOT']}/bin/cache/dart-sdk';
      final other = await Process.start('$sdk/bin/dart', [
        script.path,
        '${links.path}/lock',
      ]);
      addTearDown(other.kill);
      await other.stdout.transform(utf8.decoder).first;
      expect(await LinkInbox.open(dir), isNull);
      expect(await File('${links.path}/link').exists(), isFalse);
      expect(await LinkInbox.open(dir, link: 'otakase://party/1'), isNull);
      expect(
        await File('${links.path}/link').readAsString(),
        'otakase://party/1',
      );
    });
  });

  group('in the app', () {
    tearDown(AppLinks.instance.take);

    testWidgets('a play link opens the show at its episode, unplayed', (
      tester,
    ) async {
      AppLinks.instance.add('otakase://play/anilist/52991?ep=5');
      await fixture.launch(tester);
      expect(find.byType(ShowPage), findsOneWidget);
      expect(find.text('Play episode 5'), findsOneWidget);
      expect(find.byType(PlayerPage), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a link that comes in later opens too', (tester) async {
      await fixture.launch(tester, tv: true);
      expect(find.byType(ShowPage), findsNothing);
      AppLinks.instance.add('otakase://play/anilist/52991');
      await tester.pumpAndSettle();
      expect(find.text('Play episode 1'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a party link waits for Join', (tester) async {
      await fixture.launch(tester);
      final base = tester.widget<AppShell>(find.byType(AppShell)).services;
      await tester.pumpWidget(const SizedBox());
      final tokens = MemoryTokens();
      tokens.values['discord.link'] = jsonEncode({
        'token': 'app-secret',
        'discord_name': 'Reader',
      });
      final asked = <String>[];
      final client = MockClient((r) async {
        asked.add(r.url.path);
        if (r.url.path != '/v1/parties') return json({}, 500);
        return json({
          'parties': [
            {'id': partyId, 'title': 'Friday night', 'sync': true},
          ],
        });
      });
      final services = AppServices(
        catalog: Catalog(client: client),
        store: base.store,
        core: base.core,
        auth: AuthService(client: client, storage: tokens),
      );
      AppLinks.instance.add('otakase://party/$partyId');
      await tester.pumpWidget(OtakaseApp(services: services, isTV: false));
      await tester.pumpAndSettle();
      expect(find.byType(WatchPartiesPage), findsOneWidget);
      // Its name shows though the Discord link was read later.
      expect(find.text('Friday night'), findsNWidgets(2));
      expect(services.party.active, isFalse);
      expect(asked.where((path) => path.contains('/v1/party/')), isEmpty);
      await services.discord.close();
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a hidden title says so and stays closed', (tester) async {
      await fixture.launch(tester);
      final services = tester.widget<AppShell>(find.byType(AppShell)).services;
      await tester.pumpWidget(const SizedBox());
      final hiding = AppServices(
        catalog: HidingCatalog(),
        store: services.store,
        core: services.core,
      );
      await tester.pumpWidget(OtakaseApp(services: hiding, isTV: false));
      await tester.pumpAndSettle();
      AppLinks.instance.add('otakase://play/anilist/7');
      await tester.pumpAndSettle();
      expect(find.byType(ShowPage), findsNothing);
      expect(find.text('This title is unavailable.'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });
  });
}
