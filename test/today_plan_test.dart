import 'package:fitcheck/outfits/outfit_picker.dart';
import 'package:fitcheck/planner/plan.dart';
import 'package:fitcheck/planner/plan_schedule.dart';
import 'package:fitcheck/planner/plan_store.dart';
import 'package:fitcheck/theme/fitcheck_theme.dart';
import 'package:fitcheck/today/today_outfit_screen.dart';
import 'package:fitcheck/today/wear_bar.dart';
import 'package:fitcheck/wardrobe/wardrobe_models.dart';
import 'package:fitcheck/wardrobe/wardrobe_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/memory_outfit_repository.dart';
import 'support/memory_plan_repository.dart';
import 'support/memory_wardrobe_repository.dart';

final sunday = DateTime(2026, 10, 11);

ClothingItem piece(
  String id,
  String name,
  ClothingCategory category, {
  List<String> occasions = const ['work', 'date', 'church'],
  int wears = 0,
  DateTime? lastWorn,
}) => ClothingItem(
  id: id,
  name: name,
  colorName: 'White',
  category: category,
  formality: Formality.casual,
  occasionIds: occasions,
  wearsSinceWash: wears,
  lastWorn: lastWorn,
);

final tee = piece('tee', 'White tee', ClothingCategory.top);
final chinos = piece('chinos', 'Beige chinos', ClothingCategory.bottom);
// Never worn, so FitCheck would pick these first without a plan.
final sneakers = piece('sneakers', 'White sneakers', ClothingCategory.shoes);
final loafers = piece(
  'loafers',
  'Brown loafers',
  ClothingCategory.shoes,
  lastWorn: DateTime(2026, 9, 1),
);

Plan plan(
  String id,
  String occasionId, {
  DateTime? start,
  PlanPeriod period = PlanPeriod.allDay,
  String? shoesId,
}) => Plan(
  id: id,
  occasionId: occasionId,
  startDate: start ?? sunday,
  period: period,
  shoesId: shoesId,
  createdAt: DateTime(2026, 9, 1),
);

class Harness {
  Harness({required List<ClothingItem> items, List<Plan> plans = const []}) {
    wardrobeRepository = MemoryWardrobeRepository()..items.addAll(items);
    planRepository = MemoryPlanRepository(plans);
    wardrobe = WardrobeStore(wardrobeRepository);
    this.plans = PlanStore(planRepository);
  }
  late final MemoryWardrobeRepository wardrobeRepository;
  late final MemoryPlanRepository planRepository;
  final outfits = MemoryOutfitRepository();
  late final WardrobeStore wardrobe;
  late final PlanStore plans;
  int viewToWash = 0;

  /// Today's Wear this bar, shown like the app shell shows it.
  final wearBar = WearBarSlot();

  Future<void> pump(WidgetTester tester, DateTime now) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(() {
      wardrobe.dispose();
      plans.dispose();
      wearBar.dispose();
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: FitCheckTheme.light,
        home: Scaffold(
          body: TodayOutfitScreen(
            wardrobe: wardrobe,
            outfits: outfits,
            plans: plans,
            now: now,
            onAddClothes: () {},
            onAddFragrance: () {},
            onViewToWash: () => viewToWash++,
            wearBar: wearBar,
          ),
          bottomNavigationBar: WearBarHost(slot: wearBar),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }
}

void main() {
  group('picker with plans', () {
    const work = Occasion('work', 'Work');
    final items = [tee, chinos, sneakers, loafers];

    test('a fixed item is used even without the plan occasion', () {
      final boots = piece(
        'boots',
        'Black boots',
        ClothingCategory.shoes,
        occasions: const ['hiking'],
      );
      final pick = const OutfitPicker().pick(
        items: [...items, boots],
        date: sunday,
        occasion: work,
        fixedItems: {ClothingCategory.shoes: boots},
        planName: 'Work',
        planPeriod: PlanPeriod.morning,
      ) as OutfitSuggestion;
      expect(pick.shoes.id, 'boots');
      expect(pick.reason, 'From your Work plan.');
    });

    test('a To-wash fixed item is replaced and the reason names the plan', () {
      final dirty = piece(
        'sneakers',
        'White sneakers',
        ClothingCategory.shoes,
        wears: 2,
      );
      final pick = const OutfitPicker().pick(
        items: [tee, chinos, dirty, loafers],
        date: sunday,
        occasion: work,
        fixedItems: {ClothingCategory.shoes: dirty},
        planName: 'Work',
        planPeriod: PlanPeriod.morning,
      ) as OutfitSuggestion;
      expect(pick.shoes.id, 'loafers');
      expect(
        pick.reason,
        'For your Work plan this morning with matching casual pieces.',
      );
    });

    test('an All-day plan has no time in the reason', () {
      final pick = const OutfitPicker().pick(
        items: items,
        date: sunday,
        occasion: work,
        planName: 'Trip',
        planPeriod: PlanPeriod.allDay,
      ) as OutfitSuggestion;
      expect(pick.reason, 'For your Trip plan with matching casual pieces.');
    });

    test('a plan without an occasion says "your plan"', () {
      OutfitSuggestion pickFor(
        PlanPeriod period, {
        Map<ClothingCategory, ClothingItem> fixed = const {},
      }) => const OutfitPicker().pick(
        items: items,
        date: sunday,
        occasion: Occasion.any,
        fixedItems: fixed,
        planPeriod: period,
      ) as OutfitSuggestion;
      expect(
        pickFor(PlanPeriod.morning).reason,
        'For your plan this morning with matching casual pieces.',
      );
      expect(
        pickFor(PlanPeriod.allDay).reason,
        'For your plan with matching casual pieces.',
      );
      expect(
        pickFor(PlanPeriod.evening, fixed: {ClothingCategory.top: tee}).reason,
        'From your plan.',
      );
    });
  });

  group('schedule helpers', () {
    test('currentPlan follows the time of day', () {
      final morning = plan('m', 'work', period: PlanPeriod.morning);
      final evening = plan('e', 'date', period: PlanPeriod.evening);
      final day = [morning, evening];
      expect(currentPlan(day, DateTime(2026, 10, 11, 9))?.id, 'm');
      expect(currentPlan(day, DateTime(2026, 10, 11, 13))?.id, 'e');
      expect(currentPlan(day, DateTime(2026, 10, 11, 20))?.id, 'e');
      expect(currentPlan([morning], DateTime(2026, 10, 11, 20))?.id, 'm');
      expect(currentPlan([plan('a', 'work')], DateTime(2026, 10, 11))?.id, 'a');
      expect(currentPlan(const [], DateTime(2026, 10, 11)), isNull);
    });

    test('heldDates is the first held day from today', () {
      expect(
        heldDates({
          'a': {'2026-10-04', '2026-10-11', '2026-10-09'},
          'b': {'2026-10-01'},
        }, DateTime(2026, 10, 5)),
        {'a': DateTime(2026, 10, 9)},
      );
    });
  });

  testWidgets('a held item is not suggested before its day', (tester) async {
    final harness = Harness(
      items: [tee, chinos, sneakers, loafers],
      plans: [plan('p', 'church', shoesId: 'sneakers')],
    );
    await harness.pump(tester, DateTime(2026, 10, 5, 8));
    expect(find.text('Brown loafers'), findsOneWidget);
    expect(find.text('White sneakers'), findsNothing);
    expect(find.textContaining('Wash before'), findsNothing);
    expect(
      find.bySemanticsLabel(RegExp(r'^Sun, October 11, 1 plan')),
      findsOneWidget,
    );
  });

  testWidgets('a To-wash held item shows the laundry notice with View', (
    tester,
  ) async {
    final dirty = piece(
      'sneakers',
      'White sneakers',
      ClothingCategory.shoes,
      wears: 2,
    );
    final harness = Harness(
      items: [tee, chinos, dirty, loafers],
      plans: [plan('p', 'church', shoesId: 'sneakers')],
    );
    await harness.pump(tester, DateTime(2026, 10, 5, 8));
    expect(
      find.text('Wash before Sun, Oct 11: White sneakers'),
      findsOneWidget,
    );
    await tester.tap(find.text('View'));
    expect(harness.viewToWash, 1);
  });

  testWidgets('a day with two period plans has a switcher; each plan has its '
      'own outfit', (tester) async {
    final harness = Harness(
      items: [tee, chinos, sneakers, loafers],
      plans: [
        plan('m', 'work', period: PlanPeriod.morning),
        plan('e', 'date', period: PlanPeriod.evening, shoesId: 'loafers'),
      ],
    );
    await harness.pump(tester, DateTime(2026, 10, 11, 9));
    expect(find.text('Morning · Work'), findsOneWidget);
    expect(find.text('Work · Morning'), findsOneWidget);
    expect(find.text('Evening · Date'), findsOneWidget);
    expect(
      find.text('For your Work plan this morning with matching casual pieces.'),
      findsOneWidget,
    );
    expect(find.text('White sneakers'), findsOneWidget);

    await tester.tap(find.text('Evening · Date'));
    await tester.pumpAndSettle();
    expect(find.text('From your Date plan.'), findsOneWidget);
    expect(find.text('Brown loafers'), findsOneWidget);

    await tester.ensureVisible(find.text('Wear this'));
    await tester.tap(find.text('Wear this'));
    await tester.pumpAndSettle();
    expect(harness.outfits.records.keys, ['2026-10-11_evening']);
    expect(find.text('Outfit logged. 3 items marked worn.'), findsOneWidget);
  });

  testWidgets('changing one item and Swap all confirm the change', (
    tester,
  ) async {
    final henley = piece('henley', 'Gray henley', ClothingCategory.top);
    final shirt = piece('shirt', 'Blue shirt', ClothingCategory.top);
    final jeans = piece('jeans', 'Dark jeans', ClothingCategory.bottom);
    final harness = Harness(
      items: [tee, henley, shirt, chinos, jeans, sneakers, loafers],
    );
    await harness.pump(tester, DateTime(2026, 10, 5, 8));
    final top = find.byKey(const ValueKey('outfit-item-henley'));
    final shown = top.evaluate().isNotEmpty ? 'henley' : 'tee';
    final other = shown == 'henley' ? 'shirt' : 'henley';
    await tester.tap(find.byKey(ValueKey('outfit-item-$shown')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(ValueKey('swap-option-$other')));
    await tester.pump();
    await tester.tap(find.text('Use this top'));
    await tester.pumpAndSettle();
    final name = other == 'henley' ? 'Gray henley' : 'Blue shirt';
    expect(find.text('Top changed to $name.'), findsOneWidget);

    await tester.ensureVisible(find.text('Swap all'));
    await tester.tap(find.text('Swap all'));
    await tester.pumpAndSettle();
    expect(find.text('New outfit picked.'), findsOneWidget);
  });

  testWidgets('a planned item that needs washing on the day is replaced with '
      'a notice', (tester) async {
    final dirty = piece(
      'sneakers',
      'White sneakers',
      ClothingCategory.shoes,
      wears: 2,
    );
    final harness = Harness(
      items: [tee, chinos, dirty, loafers],
      plans: [plan('p', 'church', shoesId: 'sneakers')],
    );
    await harness.pump(tester, DateTime(2026, 10, 11, 9));
    expect(
      find.text(
        'Your planned White sneakers need washing, so FitCheck picked another '
        'pair.',
      ),
      findsOneWidget,
    );
    expect(find.text('Brown loafers'), findsOneWidget);
    expect(
      find.text('For your Church plan with matching casual pieces.'),
      findsOneWidget,
    );
  });

  group('optional occasions', () {
    testWidgets('with no plan, Today picks from all clothes as Any', (
      tester,
    ) async {
      final church = piece(
        'church-tee',
        'Church tee',
        ClothingCategory.top,
        occasions: const ['church'],
      );
      final plain = piece(
        'plain-chinos',
        'Plain chinos',
        ClothingCategory.bottom,
        occasions: const [],
      );
      final school = piece(
        'school-sneakers',
        'School sneakers',
        ClothingCategory.shoes,
        occasions: const ['school'],
      );
      final harness = Harness(items: [church, plain, school]);
      await harness.pump(tester, DateTime(2026, 10, 5, 8));
      expect(find.text('Church tee'), findsOneWidget);
      expect(find.text('Plain chinos'), findsOneWidget);
      expect(find.text('School sneakers'), findsOneWidget);
      expect(find.text('Clean pieces that match: all casual.'), findsOneWidget);

      await tester.ensureVisible(find.text('Wear this'));
      await tester.tap(find.text('Wear this'));
      await tester.pumpAndSettle();
      final record = harness.outfits.records['2026-10-05']!;
      expect(record.occasionId, Occasion.anyId);
      expect(record.worn, isTrue);
    });

    testWidgets('with no plan and missing pieces, no occasion is named', (
      tester,
    ) async {
      final harness = Harness(items: [tee]);
      await harness.pump(tester, DateTime(2026, 10, 5, 8));
      expect(
        find.text(
          'Add or wash the missing pieces. Only clean or worn clothes can be '
          'picked.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('an earlier pick for a real occasion still shows; a swap '
        'uses Any', (tester) async {
      final shirt = piece('shirt', 'Blue shirt', ClothingCategory.top);
      final harness = Harness(items: [tee, shirt, chinos, sneakers, loafers]);
      await harness.outfits.saveSuggestion(
        OutfitSuggestion(
          date: DateTime(2026, 10, 5),
          occasion: const Occasion('work', 'Work'),
          top: tee,
          bottom: chinos,
          shoes: loafers,
          reason: 'For Work with matching casual pieces.',
        ),
      );
      await harness.pump(tester, DateTime(2026, 10, 5, 8));
      expect(
        find.text('For Work with matching casual pieces.'),
        findsOneWidget,
      );
      expect(find.text('Brown loafers'), findsOneWidget);
      expect(harness.outfits.records['2026-10-05']!.occasionId, 'work');

      await tester.tap(find.byKey(const ValueKey('outfit-item-tee')));
      await tester.pumpAndSettle();
      expect(find.text('Available tops.'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('swap-option-shirt')));
      await tester.pump();
      await tester.tap(find.text('Use this top'));
      await tester.pumpAndSettle();
      expect(find.text('Top changed to Blue shirt.'), findsOneWidget);
      final record = harness.outfits.records['2026-10-05']!;
      expect(record.occasionId, Occasion.anyId);
      expect(record.topId, 'shirt');
      expect(record.shoesId, 'loafers');
      expect(find.text('Blue shirt'), findsOneWidget);
      expect(find.text('Clean pieces that match: all casual.'), findsOneWidget);
    });

    testWidgets('a plan without an occasion names "your plan"', (tester) async {
      final harness = Harness(
        items: [tee, chinos, sneakers, loafers],
        plans: [
          plan('m', Occasion.anyId, period: PlanPeriod.morning),
          plan('e', 'date', period: PlanPeriod.evening),
        ],
      );
      await harness.pump(tester, DateTime(2026, 10, 11, 9));
      expect(find.text('Morning · Plan'), findsOneWidget);
      expect(find.text('Plan · Morning'), findsOneWidget);
      expect(
        find.text('For your plan this morning with matching casual pieces.'),
        findsOneWidget,
      );
      await tester.ensureVisible(find.text('Wear this'));
      await tester.tap(find.text('Wear this'));
      await tester.pumpAndSettle();
      expect(
        harness.outfits.records['2026-10-11_morning']!.occasionId,
        Occasion.anyId,
      );
    });

    testWidgets('a plan without an occasion uses its chosen clothes', (
      tester,
    ) async {
      final harness = Harness(
        items: [tee, chinos, sneakers, loafers],
        plans: [plan('p', Occasion.anyId, shoesId: 'loafers')],
      );
      await harness.pump(tester, DateTime(2026, 10, 11, 9));
      expect(find.text('Plan · All day'), findsOneWidget);
      expect(find.text('From your plan.'), findsOneWidget);
      expect(find.text('Brown loafers'), findsOneWidget);
    });
  });
}
