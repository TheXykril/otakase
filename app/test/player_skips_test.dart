import 'package:flutter_test/flutter_test.dart';
import 'package:otakase/data/models.dart';
import 'package:otakase/player/openings.dart';
import 'package:otakase/player/skips.dart';
import 'package:otakase/services.dart';

import 'widget_test.dart' as fixture;

const opening = SkipSpan('op', 60, 150);
const ending = SkipSpan('ed', 1300, 1390);

Future<PlayerSkips> skipsWith({bool autoOp = false, int delay = 0}) async {
  final AppServices services = await fixture.services();
  await services.store.set('SkipOp', autoOp);
  await services.store.set('SkipDelay', delay);
  return PlayerSkips(services)..spans = [opening, ending];
}

void main() {
  test('entering a span offers the button once when not automatic', () async {
    final skips = await skipsWith();
    expect(skips.at(10), (changed: false, cue: SkipCue.none));
    expect(skips.at(61), (changed: true, cue: SkipCue.offer));
    expect(skips.active, opening);
    expect(skips.at(70), (changed: false, cue: SkipCue.none));
    expect(skips.at(200), (changed: true, cue: SkipCue.none));
    expect(skips.active, isNull);
  });

  test('automatic skipping waits for the delay and skips once', () async {
    final skips = await skipsWith(autoOp: true, delay: 3);
    expect(skips.at(61).cue, SkipCue.none);
    expect(skips.at(63).cue, SkipCue.skip);
    expect(skips.at(64).cue, SkipCue.none);
    // Back into it later: kept, so it plays.
    skips.at(10);
    expect(skips.at(65).cue, SkipCue.none);
    skips.reset();
    expect(skips.spans, isEmpty);
    expect(skips.kept(opening), isFalse);
  });

  test('a span watched on purpose is not skipped', () async {
    final skips = await skipsWith(autoOp: true);
    skips.keep(opening);
    expect(skips.at(61).cue, SkipCue.none);
    skips.keepAll();
    expect(skips.kept(ending), isTrue);
  });

  group('an opening plays the first time and is skipped after', () {
    /// Plays [skips] from [from] to [to], half a second at a time.
    Set<SkipCue> play(PlayerSkips skips, double from, double to) => {
      for (var at = from; at <= to; at += .5) skips.at(at).cue,
    };

    Future<PlayerSkips> episode(AppServices services, int number) async =>
        PlayerSkips(services)
          ..spans = [opening, ending]
          ..song = (show: 'al:1', episode: number);

    test('heard once, then skipped until a new song is due', () async {
      final services = await fixture.services();
      final first = await episode(services, 1);
      expect(play(first, 50, 160), isNot(contains(SkipCue.skip)));

      final second = await episode(services, 2);
      expect(second.known(opening), (episode: 1, heard: true));
      expect(second.at(60).cue, SkipCue.skip);

      expect((await episode(services, 12)).known(opening), isNotNull);
      final later = await episode(services, 13);
      expect(play(later, 50, 160), isNot(contains(SkipCue.skip)));
      expect((await episode(services, 14)).at(60).cue, SkipCue.skip);
      // Watching the first one again plays it too.
      expect((await episode(services, 1)).at(60).cue, SkipCue.offer);
    });

    test('a few seconds of it are not enough', () async {
      final services = await fixture.services();
      final first = await episode(services, 1);
      play(first, 50, 80);
      expect((await episode(services, 2)).known(opening), isNull);
    });

    test('skipped by hand is skipped in the next one', () async {
      final services = await fixture.services();
      final first = await episode(services, 1);
      play(first, 58, 64);
      first.at(150);
      expect((await episode(services, 2)).known(opening), (
        episode: 1,
        heard: false,
      ));
      // Resuming past the opening says nothing about it.
      final other = PlayerSkips(services)
        ..spans = [const SkipSpan('op', 0, 90)]
        ..song = (show: 'al:2', episode: 1);
      other.at(600);
      expect(other.openings.before('al:2', 2), isNull);
    });

    test('skipping on its own is no skip by hand', () async {
      final services = await fixture.services();
      await services.store.set('OpeningOnce', false);
      final first = await episode(services, 1);
      expect(first.at(60).cue, SkipCue.skip);
      first
        ..at(60.5)
        ..at(150);
      await services.store.set('OpeningOnce', true);
      expect((await episode(services, 2)).known(opening), isNull);
    });

    test('endings, films and watch parties skip as before', () async {
      final services = await fixture.services();
      final first = await episode(services, 1);
      expect(first.at(1300).cue, SkipCue.skip);
      expect(
        (PlayerSkips(services)..spans = [opening]).at(60).cue,
        SkipCue.skip,
      );
      final party = await episode(services, 1);
      party.together = () => true;
      expect(party.at(60).cue, SkipCue.skip);
      await services.store.set('SkipOp', false);
      expect((await episode(services, 5)).at(60).cue, SkipCue.offer);
    });

    test('only the last shows are kept', () async {
      final openings = KnownOpenings((await fixture.services()).store);
      for (var i = 0; i < KnownOpenings.most + 5; i++) {
        await openings.learn('al:$i', 1, heard: true);
      }
      expect(openings.before('al:4', 2), isNull);
      expect(openings.before('al:5', 2), isNotNull);
    });
  });

  test('voting needs an AniSkip time', () async {
    final skips = await skipsWith();
    expect(await skips.vote(up: true), 'No AniSkip time to vote on');
  });
}
