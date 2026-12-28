// What the ruler does to every open app beside arranging it.
import 'package:flutter/material.dart';

import '../data/house.dart';
import '../data/question.dart';
import '../data/world.dart';
import 'ask_side.dart';
import 'components.dart';
import 'fireworks_side.dart';
import 'gold.dart' show MoltenMark;
import 'market_side.dart';
import 'ruler_page.dart';
import 'ruler_parts.dart';
import 'sky_side.dart';
import 'summon_side.dart' show TitleFinder;
import 'vote_watch.dart';
import 'year_page.dart';
import '../words/words.dart';

/// What the ruler can do beside arranging the app.
enum Power {
  message('告', 'Message', 'Write to everybody'),
  summon('召', 'Summon', 'Title on every Home'),
  ask('問', 'Ask', 'Everybody votes'),
  theme('季', 'Theme', 'Dress every app'),
  sky('天', 'Sky', 'Weather over every app'),
  festival('祭', 'Festival', 'Open a night market'),
  fireworks('花', 'Fireworks', 'Light every sky');

  const Power(this.kanji, this._label, this._what);
  final String kanji, _label, _what;
  String get label => tr(_label);
  String get what => tr(_what);
}

/// Where [power] is used. It pops a [Decree] once the world has felt it.
Widget powerPage(
  Power power,
  Reign reign, {
  required TitleFinder find,
  AppLook? look,
  required LookTrier onTry,
}) => switch (power) {
  Power.message => RulerPage.message(reign),
  Power.summon => RulerPage.summon(reign, find: find),
  // Until one of its gates is open, the last question is watched.
  Power.ask => askedNow(reign) == null ? AskPage(reign) : VoteWatch(reign),
  Power.theme => YearPage(reign, look: look, onTry: onTry),
  Power.sky => SkyPage(reign),
  Power.festival => MarketPage(reign),
  Power.fireworks => LightPage(reign),
};

/// The question whose gates are all still closed to everybody.
Question? askedNow(Reign reign) => switch (reign.question) {
  final question? when question.opened == null => question,
  _ => null,
};

/// All of them, each with what of it is out now.
class Powers extends StatelessWidget {
  const Powers(this.reign, {super.key, required this.onUse});
  final Reign reign;
  final ValueChanged<Power> onUse;

  /// What of it is out now, or null.
  static String? _stands(Reign reign, Power power) {
    final world = reign.world, now = DateTime.now().millisecondsSinceEpoch;
    String? until(int? time) =>
        time == null ? null : tr('Until {time}', {'time': untilLabel(time)});
    return switch (power) {
      Power.message => until(world?.message?.until),
      Power.summon => until(world?.summoned?.until),
      Power.ask => switch (askedNow(reign)) {
        null => null,
        final question =>
          question.until > now ? until(question.until) : tr('The vote is over'),
      },
      // The next of the year, or the one that is on.
      Power.theme => switch (world?.looks.firstOrNull?.name) {
        null => null,
        final name => AppLook.from(
          reign.live?.house ?? House.plain,
          name,
        )?.label,
      },
      Power.sky => switch (reign.ruled) {
        null => null,
        final sky => until(sky.until) ?? tr('Until you let go'),
      },
      Power.festival => until(world?.market.streetAt(now)?.until),
      Power.fireworks => switch (world?.market.fireworksAt(now)) {
        null => null,
        final fireworks => skyLabel(fireworks.from),
      },
    };
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: reign,
    builder: (context, _) {
      final apps = reign.world?.apps;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            liveRegion: true,
            child: Text(
              switch (apps) {
                null => reign.failure ?? tr('Counting open apps…'),
                1 => tr('1 app is open now'),
                final n => tr('{n} apps are open now', {'n': n}),
              },
              style: uiStyle(
                context,
                color: reign.failure == null ? muted : danger,
              ),
            ),
          ),
          const SizedBox(height: KageSpace.s2),
          for (final power in Power.values)
            FocusBox(
              key: Key('power-${power.name}'),
              radius: KageRadius.xs,
              frameGap: 1,
              onPressed: () => onUse(power),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 7),
                child: Row(
                  children: [
                    ExcludeSemantics(
                      child: MoltenMark.kanji(power.kanji, size: 32),
                    ),
                    const SizedBox(width: KageSpace.s3),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            power.label,
                            style: uiStyle(
                              context,
                              weight: FontWeight.w600,
                              color: fgBright,
                            ),
                          ),
                          if (_stands(reign, power) case final stands?)
                            Text(
                              stands,
                              style: uiStyle(
                                context,
                                size: 15,
                                color: sealGold,
                              ),
                            )
                          else
                            Text(
                              power.what,
                              style: uiStyle(context, size: 15, color: muted),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      );
    },
  );
}
