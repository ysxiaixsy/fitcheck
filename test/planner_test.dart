import 'package:fitcheck/fragrance/fragrance.dart';
import 'package:fitcheck/fragrance/fragrance_store.dart';
import 'package:fitcheck/planner/plan.dart';
import 'package:fitcheck/planner/plan_store.dart';
import 'package:fitcheck/planner/planner_screen.dart';
import 'package:fitcheck/theme/fitcheck_theme.dart';
import 'package:fitcheck/wardrobe/add_item_screen.dart';
import 'package:fitcheck/wardrobe/wardrobe_models.dart';
import 'package:fitcheck/wardrobe/wardrobe_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/memory_fragrance_repository.dart';
import 'support/memory_plan_repository.dart';
import 'support/memory_wardrobe_repository.dart';

// Mon, Oct 5, 2026. The handoff's example plan day is Sun, Oct 11.
final today = DateTime(2026, 10, 5, 9);
final sunday = DateTime(2026, 10, 11);

const sneakers = ClothingItem(
  id: 'sneakers',
  name: 'White sneakers',
  colorName: 'White',
  category: ClothingCategory.shoes,
  formality: Formality.casual,
  occasionIds: ['church'],
);
const loafers = ClothingItem(
  id: 'loafers',
  name: 'Brown loafers',
  colorName: 'Brown',
  category: ClothingCategory.shoes,
  formality: Formality.smartCasual,
  occasionIds: ['church'],
);
const polo = ClothingItem(
  id: 'polo',
  name: 'Navy polo',
  colorName: 'Navy blue',
  category: ClothingCategory.top,
  formality: Formality.casual,
  occasionIds: ['school'],
);

class Harness {
  Harness({List<Plan> plans = const [], List<ClothingItem>? items}) {
    planRepository = MemoryPlanRepository(plans);
    wardrobeRepository = MemoryWardrobeRepository()
      ..items.addAll(items ?? const [sneakers, loafers, polo]);
    fragranceRepository = MemoryFragranceRepository(
      seed: [
        Fragrance(
          id: 'citrus',
          name: 'Citrus Eau de Toilette',
          temperatureBand: TemperatureBand.warm,
          humidityBand: HumidityBand.humid,
        ),
      ],
    );
    this.plans = PlanStore(planRepository);
    wardrobe = WardrobeStore(wardrobeRepository);
    fragrances = FragranceStore(fragranceRepository, clock: () => today);
  }

  late final MemoryPlanRepository planRepository;
  late final MemoryWardrobeRepository wardrobeRepository;
  late final MemoryFragranceRepository fragranceRepository;
  late final PlanStore plans;
  late final WardrobeStore wardrobe;
  late final FragranceStore fragrances;

  Future<void> pump(WidgetTester tester, {ThemeData? theme}) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(() {
      plans.dispose();
      wardrobe.dispose();
      fragrances.dispose();
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: theme ?? FitCheckTheme.light,
        home: Scaffold(
          body: PlannerScreen(
            plans: plans,
            wardrobe: wardrobe,
            fragrances: fragrances,
            now: today,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }
}

Plan churchPlan({
  String id = 'church-plan',
  DateTime? start,
  PlanPeriod period = PlanPeriod.allDay,
  PlanRepeat repeat = PlanRepeat.once,
  List<int> weekdays = const [],
  String? shoesId,
  String? fragranceId,
}) => Plan(
  id: id,
  occasionId: 'church',
  startDate: start ?? sunday,
  period: period,
  repeat: repeat,
  weekdays: weekdays,
  shoesId: shoesId,
  fragranceId: fragranceId,
  createdAt: DateTime(2026, 9, 1),
);

Future<void> selectDay(WidgetTester tester, DateTime day) async {
  final cell = find.byKey(
    ValueKey(
      'calendar-${DateTime(day.year, day.month, day.day).toIso8601String()}',
    ),
  );
  await tester.ensureVisible(cell);
  await tester.tap(cell);
  await tester.pumpAndSettle();
}

Future<void> tapVisible(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Finder dotOn(int month, int day) => find.byKey(
  ValueKey(
    'plan-dot-2026-${month.toString().padLeft(2, '0')}-${day.toString().padLeft(2, '0')}',
  ),
);

void main() {
  testWidgets('an empty day offers Add plan; a past day cannot be planned', (
    tester,
  ) async {
    await Harness().pump(tester);
    expect(find.text('Monday, October 5'), findsOneWidget);
    expect(find.text('No plan for this day.'), findsOneWidget);
    expect(find.byKey(const Key('add-plan')), findsOneWidget);
    expect(find.text('Planned day'), findsOneWidget);

    await selectDay(tester, DateTime(2026, 10, 2));
    expect(find.text('Past days can’t be planned.'), findsOneWidget);
    expect(find.byKey(const Key('add-plan')), findsNothing);
  });

  testWidgets('a repeating plan with chosen shoes is saved with dots on every '
      'day it covers', (tester) async {
    final harness = Harness();
    await harness.pump(tester);
    await selectDay(tester, sunday);
    await tapVisible(tester, find.byKey(const Key('add-plan')));
    expect(find.text('New plan'), findsOneWidget);
    expect(find.text('Sunday, October 11'), findsWidgets);
    // Four time-of-day segments are too narrow for "Afternoon" at 360 px, so
    // they wrap as whole-word chips rather than breaking the word.
    expect(find.widgetWithText(AppChoice, 'Afternoon'), findsOneWidget);

    await tapVisible(tester, find.text('Church'));
    await tapVisible(tester, find.text('Every Sunday'));
    await tapVisible(tester, find.byKey(const Key('plan-slot-shoes')));
    // Only shoes for the plan's occasion are listed, every laundry status.
    expect(find.text('Let FitCheck pick'), findsWidgets);
    expect(find.text('Brown loafers'), findsOneWidget);
    expect(find.text('Navy polo'), findsNothing);
    await tapVisible(
      tester,
      find.byKey(const ValueKey('slot-option-sneakers')),
    );
    expect(find.text('Use these shoes'), findsOneWidget);
    await tapVisible(tester, find.byKey(const Key('confirm-slot')));
    expect(find.text('White sneakers · White'), findsOneWidget);
    await tapVisible(tester, find.byKey(const Key('save-plan')));

    expect(find.text('New plan'), findsNothing);
    expect(find.text('Plan saved. Repeats every Sunday.'), findsOneWidget);
    final saved = harness.planRepository.plans.values.single;
    expect(saved.repeat, PlanRepeat.weekly);
    expect(saved.weekdays, [DateTime.sunday]);
    expect(saved.shoesId, 'sneakers');
    expect(find.text('Church · All day'), findsOneWidget);
    expect(find.text('Every Sunday'), findsOneWidget);
    expect(find.text('White sneakers'), findsOneWidget);
    expect(find.text('FitCheck picks on the day'), findsNWidgets(3));
    for (final day in [11, 18, 25]) {
      expect(dotOn(10, day), findsOneWidget);
    }
    expect(dotOn(10, 4), findsNothing);
    expect(dotOn(10, 12), findsNothing);
    expect(
      find.bySemanticsLabel(RegExp(r'^Sun, October 18, 1 plan$')),
      findsOneWidget,
    );
  });

  testWidgets('a range shows a dot on each day and cannot repeat', (
    tester,
  ) async {
    final harness = Harness(
      plans: [
        Plan(
          id: 'trip',
          occasionId: 'church',
          startDate: DateTime(2026, 10, 9),
          endDate: sunday,
        ),
      ],
    );
    await harness.pump(tester);
    for (final day in [9, 10, 11]) {
      expect(dotOn(10, day), findsOneWidget);
    }
    await selectDay(tester, DateTime(2026, 10, 10));
    expect(find.text('Oct 9 – Oct 11'), findsOneWidget);
    await tapVisible(tester, find.byKey(const ValueKey('edit-plan-trip')));
    expect(
      find.text('Plans longer than one day can’t repeat.'),
      findsOneWidget,
    );
  });

  testWidgets('a conflicting plan shows an inline error and is not saved', (
    tester,
  ) async {
    final harness = Harness(plans: [churchPlan(period: PlanPeriod.morning)]);
    await harness.pump(tester);
    await selectDay(tester, sunday);
    await tapVisible(tester, find.byKey(const Key('add-plan')));
    await tapVisible(tester, find.text('Church').last);
    await tapVisible(tester, find.text('Morning').last);
    await tapVisible(tester, find.byKey(const Key('save-plan')));
    expect(
      find.text(
        'You already have a Church plan on Sun, Oct 11 (Morning). Change the '
        'time of day or edit that plan.',
      ),
      findsOneWidget,
    );
    expect(harness.planRepository.plans, hasLength(1));

    await tapVisible(tester, find.text('Evening').last);
    await tapVisible(tester, find.byKey(const Key('save-plan')));
    expect(harness.planRepository.plans, hasLength(2));
    expect(find.text('Plan saved for Sun, Oct 11.'), findsOneWidget);
    expect(find.text('Church · Morning'), findsOneWidget);
    expect(find.text('Church · Evening'), findsOneWidget);
  });

  testWidgets('a plan saves without an occasion and offers all clothes', (
    tester,
  ) async {
    final harness = Harness(
      items: const [
        sneakers,
        loafers,
        polo,
        ClothingItem(
          id: 'tee',
          name: 'White tee',
          colorName: 'White',
          category: ClothingCategory.top,
          formality: Formality.casual,
          occasionIds: [],
        ),
      ],
    );
    await harness.pump(tester);
    await selectDay(tester, sunday);
    await tapVisible(tester, find.byKey(const Key('add-plan')));
    expect(find.text('Occasion (optional)'), findsOneWidget);
    expect(
      find.text(
        'Leave empty to pick from all your clothes. Tap the chosen occasion '
        'again to clear it.',
      ),
      findsOneWidget,
    );

    // A chosen occasion is cleared by tapping it again.
    await tapVisible(tester, find.widgetWithText(AppChoice, 'Church'));
    expect(find.widgetWithText(AppChoice, '✓ Church'), findsOneWidget);
    await tapVisible(tester, find.widgetWithText(AppChoice, '✓ Church'));
    expect(find.widgetWithText(AppChoice, '✓ Church'), findsNothing);
    // "Any" is never offered as an occasion.
    expect(find.widgetWithText(AppChoice, 'Any'), findsNothing);

    // Without an occasion, every top is offered, tagged or not.
    await tapVisible(tester, find.byKey(const Key('plan-slot-top')));
    expect(find.text('Navy polo'), findsOneWidget);
    expect(find.text('White tee'), findsOneWidget);
    await tapVisible(tester, find.byKey(const ValueKey('slot-option-tee')));
    await tapVisible(tester, find.byKey(const Key('confirm-slot')));

    await tapVisible(tester, find.text('Morning').last);
    await tapVisible(tester, find.byKey(const Key('save-plan')));
    expect(find.text('Plan saved for Sun, Oct 11.'), findsOneWidget);
    final saved = harness.planRepository.plans.values.single;
    expect(saved.occasionId, Occasion.anyId);
    expect(saved.topId, 'tee');
    expect(find.text('Plan · Morning'), findsOneWidget);
  });

  testWidgets('the conflict message leaves out a missing occasion', (
    tester,
  ) async {
    final harness = Harness(
      plans: [
        Plan(
          id: 'any-plan',
          occasionId: Occasion.anyId,
          startDate: sunday,
          period: PlanPeriod.morning,
          createdAt: DateTime(2026, 9, 1),
        ),
      ],
    );
    await harness.pump(tester);
    await selectDay(tester, sunday);
    await tapVisible(tester, find.byKey(const Key('add-plan')));
    await tapVisible(tester, find.text('Morning').last);
    await tapVisible(tester, find.byKey(const Key('save-plan')));
    expect(
      find.text(
        'You already have a plan on Sun, Oct 11 (Morning). Change the time '
        'of day or edit that plan.',
      ),
      findsOneWidget,
    );
    expect(harness.planRepository.plans, hasLength(1));
  });

  testWidgets('editing a plan without an occasion keeps none chosen', (
    tester,
  ) async {
    final harness = Harness(
      plans: [
        Plan(
          id: 'any-plan',
          occasionId: Occasion.anyId,
          startDate: sunday,
          createdAt: DateTime(2026, 9, 1),
        ),
      ],
    );
    await harness.pump(tester);
    await selectDay(tester, sunday);
    expect(find.text('Plan · All day'), findsOneWidget);
    await tapVisible(tester, find.byKey(const ValueKey('edit-plan-any-plan')));
    expect(find.widgetWithText(AppChoice, '✓ Church'), findsNothing);
    expect(find.widgetWithText(AppChoice, 'Church'), findsOneWidget);
    await tapVisible(tester, find.widgetWithText(AppChoice, 'Church'));
    await tapVisible(tester, find.byKey(const Key('save-plan')));
    expect(harness.planRepository.plans['any-plan']!.occasionId, 'church');
    expect(find.text('Church · All day'), findsOneWidget);
  });

  testWidgets('closing with changes asks before discarding them', (
    tester,
  ) async {
    final harness = Harness();
    await harness.pump(tester);
    await tapVisible(tester, find.byKey(const Key('add-plan')));
    // No changes: the sheet closes at once.
    await tapVisible(tester, find.byTooltip('Close plan'));
    expect(find.text('New plan'), findsNothing);

    await tapVisible(tester, find.byKey(const Key('add-plan')));
    await tapVisible(tester, find.text('Work'));
    await tapVisible(tester, find.byTooltip('Close plan'));
    expect(find.text('Discard this plan?'), findsOneWidget);
    await tapVisible(tester, find.text('Keep editing'));
    expect(find.text('New plan'), findsOneWidget);

    await tapVisible(tester, find.byTooltip('Close plan'));
    await tapVisible(tester, find.byKey(const Key('discard-plan')));
    expect(find.text('New plan'), findsNothing);
    expect(harness.planRepository.plans, isEmpty);
  });

  testWidgets('a failed save keeps the sheet open with the input', (
    tester,
  ) async {
    final harness = Harness();
    await harness.pump(tester);
    await tapVisible(tester, find.byKey(const Key('add-plan')));
    await tapVisible(tester, find.text('Date'));
    harness.planRepository.failNextWrite = const PlanFailure('offline');
    await tapVisible(tester, find.byKey(const Key('save-plan')));
    expect(
      find.text(
        'Couldn’t save your plan. Check your connection and try again.',
      ),
      findsOneWidget,
    );
    expect(find.text('New plan'), findsOneWidget);
    await tapVisible(tester, find.byKey(const Key('save-plan')));
    expect(find.text('New plan'), findsNothing);
    expect(harness.planRepository.plans.values.single.occasionId, 'date');
  });

  testWidgets('editing changes the plan and keeps its ID', (tester) async {
    final harness = Harness(plans: [churchPlan(shoesId: 'sneakers')]);
    await harness.pump(tester);
    await selectDay(tester, sunday);
    await tapVisible(
      tester,
      find.byKey(const ValueKey('edit-plan-church-plan')),
    );
    expect(find.text('Edit plan'), findsWidgets);
    // The current choice is pre-selected in the picker.
    await tapVisible(tester, find.byKey(const Key('plan-slot-shoes')));
    expect(
      tester.getSemantics(find.byKey(const ValueKey('slot-option-sneakers'))),
      isSemantics(isSelected: true),
    );
    await tapVisible(tester, find.byKey(const ValueKey('slot-option-pick')));
    await tapVisible(tester, find.byKey(const Key('confirm-slot')));
    await tapVisible(tester, find.text('Evening').last);
    await tapVisible(tester, find.byKey(const Key('save-plan')));

    final plan = harness.planRepository.plans['church-plan']!;
    expect(plan.period, PlanPeriod.evening);
    expect(plan.shoesId, isNull);
    expect(find.text('Church · Evening'), findsOneWidget);
    expect(find.text('Plan updated.'), findsOneWidget);
  });

  testWidgets('deleting one day of a repeating plan keeps the other days', (
    tester,
  ) async {
    final harness = Harness(
      plans: [
        churchPlan(repeat: PlanRepeat.weekly, weekdays: [DateTime.sunday]),
      ],
    );
    await harness.pump(tester);
    await selectDay(tester, sunday);
    await tapVisible(
      tester,
      find.byKey(const ValueKey('delete-plan-church-plan')),
    );
    expect(find.text('Delete this plan?'), findsOneWidget);
    expect(
      find.text(
        'Church · All day: remove only Sun, Oct 11, or every day of this '
        'plan.',
      ),
      findsOneWidget,
    );
    expect(find.text('Only Sun, Oct 11'), findsOneWidget);
    expect(find.text('Every Sunday'), findsWidgets);
    expect(find.text('Cancel'), findsNothing);
    expect(find.byKey(const Key('confirm-delete')), findsNothing);
    final colors = FitCheckColors.of(
      tester.element(find.byKey(const Key('delete-only-day'))),
    );
    for (final key in ['delete-only-day', 'delete-every-day']) {
      final button = tester.widget<FilledButton>(find.byKey(Key(key)));
      expect(
        button.style?.backgroundColor?.resolve({}),
        colors.danger,
        reason: '$key is styled as a delete action',
      );
      expect(
        tester.getSize(find.byKey(Key(key))).height,
        greaterThanOrEqualTo(48),
      );
    }

    // Keep closes the dialog and changes nothing.
    await tapVisible(tester, find.byKey(const Key('confirm-keep')));
    expect(find.text('Delete this plan?'), findsNothing);
    expect(harness.planRepository.plans['church-plan']!.skipDates, isEmpty);
    expect(find.text('Church · All day'), findsOneWidget);

    await tapVisible(
      tester,
      find.byKey(const ValueKey('delete-plan-church-plan')),
    );
    await tapVisible(tester, find.byKey(const Key('delete-only-day')));
    expect(find.text('No plan for this day.'), findsOneWidget);
    expect(dotOn(10, 11), findsNothing);
    expect(dotOn(10, 18), findsOneWidget);
    expect(find.text('Sun, Oct 11 removed from this plan.'), findsOneWidget);
    await tapVisible(tester, find.text('Undo'));
    expect(dotOn(10, 11), findsOneWidget);
    expect(find.text('Church · All day'), findsOneWidget);
    expect(harness.planRepository.plans['church-plan']!.skipDates, isEmpty);

    await selectDay(tester, DateTime(2026, 10, 18));
    await tapVisible(
      tester,
      find.byKey(const ValueKey('delete-plan-church-plan')),
    );
    await tapVisible(tester, find.byKey(const Key('delete-every-day')));
    expect(harness.planRepository.plans, isEmpty);
    expect(find.text('Plan deleted.'), findsOneWidget);
    expect(dotOn(10, 25), findsNothing);
  });

  testWidgets('a one-time plan asks before it is deleted', (tester) async {
    final harness = Harness(plans: [churchPlan()]);
    await harness.pump(tester);
    await selectDay(tester, sunday);
    await tapVisible(
      tester,
      find.byKey(const ValueKey('delete-plan-church-plan')),
    );
    expect(find.text('Delete this plan?'), findsOneWidget);
    expect(
      find.text('Church · All day on Sun, Oct 11 will be removed.'),
      findsOneWidget,
    );
    expect(find.byKey(const Key('delete-only-day')), findsNothing);
    expect(
      tester.getSize(find.byKey(const Key('confirm-keep'))).height,
      greaterThanOrEqualTo(48),
    );
    expect(
      tester.getSize(find.byKey(const Key('confirm-delete'))).height,
      greaterThanOrEqualTo(48),
    );

    // Keep: nothing is deleted.
    await tapVisible(tester, find.byKey(const Key('confirm-keep')));
    expect(find.text('Delete this plan?'), findsNothing);
    expect(harness.planRepository.plans.keys, ['church-plan']);
    expect(find.text('Church · All day'), findsOneWidget);
    expect(find.text('Plan deleted.'), findsNothing);

    // A tap outside the dialog also keeps the plan.
    await tapVisible(
      tester,
      find.byKey(const ValueKey('delete-plan-church-plan')),
    );
    await tester.tapAt(const Offset(4, 4));
    await tester.pumpAndSettle();
    expect(find.text('Delete this plan?'), findsNothing);
    expect(harness.planRepository.plans.keys, ['church-plan']);

    // Delete: the plan goes, with an Undo snackbar that brings it back.
    await tapVisible(
      tester,
      find.byKey(const ValueKey('delete-plan-church-plan')),
    );
    await tapVisible(tester, find.byKey(const Key('confirm-delete')));
    expect(harness.planRepository.plans, isEmpty);
    expect(find.text('Plan deleted.'), findsOneWidget);
    await tapVisible(tester, find.text('Undo'));
    expect(harness.planRepository.plans.keys, ['church-plan']);
    expect(find.text('Church · All day'), findsOneWidget);
  });

  testWidgets('a plan over several days names its range when asked to delete', (
    tester,
  ) async {
    final harness = Harness(
      plans: [
        Plan(
          id: 'trip',
          occasionId: 'church',
          startDate: DateTime(2026, 10, 9),
          endDate: sunday,
          period: PlanPeriod.allDay,
          repeat: PlanRepeat.once,
          weekdays: const [],
          createdAt: DateTime(2026, 9, 1),
        ),
      ],
    );
    await harness.pump(tester);
    await selectDay(tester, sunday);
    await tapVisible(tester, find.byKey(const ValueKey('delete-plan-trip')));
    expect(
      find.text('Church · All day for Oct 9 – Oct 11 will be removed.'),
      findsOneWidget,
    );
    await tapVisible(tester, find.byKey(const Key('confirm-delete')));
    expect(harness.planRepository.plans, isEmpty);
  });

  testWidgets('the plan card reads items from the wardrobe and warns before '
      'the day', (tester) async {
    final dirty = ClothingItem(
      id: sneakers.id,
      name: sneakers.name,
      colorName: sneakers.colorName,
      category: sneakers.category,
      formality: sneakers.formality,
      occasionIds: sneakers.occasionIds,
      wearsSinceWash: 2,
    );
    final harness = Harness(
      items: [dirty],
      plans: [
        churchPlan(shoesId: 'sneakers', fragranceId: 'citrus'),
        churchPlan(
          id: 'removed',
          start: DateTime(2026, 10, 12),
          shoesId: 'gone',
        ),
      ],
    );
    await harness.pump(tester);
    await selectDay(tester, sunday);
    expect(
      find.text('Wash before Sun, Oct 11: White sneakers'),
      findsOneWidget,
    );
    expect(find.text('To wash'), findsOneWidget);
    expect(find.text('Citrus Eau de Toilette'), findsOneWidget);

    await selectDay(tester, DateTime(2026, 10, 12));
    expect(find.text('This item was removed. Choose another.'), findsOneWidget);
    await tapVisible(tester, find.byKey(const ValueKey('edit-plan-removed')));
    expect(find.text('Let FitCheck pick'), findsNWidgets(4));
  });

  testWidgets('the planner fits a small screen with enlarged text in dark '
      'mode', (tester) async {
    final harness = Harness(
      plans: [churchPlan(shoesId: 'sneakers', fragranceId: 'citrus')],
    );
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await harness.pump(tester, theme: FitCheckTheme.dark);
    await selectDay(tester, sunday);
    await tapVisible(
      tester,
      find.byKey(const ValueKey('edit-plan-church-plan')),
    );
    await tester.drag(
      find.byType(SingleChildScrollView).last,
      const Offset(0, -2000),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('the delete dialog fits a small screen with enlarged text in '
      'dark mode', (tester) async {
    final harness = Harness(
      plans: [
        churchPlan(
          repeat: PlanRepeat.weekly,
          weekdays: [DateTime.monday, DateTime.wednesday, DateTime.sunday],
        ),
      ],
    );
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await harness.pump(tester, theme: FitCheckTheme.dark);
    await selectDay(tester, sunday);
    await tapVisible(
      tester,
      find.byKey(const ValueKey('delete-plan-church-plan')),
    );
    expect(
      find.descendant(
        of: find.byKey(const Key('delete-every-day')),
        matching: find.text('Every Mon, Wed, Sun'),
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
    for (final key in ['confirm-keep', 'delete-only-day', 'delete-every-day']) {
      final rect = tester.getRect(find.byKey(Key(key)));
      expect(rect.height, greaterThanOrEqualTo(48), reason: key);
      expect(rect.left, greaterThanOrEqualTo(0), reason: key);
      expect(rect.right, lessThanOrEqualTo(360), reason: key);
    }
  });
}
