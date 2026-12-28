import '../data/tv_install.dart';
import '../words/words.dart';
import 'tv_install_art.dart';
import 'tv_install_view.dart';

/// What the pages say on the way with one Android TV: the developer options,
/// Allow or six digits, then this phone's own app.
class AndroidTVSteps {
  const AndroidTVSteps(this.page, this.covers);
  final TVHands page;

  /// What the drawn TV shows behind Otakase.
  final List<String> covers;
  static const of = 5;

  static String get _waiting => tr('Waiting for your TV');
  static String get _why => tr(
    'Android keeps this switch for people who make apps. It lets the TV take Otakase from this phone, after you say yes on the TV. You can switch it off again afterwards.',
  );

  TVView view(TVStatus at) {
    // Where the menus of this TV keep the system.
    final system = at.older ? 'Device Preferences' : 'System';
    final different = (tr('My TV looks different'), () => page.tell('missing'));
    switch (at.step) {
      case TVStep.look:
        return reachingTV(at.tv, of);
      case TVStep.lost:
        return lostTV(of);
      case TVStep.settings:
        return TVView(
          2,
          TVMenu(system, const [
            TVRow('About', lit: true),
            TVRow('Date & time'),
            TVRow('Language'),
            TVRow('Storage'),
          ]),
          tr('Open the page About'),
          '',
          does: [
            TVDo(tr('Press the house button.'), RemoteButton.home),
            TVDo(
              tr('Go to the gear, then {system}.', {'system': system}),
              RemoteButton.arrows,
            ),
            TVDo(tr('Press OK on About.'), RemoteButton.ok),
          ],
          buttons: [
            (tr('About is open'), () => page.tell('opened')),
            different,
          ],
          help: tr(
            'The gear opens the settings of the TV. It is at the top right of Home; on some TVs behind your picture there. Some remotes have a button with a gear. About can also be in the settings themselves, at the end.',
          ),
          of: of,
        );
      case TVStep.build:
        final build = at.older ? 'Build' : 'Android TV OS build';
        return TVView(
          2,
          TVMenu('About', [
            const TVRow('Device name'),
            const TVRow('Model'),
            const TVRow('Kernel version'),
            TVRow(build, lit: true),
          ]),
          tr('Press OK 7 times'),
          '',
          does: [
            TVDo(
              tr('Go down to {build}.', {'build': build}),
              RemoteButton.arrows,
            ),
            TVDo(
              tr(
                'Press OK again and again, until the TV says you are a developer.',
              ),
              RemoteButton.ok,
            ),
          ],
          buttons: [
            (tr('The TV says so'), () => page.tell('opened')),
            different,
          ],
          help: tr(
            'That opens a hidden page in the settings, called Developer options. A TV with a PIN asks for it first. Does the TV say "No need, you are already a developer"? That is fine too, go on.',
          ),
          of: of,
        );
      case TVStep.wireless:
        return TVView(
          3,
          const TVMenu('Developer options', [
            TVRow('Stay awake', on: false),
            TVRow('USB debugging', on: false),
            TVRow('Wireless debugging', on: true, lit: true),
          ]),
          tr('Switch this on'),
          '',
          does: [
            TVDo(tr('Go back, open Developer options.'), RemoteButton.back),
            TVDo(tr('Go down to Wireless debugging.'), RemoteButton.arrows),
            TVDo(
              tr('Press OK. If the TV asks, choose Allow.'),
              RemoteButton.ok,
            ),
          ],
          buttons: [
            (tr('It is on'), () => page.tell('opened')),
            (tr('I do not see it'), () => page.tell('missing')),
          ],
          help:
              '$_why ${tr('It is under the heading Debugging, further down.')}',
          of: of,
        );
      case TVStep.usb:
        return TVView(
          3,
          const TVMenu('Developer options', [
            TVRow('Stay awake', on: false),
            TVRow('USB debugging', on: true, lit: true),
            TVRow('Select mock location app'),
          ]),
          tr('Switch this on'),
          '',
          does: [
            TVDo(tr('Go back, open Developer options.'), RemoteButton.back),
            TVDo(tr('Go down to USB debugging.'), RemoteButton.arrows),
            TVDo(
              tr('Press OK. If the TV asks, choose Allow.'),
              RemoteButton.ok,
            ),
          ],
          buttons: [
            (tr('It is on'), () => page.tell('opened')),
            (tr('I do not see it'), () => page.tell('missing')),
          ],
          help:
              '$_why ${tr('No cable is needed. On some TVs it is called ADB debugging or Network debugging. It is under the heading Debugging, further down.')}',
          of: of,
        );
      case TVStep.pair:
        final wrong = at.error == 'code';
        return TVView(
          4,
          const TVMenu('Wireless debugging', [
            TVRow('Wireless debugging', on: true),
            TVRow('Pair device with QR code'),
            TVRow('Pair device with pairing code', lit: true),
          ]),
          wrong ? tr('That was not right') : tr('Get the six digits'),
          wrong
              ? tr('The TV closed its window. Open it again for new digits.')
              : '',
          does: [
            if (!wrong)
              TVDo(tr('Press OK on Wireless debugging.'), RemoteButton.ok),
            TVDo(
              tr('Open Pair device with pairing code.'),
              wrong ? RemoteButton.ok : RemoteButton.arrows,
            ),
          ],
          waits: _waiting,
          buttons: [(tr('I see six digits'), () => page.tell('opened'))],
          help: tr(
            'With the digits the TV knows that this phone is in the same room. They change every time.',
          ),
          of: of,
        );
      case TVStep.code:
        return TVView(
          4,
          const TVDigits(),
          tr('Type the six digits'),
          tr('Your TV shows them now.'),
          onDigits: (digits) => page.tell('code', digits),
          buttons: [(tr('The TV shows no digits'), () => page.tell('missing'))],
          help: tr(
            'They are under the words Wi-Fi pairing code. Leave that window open on the TV until this page goes on. The longer number below them is not needed.',
          ),
          of: of,
        );
      case TVStep.check:
        return TVView(
          4,
          TVKanji('繋'),
          tr('Connecting to your TV'),
          tr('This takes a moment.'),
          waits: _waiting,
          help: sameWiFi,
          of: of,
        );
      case TVStep.allow:
        return TVView(
          4,
          const TVDebugAsks(),
          tr('Allow this phone'),
          '',
          does: [
            TVDo(tr('Tick "Always allow".'), RemoteButton.arrows),
            TVDo(tr('Press OK on Allow.'), RemoteButton.ok),
          ],
          waits: _waiting,
          buttons: [(tr('Ask again'), () => page.tell('again'))],
          help: tr(
            'The TV asks once whether it may take apps from this phone. The long number in the question is this phone\'s name for the TV. On some TVs the button is called OK.',
          ),
          of: of,
        );
      case TVStep.install:
        return puttingOnTV(
          page,
          of,
          help: tr(
            'This takes a few minutes, longer on slow Wi‑Fi. If the TV asks about the app, choose Install.',
          ),
        );
      case TVStep.replace:
        return otherCopy(page, of);
      case TVStep.done:
        return TVView(
          of + 1,
          TVPlays(covers),
          tr('Otakase is on your TV'),
          at.newer
              ? tr(
                  'It was there already, and newer than the one on this phone.',
                )
              : tr('Next time, press Home on the remote and pick Otakase.'),
          buttons: [
            (tr('Open it on the TV'), () => page.tell('launch')),
            (tr('Done'), page.close),
          ],
          help: tr(
            'You can now switch Developer options off again on the TV: Settings, {system}, Developer options. Otakase stays on the TV.',
            {'system': system},
          ),
          of: of,
        );
      default:
        return failed(at);
    }
  }

  TVView failed(TVStatus at) {
    final (title, text) = switch (at.error) {
      'too_old' => (
        tr('This TV is too old'),
        tr('Otakase needs Android 7 or newer on the TV.'),
      ),
      'space' => (
        tr('The TV is full'),
        tr('Take an app you do not use off the TV, then try again.'),
      ),
      'check' => (
        tr('The TV said no'),
        tr('If it asks about Otakase, choose Install. Then try again.'),
      ),
      _ => (null, null),
    };
    return failedTV(page, of, at, title: title, text: text);
  }
}
