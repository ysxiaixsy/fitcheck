import 'package:fitcheck/fragrance/fragrance_store.dart';
import 'package:fitcheck/settings/app_preferences.dart';
import 'package:fitcheck/theme/fitcheck_theme.dart';
import 'package:fitcheck/wardrobe/wardrobe_models.dart';
import 'package:fitcheck/wardrobe/wardrobe_screen.dart';
import 'package:fitcheck/wardrobe/wardrobe_store.dart';
import 'package:fitcheck/wardrobe/wardrobe_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/memory_fragrance_repository.dart';
import 'support/memory_wardrobe_repository.dart';
import 'wardrobe_view_test.dart' show clothing;

void main() {
  late AppPreferences preferences;
  late WardrobeView view;
  late MemoryWardrobeRepository repository;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    preferences = AppPreferences(await SharedPreferences.getInstance());
    view = WardrobeView();
    repository = MemoryWardrobeRepository()
      ..items.addAll([
        clothing(
          'polo',
          name: 'Alpha polo',
          createdAt: DateTime(2026, 11, 1),
          lastWorn: DateTime(2026, 11, 20),
        ),
        clothing(
          'sneakers',
          name: 'White sneakers',
          color: 'White',
          category: ClothingCategory.shoes,
          wears: 2,
          createdAt: DateTime(2026, 11, 3),
        ),
        clothing(
          'chinos',
          name: 'Beige chinos',
          color: 'Beige',
          category: ClothingCategory.bottom,
          formality: Formality.smartCasual,
          occasions: ['work'],
          createdAt: DateTime(2026, 11, 2),
        ),
      ]);
  });

  tearDown(() async {
    view.dispose();
    preferences.dispose();
    await repository.dispose();
  });

  Future<void> pumpWardrobe(
    WidgetTester tester, {
    Size size = const Size(360, 800),
    double textScale = 1,
    FragranceStore? fragrances,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = WardrobeStore(repository);
    addTearDown(store.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: FitCheckTheme.light,
        home: MediaQuery.withClampedTextScaling(
          minScaleFactor: textScale,
          maxScaleFactor: textScale,
          child: Scaffold(
            body: ListenableBuilder(
              listenable: store,
              builder: (_, _) => WardrobeScreen(
                view: view,
                preferences: preferences,
                store: store,
                onAdd: () {},
                fragrances: fragrances,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// Item names in reading order (row by row, left to right).
  List<String> shownOrder(WidgetTester tester) {
    final names = [
      'Alpha polo',
      'White sneakers',
      'Beige chinos',
    ].where((name) => find.text(name).evaluate().isNotEmpty).toList();
    Offset at(String name) => tester.getTopLeft(find.text(name));
    return names..sort((a, b) {
      final row = at(a).dy.compareTo(at(b).dy);
      return row != 0 ? row : at(a).dx.compareTo(at(b).dx);
    });
  }

  Future<void> openSheet(WidgetTester tester) async {
    await tester.tap(find.byKey(const Key('wardrobe-sort-filter')));
    await tester.pumpAndSettle();
  }

  Finder inSheet(Finder finder) =>
      find.descendant(of: find.byType(BottomSheet), matching: finder);

  /// Taps a chip in the horizontally scrolling category row.
  Future<void> tapChip(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> tapInSheet(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  testWidgets('opens sorted by Recently added', (tester) async {
    await pumpWardrobe(tester);
    expect(shownOrder(tester), [
      'White sneakers',
      'Beige chinos',
      'Alpha polo',
    ]);
    expect(find.text('Sort & filter'), findsOneWidget);
  });

  testWidgets('the sheet sorts and filters and saves the sort', (tester) async {
    await pumpWardrobe(tester);
    await openSheet(tester);
    expect(find.text('Show 3 items'), findsOneWidget);
    await tapInSheet(tester, find.byKey(const ValueKey('wardrobe-sort-name')));
    await tapInSheet(tester, inSheet(find.text('Worn')));
    expect(find.text('Show 0 items'), findsOneWidget);
    await tapInSheet(tester, inSheet(find.text('Clean')));
    expect(find.text('Show 2 items'), findsOneWidget);
    await tapInSheet(tester, find.text('Show 2 items'));

    expect(shownOrder(tester), ['Alpha polo', 'Beige chinos']);
    expect(find.text('Sort & filter · 2'), findsOneWidget);
    expect(preferences.wardrobeSort, WardrobeSort.name);
    expect(view.filter.laundry, {LaundryStatus.clean, LaundryStatus.worn});
  });

  testWidgets('dismissing the sheet changes nothing; Clear all resets', (
    tester,
  ) async {
    await pumpWardrobe(tester);
    await openSheet(tester);
    await tapInSheet(tester, inSheet(find.text('Formal')));
    await tester.tap(find.byTooltip('Close sort and filter'));
    await tester.pumpAndSettle();
    expect(view.filter.isEmpty, isTrue);
    expect(find.text('Sort & filter'), findsOneWidget);

    view.setFilter(const WardrobeFilter(occasionIds: {'work'}));
    await tester.pumpAndSettle();
    await openSheet(tester);
    await tapInSheet(tester, find.text('Clear all'));
    expect(find.text('Show 3 items'), findsOneWidget);
    await tapInSheet(tester, find.text('Show 3 items'));
    expect(view.filter.isEmpty, isTrue);
  });

  testWidgets('the To wash chip and showToWash list only items to wash', (
    tester,
  ) async {
    await pumpWardrobe(tester);
    await tapChip(tester, find.byKey(const Key('wardrobe-to-wash')));
    expect(shownOrder(tester), ['White sneakers']);
    expect(find.text('Sort & filter · 1'), findsOneWidget);

    await tapChip(tester, find.byKey(const Key('wardrobe-to-wash')));
    expect(shownOrder(tester), hasLength(3));

    view
      ..setCategory('Bottoms')
      ..setQuery('beige')
      ..showToWash();
    await tester.pumpAndSettle();
    expect(shownOrder(tester), ['White sneakers']);
    expect(find.text('✓ All'), findsOneWidget);
    expect(find.text('✓ To wash'), findsOneWidget);
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      isEmpty,
    );
  });

  testWidgets('an empty result offers Clear all', (tester) async {
    await pumpWardrobe(tester);
    view.setFilter(
      const WardrobeFilter(
        laundry: {LaundryStatus.toWash},
        formality: {Formality.formal},
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('No items match these filters.'), findsOneWidget);
    await tester.tap(find.text('Clear all'));
    await tester.pumpAndSettle();
    expect(shownOrder(tester), hasLength(3));
  });

  testWidgets('Scents show only their two sorts and no clothing filters', (
    tester,
  ) async {
    final fragranceRepository = MemoryFragranceRepository();
    addTearDown(fragranceRepository.dispose);
    final fragrances = FragranceStore(fragranceRepository);
    addTearDown(fragrances.dispose);
    await preferences.setWardrobeSort(WardrobeSort.color);
    view.setFilter(WardrobeFilter.toWash);
    await pumpWardrobe(tester, fragrances: fragrances);
    await tapChip(tester, find.text('Scents'));
    expect(find.text('Sort & filter'), findsOneWidget);
    await openSheet(tester);
    expect(find.text('Recently added'), findsOneWidget);
    expect(find.text('Name A–Z'), findsOneWidget);
    expect(find.text('Color A–Z'), findsNothing);
    expect(find.text('Laundry'), findsNothing);
    expect(find.text('Clear all'), findsNothing);
    await tapInSheet(tester, find.byKey(const Key('wardrobe-show-results')));
    // Showing Scents without choosing keeps the saved clothing sort.
    expect(preferences.wardrobeSort, WardrobeSort.color);
  });

  for (final (label, size, scale) in [
    ('360 wide', const Size(360, 800), 1.0),
    ('200 % text', const Size(360, 800), 2.0),
    ('wide screen', const Size(800, 800), 1.0),
  ]) {
    testWidgets('search and Sort & filter lay out without overflow: $label', (
      tester,
    ) async {
      view.setFilter(WardrobeFilter.toWash);
      await pumpWardrobe(tester, size: size, textScale: scale);
      expect(tester.takeException(), isNull);
      final button = tester.getSize(
        find.byKey(const Key('wardrobe-sort-filter')),
      );
      expect(button.height, greaterThanOrEqualTo(48));
      await openSheet(tester);
      expect(tester.takeException(), isNull);
    });
  }
}
