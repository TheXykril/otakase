import 'package:flutter_test/flutter_test.dart';
import 'package:otakase/core.dart';
import 'package:otakase/data/account.dart';
import 'package:otakase/data/account_center.dart';
import 'package:otakase/data/account_vault.dart';
import 'package:otakase/data/profiles.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'account_test.dart' show FakeServer, device;
import 'auth_test.dart' show MemoryTokens;
import 'profiles_test.dart' show fastLock, manager, profileClient;

/// The app as it starts on a device, asking a new profile its questions.
Future<ProfileManager> start({bool tv = false, FakeServer? server}) async {
  final preferences = await SharedPreferences.getInstance();
  final tokens = MemoryTokens();
  final m = ProfileManager(
    preferences: preferences,
    tokens: tokens,
    core: CoreClient(),
    isTV: tv,
    clientFactory: profileClient,
    hashLock: fastLock,
    platformCallbacks: false,
    setsUp: true,
  );
  if (server != null) await accountsFor(m, server);
  await m.initialize();
  addTearDown(m.close);
  return m;
}

Future<void> accountsFor(ProfileManager m, FakeServer server) async {
  final tokens = MemoryTokens();
  m.accounts = AccountCenter(
    profiles: m,
    preferences: m.preferences,
    tokens: tokens,
    device: device,
    observeLifecycle: false,
    manager: AccountManager(
      tokens: tokens,
      device: device,
      client: server.client(),
      keys: TokenStoreKeys(tokens),
    ),
  );
  await m.accounts!.initialize();
}

Future<AccountSession> signIn(ProfileManager m) async {
  await m.accounts!.manager.begin();
  await m.accounts!.manager.accept(Uri.parse('otakase://account?code=abc'));
  return m.accounts!.manager.accounts.last;
}

/// Puts profiles in the account, as another device would.
void fill(FakeServer server, Map<String, Map<String, Object>> profiles) {
  server.version++;
  for (final MapEntry(key: id, value: fields) in profiles.entries) {
    server.docs['$id|profile'] = {
      'fields': fields,
      'times': {for (final key in fields.keys) key: 5},
      'version': server.version,
    };
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('who gets the questions', () {
    test('a new device, until they are through', () async {
      final m = await start();
      expect(m.setupStep('1'), 0);
      expect(m.settingUp, isTrue);
      await m.setSetupStep('1', 3);
      // Killed while a browser was open: it goes on where it was.
      await m.close();
      final again = await start();
      expect(again.setupStep('1'), 3);
      await again.finishSetup('1');
      await again.close();
      expect((await start()).settingUp, isFalse);
    });

    test('nobody who already used the app', () async {
      await (await manager()).close();
      expect((await start()).settingUp, isFalse);
      // Not from before there were profiles either.
      SharedPreferences.setMockInitialValues({'settings.v1': '{}'});
      expect((await start()).settingUp, isFalse);
    });

    test('a new profile, and giving it up goes back', () async {
      SharedPreferences.setMockInitialValues({});
      final m = await manager();
      await m.add('Noa');
      await m.addForSetup();
      final fresh = m.activeId;
      expect(m.settingUp, isTrue);
      expect(m.session!.profileId, fresh);
      await m.cancelSetup();
      expect(m.activeId, '1');
      expect(m.session!.profileId, '1');
      expect(m.profiles, hasLength(2));
      expect(m.setupStep(fresh), isNull);
    });
  });

  group('two accounts on one TV', () {
    test('both keep their first profile, which is number 1 in each', () async {
      final m = await manager();
      await m.bind('1', 'mika');
      await m.upsertSynced('noa', '1', {'name': 'Noa'});
      expect(m.profiles.map((p) => p.name), ['Profile 1', 'Noa']);
      final noa = m.inAccount('noa', '1')!;
      expect(noa.id, isNot('1'));
      await m.upsertSynced('noa', '1', {'name': 'Noah'});
      await m.upsertSynced('mika', '1', {'name': 'Mika'});
      expect(m.profiles.map((p) => p.name), ['Mika', 'Noah']);

      // The other id outlives a restart, and signing out and in again.
      await m.unbindAll('noa');
      await m.close();
      final again = await manager();
      await again.upsertSynced('noa', '1', {'name': 'Noa'});
      expect(again.profiles, hasLength(2));
      expect(again.inAccount('noa', '1')!.id, noa.id);
      await again.delete(noa.id);
      expect(again.deletedSynced('noa'), ['1']);
    });

    test('settings go up and come down under the account’s id', () async {
      final server = FakeServer();
      fill(server, {
        '1': {'name': 'Noa'},
      });
      final m = await start(server: server);
      await m.finishSetup('1');
      await m.bind('1', 'mika');
      await m.addForSetup();
      final session = await signIn(m);
      expect(await m.accounts!.settleSetup(session, known: false), isTrue);
      expect(m.profiles.map((p) => p.name), ['Profile 1', 'Noa']);
      expect(m.active.name, 'Noa');
      expect(m.settingUp, isFalse);

      await m.session!.store.set('Quality', '720');
      final sync = m.accounts!.runFor(session.id)!.sync;
      await sync.sync();
      expect((server.docs['1|settings']!['fields'] as Map)['Quality'], '720');
      server.version++;
      server.docs['1|settings'] = {
        'fields': {'Quality': '480'},
        'times': {'Quality': DateTime.now().millisecondsSinceEpoch + 60000},
        'version': server.version,
      };
      await sync.sync();
      expect(m.session!.store.text('Quality'), '480');
    });
  });

  group('signing in while setting up', () {
    test('a new account takes the profile and the questions go on', () async {
      final server = FakeServer()..avatar = 'https://cdn/alice.png';
      final m = await start(server: server);
      final session = await signIn(m);
      expect(await m.accounts!.settleSetup(session, known: false), isFalse);
      expect(m.active.account, session.id);
      expect(m.settingUp, isTrue);

      // The account's picture stands in for the kanji until one is picked.
      await m.edit('1', name: 'Alice', color: profileColors[1], picture: true);
      expect(m.active.avatar, 'https://cdn/alice.png');
      await m.accounts!.runFor(session.id)!.sync.sync();
      expect((server.docs['1|look']!['fields'] as Map)['picture'], isTrue);
      await m.edit(
        '1',
        name: 'Alice',
        color: profileColors[1],
        mark: '星',
        picture: false,
      );
      expect(m.active.avatar, '');
    });

    test('an account with one profile opens it', () async {
      final server = FakeServer();
      fill(server, {
        'abc': {'name': 'Alice'},
      });
      final m = await start(server: server);
      await m.accounts!.settleSetup(await signIn(m), known: false);
      expect(m.profiles.map((p) => p.id), ['abc']);
      expect(m.session!.profileId, 'abc');
      expect(m.settingUp, isFalse);
    });

    test('an account with more asks who is watching', () async {
      final server = FakeServer();
      fill(server, {
        '1': {'name': 'Alice'},
        'kids': {'name': 'Kids'},
      });
      final m = await start(server: server);
      await m.accounts!.settleSetup(await signIn(m), known: false);
      expect(m.profiles.map((p) => p.name), ['Alice', 'Kids']);
      expect(m.session, isNull);
      await m.switchTo('1');
      expect(m.settingUp, isFalse);
    });

    test('the same login again puts a second profile in its account', () async {
      final server = FakeServer();
      final m = await start(server: server);
      await m.accounts!.settleSetup(await signIn(m), known: false);
      await m.finishSetup('1');
      await m.addForSetup();
      final session = await signIn(m);
      expect(await m.accounts!.settleSetup(session, known: true), isFalse);
      expect(m.boundTo(session.id), hasLength(2));
      expect(m.settingUp, isTrue);
      // The new session carries on syncing.
      final sync = m.accounts!.runFor(session.id)!.sync;
      await sync.sync();
      expect(sync.lastError, isNull);
      expect(server.docs, contains('${m.activeId}|profile'));
    });

    test('an account server out of reach says so', () async {
      final server = FakeServer();
      final m = await start(server: server);
      final session = await signIn(m);
      server.unreachable = (r) => r.url.path.endsWith('/sync');
      await expectLater(
        m.accounts!.settleSetup(session, known: false),
        throwsA(isA<AccountFailure>()),
      );
      expect(m.settingUp, isTrue);
      expect(m.active.account, '');
    });
  });
}
