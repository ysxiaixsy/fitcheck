import 'package:fitcheck/outfits/outfit_picker.dart';
import 'package:fitcheck/outfits/outfit_repository.dart';
import 'package:fitcheck/wardrobe/wardrobe_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'today_plan_test.dart'
    show Harness, piece, tee, chinos, sneakers, loafers;

final monday = DateTime(2026, 10, 5, 8);
const record = '2026-10-05';

Finder snackBarAction(String label) => find.descendant(
  of: find.byType(SnackBar),
  matching: find.widgetWithText(TextButton, label),
);

Future<void> tapVisible(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  Future<Harness> wornToday(WidgetTester tester) async {
    final harness = Harness(items: [tee, chinos, sneakers, loafers]);
    await harness.pump(tester, monday);
    expect(find.byKey(const Key('outfit-undo-wear')), findsNothing);
    await tapVisible(tester, find.text('Wear this'));
    expect(harness.outfits.records[record]!.worn, isTrue);
    return harness;
  }

  testWidgets('the wear snackbar offers Undo for 10 seconds', (tester) async {
    final harness = await wornToday(tester);
    expect(find.text('Outfit logged. 3 items marked worn.'), findsOneWidget);
    expect(
      tester.widget<SnackBar>(find.byType(SnackBar)).duration,
      const Duration(seconds: 10),
    );
    await tester.tap(snackBarAction('Undo'));
    await tester.pumpAndSettle();
    expect(harness.outfits.undoCalls, 1);
    expect(harness.outfits.records[record]!.worn, isFalse);
    expect(find.text('Wear undone. Laundry counts restored.'), findsOneWidget);
    expect(find.text('Wear this'), findsOneWidget);
    expect(find.byKey(const Key('outfit-undo-wear')), findsNothing);
  });

  testWidgets('Undo wear sits under Worn today for the rest of the day', (
    tester,
  ) async {
    final harness = await wornToday(tester);
    final undo = find.byKey(const Key('outfit-undo-wear'));
    expect(find.text('Worn today'), findsOneWidget);
    expect(
      tester.getTopLeft(undo).dy,
      greaterThan(tester.getTopLeft(find.text('Worn today')).dy),
    );
    expect(tester.getSize(undo).height, greaterThanOrEqualTo(48));
    await tapVisible(tester, undo);
    expect(harness.outfits.records[record]!.worn, isFalse);
    expect(find.text('Wear this'), findsOneWidget);
    // Wearable again.
    await tapVisible(tester, find.text('Wear this'));
    expect(harness.outfits.records[record]!.worn, isTrue);
    expect(harness.outfits.wearCalls, 2);
  });

  testWidgets('a failed undo explains itself on the card and stays worn', (
    tester,
  ) async {
    final harness = await wornToday(tester);
    harness.outfits.undoFailure = undoChangedMessage;
    await tapVisible(tester, find.byKey(const Key('outfit-undo-wear')));
    expect(find.text(undoChangedMessage), findsOneWidget);
    expect(find.text('Wear undone. Laundry counts restored.'), findsNothing);
    expect(harness.outfits.records[record]!.worn, isTrue);
    expect(find.text('Worn today'), findsOneWidget);
  });

  testWidgets('View outfit undoes a wear and can wear again', (tester) async {
    final harness = Harness(items: [tee, chinos, sneakers, loafers]);
    await harness.pump(tester, monday);
    await tapVisible(tester, find.text('View outfit'));
    await tester.tap(find.text('Wear this'));
    await tester.pumpAndSettle();
    expect(find.text('Worn today'), findsOneWidget);

    // Undo from the snackbar shown over View outfit updates its button.
    await tester.tap(snackBarAction('Undo'));
    await tester.pumpAndSettle();
    expect(harness.outfits.records[record]!.worn, isFalse);
    expect(find.text('Wear this'), findsOneWidget);
    expect(find.byKey(const Key('view-undo-wear')), findsNothing);

    await tester.tap(find.text('Wear this'));
    await tester.pumpAndSettle();
    final undo = find.byKey(const Key('view-undo-wear'));
    expect(tester.getSize(undo).height, greaterThanOrEqualTo(48));
    harness.outfits.undoFailure = undoChangedMessage;
    await tester.tap(undo);
    await tester.pumpAndSettle();
    expect(find.text(undoChangedMessage), findsOneWidget);
    expect(find.text('Worn today'), findsOneWidget);

    await tester.tap(undo);
    await tester.pumpAndSettle();
    expect(harness.outfits.records[record]!.worn, isFalse);
    expect(find.text(undoChangedMessage), findsNothing);
    expect(find.text('Wear this'), findsOneWidget);
  });

  group('swap undo', () {
    final henley = piece('henley', 'Gray henley', ClothingCategory.top);
    final shirt = piece('shirt', 'Blue shirt', ClothingCategory.top);
    final jeans = piece('jeans', 'Dark jeans', ClothingCategory.bottom);

    /// Changes the top; returns the harness and the IDs before the change.
    Future<(Harness, Set<String>)> changeTop(WidgetTester tester) async {
      final harness = Harness(
        items: [tee, henley, shirt, chinos, jeans, sneakers, loafers],
      );
      await harness.pump(tester, monday);
      final shown =
          find.byKey(const ValueKey('outfit-item-henley')).evaluate().isNotEmpty
          ? 'henley'
          : 'tee';
      final other = shown == 'henley' ? 'shirt' : 'henley';
      final before = harness.outfits.records[record]?.itemIds;
      await tester.tap(find.byKey(ValueKey('outfit-item-$shown')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey('swap-option-$other')));
      await tester.pump();
      await tester.tap(find.text('Use this top'));
      await tester.pumpAndSettle();
      expect(harness.outfits.records[record]!.itemIds, contains(other));
      return (harness, before ?? {shown, 'chinos', 'sneakers'}.toSet());
    }

    testWidgets('Undo puts the previous outfit back', (tester) async {
      final (harness, before) = await changeTop(tester);
      expect(
        tester.widget<SnackBar>(find.byType(SnackBar)).duration,
        const Duration(seconds: 10),
      );
      final previousTop = before.firstWhere(
        (id) => id == 'henley' || id == 'tee',
      );
      await tester.tap(snackBarAction('Undo'));
      await tester.pumpAndSettle();
      expect(harness.outfits.records[record]!.itemIds, contains(previousTop));
      expect(find.text('Previous outfit restored.'), findsOneWidget);
    });

    testWidgets('Undo after Swap all restores the outfit before it', (
      tester,
    ) async {
      final harness = Harness(
        items: [tee, henley, shirt, chinos, jeans, sneakers, loafers],
      );
      await harness.pump(tester, monday);
      await tapVisible(tester, find.text('Swap all'));
      expect(find.text('New outfit picked.'), findsOneWidget);
      final swapped = harness.outfits.records[record]!.itemIds;
      await tester.tap(snackBarAction('Undo'));
      await tester.pumpAndSettle();
      final restored = harness.outfits.records[record]!.itemIds;
      expect(restored.intersection(swapped), isEmpty);
    });

    testWidgets('Undo keeps the current outfit if it changed since', (
      tester,
    ) async {
      final (harness, _) = await changeTop(tester);
      // Another device saved a different outfit for today meanwhile.
      final current = harness.outfits.records[record]!;
      final elsewhere = OutfitSuggestion(
        date: monday,
        occasion: Occasion(current.occasionId, 'Work'),
        top: shirt.id == current.topId ? henley : shirt,
        bottom: jeans,
        shoes: loafers,
        reason: 'Picked on another device.',
      );
      await harness.outfits.saveSuggestion(elsewhere);
      await tester.pumpAndSettle();
      await tester.tap(snackBarAction('Undo'));
      await tester.pumpAndSettle();
      expect(harness.outfits.records[record]!.itemIds, elsewhere.itemIds);
      expect(find.text('Previous outfit restored.'), findsNothing);
    });
  });

  testWidgets('Undo wear fits at 200 % text without overflow', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await wornToday(tester);
    expect(tester.takeException(), isNull);
    await tester.ensureVisible(find.byKey(const Key('outfit-undo-wear')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
