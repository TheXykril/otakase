// The scrolling that follows a remote.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:otakase/ui/glide.dart';

void main() {
  testWidgets('a move under way survives a new scroll position', (t) async {
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    Widget list(ScrollPhysics physics) => MaterialApp(
      home: ListView(
        controller: scroll,
        physics: physics,
        children: [for (var i = 0; i < 40; i++) SizedBox(height: 100)],
      ),
    );
    await t.pumpWidget(list(const ClampingScrollPhysics()));
    final first = scroll.position;
    Glide.to(first, 2000);
    await t.pump();
    await t.pump(const Duration(milliseconds: 50));
    // Other physics, as after a change of the window or its input.
    await t.pumpWidget(list(const BouncingScrollPhysics()));
    expect(scroll.position, isNot(first));
    expect(Glide.moves(first), isFalse);
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    expect(scroll.offset, moreOrLessEquals(2000, epsilon: 1));
    expect(Glide.any, isFalse);
  });
}
