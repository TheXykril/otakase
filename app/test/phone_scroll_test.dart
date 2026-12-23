// A phone page stays where the finger left it: the Resume button that takes
// focus when Home opens must not pull the page back when Home redraws.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:otakase/main.dart';
import 'package:otakase/ui/home_page.dart';

import 'site_fixture.dart';

void main() {
  readShows();
  final main = shows.first;
  setUpAll(loadArt);

  ScrollPosition home(WidgetTester tester) => tester
      .stateList<ScrollableState>(
        find.descendant(
          of: find.byType(HomePage),
          matching: find.byType(Scrollable),
        ),
      )
      .firstWhere((s) => s.axisDirection == AxisDirection.down)
      .position;

  testWidgets('phone Home keeps its place when it redraws', (tester) async {
    setUpView(tester, const Size(412, 915));
    final app = await services(main);
    await tester.pumpWidget(art(OtakaseApp(services: app, isTV: false)));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(HomePage), const Offset(0, -900));
    await tester.pumpAndSettle();
    final at = home(tester).pixels;
    expect(at, greaterThan(600));

    // A new episode position redraws Home.
    await app.store.progress(main, resumeAt, 600, 1440);
    await tester.pumpAndSettle();

    expect(home(tester).pixels, at);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('phone Home opens at its top on a short screen', (tester) async {
    setUpView(tester, const Size(740, 360));
    final app = await services(main);
    await tester.pumpWidget(art(OtakaseApp(services: app, isTV: false)));
    await tester.pumpAndSettle();

    expect(home(tester).pixels, 0);
    await tester.pumpWidget(const SizedBox());
  });
}
