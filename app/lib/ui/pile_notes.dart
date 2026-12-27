import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../data/downloads.dart';
import '../data/episode_alerts.dart';
import '../data/notices.dart';
import '../data/tv_remote.dart';
import '../data/to_play.dart';
import 'play.dart';
import '../services.dart';
import 'components.dart';
import 'downloads_page.dart';
import 'lit_windows_page.dart';
import 'note_pile.dart';
import 'notices_page.dart';
import 'playing_card.dart';
import 'remote_now_playing.dart';
import 'show_page.dart';
import 'year_page.dart' show TryingBar;
import '../words/words.dart';

/// What lies in the pile above a phone's tabs: the TV this phone controls,
/// who wants to be a friend, new episodes, messages from Otakase, downloads
/// and a new version. It says so only when a card comes or goes; each card
/// follows its own source.
class Pile extends ChangeNotifier {
  Pile(this.services, {required this.onUpdate, required this.onStopTrying}) {
    _sources = Listenable.merge([
      services.store,
      services.notices,
      services.episodeAlerts,
      services.downloads,
      services.litWindows,
    ])..addListener(look);
    services.remoteLink.addListener(_follow);
    services.casting.addListener(look);
    _follow();
  }
  final AppServices services;
  final VoidCallback onUpdate, onStopTrying;
  late final Listenable _sources;
  RemoteLink? _link;

  /// What the shell shows as the new version, or null.
  String? get version => _version;
  String? _version;
  set version(String? name) {
    _version = name;
    look();
  }

  /// The days of the look that only its ruler wears now, or null.
  String? get trying => _trying;
  String? _trying;
  set trying(String? days) {
    _trying = days;
    look();
  }

  List<PileNote> notes = const [];

  /// The most new episodes and messages in it; the bell has the rest.
  static const newsAtOnce = 5;

  /// The version whose card was opened or cleared.
  static const _versionKey = 'Updates.bannerClosed';
  String get _clearedKey => '${services.store.namespace}Pile.cleared';
  late final _cleared = {
    ...?services.store.preferences.getStringList(_clearedKey),
  };

  /// The downloads their card is about: every one that ran since the app
  /// started, until the card is cleared.
  final _saves = <String>{}, _swept = <String>{};
  List<DownloadItem> get saves => [
    for (final d in services.downloads.items)
      if (_saves.contains(d.id)) d,
  ];

  /// How many people had asked to be a friend when their card was cleared.
  /// Not kept: they still wait for an answer after a restart.
  int _asksCleared = 0;

  void _follow() {
    _link?.removeListener(look);
    _link = services.remoteLink.value?..addListener(look);
    look();
  }

  void look() {
    for (final d in services.downloads.items) {
      // What a bento packs by itself is nobody's to wait for.
      if (d.running && !d.packed && !_swept.contains(d.id)) _saves.add(d.id);
    }
    _asksCleared = math.min(_asksCleared, services.litWindows.asking);
    final next = _notes();
    if (listEquals(
      [for (final n in next) n.id],
      [for (final n in notes) n.id],
    )) {
      return;
    }
    notes = next;
    notifyListeners();
  }

  List<PileNote> _notes() {
    final link = _link, mine = saves;
    return [
      if (_trying case final days?)
        PileNote(
          id: 'trying',
          headline: tr('Only you see this'),
          child: TryingBar(days, onBack: onStopTrying),
        ),
      if (services.casting.value case final cast?)
        PileNote(
          id: 'cast',
          headline: 'Playing on ${cast.device.screenName}',
          child: CastCard(services: services, cast: cast, isTV: false),
        ),
      if (link != null && link.status['has_player'] == true)
        PileNote(
          id: 'remote ${link.tv.id}',
          headline: tr('Playing on {name}', {'name': link.tv.name}),
          child: RemoteMiniBar(services: services, link: link),
        ),
      if (services.litWindows.asking case final asks when asks > _asksCleared)
        PileNote(
          id: 'asks $asks',
          headline: trn(
            asks,
            'Someone wants to be your friend',
            '{n} people want to be your friends',
          ),
          onClear: () {
            _asksCleared = asks;
            look();
          },
          child: _AsksCard(services),
        ),
      for (final (_, note) in _news().take(newsAtOnce)) note,
      if (mine.any((d) => d.running))
        PileNote(
          id: 'saving',
          headline: tr('Saving for offline'),
          onClear: clearSaves,
          child: _SavesCard(this),
        )
      else if (mine.isNotEmpty)
        PileNote(
          id: 'saved',
          headline: mine.every((d) => d.done)
              ? tr('Saved for offline')
              : tr('A download failed'),
          onClear: clearSaves,
          child: _SavesCard(this),
        ),
      if (_version case final name?
          when services.store.preferences.getString(_versionKey) != name)
        PileNote(
          id: 'update $name',
          headline: tr('Otakase {name} is out', {'name': name}),
          onClear: clearUpdate,
          child: UpdateCard(name, onPressed: onUpdate),
        ),
    ];
  }

  /// New episodes and messages that nobody saw yet, newest first.
  List<(DateTime, PileNote)> _news() {
    final store = services.store, now = DateTime.now();
    return [
      for (final e in services.episodeAlerts.out)
        if (!e.read &&
            !_cleared.contains('episode ${e.id}') &&
            !(store.entry(e.anime)?.watched.contains(e.episode) ?? false))
          (
            e.aired,
            PileNote(
              id: 'episode ${e.id}',
              headline: tr('Episode {episode} of {title} is out', {
                'episode': e.episode,
                'title': e.anime.title,
              }),
              onClear: () => clear('episode ${e.id}'),
              child: _EpisodeCard(this, e),
            ),
          ),
      if (store.flag('NoticePopups'))
        for (final n in services.notices.items)
          // A new version has its own card.
          if (n.action['kind'] != 'update' &&
              !services.notices.isRead(n) &&
              !_cleared.contains('notice ${n.id}') &&
              now.difference(n.sent) < popupAge)
            (
              n.sent,
              PileNote(
                id: 'notice ${n.id}',
                headline: n.title,
                onClear: () => clear('notice ${n.id}'),
                child: _NoticeCard(this, n),
              ),
            ),
    ]..sort((a, b) => b.$1.compareTo(a.$1));
  }

  /// Takes a card off the pile for good. The bell keeps what it was about,
  /// still marked as new.
  void clear(String id) {
    _cleared.add(id);
    final keep = _cleared.toList();
    unawaited(
      services.store.preferences.setStringList(
        _clearedKey,
        keep.sublist(keep.length > 200 ? keep.length - 200 : 0),
      ),
    );
    look();
  }

  /// The downloads themselves go on.
  void clearSaves() {
    _swept.addAll(_saves);
    _saves.clear();
    look();
  }

  void clearUpdate() {
    if (_version case final name?) {
      unawaited(services.store.preferences.setString(_versionKey, name));
    }
    look();
  }

  @override
  void dispose() {
    _sources.removeListener(look);
    services.remoteLink.removeListener(_follow);
    services.casting.removeListener(look);
    _link?.removeListener(look);
    super.dispose();
  }
}

/// Who wants to see this profile's window. The answers are on the page.
class _AsksCard extends StatefulWidget {
  const _AsksCard(this.services);
  final AppServices services;
  @override
  State<_AsksCard> createState() => _AsksCardState();
}

class _AsksCardState extends State<_AsksCard> {
  /// A cleared card still names them on its way out.
  String who = '';
  bool many = false;

  @override
  Widget build(BuildContext context) {
    final windows = widget.services.litWindows;
    return ListenableBuilder(
      listenable: windows,
      builder: (context, _) {
        if (windows.asking > 0) {
          many = windows.asking > 1;
          who = many
              ? trn(windows.asking, '{n} person', '{n} people')
              : windows.street?.asks.firstOrNull?.name ?? tr('Someone');
        }
        return PileCard(
          key: const Key('pile-asks'),
          band: const ColoredBox(
            color: bgDeep,
            child: Center(child: KanjiMark('灯', size: 32)),
          ),
          title: who,
          caption: many ? tr('Want to be friends') : tr('Wants to be friends'),
          trailing: const Icon(
            LucideIcons.chevronRight,
            size: 22,
            color: muted,
          ),
          onPressed: () =>
              unawaited(openLitWindows(context, widget.services, false)),
        );
      },
    );
  }
}

/// A new episode: it opens its show, and plays here.
class _EpisodeCard extends StatelessWidget {
  const _EpisodeCard(this.pile, this.out);
  final Pile pile;
  final EpisodeOut out;
  AppServices get services => pile.services;

  void open(BuildContext context) {
    unawaited(
      Navigator.push(
        context,
        OtakaseRoute<void>(
          builder: (_) =>
              ShowPage(services: services, anime: out.anime, isTV: false),
        ),
      ),
    );
    services.episodeAlerts.markRead(out.id);
  }

  void play(BuildContext context) {
    unawaited(
      startPlaying(
        context,
        services,
        ToPlay(out.anime, out.episode, mode: services.store.text('SubOrDub')),
        isTV: false,
      ),
    );
    services.episodeAlerts.markRead(out.id);
  }

  @override
  Widget build(BuildContext context) {
    final large = largeText(context), number = out.episode;
    final wide = out.anime.banner.isNotEmpty && !large;
    final width = tightActions(context) ? 92.0 : 132.0;
    return PileCard(
      key: ValueKey('pile-episode-${out.id}'),
      bandWidth: wide ? width : null,
      band: wide
          ? PilePicture(out.anime.banner, width: width)
          : PileCover(out.anime.cover),
      title: out.anime.title,
      caption: large
          ? tr('Ep {n} is out', {'n': number})
          : tr('Episode {n} is out', {'n': number}),
      captionColor: sealGold,
      onPressed: () => open(context),
      trailing: IconButton(
        key: ValueKey('pile-play-${out.id}'),
        tooltip: tr('Play episode {number}', {'number': number}),
        icon: Icon(LucideIcons.play, color: context.accentText),
        onPressed: () => play(context),
      ),
    );
  }
}

/// A message from Otakase. A press does what its button behind the bell does.
class _NoticeCard extends StatelessWidget {
  const _NoticeCard(this.pile, this.notice);
  final Pile pile;
  final Notice notice;

  @override
  Widget build(BuildContext context) => PileCard(
    key: ValueKey('pile-notice-${notice.id}'),
    band: ColoredBox(
      color: bgDeep,
      child: Center(child: KanjiMark(noticeKanji(notice), size: 32)),
    ),
    title: notice.title,
    caption: notice.text,
    trailing: const Icon(LucideIcons.chevronRight, size: 22, color: muted),
    onPressed: () {
      final services = pile.services;
      if (notice.action.isEmpty) {
        unawaited(openNotices(context, services, false));
      } else {
        unawaited(actOnNotice(context, services, notice, isTV: false));
        unawaited(services.notices.markRead(notice.id));
      }
    },
  );
}

/// A new version of the app.
class UpdateCard extends StatelessWidget {
  const UpdateCard(this.version, {super.key, required this.onPressed});
  final String version;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => PileCard(
    key: const Key('update-banner'),
    band: ColoredBox(
      color: context.accent,
      child: const Center(child: KanjiMark('版', size: 34, color: bgDeep)),
    ),
    title: tr('Otakase {version} is out', {'version': version}),
    caption: tr('Press to see what is new'),
    trailing: const Icon(LucideIcons.chevronRight, size: 22, color: muted),
    onPressed: onPressed,
  );
}

/// The downloads that run, one after the other, and how they ended.
class _SavesCard extends StatefulWidget {
  const _SavesCard(this.pile);
  final Pile pile;
  @override
  State<_SavesCard> createState() => _SavesCardState();
}

class _SavesCardState extends State<_SavesCard> {
  /// A cleared card still shows them on its way out.
  List<DownloadItem> last = const [];

  @override
  Widget build(BuildContext context) {
    final services = widget.pile.services;
    return ListenableBuilder(
      listenable: services.downloads,
      builder: (context, _) {
        final now = widget.pile.saves;
        if (now.isNotEmpty) last = now;
        final running = last.where((d) => d.running).toList();
        final failed = last.where((d) => !d.running && !d.done).toList();
        final about = running.isNotEmpty
            ? [
                running.firstWhere(
                  (d) => d.state == 'running',
                  orElse: () => running.first,
                ),
              ]
            : failed.isNotEmpty
            ? failed
            : last;
        final first = about.first, one = about.length == 1;
        return PileCard(
          key: const Key('pile-saves'),
          band: PileCover(first.poster, icon: LucideIcons.download),
          title: one
              ? first.title
              : tr('{about} downloads', {'about': about.length}),
          tail: one && first.kind != 'movie' && first.label.isNotEmpty
              ? _tail(context, first.label)
              : '',
          caption: running.length > 1
              ? tr('Saving, {running} more', {'running': running.length - 1})
              : running.isNotEmpty
              ? tr('Saving')
              : failed.isNotEmpty
              ? tr('Could not be saved')
              : tr('Saved for offline'),
          captionColor: running.isEmpty && failed.isNotEmpty ? warn : muted,
          trailing: running.isEmpty
              ? const Icon(LucideIcons.chevronRight, size: 22, color: muted)
              : Text(
                  '${(first.progress * 100).round()}%',
                  style: uiStyle(context, size: 15, color: fg),
                ),
          progress: running.isEmpty
              ? null
              : LinearProgressIndicator(
                  value: first.progress,
                  minHeight: 4,
                  color: context.accentText,
                  backgroundColor: trackRest,
                ),
          onPressed: () {
            unawaited(openDownloads(context, services, false));
            if (running.isEmpty) widget.pile.clearSaves();
          },
        );
      },
    );
  }

  /// A download's own words for its episode, such as "Episode 7" or "S1E4".
  String _tail(BuildContext context, String label) {
    final episode = RegExp(r'^Episode (\d+)$').firstMatch(label)?.group(1);
    return episode == null ? label : episodeTail(context, int.parse(episode));
  }
}
