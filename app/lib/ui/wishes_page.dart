// What people wrote themselves, on strips that hang from bamboo as at
// Tanabata.
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core.dart' show errorMessage;
import 'components.dart';
import 'gate.dart';
import 'profile_books.dart' show BooksHeader;
import 'vote_page.dart' show WishStrip;
import '../words/words.dart';

class WishesPage extends StatefulWidget {
  const WishesPage(this.load, {super.key});
  final Future<List<String>> Function() load;
  @override
  State<WishesPage> createState() => _WishesPageState();
}

class _WishesPageState extends State<WishesPage> {
  late Future<List<String>> wishes = widget.load();

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 900;
    return Scaffold(
      backgroundColor: bgDeep,
      body: GateHall(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (wide)
              const BooksHeader(isTV: true, back: true)
            else
              const SafeArea(
                bottom: false,
                minimum: EdgeInsets.fromLTRB(8, 25, 8, 0),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: AppBackButton(),
                ),
              ),
            Expanded(
              child: FutureBuilder(
                future: wishes,
                builder: (context, answer) => switch (answer) {
                  AsyncSnapshot(:final error?) => FailureView(
                    message: errorMessage(error),
                    onRetry: () => setState(() {
                      wishes = widget.load();
                    }),
                    isTV: AppLayout.tvOf(context),
                  ),
                  AsyncSnapshot(:final data?) => hung(context, data),
                  _ => const Center(child: CircularProgressIndicator()),
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget hung(BuildContext context, List<String> wishes) {
    final page = MediaQuery.sizeOf(context).width, wide = page >= 900;
    final across = wide ? (page / 260).floor() : 2;
    final width = math.min(230.0, page / across - (wide ? 36 : 24));
    return ListView.builder(
      padding: EdgeInsets.only(bottom: contentBottom(context)),
      itemCount: (wishes.length / across).ceil() + 1,
      itemBuilder: (context, row) {
        if (row == 0) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, KageSpace.s5),
            child: Column(
              children: [
                Heading(
                  child: Text(
                    switch (wishes.length) {
                      0 => tr('No wishes yet'),
                      1 => tr('1 wish'),
                      final count => tr('{count} wishes', {'count': count}),
                    },
                    textAlign: TextAlign.center,
                    style: roleStyle(context, TextRole.title, color: sealGold),
                  ),
                ),
                const SizedBox(height: KageSpace.s1),
                Text(
                  tr('Nobody can see whose they are, not even you.'),
                  textAlign: TextAlign.center,
                  style: uiStyle(context, color: muted),
                ),
              ],
            ),
          );
        }
        final first = (row - 1) * across;
        return Padding(
          padding: const EdgeInsets.only(bottom: KageSpace.s6),
          child: CustomPaint(
            painter: _Bamboo(row),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                for (var i = first; i < first + across; i++)
                  i < wishes.length
                      ? _Hung(wishes[i], place: i, width: width)
                      : SizedBox(width: width),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _Hung extends StatelessWidget {
  const _Hung(this.wish, {required this.place, required this.width});
  final String wish;
  final int place;
  final double width;

  @override
  Widget build(BuildContext context) => Transform.rotate(
    alignment: Alignment.topCenter,
    angle: (place * 37 % 5 - 2) * .008,
    child: Column(
      children: [
        ColoredBox(
          color: sealGold,
          child: SizedBox(width: 1.5, height: 44 + place * 29 % 3 * 14),
        ),
        WishStrip(
          width: width,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 96),
            child: Text(
              wish,
              textAlign: TextAlign.center,
              style: uiStyle(context, weight: FontWeight.w600, color: fgBright),
            ),
          ),
        ),
      ],
    ),
  );
}

/// The branch a row of wishes hangs from.
class _Bamboo extends CustomPainter {
  const _Bamboo(this.seed);
  final int seed;

  @override
  void paint(Canvas canvas, Size size) {
    double high(double x) => 14 - math.sin(x / size.width * math.pi) * 8;
    final branch = Path()..moveTo(0, high(0));
    for (var x = 0.0; x <= size.width; x += 12) {
      branch.lineTo(x, high(x));
    }
    final chance = math.Random(seed);
    final leaf = Paint()..color = bambooLeaf;
    for (var x = 8.0; x < size.width; x += 26 + chance.nextDouble() * 22) {
      final long = 26 + chance.nextDouble() * 22;
      canvas
        ..save()
        ..translate(x, high(x))
        ..rotate((chance.nextBool() ? .5 : 2.6) + chance.nextDouble() * .3)
        ..drawPath(
          Path()
            ..quadraticBezierTo(long * .4, -6, long, 0)
            ..quadraticBezierTo(long * .4, 5, 0, 0),
          leaf,
        )
        ..restore();
    }
    canvas.drawPath(
      branch,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 5
        ..color = bamboo,
    );
  }

  @override
  bool shouldRepaint(_Bamboo old) => old.seed != seed;
}
