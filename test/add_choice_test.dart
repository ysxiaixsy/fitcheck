import 'package:fitcheck/app.dart';
import 'package:fitcheck/settings/app_preferences.dart';
import 'package:fitcheck/theme/fitcheck_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_auth_gateway.dart';
import 'support/memory_fragrance_repository.dart';
import 'support/memory_outfit_repository.dart';
import 'support/memory_plan_repository.dart';
import 'support/memory_wardrobe_repository.dart';

void main() {
  late FakeAuthGateway auth;
  late AppPreferences preferences;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    preferences = AppPreferences(await SharedPreferences.getInstance());
    auth = FakeAuthGateway();
  });
  tearDown(() async {
    preferences.dispose();
    await auth.dispose();
  });

  final addButton = find.byKey(const Key('wardrobe-add'));
  final clothingRow = find.byKey(const Key('add-choice-clothing'));
  final fragranceRow = find.byKey(const Key('add-choice-fragrance'));

  /// Signs in and opens the Wardrobe tab.
  Future<void> openWardrobe(WidgetTester tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await auth.signIn('test@example.com', 'password1');
    await tester.pumpWidget(
      FitCheckApp(
        auth: auth,
        preferences: preferences,
        repositoryFactory: (_) => MemoryWardrobeRepository(),
        outfitRepositoryFactory: (_) => MemoryOutfitRepository(),
        planRepositoryFactory: (_) => MemoryPlanRepository(),
        fragranceRepositoryFactory: (_) {
          final repository = MemoryFragranceRepository();
          addTearDown(repository.dispose);
          return repository;
        },
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('nav-wardrobe')));
    await tester.pumpAndSettle();
  }

  Future<void> openChoices(WidgetTester tester) async {
    await tester.tap(addButton);
    await tester.pumpAndSettle();
  }

  testWidgets('the Wardrobe button reads Add', (tester) async {
    await openWardrobe(tester);
    expect(
      find.descendant(of: addButton, matching: find.text('Add')),
      findsOneWidget,
    );
    expect(find.text('Add item'), findsNothing);
  });

  testWidgets('Add offers a clothing item or a fragrance in 48 px rows', (
    tester,
  ) async {
    await openWardrobe(tester);
    await openChoices(tester);
    expect(find.byType(BottomSheet), findsOneWidget);
    expect(find.text('Clothing item'), findsOneWidget);
    expect(find.text('Fragrance'), findsOneWidget);
    for (final row in [clothingRow, fragranceRow]) {
      expect(tester.getSize(row).height, greaterThanOrEqualTo(AppSize.touch));
    }
    expect(find.bySemanticsLabel('Clothing item'), findsOneWidget);
    expect(find.bySemanticsLabel('Fragrance'), findsOneWidget);
  });

  testWidgets('Clothing item closes the sheet and opens the clothing form', (
    tester,
  ) async {
    await openWardrobe(tester);
    await openChoices(tester);
    await tester.tap(clothingRow);
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsNothing);
    expect(find.byKey(const Key('save-item')), findsOneWidget);
    expect(find.byKey(const Key('save-fragrance')), findsNothing);
  });

  testWidgets('Fragrance closes the sheet and opens the fragrance form', (
    tester,
  ) async {
    await openWardrobe(tester);
    await openChoices(tester);
    await tester.tap(fragranceRow);
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsNothing);
    expect(find.byKey(const Key('save-fragrance')), findsOneWidget);
    expect(find.byKey(const Key('save-item')), findsNothing);
  });

  testWidgets('closing the sheet opens no form', (tester) async {
    await openWardrobe(tester);
    await openChoices(tester);
    await tester.tap(find.byTooltip('Close add options'));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsNothing);
    expect(find.byKey(const Key('save-item')), findsNothing);
    expect(find.byKey(const Key('save-fragrance')), findsNothing);
  });

  testWidgets('Add shows on every filter, Scents included', (tester) async {
    await openWardrobe(tester);
    expect(addButton.hitTestable(), findsOneWidget, reason: 'All');
    for (final filter in ['Tops', 'Bottoms', 'Shoes', 'Scents']) {
      final chip = find.text(filter);
      await tester.ensureVisible(chip);
      await tester.pumpAndSettle();
      await tester.tap(chip);
      await tester.pumpAndSettle();
      expect(find.text('✓ $filter'), findsOneWidget);
      expect(addButton.hitTestable(), findsOneWidget, reason: filter);
    }
    // Scents shows only the Wardrobe's Add button, not a second Add fragrance.
    expect(find.text('Add fragrance'), findsNothing);
    await openChoices(tester);
    expect(clothingRow, findsOneWidget);
    expect(fragranceRow, findsOneWidget);
  });
}
