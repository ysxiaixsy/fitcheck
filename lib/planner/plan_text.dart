import '../wardrobe/wardrobe_models.dart';
import 'plan.dart';

const _weekdayLong = [
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
  'Sunday',
];
const _weekdayShort = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _monthLong = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];
const _monthShort = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

String weekdayLong(int weekday) => _weekdayLong[weekday - 1];
String weekdayShort(int weekday) => _weekdayShort[weekday - 1];

/// "Sunday, October 11"
String fullDate(DateTime date) =>
    '${weekdayLong(date.weekday)}, ${_monthLong[date.month - 1]} ${date.day}';

/// "Sun, Oct 11"
String shortDate(DateTime date) =>
    '${weekdayShort(date.weekday)}, ${monthDay(date)}';

/// "Oct 11"
String monthDay(DateTime date) => '${_monthShort[date.month - 1]} ${date.day}';

/// A plan's occasion name; null for a plan without one ([Occasion.anyId]) or
/// whose occasion was removed.
String? planOccasionName(Iterable<Occasion> occasions, String id) =>
    id == Occasion.anyId
    ? null
    : occasions.where((occasion) => occasion.id == id).firstOrNull?.name;

/// A plan's occasion name, or "Plan" when it has none.
String occasionName(Iterable<Occasion> occasions, String id) =>
    planOccasionName(occasions, id) ?? 'Plan';

/// "Church · Morning", or "Plan · Morning" without an occasion.
String planTitle(PlanDraft plan, Iterable<Occasion> occasions) =>
    '${occasionName(occasions, plan.occasionId)} · ${plan.period.label}';

/// "Every Sunday" or "Every Mon, Wed, Fri", without the end date.
String repeatDays(List<int> weekdays) => weekdays.length == 1
    ? 'Every ${weekdayLong(weekdays.single)}'
    : 'Every ${weekdays.map(weekdayShort).join(', ')}';

/// The plan's rule in words: "Once", "Oct 9 – Oct 11", "Every Sunday",
/// "Every Mon, Wed, Fri until Dec 20".
String planRule(PlanDraft plan) {
  switch (plan.repeat) {
    case PlanRepeat.once:
      return plan.startDate == plan.endDate
          ? 'Once'
          : '${monthDay(plan.startDate)} – ${monthDay(plan.endDate)}';
    case PlanRepeat.weekly:
      final until = plan.repeatUntil;
      final days = repeatDays(plan.weekdays);
      return until == null ? days : '$days until ${monthDay(until)}';
  }
}

/// The confirmation after saving a new plan: "Plan saved for Sun, Oct 11.",
/// "Plan saved for Oct 9 – Oct 11.", or "Plan saved. Repeats every Sunday."
String planSavedMessage(PlanDraft plan) {
  if (plan.repeat == PlanRepeat.weekly) {
    final days = repeatDays(plan.weekdays);
    return 'Plan saved. Repeats ${days[0].toLowerCase()}${days.substring(1)}.';
  }
  return plan.startDate == plan.endDate
      ? 'Plan saved for ${shortDate(plan.startDate)}.'
      : 'Plan saved for ${planRule(plan)}.';
}

/// "a top", "a bottom", "shoes", "a fragrance"
String slotNoun(ClothingCategory? category) => switch (category) {
  ClothingCategory.top => 'top',
  ClothingCategory.bottom => 'bottom',
  ClothingCategory.shoes => 'shoes',
  null => 'fragrance',
};

/// The confirm label of a slot's picker: "Use this top", "Use these shoes".
String useSlotLabel(ClothingCategory? category) =>
    category == ClothingCategory.shoes
    ? 'Use these shoes'
    : 'Use this ${slotNoun(category)}';
