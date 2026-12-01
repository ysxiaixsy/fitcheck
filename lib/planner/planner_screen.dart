import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../fragrance/fragrance_store.dart';
import '../outfits/outfit_picker.dart';
import '../fragrance/today_fragrance.dart';
import '../theme/fitcheck_theme.dart';
import '../today/outfit_card.dart';
import '../wardrobe/wardrobe_models.dart';
import '../wardrobe/wardrobe_screen.dart';
import '../wardrobe/wardrobe_store.dart';
import '../widgets/common.dart';
import 'plan.dart';
import 'plan_sheet.dart';
import 'plan_store.dart';
import 'plan_text.dart';

class PlannerScreen extends StatefulWidget {
  const PlannerScreen({
    super.key,
    required this.plans,
    required this.wardrobe,
    this.fragrances,
    this.now,
  });
  final PlanStore plans;
  final WardrobeStore wardrobe;
  final FragranceStore? fragrances;
  final DateTime? now;
  @override
  State<PlannerScreen> createState() => _PlannerScreenState();
}

enum _DeleteChoice { onlyThisDay, every }

class _PlannerScreenState extends State<PlannerScreen> {
  late DateTime _selected, _month;
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _selected = dateOnly(widget.now ?? DateTime.now());
    _month = DateTime(_selected.year, _selected.month);
  }

  DateTime get _today => dateOnly(widget.now ?? DateTime.now());

  void _move(int offset) =>
      setState(() => _month = DateTime(_month.year, _month.month + offset));

  Future<void> _openSheet({Plan? plan}) async {
    setState(() => _error = null);
    final saved = await showPlanSheet(
      context,
      plans: widget.plans,
      wardrobe: widget.wardrobe,
      fragrances: widget.fragrances,
      date: _selected,
      today: _today,
      plan: plan,
    );
    if (saved == null || !mounted) return;
    showSaved(
      context,
      saved.isNew ? planSavedMessage(saved.draft) : 'Plan updated.',
    );
  }

  Future<void> _undo(Plan plan) async {
    try {
      await widget.plans.restore(plan);
    } catch (_) {
      if (mounted) {
        setState(
          () => _error =
              'Couldn’t bring back your plan. Check your connection and try '
              'again.',
        );
      }
    }
  }

  Future<void> _delete(Plan plan) async {
    if (_busy) return;
    final day = _selected;
    final title = planTitle(plan, widget.wardrobe.occasions);
    final _DeleteChoice? choice;
    if (plan.repeat == PlanRepeat.weekly) {
      choice = await showDeleteChoices<_DeleteChoice>(
        context,
        title: 'Delete this plan?',
        message:
            '$title: remove only ${shortDate(day)}, or every day of this '
            'plan.',
        choices: [
          DeleteChoice(
            key: const Key('delete-only-day'),
            label: 'Only ${shortDate(day)}',
            value: _DeleteChoice.onlyThisDay,
          ),
          DeleteChoice(
            key: const Key('delete-every-day'),
            label: repeatDays(plan.weekdays),
            value: _DeleteChoice.every,
          ),
        ],
      );
    } else {
      final when = plan.startDate == plan.endDate
          ? 'on ${shortDate(plan.startDate)}'
          : 'for ${planRule(plan)}';
      final confirmed = await confirmDelete(
        context,
        title: 'Delete this plan?',
        message: '$title $when will be removed.',
      );
      choice = confirmed ? _DeleteChoice.every : null;
    }
    if (choice == null || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (choice == _DeleteChoice.onlyThisDay) {
        await widget.plans.skipDate(plan.id, day);
      } else {
        await widget.plans.delete(plan.id);
      }
      if (mounted) {
        showSaved(
          context,
          choice == _DeleteChoice.onlyThisDay
              ? '${shortDate(day)} removed from this plan.'
              : 'Plan deleted.',
          actionLabel: 'Undo',
          onAction: () => _undo(plan),
        );
      }
    } on PlanFailure catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) {
        setState(
          () => _error =
              'Couldn’t delete your plan. Check your connection and try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      widget.plans,
      widget.wardrobe,
      ?widget.fragrances,
    ]),
    builder: (context, _) => _build(context),
  );

  Widget _build(BuildContext context) {
    final c = FitCheckColors.of(context), text = Theme.of(context).textTheme;
    final today = _today;
    final first = DateTime(_month.year, _month.month, 2 - _month.weekday);
    final count =
        ((_month.weekday - 1 + DateTime(_month.year, _month.month + 1, 0).day) /
                7)
            .ceil() *
        7;
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(vertical: AppSpace.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpace.lg),
            child: Row(
              children: [
                IconButton(
                  tooltip: 'Previous month',
                  onPressed: () => _move(-1),
                  icon: AppSvg('previous', color: c.primary),
                ),
                Expanded(
                  child: Text(
                    '${monthNames[_month.month - 1]} ${_month.year}',
                    key: const Key('calendar-month'),
                    textAlign: TextAlign.center,
                    style: text.titleLarge,
                  ),
                ),
                IconButton(
                  tooltip: 'Next month',
                  onPressed: () => _move(1),
                  icon: AppSvg('next', color: c.primary),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpace.md),
          LayoutBuilder(
            builder: (context, constraints) {
              final width = math.max(
                constraints.maxWidth - AppSpace.xxl,
                AppSize.touch * 7,
              );
              return SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: AppSpace.md),
                child: SizedBox(
                  width: width,
                  child: Column(
                    children: [
                      Row(
                        children: [
                          for (final day in weekdayNames)
                            Expanded(
                              child: Text(
                                day,
                                textAlign: TextAlign.center,
                                style: text.labelSmall?.copyWith(
                                  color: c.secondary,
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: AppSpace.xs),
                      for (var row = 0; row < count ~/ 7; row++)
                        Row(
                          children: List.generate(7, (column) {
                            final date = DateTime(
                              first.year,
                              first.month,
                              first.day + row * 7 + column,
                            );
                            return Expanded(
                              child: _CalendarCell(
                                date: date,
                                selected: date == _selected,
                                isToday: date == today,
                                inMonth: date.month == _month.month,
                                planCount: widget.plans.plansOn(date).length,
                                onTap: () => setState(() {
                                  _selected = date;
                                  _month = DateTime(date.year, date.month);
                                  _error = null;
                                }),
                              ),
                            );
                          }),
                        ),
                    ],
                  ),
                ),
              );
            },
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpace.lg,
              AppSpace.sm,
              AppSpace.lg,
              0,
            ),
            child: Row(
              children: [
                PlanDot(color: c.accent),
                const SizedBox(width: AppSpace.sm),
                Flexible(
                  child: Text(
                    'Planned day',
                    style: text.bodySmall?.copyWith(color: c.secondary),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(AppSpace.lg),
            child: _planCard(context, today),
          ),
        ],
      ),
    );
  }

  Widget _planCard(BuildContext context, DateTime today) {
    final c = FitCheckColors.of(context), text = Theme.of(context).textTheme;
    final store = widget.plans;
    final past = _selected.isBefore(today);
    final plans = store.plansOn(_selected);
    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // The card merges its text into one group; a header flag here would
          // turn the whole card into a heading for screen readers.
          Text(
            fullDate(_selected),
            key: const Key('plan-card-date'),
            style: text.titleLarge,
          ),
          const SizedBox(height: AppSpace.sm),
          if (store.loading)
            const Center(child: CircularProgressIndicator())
          else if (store.error != null) ...[
            InlineMessage(store.error!, isError: true),
            TextButton(onPressed: store.retry, child: const Text('Try again')),
          ] else if (plans.isEmpty)
            Text(
              'No plan for this day.',
              style: text.bodyMedium?.copyWith(color: c.secondary),
            ),
          for (final (index, plan) in plans.indexed) ...[
            if (index > 0) Divider(height: AppSpace.xxxl, color: c.border),
            _PlanSection(
              plan: plan,
              day: _selected,
              today: today,
              wardrobe: widget.wardrobe,
              fragrances: widget.fragrances,
              actions: past
                  ? null
                  : Wrap(
                      spacing: AppSpace.sm,
                      runSpacing: AppSpace.sm,
                      children: [
                        OutlinedButton(
                          key: ValueKey('edit-plan-${plan.id}'),
                          onPressed: _busy
                              ? null
                              : () => _openSheet(plan: plan),
                          child: const Text('Edit plan'),
                        ),
                        TextButton(
                          key: ValueKey('delete-plan-${plan.id}'),
                          onPressed: _busy ? null : () => _delete(plan),
                          child: const Text('Delete'),
                        ),
                      ],
                    ),
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: AppSpace.md),
            InlineMessage(_error!, isError: true),
          ],
          const SizedBox(height: AppSpace.lg),
          if (past)
            Text(
              'Past days can’t be planned.',
              style: text.bodyMedium?.copyWith(color: c.secondary),
            )
          else
            FilledButton.icon(
              key: const Key('add-plan'),
              onPressed: _busy || store.loading ? null : _openSheet,
              icon: AppSvg('plus', color: c.onAccent, size: AppSize.iconMedium),
              label: const Text('Add plan'),
            ),
        ],
      ),
    );
  }
}

/// The planned-day dot shared by the Planner calendar and Today's week strip.
class PlanDot extends StatelessWidget {
  const PlanDot({super.key, required this.color});
  final Color color;
  static const double size = 6;
  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
  );
}

/// "1 plan" / "2 plans", for screen readers next to the dot.
String planCountLabel(int count) => count == 1 ? '1 plan' : '$count plans';

class _CalendarCell extends StatelessWidget {
  const _CalendarCell({
    required this.date,
    required this.selected,
    required this.isToday,
    required this.inMonth,
    required this.planCount,
    required this.onTap,
  });
  final DateTime date;
  final bool selected, isToday, inMonth;
  final int planCount;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = FitCheckColors.of(context), text = Theme.of(context).textTheme;
    return Semantics(
      button: true,
      selected: selected,
      label: [
        readableDate(date),
        if (planCount > 0) planCountLabel(planCount),
      ].join(', '),
      child: ExcludeSemantics(
        child: InkWell(
          key: ValueKey('calendar-${date.toIso8601String()}'),
          borderRadius: BorderRadius.circular(AppRadius.md),
          onTap: onTap,
          child: SizedBox(
            height: AppSize.touch,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  width: AppSize.dateCircle,
                  height: AppSize.dateCircle,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: selected ? c.accent : null,
                    border: isToday && !selected
                        ? Border.all(color: c.accent, width: AppSize.focus)
                        : null,
                  ),
                  child: Text(
                    '${date.day}',
                    style: text.bodyMedium?.copyWith(
                      color: selected
                          ? c.onAccent
                          : inMonth
                          ? c.primary
                          : c.secondary,
                    ),
                  ),
                ),
                SizedBox(
                  height: PlanDot.size,
                  child: planCount > 0
                      ? PlanDot(
                          key: ValueKey('plan-dot-${outfitDateKey(date)}'),
                          color: c.accent,
                        )
                      : null,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PlanSection extends StatelessWidget {
  const _PlanSection({
    required this.plan,
    required this.day,
    required this.today,
    required this.wardrobe,
    required this.fragrances,
    required this.actions,
  });
  final Plan plan;
  final DateTime day, today;
  final WardrobeStore wardrobe;
  final FragranceStore? fragrances;
  final Widget? actions;

  @override
  Widget build(BuildContext context) {
    final c = FitCheckColors.of(context), text = Theme.of(context).textTheme;
    final items = {for (final item in wardrobe.items) item.id: item};
    final dirty = [
      for (final id in plan.chosenClothes.values)
        if (items[id]?.laundryStatus == LaundryStatus.toWash) items[id]!,
    ];
    return Column(
      key: ValueKey('plan-section-${plan.id}'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(planTitle(plan, wardrobe.occasions), style: text.labelLarge),
        Text(
          planRule(plan),
          style: text.bodySmall?.copyWith(color: c.secondary),
        ),
        if (dirty.isNotEmpty && day.isAfter(today)) ...[
          const SizedBox(height: AppSpace.sm),
          InlineNotice(
            'Wash before ${shortDate(day)}: '
            '${dirty.map((item) => item.name).join(', ')}',
          ),
        ],
        const SizedBox(height: AppSpace.md),
        for (final category in ClothingCategory.values)
          _SlotLine(
            label: category.label,
            chosenId: plan.chosenClothes[category],
            child: switch (items[plan.chosenClothes[category]]) {
              final item? when item.category == category => _ChosenItem(
                name: item.name,
                detail: item.colorName,
                badge: LaundryBadge(status: item.laundryStatus),
                semanticsLabel:
                    '${category.label}: ${item.name}, ${item.colorName}, '
                    '${item.laundryStatus.label}',
                image: OutfitPieceImage(
                  item: item,
                  width: OutfitMetrics.optionImage,
                  height: OutfitMetrics.optionImage,
                  illustrationSize: OutfitMetrics.optionIllustration,
                ),
              ),
              _ => null,
            },
          ),
        _SlotLine(
          label: 'Fragrance',
          chosenId: plan.fragranceId,
          child: switch (fragrances?.items
              .where((f) => f.id == plan.fragranceId)
              .firstOrNull) {
            final fragrance? => _ChosenItem(
              name: fragrance.name,
              detail: fragrance.scentNotes,
              semanticsLabel: 'Fragrance: ${fragrance.name}',
              image: FragranceImage(
                fragrance: fragrance,
                size: FragranceMetrics.optionImage,
              ),
            ),
            null => null,
          },
        ),
        if (actions != null) ...[const SizedBox(height: AppSpace.sm), actions!],
      ],
    );
  }
}

/// One slot of a plan: its chosen item, "FitCheck picks on the day", or a
/// note that the chosen item was removed (the slot then falls back to a pick).
class _SlotLine extends StatelessWidget {
  const _SlotLine({
    required this.label,
    required this.chosenId,
    required this.child,
  });
  final String label;
  final String? chosenId;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final c = FitCheckColors.of(context), text = Theme.of(context).textTheme;
    final fallback = chosenId == null
        ? 'FitCheck picks on the day'
        : 'This item was removed. Choose another.';
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // The chosen item's own label repeats the slot for screen readers.
          ExcludeSemantics(
            excluding: child != null,
            child: Semantics(
              label: child == null ? '$label: $fallback' : null,
              excludeSemantics: child == null,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: text.labelSmall?.copyWith(color: c.secondary),
                  ),
                  if (child == null)
                    Text(
                      fallback,
                      style: text.bodyMedium?.copyWith(
                        color: chosenId == null ? c.secondary : c.warning,
                      ),
                    ),
                ],
              ),
            ),
          ),
          if (child != null) ...[const SizedBox(height: AppSpace.xs), child!],
        ],
      ),
    );
  }
}

class _ChosenItem extends StatelessWidget {
  const _ChosenItem({
    required this.name,
    required this.image,
    required this.semanticsLabel,
    this.detail,
    this.badge,
  });
  final String name, semanticsLabel;
  final String? detail;
  final Widget image;
  final Widget? badge;

  @override
  Widget build(BuildContext context) {
    final c = FitCheckColors.of(context), text = Theme.of(context).textTheme;
    return Semantics(
      label: semanticsLabel,
      excludeSemantics: true,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          image,
          const SizedBox(width: AppSpace.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name, style: text.labelLarge),
                if (detail != null)
                  Text(
                    detail!,
                    style: text.bodySmall?.copyWith(color: c.secondary),
                  ),
                if (badge != null) ...[
                  const SizedBox(height: AppSpace.xs),
                  badge!,
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
