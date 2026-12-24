// People for the "Who's watching?" screen, with a last show each.
import 'dart:convert';

import 'package:otakase/core.dart';
import 'package:otakase/data/models.dart';
import 'package:otakase/data/profiles.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'auth_test.dart' show MemoryTokens;
import 'profiles_test.dart' show fastLock, profileClient;
import 'site_fixture.dart' show shows;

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

/// [people] profiles with ids from 1, waiting for one to be chosen. The
/// second has a tracker picture, the third is locked, the seventh is new.
/// [code] is the third one's code and [account] the account it is in.
/// Call [readShows] first.
Future<ProfileManager> household({
  required bool isTV,
  int people = 4,
  String code = 'UDLRUD',
  String account = '',
}) async {
  final hash = await fastLock('salt', code);
  SharedPreferences.setMockInitialValues({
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
            if (i == 2 || people == 1) ...{
              'lockHash': hash,
              'lockSalt': 'salt',
              'account': account,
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
  await m.initialize();
  return m;
}
