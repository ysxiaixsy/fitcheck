import 'package:fitcheck/app.dart';
import 'package:fitcheck/fragrance/fragrance.dart';
import 'package:fitcheck/outfits/outfit_picker.dart';
import 'package:fitcheck/settings/app_preferences.dart';
import 'package:fitcheck/theme/fitcheck_theme.dart';
import 'package:fitcheck/today/outfit_card.dart';
import 'package:fitcheck/wardrobe/wardrobe_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_auth_gateway.dart';
import 'support/memory_fragrance_repository.dart';
import 'support/memory_outfit_repository.dart';
import 'support/memory_plan_repository.dart';
import 'support/memory_wardrobe_repository.dart';

const _everyOccasion = ['school', 'work', 'church', 'date'];

ClothingItem _piece(String id, String name, ClothingCategory category) =>
    ClothingItem(
      id: id,
      name: name,
      colorName: 'Navy blue',
      category: category,
      formality: Formality.casual,
      occasionIds: _everyOccasion,
    );

final _top = _piece(
  'top',
  'Navy cotton polo with a long embroidered school crest',
  ClothingCategory.top,
);
final _bottom = _piece('bottom', 'Beige chinos', ClothingCategory.bottom);
final _shoes = _piece('shoes', 'White sneakers', ClothingCategory.shoes);

void main() {
  setUpAll(() async {
    final loader = FontLoader('Plus Jakarta Sans')
      ..addFont(rootBundle.load('assets/fonts/PlusJakartaSans.ttf'));
    await loader.load();
  });

  void viewport(WidgetTester tester, {double textScale = 1}) {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  }

  Future<void> pumpCard(
    WidgetTester tester, {
    String? planLine,
    bool worn = false,
  }) async {
    viewport(tester);
    await tester.pumpWidget(
      MaterialApp(
        theme: FitCheckTheme.light,
        home: Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(AppSpace.lg),
            child: OutfitCard(
              outfit: OutfitSuggestion(
                date: DateTime(2026, 11, 30),
                occasion: const Occasion('church', 'Church'),
                top: _top,
                bottom: _bottom,
                shoes: _shoes,
                reason: 'For Church with matching casual pieces.',
              ),
              planLine: planLine,
              worn: worn,
              onSwapAll: () {},
              onSwapItem: (_) {},
              onViewOutfit: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  double top(WidgetTester tester, Finder finder) =>
      tester.getTopLeft(finder).dy;

  testWidgets('title, plan line, items, reason, then actions', (tester) async {
    await pumpCard(tester, planLine: 'Church · Morning');
    final order = [
      find.text('Outfit of the day'),
      find.byKey(const Key('outfit-plan-line')),
      find.byKey(const ValueKey('outfit-item-top')),
      find.text('For Church with matching casual pieces.'),
      find.text('Swap all'),
    ];
    for (var i = 1; i < order.length; i++) {
      expect(top(tester, order[i]), greaterThan(top(tester, order[i - 1])));
    }
    expect(
      top(tester, find.text('Swap all')),
      top(tester, find.text('View outfit')),
    );
    final planLine = tester.widget<Text>(
      find.byKey(const Key('outfit-plan-line')),
    );
    expect(planLine.data, 'Church · Morning');
    expect(planLine.style?.fontSize, 12);
  });

  testWidgets('Wear this is not on the card; Today pins it at the bottom', (
    tester,
  ) async {
    for (final worn in [false, true]) {
      await pumpCard(tester, worn: worn);
      expect(find.text('Wear this'), findsNothing);
      expect(find.text('Worn today'), findsNothing);
      expect(find.byKey(const Key('outfit-undo-wear')), findsNothing);
    }
  });

  testWidgets('no plan line without a plan', (tester) async {
    await pumpCard(tester);
    expect(find.byKey(const Key('outfit-plan-line')), findsNothing);
  });

  testWidgets('tiles show a 96 px image, name, then color and category', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await pumpCard(tester);
    expect(OutfitMetrics.tileImageHeight, 96);
    final image = find.descendant(
      of: find.byKey(const ValueKey('outfit-item-top')),
      matching: find.byType(OutfitPieceImage),
    );
    expect(tester.getSize(image).height, 96);
    final name = tester.widget<Text>(find.text(_top.name));
    expect(name.maxLines, 2);
    expect(name.overflow, TextOverflow.ellipsis);
    expect(name.style?.fontSize, 14);
    expect(name.style?.fontWeight, FontWeight.w600);
    final caption = tester.widget<Text>(find.text('Navy blue · Top'));
    expect(caption.style?.fontSize, 12);
    expect(
      caption.style?.color,
      FitCheckColors.of(tester.element(image)).secondary,
    );
    expect(
      top(tester, find.text('Navy blue · Top')),
      greaterThan(top(tester, find.text(_top.name))),
    );
    expect(
      find.bySemanticsLabel(
        'Change top: ${_top.name}, Navy blue, ${LaundryStatus.clean.label}',
      ),
      findsOneWidget,
    );
    semantics.dispose();
  });

  // The browser test finds the card by this name, worn or not.
  for (final worn in [false, true]) {
    testWidgets('card name is the title, then the reason (worn: $worn)', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await pumpCard(tester, worn: worn);
      expect(
        find.bySemanticsLabel(
          RegExp(r'^Outfit of the day\nFor Church with matching casual'),
        ),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel(RegExp('^(Change top: )?${_top.name}, ')),
        findsOneWidget,
      );
      semantics.dispose();
    });
  }

  for (final scale in [1.0, 2.0]) {
    testWidgets('Today fits 360 × 800 at ${(scale * 100).round()} % text', (
      tester,
    ) async {
      viewport(tester, textScale: scale);
      SharedPreferences.setMockInitialValues({});
      final preferences = AppPreferences(await SharedPreferences.getInstance());
      final auth = FakeAuthGateway();
      addTearDown(() async {
        preferences.dispose();
        await auth.dispose();
      });
      await auth.signIn('test@example.com', 'password1');
      await tester.pumpWidget(
        FitCheckApp(
          auth: auth,
          preferences: preferences,
          repositoryFactory: (_) =>
              MemoryWardrobeRepository()..items.addAll([_top, _bottom, _shoes]),
          outfitRepositoryFactory: (_) => MemoryOutfitRepository(),
          planRepositoryFactory: (_) => MemoryPlanRepository(),
          fragranceRepositoryFactory: (_) {
            final repository = MemoryFragranceRepository(
              seed: [
                Fragrance(
                  id: 'citrus',
                  name: 'Citrus Eau de Toilette',
                  temperatureBand: TemperatureBand.warm,
                  humidityBand: HumidityBand.humid,
                ),
              ],
            );
            addTearDown(repository.dispose);
            return repository;
          },
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Outfit of the day'), findsOneWidget);
      if (scale == 1) {
        // The Fragrance card starts above the navigation bar.
        expect(
          top(tester, find.text('Fragrance of the day')),
          lessThan(top(tester, find.byKey(const Key('nav-today')))),
        );
      } else {
        await tester.ensureVisible(find.text('Fragrance of the day'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }
    });
  }
}
