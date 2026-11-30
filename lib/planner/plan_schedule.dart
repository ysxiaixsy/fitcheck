import '../outfits/outfit_picker.dart';
import 'plan.dart';

/// Days a reservation holds its items before the plan's next day.
const reservationWindowDays = 7;

/// Days after a candidate's start that [conflicts] checks.
const conflictHorizonDays = 365;

/// True when [plan] covers the calendar day of [day].
bool occursOn(PlanDraft plan, DateTime day) {
  final key = outfitDateKey(day);
  if (plan.skipDates.contains(key)) return false;
  switch (plan.repeat) {
    case PlanRepeat.once:
      return key.compareTo(plan.startKey) >= 0 &&
          key.compareTo(plan.endKey) <= 0;
    case PlanRepeat.weekly:
      final until = plan.repeatUntilKey;
      return key.compareTo(plan.startKey) >= 0 &&
          (until == null || key.compareTo(until) <= 0) &&
          plan.weekdays.contains(day.weekday);
  }
}

/// Plans that occur on [day], in period order (All day first), then by
/// creation time and ID so the order never depends on storage order.
List<T> plansOn<T extends Plan>(Iterable<T> plans, DateTime day) =>
    plans.where((plan) => occursOn(plan, day)).toList()..sort(comparePlans);

int comparePlans(Plan a, Plan b) {
  final period = a.period.index.compareTo(b.period.index);
  if (period != 0) return period;
  final aCreated = a.createdAt, bCreated = b.createdAt;
  if (aCreated != null && bCreated != null) {
    final created = aCreated.compareTo(bCreated);
    if (created != 0) return created;
  }
  return a.id.compareTo(b.id);
}

/// The first day on or after [from] on which [plan] occurs, or null.
DateTime? nextOccurrence(PlanDraft plan, DateTime from) {
  var day = DateTime(from.year, from.month, from.day);
  if (day.isBefore(plan.startDate)) day = plan.startDate;
  final DateTime last;
  switch (plan.repeat) {
    case PlanRepeat.once:
      last = plan.endDate;
    case PlanRepeat.weekly:
      // Every skipped day can push the next one back by up to a week.
      final limit = addDays(day, 7 * (plan.skipDates.length + 1));
      final until = plan.repeatUntil;
      last = until != null && until.isBefore(limit) ? until : limit;
  }
  while (!day.isAfter(last)) {
    if (occursOn(plan, day)) return day;
    day = addDays(day, 1);
  }
  return null;
}

/// The days of the occurrence that starts at [day]: the remaining range of a
/// multi-day plan, or the single day of a one-day or repeating plan.
List<DateTime> occurrenceDays(PlanDraft plan, DateTime day) {
  if (plan.repeat == PlanRepeat.weekly) return [day];
  return [
    for (
      var date = plan.startDate;
      !date.isAfter(plan.endDate);
      date = addDays(date, 1)
    )
      if (occursOn(plan, date)) date,
  ];
}

class PlanConflict {
  const PlanConflict(this.date, this.plan);
  final DateTime date;
  final Plan plan;
}

/// The first day on which [candidate] overlaps another plan: both occur on
/// the same day and either is All day or both share a period. [candidateId]
/// excludes the plan being edited. Checks [conflictHorizonDays] days.
PlanConflict? conflicts(
  Iterable<Plan> plans,
  PlanDraft candidate, {
  String? candidateId,
}) {
  final others = [
    for (final plan in plans)
      if (plan.id != candidateId &&
          (plan.period == PlanPeriod.allDay ||
              candidate.period == PlanPeriod.allDay ||
              plan.period == candidate.period))
        plan,
  ]..sort(comparePlans);
  if (others.isEmpty) return null;
  for (var offset = 0; offset <= conflictHorizonDays; offset++) {
    final day = addDays(candidate.startDate, offset);
    if (candidate.repeat == PlanRepeat.once && day.isAfter(candidate.endDate)) {
      break;
    }
    if (!occursOn(candidate, day)) continue;
    for (final plan in others) {
      if (occursOn(plan, day)) return PlanConflict(day, plan);
    }
  }
  return null;
}

/// The first held day on or after [today] of each held item, for the
/// "Saved for" tag and the laundry notice.
Map<String, DateTime> heldDates(ItemReservations reservations, DateTime today) {
  final from = outfitDateKey(today);
  final result = <String, DateTime>{};
  for (final entry in reservations.entries) {
    final days = entry.value.where((day) => day.compareTo(from) >= 0).toList()
      ..sort();
    if (days.isNotEmpty) result[entry.key] = parseDateKey(days.first);
  }
  return result;
}

/// The plan Today shows at [now]: the period plan for the current part of the
/// day, else the next one later today, else the last one. An All-day plan is
/// used only when the day has no period plan.
Plan? currentPlan(List<Plan> dayPlans, DateTime now) {
  final periods = [
    for (final plan in dayPlans)
      if (plan.period != PlanPeriod.allDay) plan,
  ]..sort(comparePlans);
  if (periods.isEmpty) return dayPlans.firstOrNull;
  final current = PlanPeriod.at(now);
  return periods.where((plan) => plan.period == current).firstOrNull ??
      periods.where((plan) => plan.period.index > current.index).firstOrNull ??
      periods.last;
}

/// Holds each plan's chosen clothes for its next occurrence on or after
/// [today], once that day is within [reservationWindowDays] days. A repeating
/// plan holds its items only in the week before each of its days.
ItemReservations reservations(Iterable<PlanDraft> plans, DateTime today) {
  final day = DateTime(today.year, today.month, today.day);
  final result = <String, Set<String>>{};
  for (final plan in plans) {
    final chosen = plan.chosenClothes.values;
    if (chosen.isEmpty) continue;
    final next = nextOccurrence(plan, day);
    if (next == null || daysBetween(day, next) > reservationWindowDays) {
      continue;
    }
    final keys = occurrenceDays(plan, next).map(outfitDateKey);
    for (final id in chosen) {
      (result[id] ??= <String>{}).addAll(keys);
    }
  }
  return result;
}
