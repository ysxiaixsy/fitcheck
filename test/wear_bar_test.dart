import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'today_plan_test.dart' show Harness, tee, chinos, sneakers;

final monday = DateTime(2026, 10, 5, 8);

void main() {
  final bar = find.byKey(const Key('wear-bar'));

  testWidgets('Wear this is pinned at the bottom, below the outfit card', (
    tester,
  ) async {
    final harness = Harness(items: [tee, chinos, sneakers]);
    await harness.pump(tester, monday);

    expect(find.text('Wear this'), findsOneWidget);
    expect(
      find.descendant(of: bar, matching: find.text('Wear this')),
      findsOneWidget,
    );
    final screen = tester.view.physicalSize.height;
    expect(tester.getBottomLeft(bar).dy, screen);
    expect(
      tester.getTopLeft(bar).dy,
      greaterThanOrEqualTo(tester.getBottomLeft(find.text('Swap all')).dy),
    );
    // Full width, with a 48 px button.
    expect(tester.getSize(bar).width, tester.view.physicalSize.width);
    expect(
      tester.getSize(find.widgetWithText(FilledButton, 'Wear this')).height,
      greaterThanOrEqualTo(48),
    );

    // It stays put while Today scrolls.
    final before = tester.getTopLeft(bar);
    await tester.drag(find.text('Swap all'), const Offset(0, -300));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(bar), before);
  });

  testWidgets('the Outfit logged snackbar floats above the bar', (
    tester,
  ) async {
    final harness = Harness(items: [tee, chinos, sneakers]);
    await harness.pump(tester, monday);
    await tester.tap(find.text('Wear this'));
    await tester.pumpAndSettle();

    expect(find.text('Worn today'), findsOneWidget);
    final snackBar = find.byType(SnackBar);
    expect(snackBar, findsOneWidget);
    expect(
      tester.getBottomLeft(snackBar).dy,
      lessThanOrEqualTo(tester.getTopLeft(bar).dy),
    );
    // Undo wear in the bar is not covered.
    await tester.tap(find.byKey(const Key('outfit-undo-wear')));
    await tester.pumpAndSettle();
    expect(find.text('Wear this'), findsOneWidget);
  });

  testWidgets('no bar without an outfit', (tester) async {
    final harness = Harness(items: [tee, chinos]);
    await harness.pump(tester, monday);
    expect(find.text('Let’s add your clothes'), findsOneWidget);
    expect(bar, findsNothing);
  });
}
