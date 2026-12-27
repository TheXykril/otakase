import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:otakase/ui/slow_ticker.dart';

/// Whether another picture is asked for within a moment.
Future<bool> asksForPicture(WidgetTester tester) async {
  await tester.binding.delayed(const Duration(milliseconds: 40));
  return tester.binding.hasScheduledFrame;
}

/// The pictures a screen that refreshes 60 times a second makes in [seconds].
Future<int> pictures(WidgetTester tester, {int seconds = 1}) async {
  var made = 0;
  for (var i = 0; i < 60 * seconds; i++) {
    await tester.binding.delayed(const Duration(microseconds: 16667));
    if (!tester.binding.hasScheduledFrame) continue;
    await tester.pump();
    made++;
  }
  return made;
}

class Moving extends StatefulWidget {
  const Moving({super.key, required this.onTick, this.rate = SlowTicker.calm});
  final TickerCallback onTick;
  final int rate;

  @override
  State<Moving> createState() => _MovingState();
}

class _MovingState extends State<Moving> with SingleTickerProviderStateMixin {
  late final ticker = SlowTicker(this, widget.onTick, rate: widget.rate);

  @override
  void initState() {
    super.initState();
    ticker.start();
  }

  @override
  void dispose() {
    ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const SizedBox();
}

void main() {
  testWidgets('asks for half the pictures, all things at the same moments', (
    tester,
  ) async {
    final ticks = [0, 0, 0];
    var last = Duration.zero;
    await tester.pumpWidget(
      Column(
        children: [
          for (var i = 0; i < 3; i++)
            Moving(
              onTick: (elapsed) {
                ticks[i]++;
                last = elapsed;
              },
            ),
        ],
      ),
    );
    final made = await pictures(tester);
    expect(made, inInclusiveRange(28, 32));
    expect(ticks, everyElement(inInclusiveRange(28, 32)));
    // It is late by no more than one picture.
    expect(last.inMilliseconds, inInclusiveRange(950, 1000));
    await tester.pumpWidget(const SizedBox());
    expect(await asksForPicture(tester), isFalse);
  });

  testWidgets('can still go with every refresh', (tester) async {
    await tester.pumpWidget(Moving(rate: 60, onTick: (_) {}));
    expect(await pictures(tester), inInclusiveRange(57, 60));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('asks for none where it cannot be seen', (tester) async {
    Widget page(bool shown) => TickerMode(
      enabled: shown,
      child: Moving(onTick: (_) {}),
    );
    await tester.pumpWidget(page(true));
    expect(await asksForPicture(tester), isTrue);
    await tester.pumpWidget(page(false));
    expect(await pictures(tester), lessThan(2));
    expect(await asksForPicture(tester), isFalse);
    await tester.pumpWidget(page(true));
    expect(await pictures(tester), inInclusiveRange(28, 32));
    await tester.pumpWidget(const SizedBox());
  });
}
