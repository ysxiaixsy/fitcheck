import 'package:fitcheck/planner/plan.dart';
import 'package:fitcheck/planner/plan_text.dart';
import 'package:fitcheck/wardrobe/wardrobe_models.dart';
import 'package:flutter_test/flutter_test.dart';

final sunday = DateTime(2026, 10, 11);

PlanDraft draft({
  String occasionId = 'church',
  DateTime? start,
  DateTime? end,
  PlanRepeat repeat = PlanRepeat.once,
  List<int> weekdays = const [],
  DateTime? until,
  String? topId,
  String? shoesId,
  List<String> skipDates = const [],
}) => PlanDraft(
  occasionId: occasionId,
  startDate: start ?? sunday,
  endDate: end,
  repeat: repeat,
  weekdays: weekdays,
  repeatUntil: until,
  topId: topId,
  shoesId: shoesId,
  skipDates: skipDates,
);

Matcher failsWith(String message) => throwsA(
  isA<PlanFailure>().having((error) => error.message, 'message', message),
);

ClothingItem item(String id, ClothingCategory category) => ClothingItem(
  id: id,
  name: id,
  colorName: 'White',
  category: category,
  formality: Formality.casual,
  occasionIds: const ['church'],
);

void main() {
  test('period of a time follows the handoff bounds', () {
    expect(PlanPeriod.at(DateTime(2026, 1, 1, 0)), PlanPeriod.morning);
    expect(PlanPeriod.at(DateTime(2026, 1, 1, 11, 59)), PlanPeriod.morning);
    expect(PlanPeriod.at(DateTime(2026, 1, 1, 12)), PlanPeriod.afternoon);
    expect(PlanPeriod.at(DateTime(2026, 1, 1, 16, 59)), PlanPeriod.afternoon);
    expect(PlanPeriod.at(DateTime(2026, 1, 1, 17)), PlanPeriod.evening);
  });

  test('valid one-day, 14-day, and repeating plans pass', () {
    draft().validate();
    draft(end: DateTime(2026, 10, 24)).validate();
    draft(
      repeat: PlanRepeat.weekly,
      weekdays: const [DateTime.sunday, DateTime.monday],
      until: sunday,
    ).validate();
  });

  test('invalid plans fail with plain messages', () {
    expect(
      () => draft(occasionId: '').validate(),
      failsWith('Choose an occasion.'),
    );
    expect(
      () => draft().validate(occasions: Occasion.defaults.take(2)),
      failsWith('Choose an occasion.'),
    );
    expect(
      () => draft(end: DateTime(2026, 10, 10)).validate(),
      failsWith('The end date must be on or after the start.'),
    );
    expect(
      () => draft(end: DateTime(2026, 10, 25)).validate(),
      failsWith('A plan can cover up to 14 days.'),
    );
    expect(
      () => draft(weekdays: const [7]).validate(),
      failsWith('A one-time plan can’t repeat.'),
    );
    expect(
      () => draft(
        repeat: PlanRepeat.weekly,
        weekdays: const [7],
        end: DateTime(2026, 10, 12),
      ).validate(),
      failsWith('Plans longer than one day can’t repeat.'),
    );
    expect(
      () => draft(repeat: PlanRepeat.weekly).validate(),
      failsWith('Choose the days this plan repeats.'),
    );
    expect(
      () => draft(repeat: PlanRepeat.weekly, weekdays: const [1]).validate(),
      failsWith('A repeating plan must include the weekday it starts on.'),
    );
    expect(
      () => draft(
        repeat: PlanRepeat.weekly,
        weekdays: const [7],
        until: DateTime(2026, 10, 10),
      ).validate(),
      failsWith('“Until” must be on or after the start.'),
    );
    expect(
      () => draft(topId: 'a/b').validate(),
      failsWith('This plan contains an invalid item.'),
    );
    expect(
      () =>
          draft(skipDates: [for (var i = 0; i < 367; i++) '2027-01-01x$i'])
              .validate(),
      failsWith('This plan has too many removed days.'),
    );
    expect(
      () => draft(skipDates: const ['2026-02-30']).validate(),
      failsWith('This plan has an invalid date.'),
    );
  });

  test('chosen items must exist and match their slot', () {
    final items = [
      item('polo', ClothingCategory.top),
      item('sneakers', ClothingCategory.shoes),
    ];
    draft(topId: 'polo', shoesId: 'sneakers').validate(items: items);
    expect(
      () => draft(topId: 'sneakers').validate(items: items),
      failsWith('Choose a top for the top slot.'),
    );
    expect(
      () => draft(shoesId: 'gone').validate(items: items),
      failsWith('This item was removed. Choose another.'),
    );
  });

  test('stored plans round trip with sorted weekdays and skip days', () {
    final original = draft(
      repeat: PlanRepeat.weekly,
      weekdays: const [7, 3, 7],
      topId: 'polo',
      skipDates: const ['2026-10-25', '2026-10-18'],
    );
    final map = original.toMap();
    expect(map['weekdays'], [3, 7]);
    expect(map['skipDates'], ['2026-10-18', '2026-10-25']);
    expect(map['startDate'], '2026-10-11');
    expect(map['endDate'], '2026-10-11');
    expect(map['repeatUntil'], isNull);
    expect(map.keys, hasLength(12));
    // Firestore on the web can return whole numbers as doubles.
    final restored = Plan.fromMap('p', {
      ...map,
      'weekdays': [3.0, 7.0],
    });
    expect(restored.weekdays, [3, 7]);
    expect(restored.startDate, sunday);
    expect(restored.topId, 'polo');
    expect(restored.skipDates, {'2026-10-18', '2026-10-25'});
  });

  test('malformed stored plans fail to read', () {
    final map = draft().toMap();
    for (final broken in [
      {...map, 'period': 'night'},
      {...map, 'startDate': '2026-10-1'},
      {...map, 'weekdays': 'sunday'},
      {...map, 'occasionId': 42},
      {...map, 'endDate': '2026-10-01'},
    ]) {
      expect(() => Plan.fromMap('p', broken), throwsA(isA<PlanFailure>()));
    }
  });

  test('plan saved messages name the day, range, or repeat', () {
    expect(planSavedMessage(draft()), 'Plan saved for Sun, Oct 11.');
    expect(
      planSavedMessage(draft(end: DateTime(2026, 10, 13))),
      'Plan saved for Oct 11 – Oct 13.',
    );
    expect(
      planSavedMessage(draft(repeat: PlanRepeat.weekly, weekdays: const [7])),
      'Plan saved. Repeats every Sunday.',
    );
    expect(
      planSavedMessage(
        draft(repeat: PlanRepeat.weekly, weekdays: const [1, 3, 7]),
      ),
      'Plan saved. Repeats every Mon, Wed, Sun.',
    );
  });

  test('copyWith can clear a chosen item', () {
    final chosen = draft(topId: 'polo');
    expect(chosen.copyWith(topId: () => null).topId, isNull);
    expect(chosen.copyWith().topId, 'polo');
  });
}
