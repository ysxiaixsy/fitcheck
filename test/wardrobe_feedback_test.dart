import 'package:fitcheck/settings/app_preferences.dart';
import 'package:fitcheck/theme/fitcheck_theme.dart';
import 'package:fitcheck/wardrobe/wardrobe_models.dart';
import 'package:fitcheck/wardrobe/wardrobe_screen.dart';
import 'package:fitcheck/wardrobe/wardrobe_store.dart';
import 'package:fitcheck/wardrobe/wardrobe_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/memory_wardrobe_repository.dart';

const sneakers = ClothingItem(
  id: 'sneakers',
  name: 'White sneakers',
  colorName: 'White',
  category: ClothingCategory.shoes,
  formality: Formality.casual,
  occasionIds: ['church'],
  wearsSinceWash: 2,
);

void main() {
  testWidgets('held items show "Saved for" and washing is confirmed', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final preferences = AppPreferences(await SharedPreferences.getInstance());
    final view = WardrobeView();
    final repository = MemoryWardrobeRepository()..items.add(sneakers);
    final store = WardrobeStore(repository);
    addTearDown(() async {
      store.dispose();
      view.dispose();
      preferences.dispose();
      await repository.dispose();
    });
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        theme: FitCheckTheme.light,
        home: Scaffold(
          body: ListenableBuilder(
            listenable: store,
            builder: (_, _) => WardrobeScreen(
              view: view,
              preferences: preferences,
              store: store,
              onAdd: () {},
              savedFor: {'sneakers': DateTime(2026, 10, 11)},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Saved for Sun, Oct 11'), findsOneWidget);
    expect(
      find.bySemanticsLabel(
        'White sneakers, White, To wash, Saved for Sun, Oct 11',
      ),
      findsOneWidget,
    );

    await tester.tap(find.text('White sneakers'));
    await tester.pumpAndSettle();
    expect(find.text('Saved for Sun, Oct 11'), findsNWidgets(2));
    await tester.tap(find.text('Mark washed'));
    await tester.pumpAndSettle();
    expect(find.text('White sneakers marked clean.'), findsOneWidget);
  });
}
