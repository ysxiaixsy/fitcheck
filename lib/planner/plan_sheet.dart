import 'package:flutter/material.dart';

import '../fragrance/fragrance.dart';
import '../fragrance/fragrance_store.dart';
import '../fragrance/today_fragrance.dart';
import '../theme/fitcheck_theme.dart';
import '../today/outfit_card.dart';
import '../wardrobe/add_item_screen.dart';
import '../wardrobe/wardrobe_models.dart';
import '../wardrobe/wardrobe_screen.dart';
import '../wardrobe/wardrobe_store.dart';
import '../widgets/common.dart';
import 'plan.dart';
import 'plan_schedule.dart';
import 'plan_store.dart';
import 'plan_text.dart';

/// What the Edit plan sheet saved; the caller confirms it to the user.
class PlanSaved {
  const PlanSaved({required this.draft, required this.isNew});
  final PlanDraft draft;
  final bool isNew;
}

/// Opens the Edit plan sheet for [date], or for [plan] when editing.
/// Returns null when the sheet closes without saving.
Future<PlanSaved?> showPlanSheet(
  BuildContext context, {
  required PlanStore plans,
  required WardrobeStore wardrobe,
  FragranceStore? fragrances,
  required DateTime date,
  required DateTime today,
  Plan? plan,
}) => showModalBottomSheet<PlanSaved>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  enableDrag: false,
  builder: (_) => PlanSheet(
    plans: plans,
    wardrobe: wardrobe,
    fragrances: fragrances,
    date: date,
    today: today,
    plan: plan,
  ),
);

enum _RepeatMode { once, weekly, custom }

/// A plan slot: a clothing category, or null for the fragrance.
typedef _Slot = ClothingCategory?;
const _slots = <_Slot>[...ClothingCategory.values, null];

class PlanSheet extends StatefulWidget {
  const PlanSheet({
    super.key,
    required this.plans,
    required this.wardrobe,
    required this.date,
    required this.today,
    this.fragrances,
    this.plan,
  });
  final PlanStore plans;
  final WardrobeStore wardrobe;
  final FragranceStore? fragrances;
  final DateTime date, today;
  final Plan? plan;

  @override
  State<PlanSheet> createState() => _PlanSheetState();
}

class _PlanSheetState extends State<PlanSheet> {
  String? _occasionId;
  PlanPeriod _period = PlanPeriod.allDay;
  late DateTime _start, _end;
  _RepeatMode _repeat = _RepeatMode.once;
  final _customDays = <int>{};
  DateTime? _until;
  final _chosen = <_Slot, String?>{};
  late final String _initial;
  bool _saving = false;
  String? _timeError, _repeatError, _saveError;

  @override
  void initState() {
    super.initState();
    final plan = widget.plan;
    _start = dateOnly(widget.date);
    _end = _start;
    if (plan != null) {
      // No occasion ("Any") or a removed one: no chip is chosen.
      final occasionId = plan.occasionId;
      if (widget.wardrobe.occasions.any((o) => o.id == occasionId)) {
        _occasionId = occasionId;
      }
      _period = plan.period;
      _start = plan.startDate;
      _end = plan.endDate;
      if (plan.repeat == PlanRepeat.weekly) {
        _repeat =
            plan.weekdays.length == 1 &&
                plan.weekdays.single == plan.startDate.weekday &&
                plan.repeatUntil == null
            ? _RepeatMode.weekly
            : _RepeatMode.custom;
        _customDays.addAll(plan.weekdays);
        _until = plan.repeatUntil;
      }
      // A removed wardrobe item falls back to "Let FitCheck pick".
      final items = {for (final item in widget.wardrobe.items) item.id: item};
      for (final entry in plan.chosenClothes.entries) {
        if (items[entry.value]?.category == entry.key) {
          _chosen[entry.key] = entry.value;
        }
      }
      final fragranceId = plan.fragranceId;
      if (fragranceId != null &&
          (widget.fragrances?.items.any((f) => f.id == fragranceId) ?? false)) {
        _chosen[null] = fragranceId;
      }
    }
    _initial = _draft().toMap().toString();
  }

  bool get _multiDay => _end != _start;
  bool get _dirty => _draft().toMap().toString() != _initial;

  PlanDraft _draft() {
    final repeat = _multiDay ? _RepeatMode.once : _repeat;
    return PlanDraft(
      occasionId: _occasionId ?? Occasion.anyId,
      startDate: _start,
      endDate: _end,
      period: _period,
      repeat: repeat == _RepeatMode.once ? PlanRepeat.once : PlanRepeat.weekly,
      weekdays: switch (repeat) {
        _RepeatMode.once => const [],
        _RepeatMode.weekly => [_start.weekday],
        _RepeatMode.custom => {..._customDays, _start.weekday},
      },
      repeatUntil: repeat == _RepeatMode.custom ? _until : null,
      topId: _chosen[ClothingCategory.top],
      bottomId: _chosen[ClothingCategory.bottom],
      shoesId: _chosen[ClothingCategory.shoes],
      fragranceId: _chosen[null],
      skipDates: widget.plan?.skipDates ?? const {},
    );
  }

  void _change(VoidCallback update) => setState(() {
    update();
    _timeError = null;
    _repeatError = null;
    _saveError = null;
  });

  Future<DateTime?> _pickDate(
    DateTime initial,
    DateTime first,
    DateTime last,
    String help,
  ) => showDatePicker(
    context: context,
    initialDate: initial,
    firstDate: first,
    lastDate: last,
    helpText: help,
  );

  Future<void> _pickStart() async {
    final today = dateOnly(widget.today);
    final first = _start.isBefore(today) ? _start : today;
    final picked = await _pickDate(
      _start,
      first,
      addDays(today, 365 * 5),
      'Starts',
    );
    if (picked == null || !mounted) return;
    _change(() {
      final length = daysBetween(_start, _end);
      _start = dateOnly(picked);
      _end = addDays(_start, length);
      if (_until != null && _until!.isBefore(_start)) _until = null;
    });
  }

  Future<void> _pickEnd() async {
    final picked = await _pickDate(
      _end,
      _start,
      addDays(_start, maxPlanDays - 1),
      'Ends',
    );
    if (picked != null && mounted) _change(() => _end = dateOnly(picked));
  }

  Future<void> _pickUntil() async {
    final picked = await _pickDate(
      _until ?? addDays(_start, 28),
      _start,
      addDays(_start, 365 * 5),
      'Repeat until',
    );
    if (picked != null && mounted) _change(() => _until = dateOnly(picked));
  }

  Future<void> _newOccasion() async {
    final value = await showModalBottomSheet<Occasion>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => NewOccasionSheet(repository: widget.wardrobe.repository),
    );
    if (value != null && mounted) _change(() => _occasionId = value.id);
  }

  Future<void> _pickSlot(_Slot slot) async {
    final choice = await showModalBottomSheet<_SlotChoice>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _SlotPickerSheet(
        slot: slot,
        occasionId: _occasionId,
        wardrobe: widget.wardrobe,
        fragrances: widget.fragrances?.items ?? const [],
        selectedId: _chosen[slot],
      ),
    );
    if (choice != null && mounted) _change(() => _chosen[slot] = choice.id);
  }

  Future<void> _close() => Navigator.maybePop(context);

  Future<void> _confirmDiscard() async {
    final discard = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Discard this plan?'),
        content: const Text('Your changes to this plan won’t be saved.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep editing'),
          ),
          TextButton(
            key: const Key('discard-plan'),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Discard'),
          ),
        ],
      ),
    );
    if (discard == true && mounted) Navigator.pop(context);
  }

  Future<void> _save() async {
    if (_saving) return;
    final occasions = widget.wardrobe.occasions;
    final draft = _draft();
    try {
      draft.validate(occasions: occasions);
    } on PlanFailure catch (error) {
      setState(() => _repeatError = error.message);
      return;
    }
    final conflict = conflicts(
      widget.plans.plans,
      draft,
      candidateId: widget.plan?.id,
    );
    if (conflict != null) {
      final other = conflict.plan;
      final name = planOccasionName(occasions, other.occasionId);
      setState(
        () => _timeError =
            'You already have a ${name == null ? '' : '$name '}'
            'plan on ${shortDate(conflict.date)} (${other.period.label}). '
            'Change the time of day or edit that plan.',
      );
      return;
    }
    setState(() {
      _saving = true;
      _saveError = null;
    });
    try {
      final plan = widget.plan;
      if (plan == null) {
        await widget.plans.create(draft);
      } else {
        await widget.plans.update(plan.id, draft);
      }
      if (mounted) {
        Navigator.pop(context, PlanSaved(draft: draft, isNew: plan == null));
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _saveError =
              'Couldn’t save your plan. Check your connection and try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  String _slotValue(_Slot slot) {
    final id = _chosen[slot];
    if (id == null) return 'Let FitCheck pick';
    if (slot == null) {
      return widget.fragrances?.items
              .where((f) => f.id == id)
              .firstOrNull
              ?.name ??
          'Let FitCheck pick';
    }
    final item = widget.wardrobe.items.where((i) => i.id == id).firstOrNull;
    return item == null
        ? 'Let FitCheck pick'
        : '${item.name} · ${item.colorName}';
  }

  @override
  Widget build(BuildContext context) {
    final c = FitCheckColors.of(context), text = Theme.of(context).textTheme;
    final weekday = weekdayLong(_start.weekday);
    final repeatEnabled = !_saving && !_multiDay;
    return PopScope(
      canPop: !_saving && !_dirty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_saving) _confirmDiscard();
      },
      child: SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * .92,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpace.lg,
                  AppSpace.md,
                  AppSpace.sm,
                  AppSpace.sm,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Semantics(
                            header: true,
                            child: Text(
                              widget.plan == null ? 'New plan' : 'Edit plan',
                              style: text.titleLarge,
                            ),
                          ),
                          Text(
                            fullDate(widget.date),
                            style: text.bodySmall?.copyWith(color: c.secondary),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Close plan',
                      onPressed: _saving ? null : _close,
                      icon: AppSvg('close', color: c.primary),
                    ),
                  ],
                ),
              ),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpace.lg,
                    0,
                    AppSpace.lg,
                    AppSpace.lg,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _Section('Occasion (optional)'),
                      Text(
                        'Leave empty to pick from all your clothes. Tap the '
                        'chosen occasion again to clear it.',
                        style: text.bodySmall?.copyWith(color: c.secondary),
                      ),
                      const SizedBox(height: AppSpace.sm),
                      Wrap(
                        spacing: AppSpace.sm,
                        runSpacing: AppSpace.sm,
                        children: [
                          for (final occasion in widget.wardrobe.occasions)
                            AppChoice(
                              label: occasion.name,
                              selected: _occasionId == occasion.id,
                              onPressed: _saving
                                  ? null
                                  : () => _change(
                                      () => _occasionId =
                                          _occasionId == occasion.id
                                          ? null
                                          : occasion.id,
                                    ),
                            ),
                          OutlinedButton(
                            onPressed: _saving ? null : _newOccasion,
                            child: const Text('+ New'),
                          ),
                        ],
                      ),
                      _Section('Time of day'),
                      AppSegments<PlanPeriod>(
                        options: [
                          for (final value in PlanPeriod.values)
                            (value, value.label),
                        ],
                        value: _period,
                        onChanged: _saving
                            ? null
                            : (value) => _change(() => _period = value),
                      ),
                      if (_timeError != null) _FieldError(_timeError!),
                      _Section('Dates'),
                      PlanOptionRow(
                        key: const Key('plan-starts'),
                        label: 'Starts',
                        value: shortDate(_start),
                        onTap: _saving ? null : _pickStart,
                      ),
                      const SizedBox(height: AppSpace.sm),
                      PlanOptionRow(
                        key: const Key('plan-ends'),
                        label: 'Ends',
                        value: shortDate(_end),
                        onTap: _saving ? null : _pickEnd,
                      ),
                      _Section('Repeat'),
                      AppSegments<_RepeatMode>(
                        options: [
                          (_RepeatMode.once, 'Once'),
                          (_RepeatMode.weekly, 'Every $weekday'),
                          (_RepeatMode.custom, 'Custom'),
                        ],
                        value: _multiDay ? _RepeatMode.once : _repeat,
                        onChanged: repeatEnabled
                            ? (value) => _change(() {
                                _repeat = value;
                                if (value == _RepeatMode.custom) {
                                  _customDays.add(_start.weekday);
                                }
                              })
                            : null,
                      ),
                      if (_multiDay)
                        Padding(
                          padding: const EdgeInsets.only(top: AppSpace.xs),
                          child: Text(
                            'Plans longer than one day can’t repeat.',
                            style: text.bodySmall?.copyWith(color: c.secondary),
                          ),
                        ),
                      if (!_multiDay && _repeat == _RepeatMode.custom) ...[
                        const SizedBox(height: AppSpace.md),
                        Wrap(
                          spacing: AppSpace.sm,
                          runSpacing: AppSpace.sm,
                          children: [
                            for (var day = 1; day <= 7; day++)
                              AppChoice(
                                label: weekdayShort(day),
                                selected:
                                    day == _start.weekday ||
                                    _customDays.contains(day),
                                // The start day always repeats.
                                onPressed: _saving || day == _start.weekday
                                    ? null
                                    : () => _change(() {
                                        if (!_customDays.add(day)) {
                                          _customDays.remove(day);
                                        }
                                      }),
                              ),
                          ],
                        ),
                        const SizedBox(height: AppSpace.sm),
                        PlanOptionRow(
                          key: const Key('plan-until'),
                          label: 'Until (optional)',
                          value: _until == null
                              ? 'No end date'
                              : shortDate(_until!),
                          onTap: _saving ? null : _pickUntil,
                        ),
                        if (_until != null)
                          Align(
                            alignment: Alignment.centerLeft,
                            child: TextButton(
                              onPressed: _saving
                                  ? null
                                  : () => _change(() => _until = null),
                              child: const Text('Remove end date'),
                            ),
                          ),
                      ],
                      if (_repeatError != null) _FieldError(_repeatError!),
                      _Section('Clothes and fragrance'),
                      for (final slot in _slots) ...[
                        PlanOptionRow(
                          key: Key('plan-slot-${slotNoun(slot)}'),
                          label: slot?.label ?? 'Fragrance',
                          value: _slotValue(slot),
                          onTap: _saving ? null : () => _pickSlot(slot),
                        ),
                        const SizedBox(height: AppSpace.sm),
                      ],
                      Text(
                        'Chosen clothes are saved for this plan. FitCheck '
                        'won’t suggest them in the 7 days before.',
                        style: text.bodySmall?.copyWith(color: c.secondary),
                      ),
                    ],
                  ),
                ),
              ),
              DecoratedBox(
                decoration: BoxDecoration(
                  color: c.surface,
                  border: Border(top: BorderSide(color: c.border)),
                ),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpace.lg,
                    AppSpace.md,
                    AppSpace.lg,
                    AppSpace.lg,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (_saveError != null) ...[
                        InlineMessage(_saveError!, isError: true),
                        const SizedBox(height: AppSpace.sm),
                      ],
                      FilledButton(
                        key: const Key('save-plan'),
                        onPressed: _saving ? null : _save,
                        child: Text(_saving ? 'Saving…' : 'Save plan'),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section(this.label);
  final String label;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: AppSpace.lg, bottom: AppSpace.sm),
    child: Semantics(
      header: true,
      child: Text(label, style: Theme.of(context).textTheme.labelLarge),
    ),
  );
}

class _FieldError extends StatelessWidget {
  const _FieldError(this.message);
  final String message;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: AppSpace.sm),
    child: InlineMessage(message, isError: true),
  );
}

/// A full-width row that shows a label and its current value and opens a
/// picker. At least 48 px tall.
class PlanOptionRow extends StatelessWidget {
  const PlanOptionRow({
    super.key,
    required this.label,
    required this.value,
    required this.onTap,
  });
  final String label, value;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = FitCheckColors.of(context), text = Theme.of(context).textTheme;
    return Semantics(
      button: true,
      enabled: onTap != null,
      label: '$label: $value',
      onTap: onTap,
      excludeSemantics: true,
      child: Material(
        color: c.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.md),
          side: BorderSide(color: c.border),
        ),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(AppRadius.md),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: AppSize.touch),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpace.md,
                vertical: AppSpace.sm,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          label,
                          style: text.bodySmall?.copyWith(color: c.secondary),
                        ),
                        Text(
                          value,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: text.labelLarge,
                        ),
                      ],
                    ),
                  ),
                  AppSvg('next', color: c.secondary, size: AppSize.iconMedium),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SlotChoice {
  const _SlotChoice(this.id);
  final String? id;
}

/// "Let FitCheck pick", then every item of the slot's category that fits the
/// plan's occasion (all of them without one), in any laundry status. The
/// current choice is selected.
class _SlotPickerSheet extends StatefulWidget {
  const _SlotPickerSheet({
    required this.slot,
    required this.occasionId,
    required this.wardrobe,
    required this.fragrances,
    required this.selectedId,
  });
  final _Slot slot;
  final String? occasionId;
  final WardrobeStore wardrobe;
  final List<Fragrance> fragrances;
  final String? selectedId;

  @override
  State<_SlotPickerSheet> createState() => _SlotPickerSheetState();
}

class _SlotPickerSheetState extends State<_SlotPickerSheet> {
  late String? _selected = widget.selectedId;

  @override
  Widget build(BuildContext context) {
    final c = FitCheckColors.of(context), text = Theme.of(context).textTheme;
    final slot = widget.slot;
    final noun = slotNoun(slot);
    final clothes = slot == null
        ? const <ClothingItem>[]
        : [
            for (final item in widget.wardrobe.items)
              if (item.category == slot &&
                  (item.id == widget.selectedId ||
                      widget.occasionId == null ||
                      item.fitsOccasion(widget.occasionId!)))
                item,
          ];
    final occasion = widget.occasionId == null
        ? null
        : occasionName(widget.wardrobe.occasions, widget.occasionId!);
    final rows = <Widget>[
      _PickerRow(
        key: const Key('slot-option-pick'),
        selected: _selected == null,
        title: 'Let FitCheck pick',
        subtitle: 'FitCheck picks on the day',
        leading: AppSvg('outfit_sparkles', color: c.accent),
        onTap: () => setState(() => _selected = null),
      ),
      for (final item in clothes)
        _PickerRow(
          key: ValueKey('slot-option-${item.id}'),
          selected: _selected == item.id,
          title: item.name,
          subtitle: item.colorName,
          semanticsLabel:
              '${item.name}, ${item.colorName}, ${item.laundryStatus.label}',
          badge: LaundryBadge(status: item.laundryStatus),
          leading: OutfitPieceImage(
            item: item,
            width: OutfitMetrics.optionImage,
            height: OutfitMetrics.optionImage,
            illustrationSize: OutfitMetrics.optionIllustration,
          ),
          onTap: () => setState(() => _selected = item.id),
        ),
      if (slot == null)
        for (final fragrance in widget.fragrances)
          _PickerRow(
            key: ValueKey('slot-option-${fragrance.id}'),
            selected: _selected == fragrance.id,
            title: fragrance.name,
            subtitle: fragrance.scentNotes,
            leading: FragranceImage(
              fragrance: fragrance,
              size: FragranceMetrics.optionImage,
            ),
            onTap: () => setState(() => _selected = fragrance.id),
          ),
    ];
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * .9,
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpace.lg,
            AppSpace.md,
            AppSpace.lg,
            AppSpace.xxl,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Choose ${slot == ClothingCategory.shoes ? noun : 'a $noun'}',
                          style: text.titleLarge,
                        ),
                        if (slot != null && occasion != null)
                          Text(
                            '${slot.plural} for $occasion.',
                            style: text.bodySmall?.copyWith(color: c.secondary),
                          ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    onPressed: () => Navigator.pop(context),
                    icon: AppSvg('close', color: c.primary),
                  ),
                ],
              ),
              const SizedBox(height: AppSpace.md),
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: rows.length,
                  separatorBuilder: (_, _) =>
                      const SizedBox(height: AppSpace.sm),
                  itemBuilder: (_, index) => rows[index],
                ),
              ),
              const SizedBox(height: AppSpace.md),
              FilledButton(
                key: const Key('confirm-slot'),
                onPressed: () => Navigator.pop(context, _SlotChoice(_selected)),
                child: Text(
                  _selected == null ? 'Let FitCheck pick' : useSlotLabel(slot),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// An option row: border and a check mark when selected, never color alone.
class _PickerRow extends StatelessWidget {
  const _PickerRow({
    super.key,
    required this.selected,
    required this.title,
    required this.leading,
    required this.onTap,
    this.subtitle,
    this.badge,
    this.semanticsLabel,
  });
  final bool selected;
  final String title;
  final String? subtitle, semanticsLabel;
  final Widget leading;
  final Widget? badge;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = FitCheckColors.of(context), text = Theme.of(context).textTheme;
    return Semantics(
      button: true,
      selected: selected,
      onTap: onTap,
      excludeSemantics: true,
      label: semanticsLabel ?? [title, ?subtitle].join(', '),
      child: Material(
        color: selected ? c.accentSubtle : c.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.md),
          side: BorderSide(
            color: selected ? c.accent : c.border,
            width: selected ? AppSize.focus : AppSize.stroke,
          ),
        ),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(AppRadius.md),
          child: Padding(
            padding: const EdgeInsets.all(AppSpace.md),
            child: Row(
              children: [
                leading,
                const SizedBox(width: AppSpace.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: text.labelLarge,
                      ),
                      if (subtitle != null)
                        Text(
                          subtitle!,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: text.bodySmall?.copyWith(color: c.secondary),
                        ),
                      if (badge != null) ...[
                        const SizedBox(height: AppSpace.xs),
                        badge!,
                      ],
                    ],
                  ),
                ),
                if (selected) ...[
                  const SizedBox(width: AppSpace.sm),
                  AppSvg('outfit_selected_check', color: c.accent),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
