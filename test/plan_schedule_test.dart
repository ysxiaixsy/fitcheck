import 'package:fitcheck/outfits/outfit_picker.dart';
import 'package:fitcheck/planner/plan.dart';
import 'package:fitcheck/planner/plan_schedule.dart';
import 'package:fitcheck/wardrobe/wardrobe_models.dart';
import 'package:flutter_test/flutter_test.dart';

// Sun, Oct 11, 2026 is the handoff's example day.
final sunday = DateTime(2026, 10, 11);

Plan plan(
  String id, {
  String occasionId = 'church',
  DateTime? start,
  DateTime? end,
  PlanPeriod period = PlanPeriod.allDay,
  PlanRepeat repeat = PlanRepeat.once,
  List<int> weekdays = const [],
  DateTime? until,
  String? topId,
  String? bottomId,
  String? shoesId,
  String? fragranceId,
  List<String> skipDates = const [],
}) => Plan(
  id: id,
  occasionId: occasionId,
  startDate: start ?? sunday,
  endDate: end,
  period: period,
  repeat: repeat,
  weekdays: weekdays,
  repeatUntil: until,
  topId: topId,
  bottomId: bottomId,
  shoesId: shoesId,
  fragranceId: fragranceId,
  skipDates: skipDates,
);

Plan everySunday(String id, {List<String> skipDates = const []}) => plan(
  id,
  repeat: PlanRepeat.weekly,
  weekdays: const [DateTime.sunday],
  skipDates: skipDates,
);

void main() {
  test('Oct 11, 2026 is a Sunday', () {
    expect(sunday.weekday, DateTime.sunday);
  });

  group('occursOn', () {
    test('a one-day plan covers only its day', () {
      final once = plan('a');
      expect(occursOn(once, sunday), isTrue);
      expect(occursOn(once, DateTime(2026, 10, 11, 23, 59)), isTrue);
      expect(occursOn(once, DateTime(2026, 10, 10)), isFalse);
      expect(occursOn(once, DateTime(2026, 10, 12)), isFalse);
    });

    test('a range covers every day from start to end, across months', () {
      final trip = plan(
        'trip',
        start: DateTime(2026, 10, 30),
        end: DateTime(2026, 11, 2),
      );
      for (final day in [30, 31]) {
        expect(occursOn(trip, DateTime(2026, 10, day)), isTrue);
      }
      for (final day in [1, 2]) {
        expect(occursOn(trip, DateTime(2026, 11, day)), isTrue);
      }
      expect(occursOn(trip, DateTime(2026, 10, 29)), isFalse);
      expect(occursOn(trip, DateTime(2026, 11, 3)), isFalse);
    });

    test('a range covers a leap day', () {
      final trip = plan(
        'leap',
        start: DateTime(2028, 2, 28),
        end: DateTime(2028, 3, 1),
      );
      expect(occursOn(trip, DateTime(2028, 2, 29)), isTrue);
      expect(occursOn(trip, DateTime(2028, 3, 2)), isFalse);
    });

    test('a weekly plan repeats on its weekday from its start, forever', () {
      final weekly = everySunday('w');
      expect(occursOn(weekly, DateTime(2026, 10, 4)), isFalse);
      expect(occursOn(weekly, sunday), isTrue);
      expect(occursOn(weekly, DateTime(2026, 10, 18)), isTrue);
      expect(occursOn(weekly, DateTime(2026, 10, 19)), isFalse);
      expect(occursOn(weekly, DateTime(2027, 10, 10)), isTrue);
    });

    test('a custom plan repeats on each chosen weekday until its end', () {
      final custom = plan(
        'c',
        start: DateTime(2026, 11, 30), // Monday
        repeat: PlanRepeat.weekly,
        weekdays: const [DateTime.monday, DateTime.wednesday, DateTime.friday],
        until: DateTime(2026, 12, 9),
      );
      final covered = [
        DateTime(2026, 11, 30),
        for (var day = 1; day <= 12; day++) DateTime(2026, 12, day),
      ].where((day) => occursOn(custom, day)).map((day) => day.day);
      expect(covered, [30, 2, 4, 7, 9]);
    });

    test('a weekly plan on a leap day repeats on that weekday', () {
      final leap = DateTime(2028, 2, 29);
      final weekly = plan(
        'leap',
        start: leap,
        repeat: PlanRepeat.weekly,
        weekdays: [leap.weekday],
      );
      expect(occursOn(weekly, DateTime(2028, 3, 7)), isTrue);
      expect(occursOn(weekly, DateTime(2028, 3, 1)), isFalse);
    });

    test('skipped days are not covered', () {
      final weekly = everySunday('w', skipDates: const ['2026-10-18']);
      expect(occursOn(weekly, DateTime(2026, 10, 18)), isFalse);
      expect(occursOn(weekly, DateTime(2026, 10, 25)), isTrue);
    });
  });

  test('plansOn sorts by period, then creation and ID', () {
    final evening = plan('e', period: PlanPeriod.evening);
    final morning = plan('m', period: PlanPeriod.morning);
    final allDay = plan('a', start: DateTime(2026, 10, 10), end: sunday);
    final afternoon = plan('b', period: PlanPeriod.afternoon);
    final other = plan('x', start: DateTime(2026, 10, 12));
    expect(
      plansOn([
        evening,
        other,
        afternoon,
        morning,
        allDay,
      ], sunday).map((value) => value.id),
      ['a', 'm', 'b', 'e'],
    );
  });

  group('nextOccurrence', () {
    test('finds the next weekly day, skipping removed days', () {
      final weekly = everySunday('w', skipDates: const ['2026-10-18']);
      expect(nextOccurrence(weekly, DateTime(2026, 10, 1)), sunday);
      expect(
        nextOccurrence(weekly, DateTime(2026, 10, 12)),
        DateTime(2026, 10, 25),
      );
    });

    test('returns today inside a range and null after it', () {
      final trip = plan('t', start: DateTime(2026, 10, 9), end: sunday);
      expect(
        nextOccurrence(trip, DateTime(2026, 10, 10)),
        DateTime(2026, 10, 10),
      );
      expect(nextOccurrence(trip, DateTime(2026, 10, 12)), isNull);
    });

    test('returns null after a repeat ends', () {
      final ended = plan(
        'w',
        repeat: PlanRepeat.weekly,
        weekdays: const [DateTime.sunday],
        until: DateTime(2026, 10, 24),
      );
      expect(nextOccurrence(ended, DateTime(2026, 10, 19)), isNull);
    });

    test('finds a day after many skipped weeks', () {
      final skipped = [
        for (var week = 0; week < 60; week++)
          outfitDateKey(DateTime(2026, 10, 11 + week * 7)),
      ];
      final weekly = everySunday('w', skipDates: skipped);
      expect(nextOccurrence(weekly, sunday), DateTime(2026, 10, 11 + 60 * 7));
    });
  });

  group('conflicts', () {
    test('the same period on the same day conflicts', () {
      final existing = plan('a', period: PlanPeriod.morning);
      final candidate = plan('new', period: PlanPeriod.morning);
      final conflict = conflicts([existing], candidate);
      expect(conflict?.plan.id, 'a');
      expect(conflict?.date, sunday);
    });

    test('different periods on the same day do not conflict', () {
      final existing = plan('a', period: PlanPeriod.morning);
      final candidate = plan('new', period: PlanPeriod.evening);
      expect(conflicts([existing], candidate), isNull);
    });

    test('an All-day plan conflicts with any period', () {
      final existing = plan('a', period: PlanPeriod.evening);
      expect(conflicts([existing], plan('new')), isNotNull);
      expect(
        conflicts([plan('b')], plan('new', period: PlanPeriod.morning)),
        isNotNull,
      );
    });

    test('a plan does not conflict with itself while editing', () {
      final existing = plan('a');
      expect(conflicts([existing], existing, candidateId: 'a'), isNull);
    });

    test('a repeating candidate reports the first shared day', () {
      final trip = plan(
        'trip',
        start: DateTime(2026, 11, 20),
        end: DateTime(2026, 11, 23),
      );
      final conflict = conflicts([trip], everySunday('new'));
      expect(conflict?.date, DateTime(2026, 11, 22));
    });

    test('days removed from either plan do not conflict', () {
      final existing = everySunday('a', skipDates: const ['2026-10-11']);
      final candidate = plan('new');
      expect(conflicts([existing], candidate), isNull);
    });

    test('checks up to 365 days after the candidate starts', () {
      // Day 365 is Mon, Oct 11, 2027; the next Sunday is past the horizon.
      final late = plan('late', start: DateTime(2027, 10, 17));
      final lateButInRange = plan('in', start: DateTime(2027, 10, 10));
      expect(conflicts([late], everySunday('new')), isNull);
      expect(
        conflicts([lateButInRange], everySunday('new'))?.date,
        DateTime(2027, 10, 10),
      );
    });
  });

  group('reservations', () {
    test('holds chosen clothes for the next day within 7 days', () {
      final weekly = plan(
        'w',
        repeat: PlanRepeat.weekly,
        weekdays: const [DateTime.sunday],
        shoesId: 'sneakers',
        fragranceId: 'citrus',
      );
      expect(reservations([weekly], DateTime(2026, 10, 4)), {
        'sneakers': {'2026-10-11'},
      });
      expect(reservations([weekly], DateTime(2026, 10, 3)), isEmpty);
      // After Oct 11, only the next Sunday is held, not every future Sunday.
      expect(reservations([weekly], DateTime(2026, 10, 12)), {
        'sneakers': {'2026-10-18'},
      });
    });

    test('holds every day of a range and ignores plans without items', () {
      final trip = plan(
        't',
        start: DateTime(2026, 10, 9),
        end: sunday,
        topId: 'polo',
        bottomId: 'chinos',
      );
      final picksAll = plan('p', start: DateTime(2026, 10, 8));
      final held = reservations([trip, picksAll], DateTime(2026, 10, 5));
      expect(held.keys, unorderedEquals(['polo', 'chinos']));
      expect(held['polo'], {'2026-10-09', '2026-10-10', '2026-10-11'});
    });

    test('ignores past plans and skipped days', () {
      final past = plan('p', start: DateTime(2026, 10, 1), topId: 'polo');
      final skipped = plan(
        's',
        start: sunday,
        topId: 'shirt',
        skipDates: const ['2026-10-11'],
      );
      expect(reservations([past, skipped], DateTime(2026, 10, 5)), isEmpty);
    });

    test('merges days when two plans hold the same item', () {
      final a = plan('a', start: DateTime(2026, 10, 9), shoesId: 'boots');
      final b = plan('b', start: sunday, shoesId: 'boots');
      expect(reservations([a, b], DateTime(2026, 10, 5)), {
        'boots': {'2026-10-09', '2026-10-11'},
      });
    });
  });

  test('chosenClothes lists only chosen clothing slots', () {
    expect(plan('a', topId: 't', fragranceId: 'f').chosenClothes, {
      ClothingCategory.top: 't',
    });
  });
}
