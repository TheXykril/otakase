import 'dart:async';
import 'dart:io' show Directory;

import 'data/app_log.dart';
import 'data/remote_relay.dart';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import 'cast/screens.dart';
import 'core.dart';
import 'data/auth.dart';
import 'data/tracking.dart';
import 'data/catalog.dart';
import 'data/store.dart';
import 'data/list_sync.dart';
import 'data/lit_windows.dart';
import 'data/profiles.dart';
import 'data/discord.dart';
import 'data/episode_alerts.dart';
import 'data/heritage.dart';
import 'data/models.dart';
import 'data/notices.dart';
import 'data/watch_party.dart';
import 'data/community_extras.dart';
import 'data/tv_remote.dart';
import 'data/outside.dart';
import 'data/world.dart';
import 'data/your_year.dart';
import 'data/app_updates.dart';
import 'data/bento_kitchen.dart';
import 'data/downloads.dart';
import 'data/availability.dart';
import 'data/movies.dart';
import 'data/stay_awake.dart';
import 'data/trakt.dart';
import 'data/presence.dart';
import 'data/skip_times.dart';
import 'host.dart';
import 'desktop/desktop_core.dart';
import 'desktop/desktop_updates.dart';
import 'data/tizen_updates.dart';
import 'player/cast_session.dart';
import 'player/system_volume.dart';
import 'words/words.dart';

class AppServices {
  AppServices({
    required this.catalog,
    required this.store,
    required this.core,
    AuthService? auth,
    TVRemote? remoteControl,
    AppUpdates? appUpdates,
    this.profiles,
    this.profileId = '1',
    StayAwake? awake,
  }) : awake = awake ?? StayAwake.instance,
       auth = auth ?? AuthService(client: catalog.client) {
    updates =
        appUpdates ??
        AppUpdates(
          platform: isDesktop
              ? DesktopUpdatePlatform()
              : Host.tizen
              ? TizenUpdatePlatform()
              : null,
          devBuilds: () => store.flag('DevBuilds'),
        );
    discord = DiscordService(
      client: catalog.client,
      storage: this.auth.storage,
      store: store,
    );
    discord.toldAlready = (id, episode) => episodeAlerts.tells(id, episode);
    heritage = Heritage(store, StatsRepository(this.auth));
    party = WatchParties(discord: discord, store: store);
    // A watch party follows anime only; a film playing is no party state.
    party.status = () {
      final s = nowPlaying;
      return s?['kind'] == 'movie' ? null : s;
    };
    party.command = steer;
    litWindows = LitWindows(
      playing: () => atWindow?.call() ?? casting.value?.inWindow,
      command: steer,
    );
    extras = CommunityExtras(discord: discord, store: store);
    tvRemote =
        remoteControl ??
        TVRemote(storage: this.auth.storage, lookupName: localDeviceName);
    tvRemote.command = steer;
    store.addListener(_relayCheck);
    tvRemote.status = () => {
      ...nowPlaying ??
          {
            'has_player': false,
            'playing': false,
            'volume': ?_idleVolume.current(),
          },
      if (isDesktop) 'computer': true,
    };
    resolver = SourceResolver(core, store, report: discord.reportProvider);
    skipTimes = SkipTimes(core, store);
    presence = DiscordPresence(core, store);
    tracking = TrackingService(this.auth, store: store);
    tracking.onProgressWritten = () => heritage.progressWritten = true;
    listSync = ListSync(tracking: tracking, store: store);
    trakt = Trakt(client: catalog.client, storage: this.auth.storage);
    movies = MovieService(trakt: trakt, core: core, store: store);
    year = YearReader(
      auth: this.auth,
      tracking: tracking,
      trakt: trakt,
      movies: movies,
      store: store,
    );
    availability = Availability(
      store: store,
      resolver: resolver,
      movies: movies,
    );
    Availability.active = availability;
    downloads = DownloadManager(
      core: core,
      preferences: store.preferences,
      client: catalog.client,
    );
    this.auth.addListener(_adultPreference);
    _adultPreference();
    updates.addListener(_updateAwake);
    downloads.addListener(_downloadsAwake);
    store.addListener(_screenSetting);
    _screenSetting();
    store.addListener(_dnsSetting);
    _dnsSetting();
  }
  final StayAwake awake;
  void _updateAwake() => awake.busy(
    'update',
    updates.phase == UpdatePhase.downloading,
    said: workNote(
      tr('Downloading the Otakase update'),
      progress: updates.progress,
    ),
  );

  void _downloadsAwake() {
    final running = [
      for (final d in downloads.items)
        if (d.running) d,
    ];
    awake.busy(
      'downloads',
      running.isNotEmpty,
      said: running.isEmpty ? null : _savingNote(running),
    );
    // Going on or deleting them on the Downloads page answers it too.
    if (!downloads.items.any((d) => d.paused)) awake.paused(null);
  }

  static WorkNote _savingNote(List<DownloadItem> running) {
    // The one that began first, and not whichever is ahead this second.
    final first = running.reduce((a, b) => a.created <= b.created ? a : b);
    final known = first.progress > 0, n = running.length;
    return workNote(
      running.every((d) => d.kind != 'movie')
          ? trn(n, 'Saving {n} episode', 'Saving {n} episodes')
          : trn(n, 'Saving {n} download', 'Saving {n} downloads'),
      text: known
          ? tr('{name}, {percent}%', {
              'name': first.name,
              'percent': (first.progress * 100).round(),
            })
          : first.name,
      picture: first.poster,
      progress: known ? first.progress : null,
      downloads: true,
    );
  }

  /// Stops every download for now, from its notification.
  Future<void> pauseDownloads() async {
    final running = [
      for (final d in downloads.items)
        if (d.running) d,
    ];
    if (running.isEmpty) return;
    await Future.wait([for (final d in running) downloads.pause(d)]);
    awake.paused(
      workNote(
        trn(running.length, 'Download paused', '{n} downloads paused'),
        text: running.length == 1
            ? running.single.name
            : tr('What is saved so far stays.'),
        downloads: true,
      ),
    );
  }

  Future<void> cancelDownloads() async {
    for (final d in [...downloads.items]) {
      if (d.running) await downloads.remove(d);
    }
  }

  void _screenSetting() => awake.always = store.flag('KeepScreenOn');

  /// The last DNS workaround setting the core was told, so a store change
  /// that is not this one sends nothing.
  bool? _dnsSent;
  void _dnsSetting() {
    final on = store.flag('DNSWorkaround');
    if (on == _dnsSent) return;
    _dnsSent = on;
    unawaited(
      core
          .request({'operation': 'dns_fallback', 'enabled': on})
          .then<void>((_) {}, onError: (Object _) => _dnsSent = null),
    );
  }

  void _adultPreference() => store.setAdultAllowed(
    auth.account('AniList')?.displayAdultContent ?? false,
  );
  int root = 0;
  void Function(int)? selectRoot;

  /// Shows the tour of Home, once the app's pages are up.
  VoidCallback? startTour;
  final AuthService auth;
  late final TrackingService tracking;
  late final ListSync listSync;
  late final Trakt trakt;
  late final MovieService movies;
  late final Availability availability;
  late final YearReader year;
  late final DownloadManager downloads;

  /// The profile's box of downloads for a trip.
  BentoKitchen get bento => _bento ??= BentoKitchen(this);
  BentoKitchen? _bento;
  late final DiscordService discord;
  late final SkipTimes skipTimes;
  late final DiscordPresence presence;
  late final Heritage heritage;
  late final WatchParties party;
  late final LitWindows litWindows;
  late final CommunityExtras extras;
  late final TVRemote tvRemote;

  /// The TV this phone is controlling, kept across pages so the now
  /// playing bar can show it anywhere in the app.
  final remoteLink = ValueNotifier<RemoteLink?>(null);

  /// Starts controlling [tv], closing any other TV's connection.
  RemoteLink controlTV(
    TVDevice tv, {
    Future<List<TVDevice>> Function()? findTVs,
  }) {
    final old = remoteLink.value;
    if (old != null && old.tv.id == tv.id) {
      // Chosen now: no longer one to let go in the background.
      if (autoLink == old) autoLink = null;
      return old;
    }
    unawaited(old?.close());
    final link = RemoteLink(
      tvRemote,
      tv,
      findTVs: findTVs ?? discoverTVs,
      relay: relay,
      phoneName: tvRemote.name,
    );
    remoteLink.value = link..start();
    return link;
  }

  /// The phone remote away from home: through the Otakase account when this
  /// profile belongs to one.
  AwayRoutes get relay => AwayRoutes([
    ?accountRoute?.call(),
  ], enabled: store.flag('RemoteAnywhere'));

  /// Set by the account center while this profile's account is online.
  AwayRoute? Function()? accountRoute;

  /// Opens Otakase on a TV of the account where it is closed. Set beside
  /// [accountRoute]; false when that TV can't.
  Future<bool> Function(TVDevice tv)? ringTV;

  /// How long a TV may take to start and connect, with somebody picking a
  /// profile there.
  static const _tvStarts = Duration(seconds: 90);

  /// Controls [tv] and waits until it answers. When it does not and Otakase is
  /// closed there, it is opened, which [opening] is told.
  Future<RemoteLink> reachTV(TVDevice tv, {void Function()? opening}) async {
    final link = controlTV(tv);
    final ring = store.flag('RemoteAnywhere') ? ringTV : null;
    if (ring == null) {
      await link.ready();
      return link;
    }
    try {
      await link.ready(timeout: const Duration(seconds: 4));
    } on StateError {
      if (!await ring(tv)) {
        await link.ready();
        return link;
      }
      opening?.call();
      await link.ready(timeout: _tvStarts);
    }
    return link;
  }

  /// How the profile's Otakase account sync stands, set by the account
  /// center while the profile belongs to one.
  String Function()? accountSyncText;

  /// Ticks when that account sync state changes, so lines showing it
  /// follow along.
  final accountSyncChanged = ValueNotifier<int>(0);

  bool _hostsRemote = false;

  /// Notifications from Otakase and the inbox behind the bell.
  /// Everything behind the bell: messages from Otakase, new episodes and
  /// what came from Discord.
  late final news = Listenable.merge([notices, episodeAlerts, discord]);
  int get newsUnread => notices.unread + episodeAlerts.unread + discord.unread;

  late final notices = Notices(
    client: catalog.client,
    preferences: store.preferences,
    store: store,
    discord: discord,
    claim: folderClaims(
      () async =>
          Directory('${(await getApplicationSupportDirectory()).path}/notices'),
    ),
    live: () => world.bringsNews,
    owner: () => profiles?.accounts?.activeRun?.session.owner ?? false,
  );

  /// What the owner of Otakase does to every open app.
  late World world = World(
    store.preferences,
    cast: (vote) async {
      final server = profiles!.accounts!.manager;
      final (answer, _) = await server.send('POST', '/world/vote', body: vote);
      return answer;
    },
    account: () => profiles?.accounts?.activeRun?.session.id,
    onNews: (news) => unawaited(notices.hear(news)),
  );

  /// The weather and the hour around this app.
  late Outside outside = Outside(
    store.preferences,
    world,
    client: catalog.client,
  );

  /// New episode alerts for the shows this profile watches.
  late final episodeAlerts = EpisodeAlerts(
    store.preferences,
    namespace: store.namespace,
  );

  DateTime? _seriesAsked;

  /// Tells the alerts which episodes of the viewer's series come next, by
  /// their Trakt calendar.
  Future<void> lookForSeries() async {
    if (!store.flag('EpisodeAlerts') ||
        !trakt.signedIn ||
        contentModeOf(store) == ContentMode.anime) {
      return;
    }
    final now = DateTime.now(), last = _seriesAsked;
    if (last != null && now.difference(last) < const Duration(hours: 3)) return;
    _seriesAsked = now;
    try {
      final found = await trakt.calendar(now, 8);
      if (closed) return;
      episodeAlerts.watchSeries(
        [
          for (final e in found)
            EpisodeOut.series(
              e.show,
              e.episode.season,
              e.episode.number,
              e.at.millisecondsSinceEpoch ~/ 1000,
            ),
        ],
        watched: (out) => movies.watched(
          out.series!,
          season: out.season,
          episode: out.episode,
        ),
      );
    } catch (caught) {
      logCaught('services', caught);
      _seriesAsked = null;
    }
  }

  /// Whether this TV or computer answers phone remotes away from home.
  final hostsRemote = ValueNotifier<bool>(false);

  /// On a TV or computer: answers the account's phones away from home
  /// while RemoteAnywhere is on (the account center listens to
  /// [hostsRemote]).
  void hostRemote(bool on) {
    _hostsRemote = on;
    if (!on) {
      _relayCheck();
      return;
    }
    // Phones find this device by its remote id, which is only known once
    // the remote read its saved state. Announcing before that told the
    // account an empty id, so no phone away from home ever found the TV.
    unawaited(
      tvRemote.initialize().then((_) {
        if (!closed) _relayCheck();
      }),
    );
  }

  void _relayCheck() {
    hostsRemote.value =
        _hostsRemote &&
        !closed &&
        tvRemote.id.isNotEmpty &&
        store.flag('RemoteAnywhere');
  }

  /// The connection [findPlayingTV] made on its own, not one the viewer
  /// opened, so it can be let go when the app goes to the background.
  RemoteLink? autoLink;

  /// Looks for a paired TV or computer, or one on this phone's Otakase
  /// account, that plays something now. The first one found is
  /// controlled, so the now playing bar shows; true when one was.
  Future<bool> findPlayingTV({
    Duration wait = const Duration(seconds: 4),
    int most = 4,
  }) async {
    if (remoteLink.value != null || closed) return false;
    await tvRemote.initialize();
    final tvs = <String, TVDevice>{for (final tv in tvRemote.paired) tv.id: tv};
    try {
      for (final tv in await relay.tvs()) {
        tvs.putIfAbsent(tv.id, () => tv);
      }
    } catch (caught) {
      logCaught('services', caught);
      /* Paired TVs on this Wi-Fi still count. */
    }
    for (final tv in tvs.values.take(most)) {
      if (remoteLink.value != null || closed) return false;
      final link = RemoteLink(
        tvRemote,
        tv,
        findTVs: () async => [],
        relay: relay,
        phoneName: tvRemote.name,
      );
      link.start();
      try {
        await link.ready(timeout: wait);
        for (var i = 0; i < 20 && link.status.isEmpty; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }
        if (link.status['has_player'] == true &&
            remoteLink.value == null &&
            !closed) {
          remoteLink.value = autoLink = link;
          return true;
        }
      } catch (caught) {
        logCaught('services', caught);
        /* Off, or not reachable from here. */
      }
      await link.close();
    }
    return false;
  }

  /// Lets go of a TV [findPlayingTV] connected to on its own.
  Future<void> leaveAutoTV() async {
    final link = autoLink;
    autoLink = null;
    if (link != null && remoteLink.value == link) await leaveTV();
  }

  /// Stops controlling the TV.
  Future<void> leaveTV() async {
    final old = remoteLink.value;
    remoteLink.value = null;
    await old?.close();
  }

  late final AppUpdates updates;

  /// A show the last player finished, to be scored once it closes.
  Anime? ratingDue;

  /// A film or show just finished, to ask a score for as the player closes.
  MediaTitle? titleRatingDue;

  /// The player on this screen, null while none is open.
  Json Function()? playerStatus;

  /// What the open player shows at this profile's lit window.
  Playing Function()? atWindow;
  Future<void> Function(String action, Json args)? playerCommand;

  /// What plays on a cast device, null while nothing does.
  final casting = ValueNotifier<CastSession?>(null);

  /// Where to play, picked once on the page of a show.
  late final screens = Screens(this);

  /// Tells the viewer what a cast has to say in a word.
  void Function(String text)? castSays;

  /// A cast came to its end or was stopped.
  void Function(CastSession cast)? castOver;

  /// What plays, on this screen or on a cast device.
  Json? get nowPlaying => playerStatus?.call() ?? casting.value?.toJson();

  /// How loud this TV is while it plays nothing.
  final _idleVolume = SystemVolume(enabled: Host.android && Host.tv);

  /// Does what a phone remote or a watch party asks for.
  Future<void> steer(String action, Json args) async {
    final control = playerCommand ?? casting.value?.control;
    if (control != null) return control(action, args);
    if (action == 'volume') {
      await _idleVolume.set(number(args['volume']).round());
    }
  }

  final ProfileManager? profiles;
  final String profileId;
  Future<void> Function()? stopPlayback;
  bool closed = false;
  Future<void>? _closing;
  Future<void> close() => _closing ??= _close();
  Future<void> _close() async {
    await stopPlayback?.call();
    await casting.value?.close();
    episodeAlerts.dispose();
    notices.dispose();
    outside.dispose();
    world.dispose();
    heritage.closed = true;
    await party.close();
    litWindows.dispose();
    extras.dispose();
    await leaveTV();
    store.removeListener(_relayCheck);
    await tvRemote.close();
    await presence.clear();
    await discord.close();
    closed = true;
    updates.removeListener(_updateAwake);
    downloads.removeListener(_downloadsAwake);
    store.removeListener(_screenSetting);
    store.removeListener(_dnsSetting);
    awake
      ..busy('update', false)
      ..busy('downloads', false)
      ..always = false;
    updates.dispose();
    _bento?.dispose();
    screens.dispose();
    casting.dispose();
    auth.removeListener(_adultPreference);
    listSync.dispose();
    availability.dispose();
    movies.dispose();
    trakt.dispose();
    downloads.dispose();
    await auth.cancelLogin();
    auth.dispose();
    if (auth.storage case final ProfileTokens scoped) await scoped.deactivate();
    tracking.dispose();
    catalog.client.close();
    store.dispose();
  }

  final Catalog catalog;
  final AppStore store;
  final CoreClient core;
  late final SourceResolver resolver;
}
