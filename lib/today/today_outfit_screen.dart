import 'dart:async';

import 'package:flutter/material.dart';

import '../outfits/outfit_picker.dart';
import '../outfits/outfit_repository.dart';
import '../planner/plan.dart';
import '../planner/plan_schedule.dart';
import '../planner/plan_store.dart';
import '../planner/plan_text.dart';
import '../theme/fitcheck_theme.dart';
import '../wardrobe/add_item_screen.dart';
import '../wardrobe/wardrobe_models.dart';
import '../wardrobe/wardrobe_store.dart';
import '../widgets/common.dart';
import 'outfit_card.dart';
import 'outfit_sheets.dart';
import 'today_screen.dart';
import 'week_strip.dart';

class TodayOutfitScreen extends StatefulWidget {
  const TodayOutfitScreen({
    super.key,
    required this.wardrobe,
    required this.outfits,
    required this.onAddClothes,
    required this.onAddFragrance,
    this.now,
    this.fragrance,
    this.fragranceBuilder,
    this.showFragranceInEmpty = false,
    this.plans,
    this.onViewToWash,
  });
  final WardrobeStore wardrobe;
  final OutfitRepository outfits;
  final VoidCallback onAddClothes, onAddFragrance;
  final DateTime? now;
  final Widget? fragrance;

  /// Builds the fragrance card for the plan Today shows; overrides [fragrance].
  final Widget Function(Plan? plan)? fragranceBuilder;
  final bool showFragranceInEmpty;
  final PlanStore? plans;

  /// Opens the Wardrobe from the laundry notice's View button.
  final VoidCallback? onViewToWash;
  @override
  State<TodayOutfitScreen> createState() => _TodayOutfitScreenState();
}

class _TodayOutfitScreenState extends State<TodayOutfitScreen>
    with WidgetsBindingObserver {
  final _picker = const OutfitPicker();
  StreamSubscription<SavedOutfit?>? _subscription;
  Timer? _dayTimer;
  late DateTime _date;
  SavedOutfit? _saved;
  OutfitSuggestion? _pendingOutfit;
  bool _waiting = true, _busy = false;
  int _generation = 0;
  String? _readError, _actionError;

  /// The outfit record being watched: null for the day's own record.
  PlanPeriod? _watchedPeriod;

  /// The plan chosen in the plan switcher; null follows the time of day.
  String? _chosenPlanId;

  @override
  void initState() {
    super.initState();
    _date = dateOnly(_now());
    widget.wardrobe.addListener(_refresh);
    widget.plans?.addListener(_plansChanged);
    WidgetsBinding.instance.addObserver(this);
    _watch();
    _dayTimer = Timer.periodic(const Duration(minutes: 1), (_) => _checkDay());
  }

  DateTime _now() => widget.now ?? DateTime.now();

  void _refresh() {
    if (mounted) setState(() {});
  }

  void _plansChanged() {
    if (!mounted) return;
    setState(_syncPeriod);
  }

  /// Watches the record of the plan Today now shows, if it changed.
  void _syncPeriod() {
    if (outfitRecordPeriod(_activePlan()?.period) != _watchedPeriod) _watch();
  }

  void _watch() {
    final generation = ++_generation;
    _subscription?.cancel().ignore();
    _waiting = true;
    _saved = null;
    _readError = null;
    _actionError = null;
    final period = outfitRecordPeriod(_activePlan()?.period);
    _watchedPeriod = period;
    _subscription = widget.outfits
        .watchDate(_date, period: period)
        .listen(
          (value) {
            if (!mounted || generation != _generation) return;
            setState(() {
              _saved = value;
              _waiting = false;
              _readError = null;
            });
          },
          onError: (Object error) {
            if (!mounted || generation != _generation) return;
            setState(() {
              _waiting = false;
              _readError = error is OutfitFailure
                  ? error.message
                  : 'Could not load your outfit. Please try again.';
            });
          },
        );
  }

  void _checkDay() {
    if (widget.now != null || !mounted) return;
    final today = dateOnly(DateTime.now());
    setState(() {
      if (today != _date) {
        _date = today;
        _chosenPlanId = null;
        _watch();
      } else {
        // Morning becomes afternoon: follow the plan for the new period.
        _syncPeriod();
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _checkDay();
  }

  @override
  void dispose() {
    _generation++;
    _dayTimer?.cancel();
    _subscription?.cancel().ignore();
    widget.wardrobe.removeListener(_refresh);
    widget.plans?.removeListener(_plansChanged);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  List<Plan> _dayPlans() => widget.plans?.plansOn(_date) ?? const [];

  Plan? _activePlan() {
    final plans = _dayPlans();
    return plans.where((plan) => plan.id == _chosenPlanId).firstOrNull ??
        currentPlan(plans, _now());
  }

  ItemReservations _reservations() =>
      widget.plans?.reservationsFrom(_date) ?? const {};

  /// The plan's chosen clothes that are still in the wardrobe.
  Map<ClothingCategory, ClothingItem> _fixedItems(Plan? plan) {
    if (plan == null) return const {};
    final items = {for (final item in widget.wardrobe.items) item.id: item};
    return {
      for (final entry in plan.chosenClothes.entries)
        if (items[entry.value]?.category == entry.key)
          entry.key: items[entry.value]!,
    };
  }

  Occasion _occasion() {
    final occasions = widget.wardrobe.occasions;
    final plan = _activePlan();
    if (plan != null) {
      final planned = resolveOutfitOccasion(
        occasions: occasions,
        plannedOccasionId: plan.occasionId,
      );
      if (planned != null) return planned;
    }
    final savedOccasion = occasions
        .where((value) => value.id == _saved?.occasionId)
        .firstOrNull;
    if (savedOccasion != null) return savedOccasion;
    final counts = <String, int>{};
    for (final item in widget.wardrobe.items) {
      for (final id in item.occasionIds) {
        counts[id] = (counts[id] ?? 0) + 1;
      }
    }
    return resolveOutfitOccasion(occasions: occasions, useCounts: counts) ??
        Occasion.defaults.first;
  }

  OutfitSelection _pick({
    Iterable<ClothingItem>? items,
    Set<String> excludeItemIds = const {},
    Map<ClothingCategory, ClothingItem>? fixedItems,
    Occasion? occasion,
  }) {
    final plan = _activePlan();
    return _picker.pick(
      items: items ?? widget.wardrobe.items,
      date: _date,
      occasion: occasion ?? _occasion(),
      reservations: _reservations(),
      excludeItemIds: excludeItemIds,
      fixedItems: fixedItems ?? _fixedItems(plan),
      planName: plan == null
          ? null
          : occasionName(widget.wardrobe.occasions, plan.occasionId),
      planPeriod: plan?.period,
    );
  }

  OutfitSelection _selection() {
    if (_busy && _pendingOutfit != null) return _pendingOutfit!;
    final saved = _saved?.resolve(
      items: widget.wardrobe.items,
      occasions: widget.wardrobe.occasions,
    );
    final planIds = _fixedItems(_activePlan()).values.map((item) => item.id);
    final plan = _activePlan();
    if (saved != null &&
        (_saved!.worn ||
            ((plan == null || saved.occasion.id == plan.occasionId) &&
                saved.pieces.every(
                  (item) =>
                      item.laundryStatus != LaundryStatus.toWash &&
                      (item.occasionIds.contains(saved.occasion.id) ||
                          planIds.contains(item.id)),
                )))) {
      return saved;
    }
    return _pick();
  }

  /// Saves [outfit] as this record's pick; true when it was saved.
  Future<bool> _save(OutfitSuggestion outfit) async {
    if (_busy) return false;
    final period = _watchedPeriod;
    setState(() {
      _busy = true;
      _pendingOutfit = outfit;
      _actionError = null;
    });
    try {
      await widget.outfits.saveSuggestion(outfit, period: period);
      if (mounted &&
          outfitDateKey(_date) == outfitDateKey(outfit.date) &&
          period == _watchedPeriod) {
        setState(
          () => _saved = SavedOutfit.fromSuggestion(outfit, period: period),
        );
      }
      return true;
    } on OutfitFailure catch (error) {
      if (mounted) setState(() => _actionError = error.message);
    } catch (_) {
      if (mounted) {
        setState(
          () =>
              _actionError = 'Could not change your outfit. Please try again.',
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _pendingOutfit = null;
        });
      }
    }
    return false;
  }

  Future<void> _wear(OutfitSuggestion outfit) async {
    if (_busy) {
      throw const OutfitFailure(
        'Please wait for the current action to finish.',
      );
    }
    final period = _watchedPeriod;
    final planItemIds = _fixedItems(_activePlan()).values
        .map((item) => item.id)
        .toSet();
    setState(() {
      _busy = true;
      _pendingOutfit = outfit;
      _actionError = null;
    });
    try {
      final expected = SavedOutfit.fromSuggestion(outfit);
      if (_saved == null ||
          !_saved!.itemIds.containsAll(expected.itemIds) ||
          _saved!.occasionId != expected.occasionId) {
        await widget.outfits.saveSuggestion(outfit, period: period);
      }
      await widget.outfits.wear(
        outfit,
        period: period,
        planItemIds: planItemIds,
      );
      if (mounted &&
          outfitDateKey(_date) == outfitDateKey(outfit.date) &&
          period == _watchedPeriod) {
        setState(
          () => _saved = SavedOutfit.fromSuggestion(
            outfit,
            worn: true,
            period: period,
          ),
        );
      }
      if (mounted) {
        showSaved(
          context,
          'Outfit logged. ${outfit.pieces.length} items marked worn.',
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _pendingOutfit = null;
        });
      }
    }
  }

  Future<void> _wearFromCard(OutfitSuggestion outfit) async {
    try {
      await _wear(outfit);
    } on OutfitFailure catch (error) {
      if (mounted) setState(() => _actionError = error.message);
    } catch (_) {
      if (mounted) {
        setState(
          () =>
              _actionError = 'Could not record your outfit. Please try again.',
        );
      }
    }
  }

  Future<void> _swapAll(OutfitSuggestion outfit) async {
    final alternative = _pick(
      occasion: outfit.occasion,
      excludeItemIds: outfit.itemIds,
    );
    if (alternative is OutfitSuggestion) {
      if (await _save(alternative) && mounted) {
        showSaved(context, 'New outfit picked.');
      }
    } else if (mounted) {
      setState(
        () => _actionError = 'There aren’t enough clean alternatives for a full swap. Your current outfit is kept.',
      );
    }
  }

  Future<void> _swapOne(OutfitSuggestion outfit, ClothingItem current) async {
    final candidates = _picker.swapCandidates(
      items: widget.wardrobe.items,
      date: _date,
      occasion: outfit.occasion,
      category: current.category,
      currentItemId: current.id,
      preferredFormality: current.formality,
      reservations: _reservations(),
    );
    final chosen = await showSwapItemSheet(
      context,
      category: current.category,
      occasion: outfit.occasion,
      candidates: candidates,
      currentItemId: current.id,
    );
    if (chosen == null ||
        !mounted ||
        chosen.id == current.id ||
        outfitDateKey(outfit.date) != outfitDateKey(_date)) {
      return;
    }
    final ids = {...outfit.itemIds}
      ..remove(current.id)
      ..add(chosen.id);
    final selection = _pick(
      items: widget.wardrobe.items.where((item) => ids.contains(item.id)),
      occasion: outfit.occasion,
      // Plan items the user kept stay in the outfit even without the occasion.
      fixedItems: {
        for (final entry in _fixedItems(_activePlan()).entries)
          if (ids.contains(entry.value.id)) entry.key: entry.value,
      },
    );
    if (selection is OutfitSuggestion) {
      if (await _save(selection) && mounted) {
        showSaved(
          context,
          '${chosen.category.label} changed to ${chosen.name}.',
        );
      }
    } else {
      setState(
        () => _actionError =
            'Your wardrobe changed. Please choose your outfit again.',
      );
    }
  }

  Future<void> _view(OutfitSuggestion outfit) =>
      Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => ViewOutfitScreen(
            outfit: outfit,
            worn: _saved?.worn ?? false,
            updates: widget.wardrobe,
            savedFor: heldDates(_reservations(), _date),
            resolveOutfit: () =>
                _saved?.resolve(
                  items: widget.wardrobe.items,
                  occasions: widget.wardrobe.occasions,
                ) ??
                outfit,
            onWear: _saved?.worn == true
                ? null
                : () async {
                    try {
                      await _wear(outfit);
                    } on OutfitFailure catch (error) {
                      throw OutfitWearFailure(error.message);
                    }
                  },
          ),
        ),
      );
  Future<void> _retry() async {
    setState(_watch);
    widget.plans?.retry();
    await widget.wardrobe.retry();
  }

  void _choosePlan(String id) => setState(() {
    _chosenPlanId = id;
    _syncPeriod();
  });

  int _planCount(DateTime day) => widget.plans?.plansOn(day).length ?? 0;

  /// "Wash before Sun, Oct 11: White sneakers, Beige chinos" for held items
  /// that are To wash before their day, one notice per day.
  List<Widget> _laundryNotices() {
    final held = heldDates(_reservations(), _date);
    final byDay = <DateTime, List<String>>{};
    for (final item in widget.wardrobe.items) {
      final day = held[item.id];
      if (day != null &&
          day.isAfter(_date) &&
          item.laundryStatus == LaundryStatus.toWash) {
        (byDay[day] ??= []).add(item.name);
      }
    }
    final days = byDay.keys.toList()..sort();
    return [
      for (final day in days) ...[
        InlineNotice(
          'Wash before ${shortDate(day)}: ${byDay[day]!.join(', ')}',
          actionLabel: widget.onViewToWash == null ? null : 'View',
          onAction: widget.onViewToWash,
        ),
        const SizedBox(height: AppSpace.md),
      ],
    ];
  }

  /// A planned item that is To wash on its own day is replaced; say so.
  List<Widget> _fixedNotices(Plan? plan) {
    if (plan == null || _saved?.worn == true) return const [];
    return [
      for (final entry in _fixedItems(plan).entries)
        if (entry.value.laundryStatus == LaundryStatus.toWash) ...[
          InlineNotice(
            entry.key == ClothingCategory.shoes
                ? 'Your planned ${entry.value.name} need washing, so FitCheck '
                      'picked another pair.'
                : 'Your planned ${entry.value.name} needs washing, so '
                      'FitCheck picked another ${slotNoun(entry.key)}.',
          ),
          const SizedBox(height: AppSpace.md),
        ],
    ];
  }

  @override
  Widget build(BuildContext context) {
    if (_waiting ||
        widget.wardrobe.loading ||
        (widget.plans?.loading ?? false)) {
      return const Center(child: CircularProgressIndicator());
    }
    final error = _readError ?? widget.wardrobe.error;
    if (error != null) {
      return SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpace.lg),
        child: Column(
          children: [
            InlineMessage(error, isError: true),
            TextButton(onPressed: _retry, child: const Text('Try again')),
          ],
        ),
      );
    }
    final plan = _activePlan();
    final fragrance = widget.fragranceBuilder?.call(plan) ?? widget.fragrance;
    if (_saved?.worn == true &&
        _saved!.resolve(
              items: widget.wardrobe.items,
              occasions: widget.wardrobe.occasions,
            ) ==
            null) {
      return const Padding(
        padding: EdgeInsets.all(AppSpace.lg),
        child: InlineMessage(
          'This day’s outfit was worn, but some of its pieces are no longer available.',
          isError: true,
        ),
      );
    }
    final selection = _selection();
    if (selection is MissingOutfitItems) {
      return TodayScreen(
        onAddClothes: widget.onAddClothes,
        onAddFragrance: widget.onAddFragrance,
        now: _date,
        planCount: _planCount,
        occasionName: widget.wardrobe.items.isEmpty
            ? null
            : selection.occasion.name,
        readyCategories: ClothingCategory.values
            .where((value) => !selection.categories.contains(value))
            .toSet(),
        fragrance: widget.showFragranceInEmpty ? fragrance : null,
      );
    }
    final outfit = selection as OutfitSuggestion;
    final worn = _saved?.worn ?? false;
    final dayPlans = _dayPlans();
    final planError = widget.plans?.error;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(
        AppSpace.lg,
        AppSpace.sm,
        AppSpace.lg,
        AppSpace.xxl,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TodayWeekStrip(date: _date, planCount: _planCount),
          const SizedBox(height: AppSpace.xxl),
          if (planError != null) ...[
            InlineMessage(planError, isError: true),
            TextButton(
              onPressed: widget.plans!.retry,
              child: const Text('Try again'),
            ),
            const SizedBox(height: AppSpace.md),
          ],
          ..._laundryNotices(),
          if (dayPlans.length > 1) ...[
            Semantics(
              header: true,
              child: Text(
                'Your plans today',
                style: Theme.of(context).textTheme.labelLarge,
              ),
            ),
            const SizedBox(height: AppSpace.sm),
            AppSegments<String>(
              key: const Key('plan-switcher'),
              options: [
                for (final value in dayPlans)
                  (
                    value.id,
                    '${value.period.label} · '
                        '${occasionName(widget.wardrobe.occasions, value.occasionId)}',
                  ),
              ],
              value: plan!.id,
              onChanged: _busy ? null : _choosePlan,
            ),
            const SizedBox(height: AppSpace.md),
          ],
          ..._fixedNotices(plan),
          OutfitCard(
            outfit: outfit,
            planLine: plan == null
                ? null
                : '${occasionName(widget.wardrobe.occasions, plan.occasionId)}'
                      ' · ${plan.period.label}',
            busy: _busy,
            worn: worn,
            error: _actionError,
            onWear: worn ? null : () => _wearFromCard(outfit),
            onSwapAll: worn ? null : () => _swapAll(outfit),
            onSwapItem: worn ? null : (item) => _swapOne(outfit, item),
            onViewOutfit: () => _view(outfit),
          ),
          const SizedBox(height: AppSpace.md),
          if (fragrance != null)
            fragrance
          else
            TextButton(
              onPressed: widget.onAddFragrance,
              child: const Text('Add a fragrance (optional)'),
            ),
        ],
      ),
    );
  }
}
