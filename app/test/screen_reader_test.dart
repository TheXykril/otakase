import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:otakase/ui/screen_reader.dart';

void main() {
  testWidgets('the answer reaches the page tree a profile opens', (
    tester,
  ) async {
    // Android sends its answer to a listener right away, and only once.
    MockStreamHandlerEventSink? android;
    tester.binding.defaultBinaryMessenger.setMockStreamHandler(
      const EventChannel('otakase/screen_reader'),
      MockStreamHandler.inline(
        onListen: (_, sink) => (android = sink).success(false),
        onCancel: (_) => android = null,
      ),
    );
    ReadersOnly.debugAndroid = true;
    addTearDown(() => ReadersOnly.debugAndroid = false);
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(accessibleNavigation: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);

    late bool assisted;
    Future<void> tree(String profile) async {
      await tester.pumpWidget(
        ReadersOnly(
          key: ValueKey(profile),
          child: Builder(
            builder: (context) {
              assisted = MediaQuery.accessibleNavigationOf(context);
              return const SizedBox();
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    await tree('who is watching');
    expect(assisted, isFalse);
    await tree('Mika');
    expect(assisted, isFalse);

    android!.success(true);
    await tester.pumpAndSettle();
    expect(assisted, isTrue);
    await tree('Ana');
    expect(assisted, isTrue);
    android!.success(false);
    await tester.pumpAndSettle();
    expect(assisted, isFalse);
    await tester.pumpWidget(const SizedBox());
  });
}
