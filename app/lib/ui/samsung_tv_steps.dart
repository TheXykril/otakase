import 'dart:async';

import '../data/tv_install.dart';
import '../words/words.dart';
import 'tv_install_art.dart';
import 'tv_install_view.dart';

/// What the pages say on the way with one Samsung TV: Developer Mode, a
/// Samsung sign-in, then the app.
class SamsungTVSteps {
  const SamsungTVSteps(this.page, this.covers);
  final TVHands page;

  /// What the drawn TV shows behind Otakase.
  final List<String> covers;
  static const of = 6;

  static String get _whyDeveloper => tr(
    'Samsung keeps this window for people who make apps. Switched on, it lets the TV take Otakase from this phone. It changes nothing else.',
  );
  static String get _whatNumber =>
      tr('The number is the address of this phone in your home.');

  static TVView tooOld(HomeTV tv, Future<void> Function() look) => TVView(
    1,
    TVNamed(tv.label, tv.year == 0 ? tv.kind : '${tv.kind}, ${tv.year}'),
    tr('This TV is too old'),
    tr('Otakase needs a Samsung TV from 2021 or newer.'),
    buttons: [(tr('Look for another'), () => unawaited(look()))],
    help: tr('The year is in the name of the model, in the TV\'s settings.'),
  );

  TVView view(TVStatus at) {
    final byHand = (
      tr('Go on without the question'),
      () => page.tell('by_hand'),
    );
    switch (at.step) {
      case TVStep.look:
        return reachingTV(at.tv, of);
      case TVStep.off:
        return TVView(
          1,
          TVDark(),
          tr('Turn the TV on'),
          '',
          does: [TVDo(tr('Press the power button.'), RemoteButton.power)],
          waits: tr('Waiting for your TV'),
          help: sameWiFi,
        );
      case TVStep.lost:
        return lostTV(of);
      case TVStep.allow:
        return TVView(
          2,
          const TVAsks(),
          tr('Allow this phone'),
          '',
          does: [
            TVDo(tr('Look at the TV. It asks about Otakase.')),
            TVDo(tr('Move to Allow.'), RemoteButton.arrows),
            TVDo(tr('Press OK.'), RemoteButton.ok),
          ],
          waits: tr('Waiting for your TV'),
          help: tr(
            'The question lets this phone press the buttons of the TV for you. No question on the TV? Wait a moment, it comes again. If it never does, go on without it: you press a few more buttons yourself.',
          ),
          helpButton: byHand,
        );
      case TVStep.refused:
        return TVView(
          2,
          const TVAsks(refused: true),
          tr('The TV said no'),
          tr('Somebody pressed Deny. Ask again, and choose Allow.'),
          buttons: [(tr('Ask again'), () => page.tell('again')), byHand],
          help: tr(
            'A TV that was told no can keep saying no without a question. Go on without it then.',
          ),
        );
      case TVStep.apps:
        return TVView(
          3,
          const TVHomeRow(),
          tr('Open Apps on the TV'),
          '',
          does: [
            TVDo(tr('Press the house button.'), RemoteButton.home),
            TVDo(tr('Move to Apps.'), RemoteButton.arrows),
            TVDo(tr('Press OK.'), RemoteButton.ok),
          ],
          buttons: [(tr('Apps is open'), () => page.tell('opened'))],
          help: tr(
            'Apps is the page where you get new apps for the TV. It is in the row that Home shows, mostly at the left.',
          ),
        );
      case TVStep.settings:
        return TVView(
          3,
          const TVAppsEnd(),
          tr('Open App Settings'),
          '',
          does: [
            TVDo(tr('Go down to the very end of Apps.'), RemoteButton.arrows),
            TVDo(tr('Press OK on App Settings.'), RemoteButton.ok),
          ],
          buttons: [(tr('App Settings is open'), () => page.tell('opened'))],
          help: tr(
            'Newer TVs keep the window we need in App Settings. Is there no App Settings? Stay in Apps and go on.',
          ),
        );
      case TVStep.code:
        return TVView(
          3,
          const TVNumbers(),
          tr('Type 1 2 3 4 5'),
          '',
          does: [
            TVDo(tr('Press the 123 button.'), RemoteButton.numbers),
            TVDo(tr('Type the numbers on the TV.')),
          ],
          buttons: [(tr('I typed it'), () => page.tell('opened'))],
          help: tr(
            'On some remotes you hold the button with the 123 on it. An older remote has its own number buttons. A new window opens on the TV after the 5.',
          ),
        );
      case TVStep.window:
        return TVView(
          3,
          const TVDeveloper.opened(),
          tr('Do you see this window?'),
          switch (at) {
            _ when at.fills => tr('Then this phone fills it in.'),
            _ when at.byHand => tr('It can take a few seconds.'),
            _ => tr('This phone could not fill it in. You can.'),
          },
          buttons: [
            (
              at.fills ? tr('Yes, fill it in') : tr('Yes, I see it'),
              () => page.tell('opened'),
            ),
            (tr('No, I do not see it'), () => page.tell('missing')),
          ],
          help: _whyDeveloper,
        );
      case TVStep.fill:
        return TVView(
          3,
          TVDeveloper(at.own),
          tr('Filling it in'),
          tr('Look at the TV. Leave its remote alone for a moment.'),
          waits: tr('Takes about 20 seconds'),
          help: '$_whyDeveloper $_whatNumber',
        );
      case TVStep.developer || TVStep.address:
        return developer(at);
      case TVStep.restart:
        return TVView(
          4,
          const TVStarts(),
          at.again ? tr('Hold it longer') : tr('Restart the TV'),
          at.again ? tr('The TV went off, but it did not restart.') : '',
          does: [
            TVDo(
              tr('Hold the power button until you see the word SAMSUNG.'),
              RemoteButton.power,
            ),
          ],
          waits: tr('Waiting for your TV'),
          help: tr(
            'A short press only puts the TV to sleep. Hold the button for about five seconds. You can also pull the plug of the TV, wait ten seconds, and put it back.',
          ),
        );
      case TVStep.starting when !at.account:
        return TVView(
          4,
          TVStarts(dim: true),
          tr('Your TV is starting'),
          tr('This takes about a minute.'),
          waits: tr('Waiting for your TV'),
          help: sameWiFi,
        );
      case TVStep.starting || TVStep.account:
        return account(at);
      case TVStep.install when page.install.stuck:
        return TVView(
          6,
          const TVKanji('任'),
          tr('The download stopped'),
          tr('Is this phone on the internet? Then try again.'),
          buttons: [(tr('Try again'), () => unawaited(page.install.fetch()))],
          help: tr('The TV is ready. Only the app for it is missing.'),
        );
      case TVStep.install:
        return puttingOnTV(
          page,
          of,
          help: tr('This takes a few minutes, longer on slow Wi‑Fi.'),
        );
      case TVStep.replace:
        return otherCopy(page, of);
      case TVStep.done:
        return TVView(
          of + 1,
          TVPlays(covers),
          tr('Otakase is on your TV'),
          tr('Next time, press Home on the remote and pick Otakase.'),
          buttons: [
            (tr('Open it on the TV'), () => page.tell('launch')),
            (tr('Done'), page.close),
          ],
        );
      default:
        return failed(at);
    }
  }

  TVView developer(TVStatus at) {
    final own = at.own.split('.'), typed = at.typed.split('.');
    final wrong = at.step == TVStep.address && typed.length == own.length;
    final off = [
      for (var i = 0; wrong && i < own.length; i++)
        if (typed[i] != own[i]) i,
    ];
    final (title, change) = switch (off) {
      [final i] => (
        switch (i) {
          0 => tr('The first number is wrong'),
          1 => tr('The second number is wrong'),
          2 => tr('The third number is wrong'),
          _ => tr('The last number is wrong'),
        },
        tr('Change {typed} to {own}.', {'typed': typed[i], 'own': own[i]}),
      ),
      [] => (tr('Make it look like this'), tr('Type the gold number.')),
      _ => (tr('The number is not right yet'), tr('Change the gold parts.')),
    };
    return TVView(
      3,
      wrong ? TVDeveloper(at.typed, right: at.own) : TVDeveloper(at.own),
      title,
      '',
      number: at.own,
      wrong: wrong ? at.typed : '',
      does: [
        if (!wrong)
          TVDo(tr('Move to On.'), RemoteButton.arrows)
        else if (at.byHand)
          // The window closed with the wrong number.
          TVDo(tr('Type 1 2 3 4 5 in Apps.'), RemoteButton.numbers),
        TVDo(change, wrong ? RemoteButton.arrows : null),
        TVDo(tr('Press OK.'), RemoteButton.ok),
      ],
      waits: tr('Waiting for your TV'),
      buttons: [(tr('The window is gone'), () => page.tell('missing'))],
      help: '$_whyDeveloper $_whatNumber',
    );
  }

  TVView account(TVStatus at) {
    final how = tr(
      'Here on the phone, with email and password. The Google button does not work here.',
    );
    final (title, text) = switch (at.error) {
      'no_email' => (
        tr('Use an email address'),
        tr(
          'That Samsung account has no email address. Sign in with one that has.',
        ),
      ),
      'sign_in' => (
        tr('Sign in once more'),
        '${tr('Samsung did not take the last sign-in.')} $how',
      ),
      _ when at.step == TVStep.starting => (
        tr('Sign in to Samsung'),
        tr(
          'Your TV is starting. Sign in meanwhile, here on the phone, with email and password. The Google button does not work here.',
        ),
      ),
      _ => (tr('Sign in to Samsung'), how),
    };
    return TVView(
      5,
      const TVStarts(dim: true),
      title,
      text,
      buttons: [
        (tr('Open Samsung sign-in'), () => page.signIn(how)),
        (
          tr('Make a new account'),
          () => page.signIn(tr('Press "Create account" to make a new one.')),
        ),
      ],
      help: tr(
        'A TV takes an app only with a Samsung account behind it. Your password goes to Samsung, not to Otakase, and nobody stays signed in. Any Samsung account will do, also a new one. If you only ever used it with Google, set a password at account.samsung.com first.',
      ),
    );
  }

  TVView failed(TVStatus at) {
    if (at.error == 'too_old' || at.error == 'system') {
      return tooOld(at.tv, page.install.look);
    }
    final (title, text) = switch (at.error) {
      'space' => (
        tr('The TV is full'),
        tr('Take an app you do not use off the TV, then try again.'),
      ),
      'certificate' => (
        tr('The TV did not take it'),
        tr(
          'Is the date on the TV right? Look in its settings, then try again.',
        ),
      ),
      'busy' => (
        tr('Samsung needs a pause'),
        tr('Too many tries in a short time. Try again in an hour.'),
      ),
      _ => (null, null),
    };
    return failedTV(page, of, at, title: title, text: text);
  }
}
