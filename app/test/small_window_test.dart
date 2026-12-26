import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:otakase/desktop/small_window.dart';
import 'package:otakase/player/small_window.dart';
import 'package:otakase/ui/components.dart';
import 'package:otakase/ui/gold.dart';
import 'package:otakase/ui/player_keys.dart';
import 'package:otakase/ui/seal.dart';
import 'package:otakase/ui/small_player.dart';
import 'package:otakase/ui/theme.dart';

const offer = SmallWindowOffer(
  leaving: true,
  playing: true,
  next: false,
  width: 1920,
  height: 1080,
  picture: Rect.fromLTRB(0, 10, 100, 66),
);

void main() {
  group('on a phone', () {
    const channel = MethodChannel('otakase/small_window');
    final calls = <MethodCall>[];
    final player = Object();
    var answers = <String, Object?>{};

    setUp(() {
      PhoneSmallWindow.debugPhone = true;
      PhoneSmallWindow.instance.debugReset();
      calls.clear();
      answers = {'supported': true, 'enter': true};
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            calls.add(call);
            return answers[call.method];
          });
    });

    tearDown(() {
      PhoneSmallWindow.debugPhone = null;
      PhoneSmallWindow.instance.debugReset();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    Future<void> fromAndroid(String method, Object argument) =>
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .handlePlatformMessage(
              channel.name,
              const StandardMethodCodec().encodeMethodCall(
                MethodCall(method, argument),
              ),
              (_) {},
            );

    testWidgets('the player that is open gives it video and buttons', (
      t,
    ) async {
      final window = PhoneSmallWindow.instance;
      final pressed = <String>[];
      await window.start();
      expect(window.supported, isTrue);
      window.offer(player, offer, pressed.add);
      window.offer(player, offer, pressed.add);
      expect(calls.where((c) => c.method == 'offer'), hasLength(1));
      expect(calls.last.arguments, {
        'leaving': true,
        'playing': true,
        'next': false,
        'width': 1920,
        'height': 1080,
        'picture': [0, 10, 100, 66],
      });
      await fromAndroid('changed', true);
      expect(smallWindow.value, isTrue);
      await fromAndroid('button', 'pause');
      expect(pressed, ['pause']);

      // The next player took over before the old one is gone.
      final next = Object();
      window.offer(next, offer, (_) {});
      window.withdraw(player);
      expect(window.offered, isTrue);
      window.withdraw(next);
      expect(window.offered, isFalse);
      expect(calls.last.arguments, isNull);
    });

    testWidgets('a phone without it is left alone', (t) async {
      answers = {'supported': false};
      final window = PhoneSmallWindow.instance;
      await window.start();
      window.offer(player, offer, (_) {});
      expect(await window.enter(), isFalse);
      expect(calls.map((c) => c.method), ['supported']);
    });

    testWidgets('pages without a video hide behind the seal there', (t) async {
      final window = PhoneSmallWindow.instance;
      await window.start();
      await t.pumpWidget(
        const MaterialApp(home: SmallWindowCover(child: Text('Home'))),
      );
      expect(find.byType(OtakaseSeal), findsNothing);
      smallWindow.value = true;
      await t.pump();
      expect(find.byType(OtakaseSeal), findsOneWidget);
      window.offer(player, offer, (_) {});
      smallWindow.value = false;
      smallWindow.value = true;
      await t.pump();
      expect(find.byType(OtakaseSeal), findsNothing);
    });
  });

  test('a computer window keeps its area in every picture shape', () {
    expect(DesktopSmallWindow.sizeFor(16 / 9), const Size(480, 270));
    final wide = DesktopSmallWindow.sizeFor(2.39);
    expect(wide.width / wide.height, closeTo(2.39, .01));
    expect(wide.width * wide.height, closeTo(480 * 270, 400));
  });

  test('T moves the video to the small window and back', () {
    expect(
      playerActionFor(LogicalKeyboardKey.keyT, 't'),
      PlayerAction.smallWindow,
    );
  });

  Future<void> pump(
    WidgetTester t, {
    bool shown = true,
    bool ended = false,
    String error = '',
    VoidCallback? onBig,
    VoidCallback? onPlayPause,
    ValueChanged<int>? onSeekBy,
    ({IconData icon, String label, VoidCallback onPressed})? offer,
  }) async {
    t.view
      ..physicalSize = const Size(480, 270)
      ..devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      MaterialApp(
        theme: buildOtakaseTheme(isTV: true),
        home: AppLayout(
          isTV: true,
          child: Scaffold(
            body: SmallPlayer(
              position: ValueNotifier(const Duration(minutes: 6)),
              duration: const Duration(minutes: 24),
              error: error,
              ended: ended,
              controls: SmallControls(
                shown: shown,
                title:
                    'That Time I Got Reincarnated as a Slime Season 4, '
                    'episode 12',
                playing: true,
                onBig: onBig ?? () {},
                onClose: () {},
                onPlayPause: onPlayPause,
                onSeekBy: onSeekBy,
                offer: offer,
              ),
            ),
          ),
        ),
      ),
    );
  }

  testWidgets('its controls fit and answer the mouse', (t) async {
    final seeks = <int>[];
    var big = 0, played = 0, skipped = 0;
    await pump(
      t,
      onBig: () => big++,
      onPlayPause: () => played++,
      onSeekBy: seeks.add,
      offer: (
        icon: LucideIcons.chevronsRight,
        label: 'Skip opening',
        onPressed: () => skipped++,
      ),
    );
    expect(t.takeException(), isNull);
    expect(t.widget<GoldBar>(find.byType(GoldBar)).value, .25);
    await t.tap(find.byTooltip('Back 10 seconds'));
    await t.tap(find.byTooltip('Forward 10 seconds'));
    await t.tap(find.byTooltip('Pause'));
    await t.tap(find.text('Skip opening'));
    await t.tap(find.byTooltip('Big window'));
    await t.pump(const Duration(milliseconds: 400));
    expect(seeks, [-10, 10]);
    expect((played, skipped, big), (1, 1, 1));
    // A double click on the picture does the same as the button.
    await t.tapAt(const Offset(60, 200));
    await t.pump(const Duration(milliseconds: 80));
    await t.tapAt(const Offset(60, 200));
    await t.pump(const Duration(milliseconds: 400));
    expect(big, 2);
  });

  testWidgets('hidden controls leave the picture and its bar', (t) async {
    await pump(t, shown: false, onPlayPause: () {});
    expect(find.byType(IconButton), findsNothing);
    expect(find.byType(GoldBar), findsOneWidget);
  });

  testWidgets('the end and a fault have their own look', (t) async {
    await pump(t, ended: true);
    expect(find.text('完'), findsOneWidget);
    expect(find.byKey(const Key('small-window-play')), findsNothing);
    expect(find.byKey(const Key('small-window-close')), findsOneWidget);
    await pump(t, error: 'No copy of this episode would play.');
    expect(find.text('No copy of this episode would play.'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
