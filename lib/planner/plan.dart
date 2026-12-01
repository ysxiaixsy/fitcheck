import 'dart:convert';

import '../outfits/outfit_picker.dart';
import '../wardrobe/wardrobe_models.dart';

class PlanFailure implements Exception {
  const PlanFailure(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Time of day a plan covers. Order is the display order on a day.
enum PlanPeriod {
  allDay('All day'),
  morning('Morning'),
  afternoon('Afternoon'),
  evening('Evening');

  const PlanPeriod(this.label);
  final String label;

  /// The part of the day [time] falls in (local time): Morning until 11:59,
  /// Afternoon 12:00–16:59, Evening from 17:00.
  static PlanPeriod at(DateTime time) => time.hour < 12
      ? PlanPeriod.morning
      : time.hour < 17
      ? PlanPeriod.afternoon
      : PlanPeriod.evening;
}

enum PlanRepeat { once, weekly }

/// Longest plan, counting both the first and the last day.
const maxPlanDays = 14;
const maxPlanSkipDates = 366;

final _dateKeyPattern = RegExp(r'^\d{4}-\d{2}-\d{2}$');

/// Parses a canonical `YYYY-MM-DD` key into a local calendar date.
DateTime parseDateKey(String key) {
  if (!_dateKeyPattern.hasMatch(key)) {
    throw const PlanFailure('This plan has an invalid date.');
  }
  final date = DateTime(
    int.parse(key.substring(0, 4)),
    int.parse(key.substring(5, 7)),
    int.parse(key.substring(8, 10)),
  );
  if (outfitDateKey(date) != key) {
    throw const PlanFailure('This plan has an invalid date.');
  }
  return date;
}

/// Whole calendar days from [from] to [to], ignoring daylight-saving shifts.
int daysBetween(DateTime from, DateTime to) => DateTime.utc(
  to.year,
  to.month,
  to.day,
).difference(DateTime.utc(from.year, from.month, from.day)).inDays;

DateTime addDays(DateTime date, int days) =>
    DateTime(date.year, date.month, date.day + days);

bool _validId(String id) =>
    id.isNotEmpty &&
    id != '.' &&
    id != '..' &&
    !id.contains('/') &&
    utf8.encode(id).length <= 1500;

/// What the user chose in the Edit plan sheet. A null item means
/// "Let FitCheck pick".
class PlanDraft {
  PlanDraft({
    required this.occasionId,
    required DateTime startDate,
    DateTime? endDate,
    this.period = PlanPeriod.allDay,
    this.repeat = PlanRepeat.once,
    Iterable<int> weekdays = const [],
    DateTime? repeatUntil,
    this.topId,
    this.bottomId,
    this.shoesId,
    this.fragranceId,
    Iterable<String> skipDates = const [],
  }) : startDate = _day(startDate),
       endDate = _day(endDate ?? startDate),
       repeatUntil = repeatUntil == null ? null : _day(repeatUntil),
       weekdays = List.unmodifiable(weekdays.toSet().toList()..sort()),
       skipDates = Set.unmodifiable(skipDates);

  static DateTime _day(DateTime date) =>
      DateTime(date.year, date.month, date.day);

  /// [Occasion.anyId] for a plan without an occasion.
  final String occasionId;
  final DateTime startDate, endDate;
  final PlanPeriod period;
  final PlanRepeat repeat;

  /// Dart weekdays (Monday = 1), sorted. Empty for a one-time plan.
  final List<int> weekdays;
  final DateTime? repeatUntil;
  final String? topId, bottomId, shoesId, fragranceId;

  /// `YYYY-MM-DD` keys removed with "Only this day".
  final Set<String> skipDates;

  String get startKey => outfitDateKey(startDate);
  String get endKey => outfitDateKey(endDate);
  String? get repeatUntilKey =>
      repeatUntil == null ? null : outfitDateKey(repeatUntil!);

  /// The chosen clothing item per category; FitCheck picks the rest.
  Map<ClothingCategory, String> get chosenClothes => {
    ClothingCategory.top: ?topId,
    ClothingCategory.bottom: ?bottomId,
    ClothingCategory.shoes: ?shoesId,
  };

  /// Checks the plan's own rules. With [occasions] or [items], also checks
  /// that the occasion exists ([Occasion.anyId] always does) and that each
  /// chosen item is in its category.
  void validate({
    Iterable<Occasion>? occasions,
    Iterable<ClothingItem>? items,
  }) {
    if (!_validId(occasionId)) {
      throw const PlanFailure('Choose an occasion.');
    }
    if (occasions != null &&
        occasionId != Occasion.anyId &&
        !occasions.any((o) => o.id == occasionId)) {
      throw const PlanFailure('Choose an occasion.');
    }
    for (final date in [startDate, endDate, ?repeatUntil]) {
      if (date.year < 1 || date.year > 9999) {
        throw const PlanFailure('This plan has an invalid date.');
      }
    }
    final length = daysBetween(startDate, endDate);
    if (length < 0) {
      throw const PlanFailure('The end date must be on or after the start.');
    }
    if (length >= maxPlanDays) {
      throw const PlanFailure('A plan can cover up to 14 days.');
    }
    switch (repeat) {
      case PlanRepeat.once:
        if (weekdays.isNotEmpty || repeatUntil != null) {
          throw const PlanFailure('A one-time plan can’t repeat.');
        }
      case PlanRepeat.weekly:
        if (length != 0) {
          throw const PlanFailure('Plans longer than one day can’t repeat.');
        }
        if (weekdays.isEmpty ||
            weekdays.any((day) => day < DateTime.monday || day > 7)) {
          throw const PlanFailure('Choose the days this plan repeats.');
        }
        if (!weekdays.contains(startDate.weekday)) {
          throw const PlanFailure(
            'A repeating plan must include the weekday it starts on.',
          );
        }
        if (repeatUntil != null && repeatUntil!.isBefore(startDate)) {
          throw const PlanFailure('“Until” must be on or after the start.');
        }
    }
    for (final id in [topId, bottomId, shoesId, fragranceId]) {
      if (id != null && !_validId(id)) {
        throw const PlanFailure('This plan contains an invalid item.');
      }
    }
    if (skipDates.length > maxPlanSkipDates) {
      throw const PlanFailure('This plan has too many removed days.');
    }
    for (final key in skipDates) {
      parseDateKey(key);
    }
    if (items != null) {
      final byId = {for (final item in items) item.id: item};
      for (final entry in chosenClothes.entries) {
        final item = byId[entry.value];
        if (item == null) {
          throw const PlanFailure('This item was removed. Choose another.');
        }
        if (item.category != entry.key) {
          throw PlanFailure(
            'Choose a ${entry.key.label.toLowerCase()} for the '
            '${entry.key.label.toLowerCase()} slot.',
          );
        }
      }
    }
  }

  /// Plan fields as stored, without `createdAt` (the repository sets it).
  Map<String, Object?> toMap() => {
    'occasionId': occasionId,
    'startDate': startKey,
    'endDate': endKey,
    'period': period.name,
    'repeat': repeat.name,
    'weekdays': weekdays,
    'repeatUntil': repeatUntilKey,
    'topId': topId,
    'bottomId': bottomId,
    'shoesId': shoesId,
    'fragranceId': fragranceId,
    'skipDates': skipDates.toList()..sort(),
  };

  PlanDraft copyWith({
    String? occasionId,
    DateTime? startDate,
    DateTime? endDate,
    PlanPeriod? period,
    PlanRepeat? repeat,
    Iterable<int>? weekdays,
    DateTime? Function()? repeatUntil,
    String? Function()? topId,
    String? Function()? bottomId,
    String? Function()? shoesId,
    String? Function()? fragranceId,
    Iterable<String>? skipDates,
  }) => PlanDraft(
    occasionId: occasionId ?? this.occasionId,
    startDate: startDate ?? this.startDate,
    endDate: endDate ?? this.endDate,
    period: period ?? this.period,
    repeat: repeat ?? this.repeat,
    weekdays: weekdays ?? this.weekdays,
    repeatUntil: repeatUntil == null ? this.repeatUntil : repeatUntil(),
    topId: topId == null ? this.topId : topId(),
    bottomId: bottomId == null ? this.bottomId : bottomId(),
    shoesId: shoesId == null ? this.shoesId : shoesId(),
    fragranceId: fragranceId == null ? this.fragranceId : fragranceId(),
    skipDates: skipDates ?? this.skipDates,
  );
}

/// A saved plan: `users/{uid}/plans/{id}`.
class Plan extends PlanDraft {
  Plan({
    required this.id,
    required super.occasionId,
    required super.startDate,
    super.endDate,
    super.period,
    super.repeat,
    super.weekdays,
    super.repeatUntil,
    super.topId,
    super.bottomId,
    super.shoesId,
    super.fragranceId,
    super.skipDates,
    this.createdAt,
  });

  factory Plan.fromDraft(String id, PlanDraft draft, {DateTime? createdAt}) =>
      Plan(
        id: id,
        occasionId: draft.occasionId,
        startDate: draft.startDate,
        endDate: draft.endDate,
        period: draft.period,
        repeat: draft.repeat,
        weekdays: draft.weekdays,
        repeatUntil: draft.repeatUntil,
        topId: draft.topId,
        bottomId: draft.bottomId,
        shoesId: draft.shoesId,
        fragranceId: draft.fragranceId,
        skipDates: draft.skipDates,
        createdAt: createdAt,
      );

  /// Reads a stored plan. [createdAt] is converted by the caller because its
  /// storage type belongs to the database.
  factory Plan.fromMap(
    String id,
    Map<String, dynamic> data, {
    DateTime? createdAt,
  }) {
    T field<T>(String name) {
      final value = data[name];
      if (value is! T) {
        throw const PlanFailure('A saved plan could not be read.');
      }
      return value;
    }

    DateTime? optionalDate(String name) {
      final value = field<String?>(name);
      return value == null ? null : parseDateKey(value);
    }

    try {
      final plan = Plan(
        id: id,
        occasionId: field<String>('occasionId'),
        startDate: parseDateKey(field<String>('startDate')),
        endDate: parseDateKey(field<String>('endDate')),
        period: PlanPeriod.values.byName(field<String>('period')),
        repeat: PlanRepeat.values.byName(field<String>('repeat')),
        weekdays: [
          for (final day in field<List<dynamic>>('weekdays'))
            (day as num).toInt(),
        ],
        repeatUntil: optionalDate('repeatUntil'),
        topId: field<String?>('topId'),
        bottomId: field<String?>('bottomId'),
        shoesId: field<String?>('shoesId'),
        fragranceId: field<String?>('fragranceId'),
        skipDates: [
          for (final day in field<List<dynamic>>('skipDates')) day as String,
        ],
        createdAt: createdAt,
      )..validate();
      return plan;
    } on PlanFailure {
      rethrow;
    } catch (_) {
      throw const PlanFailure('A saved plan could not be read.');
    }
  }

  final String id;
  final DateTime? createdAt;
}
