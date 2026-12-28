// What an Android TV tells the phones around it of its own player.
// PlayingHere.kt hands it to Android.
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:otakase/data/models.dart';
import 'package:otakase/player/shown_to_phones.dart';

const _channel = MethodChannel('otakase/playing_here');

/// What Android was told, null when it should show nothing.
final told = <Json?>[];
final done = <String>[];

Json playing({Json more = const {}}) => {
  'title': 'Frieren',
  'episode': 7,
  'episodes': 28,
  'episode_name': 'Like a Fairy Tale',
  'loaded': true,
  'playing': true,
  'position': 797,
  'duration': 1440,
  'still': 'https://pictures.test/7.jpg',
  'can_next': true,
  'can_previous': true,
  ...more,
};

ShownToPhones player(Json? Function() status) => ShownToPhones(
  status: status,
  command: (action, args) async => done.add('$action $args'),
);

Future<void> press(WidgetTester tester, String action, [int? value]) =>
    tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      _channel.name,
      _channel.codec.encodeMethodCall(
        MethodCall('pressed', {'action': action, 'value': value}),
      ),
      (_) {},
    );

void main() {
  setUp(() {
    told.clear();
    done.clear();
    ShownToPhones.debugTV = true;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, (call) async {
          told.add((call.arguments as Map?)?.cast<String, dynamic>());
          return null;
        });
  });
  tearDown(() => ShownToPhones.debugTV = null);

  testWidgets('tells what plays once, and again when it changes', (
    tester,
  ) async {
    Json? status = playing();
    final shown = player(() => status);
    await tester.pump(ShownToPhones.every);
    expect(told.single, {
      'title': '7. Like a Fairy Tale',
      'text': 'Frieren',
      'picture': 'https://pictures.test/7.jpg',
      'playing': true,
      'loading': false,
      'position': 797000,
      'duration': 1440000,
      'previous': true,
      'next': true,
    });
    await tester.pump(ShownToPhones.every);
    expect(told, hasLength(1));
    status = playing(more: {'playing': false});
    await tester.pump(ShownToPhones.every);
    expect(told.last!['playing'], isFalse);
    // Out of sight, or behind an error.
    status = null;
    await tester.pump(ShownToPhones.every);
    expect(told.last, isNull);
    shown.close();
  });

  testWidgets('a title for adults has no name on phones', (tester) async {
    final shown = player(() => playing(more: {'adult': true}));
    await tester.pump(ShownToPhones.every);
    final now = told.last!;
    expect((now['title'], now['text'], now['picture']), ('Playing', '', ''));
    shown.close();
  });

  testWidgets('buttons on a phone steer the player', (tester) async {
    final shown = player(playing);
    await press(tester, 'pause');
    await press(tester, 'back');
    await press(tester, 'seek_to', 61000);
    await press(tester, 'close');
    expect(done, [
      'pause {}',
      'seek {seconds: -10}',
      'seek_to {position: 61.0}',
      'stop {}',
    ]);
    shown.close();
  });

  testWidgets('a player that closes late leaves the next one shown', (
    tester,
  ) async {
    final old = player(playing);
    final next = player(() => playing(more: {'episode': 8}));
    old.close();
    await tester.pump(ShownToPhones.every);
    expect(told.single!['title'], startsWith('8. '));
    await press(tester, 'pause');
    expect(done, ['pause {}']);
    next.close();
    expect(told.last, isNull);
  });

  testWidgets('phones and computers tell nothing', (tester) async {
    ShownToPhones.debugTV = false;
    final shown = player(playing);
    await tester.pump(ShownToPhones.every);
    shown.close();
    expect(told, isEmpty);
  });
}
