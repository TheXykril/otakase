// People for the "Who's watching?" screen, with a last show each.
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:otakase/core.dart';
import 'package:otakase/data/account.dart';
import 'package:otakase/data/account_center.dart';
import 'package:otakase/data/models.dart';
import 'package:otakase/data/profiles.dart';
import 'package:otakase/data/store.dart';
import 'package:otakase/main.dart';
import 'package:otakase/services.dart';
import 'package:otakase/ui/first_start.dart';
import 'package:otakase/ui/first_start_sign_in.dart';
import 'package:otakase/words/words.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'account_test.dart' show FakeServer, device;
import 'auth_test.dart' show MemoryTokens;
import 'profiles_test.dart' show fastLock, profileClient;
import 'site_fixture.dart' show SiteCatalog, art, shows;

const householdNames = [
  'Mika',
  'Noa',
  'Dad',
  'Living room',
  'Grandma',
  'Sleepover crew',
  'Christopher',
  'Kids',
];

AppLanguage _deviceLanguage = AppLanguage.english;

/// Sets the device of this test to [language], and what shows on it too.
void speak(AppLanguage language) {
  void set(AppLanguage language) =>
      _deviceLanguage = appLanguage.value = language;
  set(language);
  addTearDown(() => set(AppLanguage.english));
}

/// [people] profiles with ids from 1, waiting for one to be chosen. The
/// second has a tracker picture, the third is locked, the seventh is new.
/// [code] is the third one's code and [account] the account it is in. With
/// [ruler] the first and the fourth are in the account of the owner of
/// Otakase.
/// Call [readShows] first.
Future<ProfileManager> household({
  required bool isTV,
  int people = 4,
  String code = 'UDLRUD',
  String account = '',
  bool ruler = false,
}) async {
  final hash = await fastLock('salt', code);
  SharedPreferences.setMockInitialValues({
    deviceLanguageKey: _deviceLanguage.code,
    'profiles.askOnStart': true,
    'profiles.v1': jsonEncode({
      'active': '1',
      'profiles': [
        for (var i = 0; i < people; i++)
          {
            'id': '${i + 1}',
            'name': householdNames[i],
            'color': profileColors[i],
            if (i == 1) 'avatar': shows[4].cover,
            if (ruler && (i == 0 || i == 3)) 'account': 'ruler',
            if (i == 2 || people == 1) ...{
              'lockHash': hash,
              'lockSalt': 'salt',
              if (account.isNotEmpty) 'account': account,
            },
          },
      ],
    }),
    for (var i = 0; i < people; i++)
      if (i != 6)
        'profile.${i + 1}.history.v1': jsonEncode([
          WatchEntry(
            anime: shows[i % shows.length],
            episode: 3,
            position: 400,
            duration: 1420,
            updated: 1,
          ).toJson(),
        ]),
  });
  final m = ProfileManager(
    preferences: await SharedPreferences.getInstance(),
    tokens: MemoryTokens(),
    core: CoreClient(),
    isTV: isTV,
    clientFactory: profileClient,
    hashLock: fastLock,
    platformCallbacks: false,
  );
  if (ruler) {
    await m.tokens.write(
      'otakase.accounts',
      jsonEncode([
        {'id': 'ruler', 'owner': true},
      ]),
    );
    m.accounts = AccountCenter(
      profiles: m,
      preferences: m.preferences,
      tokens: m.tokens,
      device: device,
      observeLifecycle: false,
    );
    await m.accounts!.manager.initialize();
  }
  await m.initialize();
  return m;
}

/// The app on a new device, with its profile at [step] of the questions.
/// With [adding] it is a second profile, next to Mika's.
Future<ProfileManager> newcomer({
  required bool isTV,
  SetupStep step = SetupStep.signIn,
  bool adding = false,
  FakeServer? server,
}) async {
  SharedPreferences.setMockInitialValues({
    deviceLanguageKey: _deviceLanguage.code,
  });
  final m = ProfileManager(
    preferences: await SharedPreferences.getInstance(),
    tokens: MemoryTokens(),
    core: CoreClient(),
    isTV: isTV,
    clientFactory: profileClient,
    hashLock: fastLock,
    platformCallbacks: false,
    setsUp: true,
  );
  m.accounts = AccountCenter(
    profiles: m,
    preferences: m.preferences,
    tokens: m.tokens,
    device: device,
    observeLifecycle: false,
    manager: AccountManager(
      tokens: m.tokens,
      device: device,
      client: (server ?? FakeServer()).client(),
    ),
  );
  await m.accounts!.initialize();
  await m.initialize();
  if (adding) {
    await m.edit('1', name: 'Mika', color: profileColors[0], mark: '狐');
    await m.finishSetup('1');
    await m.addForSetup();
  }
  await m.setSetupStep(m.activeId, step.index);
  return m;
}

/// [m]'s open profile with the shows of the website fixture to pick from.
AppServices withShows(ProfileManager m) => AppServices(
  catalog: SiteCatalog(shows.first),
  store: AppStore(m.preferences, namespace: 'profile.${m.activeId}.'),
  core: CoreClient(),
  profiles: m,
  profileId: m.activeId,
);

/// Puts [step] of the first start on screen; [adding] as for [newcomer].
Future<ProfileManager> showSetup(
  WidgetTester tester,
  SetupStep step, {
  required bool isTV,
  bool adding = false,
  Widget Function(Widget app) frame = art,
}) async {
  final m = await newcomer(isTV: isTV, step: step, adding: adding);
  await tester.pumpWidget(
    frame(OtakaseApp(services: withShows(m), isTV: isTV)),
  );
  // The logos on the sign-in buttons are real files, which load outside the
  // test's clock.
  final page = tester.element(find.byType(OtakaseApp));
  await tester.runAsync(() async {
    for (final provider in LoginProvider.values) {
      await precacheImage(
        AssetImage('assets/brand/${provider.name}.png'),
        page,
      );
    }
  });
  await tester.pumpAndSettle();
  return m;
}
