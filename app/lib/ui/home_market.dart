// What Home needs to know of the night market: whether it stands for this
// person, how much of it shows, and how they get to its stalls.
import 'dart:async';

import 'package:flutter/material.dart';

import '../data/festival.dart';
import '../data/models.dart';
import '../data/search.dart' show SearchHit;
import '../data/world.dart';
import '../services.dart';
import 'looks.dart';
import 'market.dart';
import 'movies_pages.dart' show titleCardsOf;
import 'stalls.dart';
import '../words/words.dart';
import 'tab_note.dart';

class HomeMarket {
  HomeMarket(this.services);
  final AppServices services;
  World get _world => services.world;

  /// Whether only the lanterns and the name of the street show, on a phone.
  bool folded = false;
  String? _entered;

  /// What stands of it, to see whether something changed.
  String get stamp => [
    _world.street?.from,
    _world.street?.until,
    _world.street?.finish.toJson(),
    ..._world.stalls,
    fireworks,
  ].join(' ');

  /// The street, or null while there is none, and while the app is still
  /// changing into its lanterns.
  LookDays? on(BuildContext context) {
    final days = _world.street;
    final dressing =
        _world.look == festivalName &&
        AppLook.of(context)?.name != festivalName;
    return days == null || dressing || _stalls.isEmpty ? null : days;
  }

  List<Stall> get _stalls => [
    for (final stall in _world.stalls)
      if (stall != Stall.masks || services.profiles != null) stall,
  ];

  /// When fireworks begin, if that is within a day.
  int? get fireworks {
    final from = _world.fireworks?.from, now = DateTime.now();
    return from != null &&
            from > now.millisecondsSinceEpoch &&
            from < now.add(const Duration(days: 1)).millisecondsSinceEpoch
        ? from
        : null;
  }

  Purse _purse(LookDays days) =>
      Purse(services.store, street: days.from, now: DateTime.now);

  /// The first time on the street every night all of it shows.
  void enter(LookDays days) {
    final tonight = '${days.from} ${nightOf(DateTime.now())}';
    if (_entered == tonight) return;
    _entered = tonight;
    final purse = _purse(days);
    folded = purse.seen;
    if (!folded) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => unawaited(purse.see()),
      );
    }
  }

  Street street(LookDays days, List<Anime> shows) => Street(
    stalls: _stalls,
    nights: nightsLeft(DateTime.now(), days.until),
    now: DateTime.now(),
    fireworks: fireworks,
    covers: [for (final show in shows.take(6)) coverOf(show)],
    finish: days.finish,
  );

  Future<void> open(
    BuildContext context,
    LookDays days,
    Stall stall,
    List<Anime> shows,
    ValueChanged<Anime> watch,
  ) async {
    if (shows.isEmpty && stall != Stall.masks) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        TabNote(
          content: Text(
            tr(
              'This stall has no shows yet. Check your connection and try '
              'again.',
            ),
          ),
        ),
      );
      return;
    }
    final cards = titleCardsOf(services);
    await openStall(
      context,
      stall,
      Visit(
        purse: _purse(days),
        nights: nightsLeft(DateTime.now(), days.until),
        // Not the same ones in the pond every time.
        shows: [...shows]..shuffle(),
        hitOf: (card) => switch (cards.title(card)) {
          final title? => SearchHit.title(title),
          _ => SearchHit.anime(card),
        },
        cardOf: (hit) => hit.anime ?? cards.card(hit.title!),
        watch: watch,
        profiles: services.profiles,
      ),
    );
  }
}
