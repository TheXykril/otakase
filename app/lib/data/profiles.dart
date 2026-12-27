import 'dart:async';
import 'dart:convert';
import 'dart:isolate';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'app_log.dart';
import '../core.dart';
import '../services.dart';
import 'account_center.dart';
import 'auth.dart';
import 'catalog.dart';
import 'festival.dart';
import 'models.dart';
import 'movies.dart';
import 'store.dart';
import '../words/words.dart';
import 'steady_client.dart';

/// The most profiles on a device, and in an account: the account Worker has
/// the same limit in sync.js.
const maxProfiles = 8;

/// One for each of [maxProfiles].
const profileColors = [
  0xffd2492f,
  0xff9bb67a,
  0xff7fa2c4,
  0xffe3b45a,
  0xffb892ba,
  0xffb9b0a4,
  0xff5fb0a5,
  0xffe29aa5,
];

/// The kanji a profile can carry, each with its meaning.
/// NotoSerifJP-Marks.ttf holds only these, 誰 and 封, so a new one here needs
/// the font cut again.
const profileMarks = {
  '狐': 'Fox',
  '猫': 'Cat',
  '犬': 'Dog',
  '虎': 'Tiger',
  '狼': 'Wolf',
  '熊': 'Bear',
  '兎': 'Rabbit',
  '鶴': 'Crane',
  '亀': 'Turtle',
  '龍': 'Dragon',
  '鬼': 'Demon',
  '星': 'Star',
  '月': 'Moon',
  '空': 'Sky',
  '海': 'Sea',
  '風': 'Wind',
  '雷': 'Thunder',
  '雪': 'Snow',
  '火': 'Fire',
  '花': 'Flower',
  '桜': 'Cherry blossom',
  '剣': 'Sword',
  '父': 'Father',
  '母': 'Mother',
};
String _randomHex(int length) => List.generate(
  length,
  (_) => Random.secure().nextInt(256).toRadixString(16).padLeft(2, '0'),
).join();

Future<String> deriveProfileLock(String salt, String code) => Isolate.run(() {
  final hmac = Hmac(sha256, utf8.encode(code));
  var u = hmac.convert([...utf8.encode(salt), 0, 0, 0, 1]).bytes;
  final result = List<int>.from(u);
  for (var i = 1; i < 100000; i++) {
    u = hmac.convert(u).bytes;
    for (var j = 0; j < result.length; j++) {
      result[j] ^= u[j];
    }
  }
  return base64UrlEncode(result);
});
bool _sameHash(String a, String b) {
  if (a.length != b.length) return false;
  var difference = 0;
  for (var i = 0; i < a.length; i++) {
    difference |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
  }
  return difference == 0;
}

bool validDirectionCode(String code) => RegExp(r'^[UDLR]{4,8}$').hasMatch(code);

class Profile {
  /// The name of a new profile, until somebody gives it one.
  static final _newName = RegExp(r'^(Profile|Profilis) \d+$');
  static String newName(int n) => tr('Profile {n}', {'n': n});
  bool get named => !_newName.hasMatch(name);

  const Profile({
    required this.id,
    required this.name,
    this.color = 0xffd2492f,
    this.mark = '',
    this.mask = '',
    this.picture = false,
    this.plain = false,
    this.avatar = '',
    this.lockHash = '',
    this.lockSalt = '',
    this.failures = 0,
    this.lockUntil = 0,
    this.account = '',
    this.remote = '',
  });
  final String id, name, avatar, lockHash, lockSalt;

  /// One of [profileMarks], shown where there is no [avatar].
  final String mark;

  /// The name of the mask it wears from the night market, or ''.
  final String mask;

  /// Shows the Discord or Google picture of [account] rather than [mark]. A
  /// tracker's picture goes before both.
  final bool picture;

  /// Keeps the book in [color] where it could be golden; see
  /// [ProfileManager.gilded].
  final bool plain;

  /// The Otakase account this profile syncs with, '' for this device only.
  final String account;

  /// "account/id" where the account knows this profile by another id than
  /// this device does. Every account's first profile is number 1, so two
  /// people's accounts on one TV both bring a 1.
  final String remote;

  /// The id the account knows this profile by.
  String get syncId => remote.startsWith('$account/')
      ? remote.substring(account.length + 1)
      : id;
  final int color, failures, lockUntil;
  bool get locked => lockHash.isNotEmpty;
  Profile copyWith({
    String? name,
    int? color,
    String? mark,
    String? mask,
    bool? picture,
    bool? plain,
    String? avatar,
    String? lockHash,
    String? lockSalt,
    int? failures,
    int? lockUntil,
    String? account,
  }) => Profile(
    id: id,
    name: name ?? this.name,
    color: color ?? this.color,
    mark: mark ?? this.mark,
    mask: mask ?? this.mask,
    picture: picture ?? this.picture,
    plain: plain ?? this.plain,
    avatar: avatar ?? this.avatar,
    lockHash: lockHash ?? this.lockHash,
    lockSalt: lockSalt ?? this.lockSalt,
    failures: failures ?? this.failures,
    lockUntil: lockUntil ?? this.lockUntil,
    account: account ?? this.account,
    remote: remote,
  );
  Json toJson() => {
    'id': id,
    'name': name,
    'color': color,
    'mark': mark,
    if (mask.isNotEmpty) 'mask': mask,
    if (picture) 'picture': true,
    if (plain) 'plain': true,
    'avatar': avatar,
    'lockHash': lockHash,
    'lockSalt': lockSalt,
    'failures': failures,
    'lockUntil': lockUntil,
    if (account.isNotEmpty) 'account': account,
    if (remote.isNotEmpty) 'remote': remote,
  };
  factory Profile.fromJson(Json j) => Profile(
    id: j['id'] as String,
    name: j['name'] as String,
    color: number(j['color']),
    mark: j['mark'] as String? ?? '',
    mask: j['mask'] as String? ?? '',
    picture: j['picture'] == true,
    plain: j['plain'] == true,
    avatar: j['avatar'] as String? ?? '',
    lockHash: j['lockHash'] as String? ?? '',
    lockSalt: j['lockSalt'] as String? ?? '',
    failures: number(j['failures']),
    lockUntil: number(j['lockUntil']),
    account: j['account'] as String? ?? '',
    remote: j['remote'] as String? ?? '',
  );
}

/// The show, film or series a profile watched last, and where it stopped.
class LastWatched {
  const LastWatched({
    required this.title,
    required this.art,
    required this.place,
    this.position = 0,
    this.duration = 0,
  });

  /// [place] is the episode, '' for a film.
  final String title, art, place;
  final int position, duration;

  /// "Ep 03 · 17 min left", or what of it is known.
  String get progress => [
    if (place.isNotEmpty) place,
    if (position > 0 && duration > position)
      tr('{minutes} min left', {
        'minutes': ((duration - position) / 60).ceil(),
      }),
  ].join(' · ');
}

class ProfileUnlock {
  const ProfileUnlock._(this.id, this.nonce, this.expires);
  final String id, nonce;
  final DateTime expires;
}

class ProfileLocked implements Exception {
  const ProfileLocked();
  @override
  String toString() => tr('Enter this profile’s direction code.');
}

class ProfileTokens implements TokenStore {
  ProfileTokens(this.base, this.preferences, this.profileId);

  /// Hears every saved login, so the account vault can carry it.
  static void Function(String profile, String key, String? value)? written;
  final TokenStore base;
  final SharedPreferences preferences;
  final String profileId;
  bool active = true;
  Future<void> _writing = Future<void>.value();
  String get prefix => 'profile.$profileId.';
  @override
  Future<String?> read(String key) async {
    if (!active) return null;
    final value = await base.read('$prefix$key');
    return active ? value : null;
  }

  @override
  Future<void> write(String key, String? value) =>
      _writing = _writing.catchError((Object _) {}).then((_) async {
        if (!active) return;
        final keys = {
          ...preferences.getStringList('${prefix}secure.keys') ?? <String>[],
        };
        if (value != null) {
          keys.add(key);
          await preferences.setStringList(
            '${prefix}secure.keys',
            keys.toList()..sort(),
          );
        }
        await base.write('$prefix$key', value);
        written?.call(profileId, key, value);
        if (value == null) keys.remove(key);
        await preferences.setStringList(
          '${prefix}secure.keys',
          keys.toList()..sort(),
        );
      });
  Future<void> deactivate() async {
    active = false;
    await _writing.catchError((Object _) {});
  }

  Future<void> clear() async {
    final keys = {
      ...preferences.getStringList('${prefix}secure.keys') ?? <String>[],
      'account.AniList',
      'account.MAL',
      'login.pending',
      'discord.link',
    };
    for (final key in keys) {
      await base.write('$prefix$key', null);
    }
    await preferences.remove('${prefix}secure.keys');
  }
}

class ProfileManager extends ChangeNotifier {
  ProfileManager({
    required this.preferences,
    required this.tokens,
    required this.core,
    required this.isTV,
    http.Client Function()? clientFactory,
    DateTime Function()? now,
    Future<String> Function(String, String)? hashLock,
    this.platformCallbacks = true,
    this.setsUp = false,
  }) : clientFactory =
           clientFactory ?? (() => SteadyClient(LoggedClient('http'))),
       now = now ?? DateTime.now,
       hashLock = hashLock ?? deriveProfileLock;
  final SharedPreferences preferences;
  final TokenStore tokens;
  final CoreClient core;
  final bool isTV, platformCallbacks;

  /// Whether the first profile on a new device is asked the setup questions.
  final bool setsUp;
  final http.Client Function() clientFactory;
  final DateTime Function() now;
  final Future<String> Function(String, String) hashLock;
  final _profiles = <Profile>[];
  final _unlocks = <String, String>{};
  List<Profile> get profiles => List.unmodifiable(_profiles);
  String activeId = '1';
  AppServices? session;

  /// The Otakase accounts on this device, set once at start.
  AccountCenter? accounts;
  int generation = 0;
  bool busy = false, closed = false;

  /// The page someone picked a profile on stays up while that profile loads.
  bool staying = false;

  /// Takes that page off the screen, before the profile shows.
  Future<void> Function()? leave;
  bool initialized = false;
  bool _disposed = false;
  @override
  void notifyListeners() {
    if (!closed) super.notifyListeners();
  }

  String? error;
  bool get askOnStart => preferences.getBool('profiles.askOnStart') ?? isTV;
  Profile get active => _profiles.firstWhere(
    (p) => p.id == activeId,
    orElse: () => _profiles.first,
  );
  Profile profile(String id) => _profiles.firstWhere((p) => p.id == id);
  Future<void> initialize({String? playbackProfile}) async {
    if (session != null) return;
    _profiles.clear();
    error = null;
    final raw = preferences.getString('profiles.v1');
    if (raw != null) {
      final data = (jsonDecode(raw) as Map).cast<String, dynamic>();
      final seen = <String>{};
      for (final row in data['profiles'] as List) {
        final p = Profile.fromJson((row as Map).cast<String, dynamic>());
        if (seen.add(p.id) && _profiles.length < maxProfiles) {
          _profiles.add(p);
        }
      }
      activeId = data['active'] as String? ?? '1';
    }
    if (_profiles.isEmpty) {
      if (raw != null) throw StateError(tr('The saved profile list is empty.'));
      _profiles.add(const Profile(id: '1', name: 'Profile 1'));
      activeId = '1';
      final used = await _migrate();
      if (setsUp && !used) await setSetupStep('1', 0);
    }
    if (!_profiles.any((p) => p.id == activeId)) activeId = _profiles.first.id;
    _speak();
    if (_profiles.any((p) => p.mark.isEmpty)) {
      for (final p in _profiles.where((p) => p.mark.isEmpty).toList()) {
        _replace(p.copyWith(mark: nextMark));
      }
      await _save();
    }
    if (playbackProfile != null) {
      if (!_profiles.any((p) => p.id == playbackProfile)) {
        throw StateError(tr('The selected playback profile was removed.'));
      }
      activeId = playbackProfile;
    }
    initialized = true;
    if ((playbackProfile != null || !(askOnStart && _profiles.length > 1)) &&
        !asks(active)) {
      await switchTo(activeId);
    }
    notifyListeners();
  }

  /// Moves what the app saved before it had profiles into the first one.
  /// True when there was anything.
  Future<bool> _migrate() async {
    final scoped = ProfileTokens(tokens, preferences, '1');
    var used = false;
    for (final key in ['settings.v1', 'history.v1']) {
      final value = preferences.getString(key);
      used |= value != null;
      if (value != null && !preferences.containsKey('profile.1.$key')) {
        if (!await preferences.setString('profile.1.$key', value)) {
          throw StateError(tr('Unable to migrate profile settings.'));
        }
      }
    }
    for (final key in [
      'account.AniList',
      'account.MAL',
      'login.pending',
      'discord.link',
    ]) {
      final value = await tokens.read(key);
      used |= value != null;
      if (value != null && await scoped.read(key) == null) {
        await scoped.write(key, value);
      }
    }
    await _save();
    for (final key in ['settings.v1', 'history.v1']) {
      await preferences.remove(key);
    }
    for (final key in [
      'account.AniList',
      'account.MAL',
      'login.pending',
      'discord.link',
    ]) {
      await tokens.write(key, null);
    }
    return used;
  }

  Future<void> _save() async {
    final saved = await preferences.setString(
      'profiles.v1',
      jsonEncode({
        'active': activeId,
        'profiles': _profiles.map((p) => p.toJson()).toList(),
      }),
    );
    if (!saved) throw StateError(tr('Unable to save profiles.'));
  }

  void _replace(Profile p) {
    _profiles[_profiles.indexWhere((v) => v.id == p.id)] = p;
  }

  /// The first kanji no profile here carries yet, for one that has none.
  String get nextMark => profileMarks.keys.firstWhere(
    (mark) => !_profiles.any((p) => p.mark == mark),
  );

  Future<Profile> add(String name, {int? color, String? mark}) async {
    if (_profiles.length >= maxProfiles) {
      throw StateError(
        tr('You have {most} profiles already.', {'most': maxProfiles}),
      );
    }
    final p = Profile(
      id: _randomHex(8),
      name: _name(name),
      color: color ?? profileColors[_profiles.length],
      mark: mark ?? nextMark,
    );
    _profiles.add(p);
    await _save();
    notifyListeners();
    return p;
  }

  // ---- Setup ------------------------------------------------------------

  // Goes with the profile's other keys when it is deleted.
  String _setupKey(String id) => 'profile.$id.setup';

  /// The setup page profile [id] stopped at, null once it is through.
  int? setupStep(String id) => preferences.getInt(_setupKey(id));

  /// Whether the open profile still has setup questions to answer.
  bool get settingUp => _profiles.isNotEmpty && setupStep(activeId) != null;

  Future<void> setSetupStep(String id, int step) =>
      preferences.setInt(_setupKey(id), step);

  Future<void> finishSetup(String id) async {
    await preferences.remove(_setupKey(id));
    notifyListeners();
  }

  // ---- Language ----------------------------------------------------------

  void _speak() {
    final language = languageFor(
      preferences,
      storeOf(activeId)?.text('Language') ?? _settings(activeId)['Language'],
    );
    appLanguage.value = language;
    if (preferences.getString(spokenLanguageKey) != language.code) {
      unawaited(preferences.setString(spokenLanguageKey, language.code));
    }
  }

  /// The first answer of a new profile, which it gets its name in too.
  Future<void> pickLanguage(AppLanguage language) async {
    if (_profiles.length == 1) {
      await preferences.setString(deviceLanguageKey, language.code);
    }
    await session!.store.set('Language', language.code);
    final p = active;
    if (p.named) return;
    _replace(p.copyWith(name: Profile.newName(_profiles.length)));
    await _save();
    notifyListeners();
  }

  /// Who to go back to when a new profile is given up.
  String? _beforeSetup;

  /// Adds a profile and opens it at its first setup question.
  Future<void> addForSetup() async {
    final before = session == null ? null : activeId;
    final p = await add(Profile.newName(_profiles.length + 1));
    await setSetupStep(p.id, 0);
    await switchTo(p.id);
    _beforeSetup = before;
  }

  /// Gives up the new profile that is open.
  Future<void> cancelSetup() async {
    final id = activeId;
    // The app may have been closed since; with two profiles it is the other.
    final before = _profiles
        .where((p) => p.id == _beforeSetup || _profiles.length == 2)
        .where((p) => p.id != id && !asks(p))
        .firstOrNull;
    if (before != null) await switchTo(before.id);
    await delete(id);
  }

  /// The person setting up a profile signed in to an [account] that brought
  /// profiles of its own: those are used, and the empty new one goes.
  Future<void> openArrived(String account) async {
    final id = activeId;
    final theirs = boundTo(account);
    final joined = profile(id).account == account;
    if (theirs.length == 1 && !asks(theirs.single)) {
      await switchTo(theirs.single.id);
    } else {
      await _closeSession();
    }
    await (joined ? finishSetup(id) : delete(id));
  }

  String _name(String name) {
    final trimmed = name.trim();
    if (trimmed.isEmpty || trimmed.runes.length > 32) {
      throw ArgumentError(tr('Use a profile name with 1–32 characters.'));
    }
    return trimmed;
  }

  Future<void> edit(
    String id, {
    required String name,
    required int color,
    String? mark,
    bool? picture,
    bool? plain,
    ProfileUnlock? unlock,
  }) async {
    final p = profile(id);
    if (asks(p)) _authorize(p, unlock, allowCurrent: true);
    _replace(
      _withPicture(
        p,
        picture,
      ).copyWith(name: _name(name), color: color, mark: mark, plain: plain),
    );
    _avatarChanged();
    await _save();
    notifyListeners();
  }

  /// Puts a mask from the night market on a profile, or takes it off.
  Future<void> wear(String id, Mask? mask) async {
    _replace(profile(id).copyWith(mask: mask?.name ?? ''));
    await _save();
    notifyListeners();
  }

  // The hash a choice was made for, the code's length, and whether to ask.
  // Never synced; a new code has another hash, so every device asks once.
  String _lockKey(String id) => 'profile.$id.lock';
  List<String>? _deviceLock(Profile p) {
    final saved = preferences.getStringList(_lockKey(p.id));
    return p.locked && saved?.length == 3 && saved!.first == p.lockHash
        ? saved
        : null;
  }

  Future<void> _saveDeviceLock(Profile p, int length, {required bool asks}) =>
      preferences.setStringList(_lockKey(p.id), [
        p.lockHash,
        '$length',
        asks ? 'ask' : 'open',
      ]);

  /// Whether opening [p] on this device takes its code.
  bool asks(Profile p) => p.locked && _deviceLock(p)?.last != 'open';

  /// How many arrows the code of [p] has, once this device has seen it.
  int? codeLength(Profile p) => int.tryParse(_deviceLock(p)?[1] ?? '');

  /// Turns the question for the code of a profile off or on, on this device
  /// alone. Turning it off takes the code.
  Future<void> setAsks(String id, bool value, {ProfileUnlock? unlock}) async {
    final p = profile(id);
    if (!p.locked) return;
    if (!value) _authorize(p, unlock);
    await _saveDeviceLock(p, codeLength(p) ?? 0, asks: value);
    notifyListeners();
  }

  int waitSeconds(String id) => max<int>(
    0,
    ((profile(id).lockUntil - now().millisecondsSinceEpoch) / 1000).ceil(),
  );
  Future<ProfileUnlock?> unlock(String id, String code) async {
    final p = profile(id);
    if (waitSeconds(id) > 0) return null;
    if (!p.locked) return _permit(id);
    final matched =
        validDirectionCode(code) &&
        _sameHash(await hashLock(p.lockSalt, code), p.lockHash);
    if (matched) {
      _replace(p.copyWith(failures: 0, lockUntil: 0));
      await _saveDeviceLock(p, code.length, asks: asks(p));
      await _save();
      notifyListeners();
      return _permit(id);
    }
    final failures = p.failures >= 5 ? 1 : p.failures + 1;
    _replace(
      p.copyWith(
        failures: failures,
        lockUntil: failures >= 5
            ? now().add(const Duration(seconds: 30)).millisecondsSinceEpoch
            : 0,
      ),
    );
    await _save();
    notifyListeners();
    return null;
  }

  /// For a forgotten code: [account] was just signed in to again, which
  /// counts as the code of a profile that belongs to it.
  ProfileUnlock? unlockBySignIn(String id, String account) =>
      account.isNotEmpty && profile(id).account == account ? _permit(id) : null;

  // Long enough to enter a new code twice with a remote.
  ProfileUnlock _permit(String id) {
    final nonce = _randomHex(16);
    _unlocks[id] = nonce;
    return ProfileUnlock._(id, nonce, now().add(const Duration(minutes: 5)));
  }

  void _authorize(
    Profile p,
    ProfileUnlock? unlock, {
    bool allowCurrent = false,
  }) {
    if (!p.locked || allowCurrent && activeId == p.id && session != null) {
      return;
    }
    if (unlock == null ||
        unlock.id != p.id ||
        !unlock.expires.isAfter(now()) ||
        _unlocks.remove(p.id) != unlock.nonce) {
      throw const ProfileLocked();
    }
  }

  Future<void> setLock(String id, String code, {ProfileUnlock? unlock}) async {
    if (!validDirectionCode(code)) {
      throw ArgumentError(tr('Use 4–8 directions.'));
    }
    final p = profile(id);
    _authorize(p, unlock);
    final salt = _randomHex(24);
    final hash = await hashLock(salt, code);
    _replace(
      profile(id)
          .copyWith(lockSalt: salt, lockHash: hash, failures: 0, lockUntil: 0),
    );
    await _saveDeviceLock(profile(id), code.length, asks: true);
    _unlocks.remove(id);
    await _save();
    notifyListeners();
  }

  Future<void> removeLock(String id, {ProfileUnlock? unlock}) async {
    final p = profile(id);
    _authorize(p, unlock);
    _replace(p.copyWith(lockHash: '', lockSalt: '', failures: 0, lockUntil: 0));
    await preferences.remove(_lockKey(id));
    _unlocks.remove(id);
    await _save();
    notifyListeners();
  }

  /// Opens a profile. With [stays] the page that asked for it is [staying].
  Future<void> switchTo(
    String id, {
    ProfileUnlock? unlock,
    bool stays = false,
  }) async {
    if (busy) return;
    final target = profile(id);
    if (session != null && activeId == id) return;
    if (asks(target)) _authorize(target, unlock);
    busy = true;
    staying = stays;
    error = null;
    notifyListeners();
    try {
      await _closeSession();
      activeId = id;
      final client = clientFactory();
      final auth = AuthService(
        client: client,
        storage: ProfileTokens(tokens, preferences, id),
      );
      final services = AppServices(
        catalog: Catalog(client: client),
        store: AppStore(preferences, namespace: 'profile.$id.'),
        core: core,
        auth: auth,
        profiles: this,
        profileId: id,
      );
      await auth.initialize(platformCallbacks: platformCallbacks);
      if (stays) await leave?.call();
      if (closed) {
        await services.close();
        return;
      }
      session = services;
      generation++;
      _speak();
      services.store.addListener(_speak);
      auth.addListener(_avatarChanged);
      _avatarChanged();
      await _save();
    } catch (e) {
      logCaught('profiles', e);
      error = errorMessage(e);
      rethrow;
    } finally {
      busy = staying = false;
      if (!closed) notifyListeners();
    }
  }

  Future<void> _closeSession() async {
    final open = session;
    if (open != null) {
      open.auth.removeListener(_avatarChanged);
      open.store.removeListener(_speak);
      await open.close();
    }
    session = null;
  }

  /// Whether the book of [p] is golden.
  bool golden(Profile p) => gilded(p) && !p.plain;

  /// Whether it can be: [p] is the owner of Otakase, the first profile in
  /// their account. It hangs on the login, so a newly made account has it
  /// again.
  bool gilded(Profile p) =>
      (accounts?.manager.account(p.account)?.owner ?? false) &&
      boundTo(p.account).first.id == p.id;

  /// The Discord or Google picture of the account [p] is in.
  String accountPicture(Profile p) =>
      accounts?.manager.account(p.account)?.avatar ?? '';

  Profile _withPicture(Profile p, bool? on) {
    final url = accountPicture(p);
    return p.copyWith(
      picture: on,
      avatar: on == true && p.avatar.isEmpty
          ? url
          : on == false && p.avatar == url
          ? ''
          : null,
    );
  }

  void _avatarChanged() {
    final auth = session?.auth;
    if (auth == null) return;
    final p = active;
    final avatar =
        [
          for (final s in ['AniList', 'MAL']) auth.account(s)?.avatar ?? '',
          if (p.picture) accountPicture(p),
        ].where((s) => s.isNotEmpty).firstOrNull ??
        '';
    if (p.avatar == avatar) return;
    _replace(p.copyWith(avatar: avatar));
    unawaited(_save());
    if (!closed) notifyListeners();
  }

  Future<void> setAskOnStart(bool value) async {
    await preferences.setBool('profiles.askOnStart', value);
    notifyListeners();
  }

  Future<void> delete(String id, {ProfileUnlock? unlock}) async {
    if (_profiles.length == 1) {
      throw StateError(tr('Keep at least one profile.'));
    }
    final p = profile(id);
    _authorize(p, unlock);
    if (activeId == id) await _closeSession();
    await ProfileTokens(tokens, preferences, id).clear();
    for (final key
        in preferences
            .getKeys()
            .where((key) => key.startsWith('profile.$id.'))
            .toList()) {
      await preferences.remove(key);
    }
    if (p.account.isNotEmpty) {
      // The account learns this profile is gone on the next sync.
      final key = 'account.${p.account}.deleted';
      await preferences.setStringList(
        key,
        {...preferences.getStringList(key) ?? <String>[], p.syncId}.toList(),
      );
    }
    _profiles.removeWhere((p) => p.id == id);
    _unlocks.remove(id);
    if (activeId == id) activeId = _profiles.first.id;
    await _save();
    if (!closed) notifyListeners();
  }

  /// Deletes a profile whose code nobody remembers. One that belongs to an
  /// account gets a new code by signing in instead.
  Future<void> deleteForgotten(String id) async {
    if (profile(id).account.isNotEmpty) throw const ProfileLocked();
    if (_profiles.length == 1) await add(Profile.newName(1));
    await delete(id, unlock: _permit(id));
  }

  // ---- Otakase account sync ---------------------------------------------

  /// The open settings of profile [id], when it is the active one.
  AppStore? storeOf(String id) =>
      session != null && activeId == id ? session!.store : null;

  /// Profiles that belong to an account.
  List<Profile> boundTo(String account) =>
      _profiles.where((p) => p.account == account).toList();

  /// The profile here that [account] knows as [syncId].
  Profile? inAccount(String account, String syncId) =>
      boundTo(account).where((p) => p.syncId == syncId).firstOrNull;

  /// Ties a profile to an account, or back to this device with ''.
  Future<void> bind(String id, String account) async {
    final p = profile(id);
    if (p.account == account) return;
    _replace(p.copyWith(account: account));
    await _save();
    notifyListeners();
  }

  /// Profiles of an account deleted on this device and not yet told.
  List<String> deletedSynced(String account) =>
      preferences.getStringList('account.$account.deleted') ?? const [];

  Future<void> forgetDeleted(String account) =>
      preferences.remove('account.$account.deleted');

  /// Unties every profile of an account that signed out here. They stay on
  /// this device as local profiles.
  Future<void> unbindAll(String account) async {
    var changed = false;
    for (final p in boundTo(account)) {
      _replace(p.copyWith(account: ''));
      changed = true;
    }
    await preferences.remove('account.$account.deleted');
    if (!changed) return;
    await _save();
    notifyListeners();
  }

  /// A profile from the account: made here if new, else updated. [syncId] is
  /// the account's id for it.
  Future<void> upsertSynced(String account, String syncId, Json fields) async {
    final remote = '$account/$syncId';
    // Every device starts with profile 1: an unbound one on this device is
    // the same profile and joins the account. Not while a new profile is
    // being set up, when someone else may be signing in.
    final i = _profiles.indexOf(
      inAccount(account, syncId) ??
          _profiles
              .where((p) => p.account.isEmpty && p.remote == remote)
              .firstOrNull ??
          _profiles
              .where(
                (p) =>
                    p.account.isEmpty &&
                    p.id == syncId &&
                    (!settingUp || p.id == activeId),
              )
              .firstOrNull ??
          const Profile(id: '', name: ''),
    );
    String text(String key, String fallback) =>
        fields.containsKey(key) ? fields[key] as String? ?? '' : fallback;
    if (i < 0) {
      // The new profile makes room when the account brings its own.
      final leaving = settingUp && active.account.isEmpty ? 1 : 0;
      if (_profiles.length - leaving >= maxProfiles) return;
      final taken = _profiles.any((p) => p.id == syncId);
      final name = text('name', '').trim();
      _profiles.add(
        Profile(
          id: taken ? _randomHex(8) : syncId,
          name: name.isEmpty ? 'Profile' : name,
          color: fields.containsKey('color')
              ? number(fields['color'])
              : profileColors[_profiles.length % profileColors.length],
          mark: nextMark,
          lockHash: text('lock', ''),
          lockSalt: text('salt', ''),
          account: account,
          remote: taken ? remote : '',
        ),
      );
    } else {
      final p = _profiles[i];
      final name = text('name', p.name).trim();
      final lock = text('lock', p.lockHash);
      _profiles[i] = p.copyWith(
        name: name.isEmpty ? p.name : name,
        color: fields.containsKey('color') ? number(fields['color']) : null,
        lockHash: lock,
        lockSalt: text('salt', p.lockSalt),
        // A new lock code resets wrong tries.
        failures: lock == p.lockHash ? null : 0,
        lockUntil: lock == p.lockHash ? null : 0,
        account: account,
      );
    }
    await _save();
    notifyListeners();
  }

  /// A profile's kanji, picture, mask and gold from the account. A kanji this version
  /// cannot draw is left out.
  Future<void> applyLook(String id, Json look) async {
    final p = profile(id), mark = look['mark'];
    _replace(
      _withPicture(
        p,
        look.containsKey('picture') ? look['picture'] == true : null,
      ).copyWith(
        mark: profileMarks.containsKey(mark) ? mark as String : null,
        // One that only a newer app has stays, and is not drawn.
        mask: look.containsKey('mask') ? look['mask'] as String? ?? '' : null,
        plain: look.containsKey('plain') ? look['plain'] == true : null,
      ),
    );
    _avatarChanged();
    await _save();
    notifyListeners();
  }

  /// A profile deleted on another device goes here too. The last profile
  /// on the device stays, as a local profile.
  Future<void> removeSynced(String id) async {
    final i = _profiles.indexWhere((p) => p.id == id);
    if (i < 0) return;
    if (_profiles.length == 1) {
      _replace(_profiles[i].copyWith(account: ''));
      await _save();
      notifyListeners();
      return;
    }
    if (activeId == id) await _closeSession();
    await ProfileTokens(tokens, preferences, id).clear();
    for (final key
        in preferences
            .getKeys()
            .where((key) => key.startsWith('profile.$id.'))
            .toList()) {
      await preferences.remove(key);
    }
    _profiles.removeAt(i);
    _unlocks.remove(id);
    if (activeId == id) {
      activeId = _profiles.first.id;
      if (!asks(active)) await switchTo(activeId);
    }
    await _save();
    if (!closed) notifyListeners();
  }

  /// What profile [id] watched last, for the chooser. The whole room can see
  /// that screen, so 18+ titles are passed over, and so is what the viewer
  /// took off Continue watching.
  LastWatched? lastWatched(String id) {
    List<Json> newestFirst(Object? rows) => [
      for (final row in rows as List? ?? [])
        (row as Map).cast<String, dynamic>(),
    ]..sort((a, b) => number(b['updated']).compareTo(number(a['updated'])));
    try {
      final hidden = _settings(id)['HiddenContinue'];
      final anime =
          newestFirst(
                jsonDecode(
                  preferences.getString('profile.$id.history.v1') ?? '[]',
                ),
              )
              .map(WatchEntry.fromJson)
              .where(
                (e) =>
                    !e.anime.isAdult &&
                    !continueHiddenIn(
                      hidden,
                      e.anime.key,
                      e.episode,
                      e.updated,
                    ),
              )
              .firstOrNull;
      final titles = jsonDecode(
        preferences.getString('profile.$id.movies.v1') ?? '{}',
      ) as Map;
      final title = newestFirst(titles['entries'])
          .map(MovieEntry.fromJson)
          .where(
            (e) => !continueHiddenIn(hidden, e.title.key, e.place, e.updated),
          )
          .firstOrNull;
      if (anime != null && (title == null || anime.updated >= title.updated)) {
        return LastWatched(
          title: anime.anime.title,
          art: anime.anime.coverLarge.isNotEmpty
              ? anime.anime.coverLarge
              : anime.anime.cover,
          place: tr('Ep {n}', {'n': '${anime.episode}'.padLeft(2, '0')}),
          position: anime.position,
          duration: anime.duration,
        );
      }
      if (title == null) return null;
      return LastWatched(
        title: title.title.title,
        art: title.title.poster,
        place: title.title.isShow && title.episode > 0 ? title.code : '',
        position: title.position,
        duration: title.duration,
      );
    } catch (caught) {
      logCaught('profiles', caught);
      return null;
    }
  }

  /// What profile [id] has saved of its settings; a damaged file is empty.
  Json _settings(String id) {
    try {
      return (jsonDecode(
        preferences.getString('profile.$id.settings.v1') ?? '{}',
      ) as Map).cast<String, dynamic>();
    } catch (caught) {
      logCaught('profiles', caught);
      return {};
    }
  }

  /// Settings from the account for a profile, open or not.
  Future<void> applySettings(String id, Json values) async {
    final store = storeOf(id);
    if (store != null) return store.applyRemote(values);
    final saved = _settings(id);
    for (final MapEntry(:key, :value) in values.entries) {
      if (value == null) {
        saved.remove(key);
      } else {
        saved[key] = value;
      }
    }
    await preferences.setString('profile.$id.settings.v1', jsonEncode(saved));
  }

  /// Resume spots from the account for a profile, open or not.
  Future<void> applyResume(String id, List<WatchEntry> entries) async {
    final store = storeOf(id);
    if (store != null) return store.applyResume(entries);
    final byKey = <String, WatchEntry>{};
    try {
      for (final e in jsonDecode(
        preferences.getString('profile.$id.history.v1') ?? '[]',
      ) as List) {
        final w = WatchEntry.fromJson((e as Map).cast<String, dynamic>());
        byKey[w.anime.key] = w;
      }
    } catch (caught) {
      logCaught('profiles', caught);
      /* Damaged history starts over from the account's spots. */
    }
    for (final e in entries) {
      final merged = incomingResume(byKey[e.anime.key], e);
      if (merged != null) byKey[e.anime.key] = merged;
    }
    await preferences.setString(
      'profile.$id.history.v1',
      jsonEncode(byKey.values.map((e) => e.toJson()).toList()),
    );
  }

  Future<void>? _closing;
  Future<void> close() => _closing ??= _close();
  Future<void> _close() async {
    closed = true;
    await accounts?.close();
    await session?.close();
    session = null;
    dispose();
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    closed = true;
    unawaited(session?.close() ?? Future<void>.value());
    super.dispose();
  }
}
