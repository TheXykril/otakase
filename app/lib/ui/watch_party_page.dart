import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core.dart';
import '../data/community_extras.dart' show ServerClub;
import '../data/models.dart' show Anime;
import '../data/watch_party.dart';
import '../services.dart';
import 'community_page.dart';
import 'community_extras_page.dart' show clubLabel;
import 'components.dart';
import 'show_page.dart';
import 'top_line.dart';
import '../words/words.dart';

/// The party's chat, reactions, votes and notes over the player, and vote
/// buttons while the controls show.
class PartyOverlay extends StatefulWidget {
  const PartyOverlay({
    super.key,
    required this.party,
    required this.controls,
    required this.isTV,
  });
  final WatchParties party;
  final bool controls, isTV;
  @override
  State<PartyOverlay> createState() => _PartyOverlayState();
}

class _PartyOverlayState extends State<PartyOverlay> {
  Timer? fade;
  @override
  void initState() {
    super.initState();
    // Lines and notes fade on their own; redraw now and then.
    fade = Timer.periodic(const Duration(seconds: 2), (_) {
      if (mounted && widget.party.active) setState(() {});
    });
  }

  @override
  void dispose() {
    fade?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.party,
    builder: (context, _) {
      final p = widget.party;
      if (!p.active) return const SizedBox.shrink();
      final noteOn =
          p.noteAt != null &&
          DateTime.now().difference(p.noteAt!) < const Duration(seconds: 4);
      final lines = p.recentLines();
      return Positioned(
        left: 24,
        // Under the top bar, which an upright phone has below its camera.
        top: 72 + MediaQuery.viewPaddingOf(context).top,
        child: IgnorePointer(
          ignoring: !widget.controls,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: math.min(420, MediaQuery.sizeOf(context).width - 48),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (noteOn && p.note.isNotEmpty) _bubble(context, p.note),
                for (final l in lines)
                  _bubble(context, '${l.name}: ${l.text}', dim: true),
                if (widget.controls) ...[
                  const SizedBox(height: 8),
                  _bubble(
                    context,
                    p.hosting
                        ? tr('Watch party · {watching} watching along', {
                            'watching': p.watching,
                          })
                        : p.connected
                        ? tr('Watch party · following the host')
                        : tr('Watch party · following the host · reconnecting'),
                  ),
                  if (!widget.isTV)
                    Wrap(
                      spacing: 8,
                      children: [
                        TextButton(
                          onPressed: () => p.vote('skip'),
                          child: Text(tr('Vote skip (Alt+K)')),
                        ),
                        TextButton(
                          onPressed: () => p.vote('next'),
                          child: Text(tr('Vote next (Alt+N)')),
                        ),
                      ],
                    ),
                ],
              ],
            ),
          ),
        ),
      );
    },
  );

  Widget _bubble(BuildContext context, String text, {bool dim = false}) =>
      Container(
        margin: const EdgeInsets.only(bottom: 6),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: bgDeep.withValues(alpha: .72),
          borderRadius: BorderRadius.circular(KageRadius.toast),
        ),
        child: Text(
          text,
          style: uiStyle(context, size: 15, color: dim ? muted : fg),
        ),
      );
}

/// When a party is, on the band of its book: the day over the hour, or that
/// it is on.
class _When extends StatelessWidget {
  const _When({required this.party, required this.now});
  final PlannedParty party;
  final DateTime now;
  @override
  Widget build(BuildContext context) {
    final wide = AppLayout.tvOf(context);
    final start = party.start;
    final words = party.live
        ? tr('On now').split(' ')
        : start == null
        ? const ['', '?']
        : partyStartLabel(start, now).split(RegExp(r' (?=\S+$)'));
    final ink = party.live ? bgDeep : fgBright;
    return Padding(
      padding: const EdgeInsets.all(6),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (words.first.isNotEmpty)
              Text(
                words.first.toUpperCase(),
                style: mono.copyWith(
                  fontSize: wide ? 18 : 13,
                  color: party.live ? ink : muted,
                ),
              ),
            Text(
              party.live ? words.last.toUpperCase() : words.last,
              style: mono.copyWith(
                fontSize: wide ? 28 : 21,
                fontWeight: FontWeight.w700,
                color: ink,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Community → Watch parties: the planned list, joining by link, and the
/// party this app is in.
class WatchPartiesPage extends StatefulWidget {
  const WatchPartiesPage({
    super.key,
    required this.services,
    required this.isTV,
    this.invite,
  });
  final AppServices services;
  final bool isTV;

  /// The party a Join in Otakase link opened the app with.
  final String? invite;
  @override
  State<WatchPartiesPage> createState() => _WatchPartiesPageState();
}

class _WatchPartiesPageState extends State<WatchPartiesPage> {
  List<PlannedParty>? parties;
  String? error;
  bool joining = false;
  final link = TextEditingController();

  WatchParties get party => widget.services.party;

  @override
  void initState() {
    super.initState();
    widget.services.discord.addListener(linkChanged);
    unawaited(load());
  }

  late bool linked = widget.services.discord.linked;

  /// Discord was linked on this page, or its link was still being read.
  void linkChanged() {
    if (widget.services.discord.linked == linked) return;
    linked = !linked;
    unawaited(load());
  }

  @override
  void dispose() {
    widget.services.discord.removeListener(linkChanged);
    link.dispose();
    super.dispose();
  }

  Future<void> load() async {
    if (!widget.services.discord.linked) return;
    setState(() => error = null);
    try {
      final list = await party.planned();
      if (mounted) setState(() => parties = list);
    } catch (e) {
      if (mounted) setState(() => error = errorMessage(e));
    }
  }

  Future<void> join(String input) async {
    if (joining) return;
    setState(() => joining = true);
    try {
      await party.join(input);
      if (mounted) {
        communityMessage(
          context,
          party.hosting
              ? tr(
                  'You’re hosting. Pick the show and episode: everyone follows your player.',
                )
              : tr('Joined. Your player opens when the host plays.'),
        );
      }
    } catch (e) {
      if (mounted) communityMessage(context, errorMessage(e));
    } finally {
      if (mounted) setState(() => joining = false);
    }
  }

  Future<void> answer(PlannedParty p, bool going) async {
    try {
      final r = await party.rsvp(p.id, going);
      if (!mounted) return;
      communityMessage(
        context,
        r.going
            ? tr(
                'You’re in ({count} going). You’ll get a reminder before it starts.',
                {'count': r.count},
              )
            : tr('Took you off the going list.'),
      );
      await load();
    } catch (e) {
      if (mounted) communityMessage(context, errorMessage(e));
    }
  }

  /// The party the link named, to join with a press.
  Widget invited(BuildContext context, String id) {
    final planned = parties?.where((p) => p.id == id).firstOrNull;
    return Padding(
      padding: const EdgeInsets.only(bottom: 24),
      child: BookTile(
        key: const Key('party-invite'),
        isTV: widget.isTV,
        band: Icon(LucideIcons.users, color: context.accentText),
        edge: context.accent,
        title: planned?.title ?? tr('Join this watch party?'),
        caption: party.active
            ? tr('You leave the party you are in now.')
            : tr('Your player follows the host’s.'),
        children: [
          const SizedBox(height: 12),
          FrameOutdent(
            child: AppButton(
              label: joining ? tr('Joining…') : tr('Join'),
              filled: true,
              isTV: widget.isTV,
              autofocus: true,
              onPressed: joining ? null : () => join(id),
            ),
          ),
        ],
      ),
    );
  }

  /// What the Discord server watches together, week by week.
  Widget clubBook(ServerClub club) => FrameOutdent(
    by: 3,
    child: FocusBox(
      key: const Key('server-club'),
      isTV: widget.isTV,
      radius: KageRadius.spine,
      onPressed: () => unawaited(
        Navigator.push(
          context,
          OtakaseRoute<void>(
            builder: (_) => ShowPage(
              services: widget.services,
              anime: Anime(id: club.anilistId, title: club.title),
              isTV: widget.isTV,
            ),
          ),
        ),
      ),
      child: BookTile(
        isTV: widget.isTV,
        band: const KanjiMark('友', size: 30),
        title: tr('Server club'),
        caption: tr('{club} · {caughtUp} of {joined} caught up', {
          'club': clubLabel(club),
          'caughtUp': club.caughtUp,
          'joined': club.joined,
        }),
        trailing: Icon(LucideIcons.chevronRight, size: 22, color: muted),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      party,
      widget.services.discord,
      widget.services.extras,
      widget.services.store,
    ]),
    builder: (context, _) {
      final now = DateTime.now();
      return Scaffold(
        appBar: PageBar(isTV: widget.isTV),
        body: ListView(
          padding: AppLayout.tvOf(context)
              ? EdgeInsets.fromLTRB(48, 16, 48, contentBottom(context))
              : pagePadding(context),
          children: [
            PageHeading(tr('Watch parties'), '宴'),
            const SizedBox(height: 12),
            if (!widget.services.discord.linked)
              DiscordFirst(services: widget.services, isTV: widget.isTV)
            else ...[
              if (widget.invite case final id? when id != party.id)
                invited(context, id),
              if (party.active) ...[
                BookTile(
                  isTV: widget.isTV,
                  bandColor: context.accent,
                  edge: context.accent,
                  band: Icon(LucideIcons.users, color: bgDeep, size: 28),
                  title: party.hosting
                      ? tr('Hosting {show}', {'show': party.show})
                      : tr('In {show}', {'show': party.show}),
                  caption: party.hosting
                      ? tr(
                          '{watching} watching along. Everyone follows your player.',
                          {'watching': party.watching},
                        )
                      : tr('Your player follows the host’s.'),
                  children: [
                    if (party.joinUrl != null) ...[
                      const SizedBox(height: 8),
                      SelectableText(
                        party.joinUrl!,
                        style: uiStyle(
                          context,
                          size: 15,
                          color: context.accentText,
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    FrameOutdent(
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          if (party.joinUrl != null)
                            AppButton(
                              label: tr('Copy invite link'),
                              size: ButtonSize.sm,
                              isTV: widget.isTV,
                              onPressed: () async {
                                await Clipboard.setData(
                                  ClipboardData(text: party.joinUrl!),
                                );
                                if (context.mounted) {
                                  communityMessage(context, tr('Link copied.'));
                                }
                              },
                            ),
                          AppButton(
                            label: party.watchWithMe && party.hosting
                                ? tr('End the party')
                                : tr('Leave the party'),
                            size: ButtonSize.sm,
                            isTV: widget.isTV,
                            autofocus: true,
                            onPressed: () => party.leave(),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 24),
              ],
              PageSwitch(
                title: tr('Watch with me'),
                subtitle: tr(
                  'While you watch, others in the Discord can join and follow your player. Ends 90 seconds after you stop.',
                ),
                isTV: widget.isTV,
                value: widget.services.store.flag('DiscordWatchWithMe'),
                onChanged: (v) =>
                    widget.services.store.set('DiscordWatchWithMe', v),
              ),
              if (!widget.isTV) ...[
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: link,
                        decoration: InputDecoration(
                          labelText: tr('Party link or event id'),
                          hintText: tr('Paste the Join in Otakase link'),
                        ),
                        onSubmitted: join,
                      ),
                    ),
                    const SizedBox(width: 12),
                    AppButton(
                      label: joining ? tr('Joining…') : tr('Join'),
                      onPressed: joining ? null : () => join(link.text),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 24),
              Row(
                children: [
                  Expanded(
                    child: SectionLabel(
                      tr('Planned in the Discord'),
                      kanji: '暦',
                    ),
                  ),
                  IconButton(
                    tooltip: tr('Refresh'),
                    onPressed: load,
                    icon: const Icon(LucideIcons.refreshCw),
                  ),
                ],
              ),
              if (error != null)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Text(error!, style: uiStyle(context, color: muted)),
                )
              else if (parties == null)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 12),
                  child: SkeletonList(),
                )
              else if (parties!.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Text(
                    tr(
                      'No watch parties are planned. Start one in the Discord with /watchparty.',
                    ),
                    style: uiStyle(context, color: muted),
                  ),
                ),
              for (final p in parties ?? const <PlannedParty>[])
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: BookTile(
                    isTV: widget.isTV,
                    bandWidth: widget.isTV ? 112 : 84,
                    bandColor: p.live ? context.accent : panelRaised,
                    edge: p.live
                        ? context.accent
                        : p.rsvp
                        ? sealGold
                        : lineStrong,
                    band: _When(party: p, now: now),
                    title: p.title,
                    caption: [
                      tr('{going} going', {'going': p.going}),
                      if (p.host.isNotEmpty)
                        tr('host {host}', {'host': p.host}),
                      if (p.sync) tr('synced'),
                      if (p.rsvp) tr('you’re in'),
                    ].join(' · '),
                    children: [
                      const SizedBox(height: 12),
                      FrameOutdent(
                        child: Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            if (p.sync)
                              AppButton(
                                label: p.live
                                    ? tr('Join now')
                                    : tr('Join early'),
                                // One red button: the party that is on.
                                filled: p.live,
                                size: ButtonSize.sm,
                                isTV: widget.isTV,
                                onPressed: party.id == p.id
                                    ? null
                                    : () => join(p.id),
                              ),
                            AppButton(
                              label: p.rsvp ? tr('Not going') : tr('I’m in'),
                              size: ButtonSize.sm,
                              isTV: widget.isTV,
                              onPressed: () => answer(p, !p.rsvp),
                            ),
                            if (p.eventUrl.startsWith('https://discord.com/'))
                              AppButton(
                                label: tr('Open in Discord'),
                                size: ButtonSize.sm,
                                isTV: widget.isTV,
                                onPressed: () async {
                                  try {
                                    await widget.services.auth.launch(
                                      Uri.parse(p.eventUrl),
                                    );
                                  } catch (e) {
                                    if (context.mounted) {
                                      communityMessage(
                                        context,
                                        errorMessage(e),
                                      );
                                    }
                                  }
                                },
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              if (party.lastError != null)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(
                    party.lastError!,
                    style: uiStyle(context, color: muted, size: 15),
                  ),
                ),
            ],
            if (widget.services.extras.club case final club?) ...[
              const SizedBox(height: 24),
              clubBook(club),
            ],
          ],
        ),
      );
    },
  );
}
