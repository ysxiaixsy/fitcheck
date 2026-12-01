import 'package:flutter/material.dart';

import '../planner/saved_for_tag.dart';
import '../theme/fitcheck_theme.dart';
import '../widgets/common.dart';
import '../settings/app_preferences.dart';
import 'add_choice_sheet.dart';
import 'add_item_screen.dart';
import 'wardrobe_models.dart';
import 'wardrobe_repository.dart';
import 'wardrobe_store.dart';
import 'wardrobe_view.dart';
import '../fragrance/fragrance_store.dart';
import '../fragrance/fragrance_collection.dart';

class WardrobeScreen extends StatefulWidget {
  const WardrobeScreen({
    super.key,
    required this.view,
    required this.preferences,
    required this.store,
    required this.onAdd,
    this.fragrances,
    this.onAddFragrance,
    this.savedFor = const {},
  });
  final WardrobeView view;
  final AppPreferences preferences;
  final WardrobeStore store;
  final VoidCallback onAdd;
  final FragranceStore? fragrances;
  final VoidCallback? onAddFragrance;

  /// Items held for a plan, by ID, with the plan day they are saved for.
  final Map<String, DateTime> savedFor;
  @override
  State<WardrobeScreen> createState() => _WardrobeScreenState();
}

class _WardrobeScreenState extends State<WardrobeScreen> {
  late final _search = TextEditingController(text: widget.view.query);

  @override
  void initState() {
    super.initState();
    widget.view.addListener(_syncSearch);
  }

  @override
  void didUpdateWidget(covariant WardrobeScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.view != widget.view) {
      oldWidget.view.removeListener(_syncSearch);
      widget.view.addListener(_syncSearch);
      _syncSearch();
    }
  }

  @override
  void dispose() {
    widget.view.removeListener(_syncSearch);
    _search.dispose();
    super.dispose();
  }

  /// Keeps the field in step when another screen changes the search.
  void _syncSearch() {
    if (_search.text != widget.view.query) _search.text = widget.view.query;
  }

  /// The saved sort, limited to the options the current list offers.
  WardrobeSort get _sort {
    final saved = widget.preferences.wardrobeSort;
    return widget.view.showsScents && !WardrobeSort.scentOptions.contains(saved)
        ? WardrobeSort.recentlyAdded
        : saved;
  }

  Future<void> _openSortFilter() async {
    final view = widget.view, initialSort = _sort;
    final result = await showModalBottomSheet<(WardrobeSort, WardrobeFilter)>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _SortFilterSheet(
        scents: view.showsScents,
        sort: initialSort,
        filter: view.filter,
        occasions: widget.store.occasions,
        count: (filter) => view.showsScents
            ? (widget.fragrances?.items ?? const [])
                  .where((item) => fragranceMatches(item, view.query))
                  .length
            : view
                  .visibleClothes(
                    widget.store.items,
                    initialSort,
                    filter: filter,
                  )
                  .length,
      ),
    );
    if (result == null || !mounted) return;
    final (sort, filter) = result;
    view.setFilter(filter);
    if (sort != initialSort) await widget.preferences.setWardrobeSort(sort);
  }

  /// Asks whether to add clothing or a fragrance, then opens that form.
  Future<void> _add() async {
    final addFragrance = widget.onAddFragrance;
    if (addFragrance == null) return widget.onAdd();
    final choice = await showAddChoiceSheet(context);
    if (!mounted) return;
    switch (choice) {
      case AddChoice.clothing:
        widget.onAdd();
      case AddChoice.fragrance:
        addFragrance();
      case null:
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([widget.view, widget.preferences]),
    builder: (context, _) => _buildScreen(context),
  );

  Widget _buildScreen(BuildContext context) {
    final c = FitCheckColors.of(context), text = Theme.of(context).textTheme;
    final view = widget.view;
    final items = view.visibleClothes(widget.store.items, _sort);
    final toWash = widget.store.items
        .where((item) => item.laundryStatus == LaundryStatus.toWash)
        .length;
    final filterCount = view.activeFilterCount;
    final searchField = TextField(
      controller: _search,
      decoration: InputDecoration(
        labelText: 'Search your wardrobe',
        prefixIcon: Padding(
          padding: const EdgeInsets.all(AppSpace.md),
          child: AppSvg('search', color: c.secondary),
        ),
      ),
      onChanged: view.setQuery,
    );
    final sortFilterButton = Semantics(
      button: true,
      label: filterCount == 0
          ? 'Sort & filter'
          : 'Sort & filter, $filterCount ${filterCount == 1 ? 'filter' : 'filters'} on',
      onTap: _openSortFilter,
      excludeSemantics: true,
      child: OutlinedButton.icon(
        key: const Key('wardrobe-sort-filter'),
        onPressed: _openSortFilter,
        icon: Icon(Icons.tune, size: AppSize.iconMedium, color: c.primary),
        label: Text(
          filterCount == 0 ? 'Sort & filter' : 'Sort & filter · $filterCount',
        ),
      ),
    );
    return Stack(
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: AppSpace.lg),
              child: Row(
                children: [
                  for (final value in WardrobeView.categories)
                    Padding(
                      padding: const EdgeInsets.only(right: AppSpace.sm),
                      child: AppChoice(
                        label: value,
                        selected: view.category == value,
                        onPressed: () => view.setCategory(value),
                      ),
                    ),
                  AppChoice(
                    key: const Key('wardrobe-to-wash'),
                    label: LaundryStatus.toWash.label,
                    selected: view.toWashOn && !view.showsScents,
                    onPressed: view.toggleToWash,
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpace.lg,
                AppSpace.md,
                AppSpace.lg,
                0,
              ),
              child: LayoutBuilder(
                // The field and button share a row only when both fit.
                builder: (context, constraints) =>
                    MediaQuery.textScalerOf(context).scale(16) > 24 ||
                        constraints.maxWidth < 480
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          searchField,
                          const SizedBox(height: AppSpace.sm),
                          sortFilterButton,
                        ],
                      )
                    : Row(
                        children: [
                          Expanded(child: searchField),
                          const SizedBox(width: AppSpace.sm),
                          sortFilterButton,
                        ],
                      ),
              ),
            ),
            const SizedBox(height: AppSpace.sm),
            Expanded(
              child: view.showsScents && widget.fragrances != null
                  ? ListenableBuilder(
                      listenable: widget.fragrances!,
                      builder: (context, _) {
                        final fragrances = widget.fragrances!;
                        if (fragrances.loading) {
                          return const Center(
                            child: CircularProgressIndicator(),
                          );
                        }
                        if (fragrances.error != null) {
                          return SingleChildScrollView(
                            padding: const EdgeInsets.all(AppSpace.lg),
                            child: Column(
                              children: [
                                InlineMessage(fragrances.error!, isError: true),
                                TextButton(
                                  onPressed: fragrances.retry,
                                  child: const Text('Retry fragrances'),
                                ),
                              ],
                            ),
                          );
                        }
                        // Fragrances have no added date, so both of their
                        // sorts keep the repository's name order.
                        return FragranceCollection(
                          items: fragrances.items,
                          repository: fragrances.repository,
                          query: view.query,
                          onAdd: widget.onAddFragrance ?? () {},
                        );
                      },
                    )
                  : widget.store.loading
                  ? const Center(child: CircularProgressIndicator())
                  : SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(
                        AppSpace.lg,
                        AppSpace.sm,
                        AppSpace.lg,
                        AppSpace.touch + AppSpace.xxxl,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (widget.store.error != null) ...[
                            InlineMessage(widget.store.error!, isError: true),
                            TextButton(
                              onPressed: widget.store.retry,
                              child: const Text('Try again'),
                            ),
                          ],
                          Text(
                            '${widget.store.items.length} items${toWash == 0 ? '' : ' · $toWash need washing'}',
                            style: text.bodySmall?.copyWith(color: c.secondary),
                          ),
                          const SizedBox(height: AppSpace.md),
                          if (items.isEmpty && !view.filter.isEmpty)
                            SurfaceCard(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'No items match these filters.',
                                    style: text.bodyMedium,
                                  ),
                                  const SizedBox(height: AppSpace.sm),
                                  TextButton(
                                    onPressed: view.clearFilter,
                                    child: const Text('Clear all'),
                                  ),
                                ],
                              ),
                            )
                          else if (items.isEmpty)
                            SurfaceCard(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    view.showsScents
                                        ? 'Your fragrances'
                                        : view.query.isEmpty
                                        ? 'Your clothes'
                                        : 'No matching clothes',
                                    style: text.titleLarge,
                                  ),
                                  const SizedBox(height: AppSpace.sm),
                                  Text(
                                    view.showsScents
                                        ? 'No fragrances added yet.'
                                        : view.query.isNotEmpty
                                        ? 'Try another name or color.'
                                        : 'Add your first top, bottom, or pair of shoes.',
                                    style: text.bodyMedium?.copyWith(
                                      color: c.secondary,
                                    ),
                                  ),
                                ],
                              ),
                            )
                          else
                            LayoutBuilder(
                              builder: (context, constraints) {
                                final columns =
                                    MediaQuery.textScalerOf(context).scale(16) >
                                            24 ||
                                        constraints.maxWidth < 300
                                    ? 1
                                    : 2;
                                final width =
                                    (constraints.maxWidth -
                                        AppSpace.md * (columns - 1)) /
                                    columns;
                                return Wrap(
                                  spacing: AppSpace.md,
                                  runSpacing: AppSpace.md,
                                  children: [
                                    for (final item in items)
                                      SizedBox(
                                        width: width,
                                        child: _ClothingCard(
                                          item: item,
                                          savedFor: widget.savedFor[item.id],
                                          onPressed: () =>
                                              showModalBottomSheet<void>(
                                                context: context,
                                                isScrollControlled: true,
                                                useSafeArea: true,
                                                builder: (_) => _ItemSheet(
                                                  item: item,
                                                  savedFor:
                                                      widget.savedFor[item.id],
                                                  repository:
                                                      widget.store.repository,
                                                ),
                                              ),
                                        ),
                                      ),
                                  ],
                                );
                              },
                            ),
                        ],
                      ),
                    ),
            ),
          ],
        ),
        Positioned(
          right: AppSpace.lg,
          bottom: AppSpace.lg,
          child: FilledButton.icon(
            key: const Key('wardrobe-add'),
            onPressed: _add,
            icon: AppSvg('plus', color: c.onAccent),
            label: const Text('Add'),
          ),
        ),
      ],
    );
  }
}

class _ClothingCard extends StatelessWidget {
  const _ClothingCard({
    required this.item,
    required this.onPressed,
    this.savedFor,
  });
  final ClothingItem item;
  final VoidCallback onPressed;
  final DateTime? savedFor;
  @override
  Widget build(BuildContext context) {
    final c = FitCheckColors.of(context), text = Theme.of(context).textTheme;
    return Semantics(
      button: true,
      label:
          '${item.name}, ${item.colorName}, ${item.laundryStatus.label}'
          '${savedFor == null ? '' : ', ${savedForLabel(savedFor!)}'}',
      onTap: onPressed,
      excludeSemantics: true,
      child: Card(
        child: InkWell(
          onTap: onPressed,
          borderRadius: BorderRadius.circular(AppRadius.lg),
          child: Padding(
            padding: const EdgeInsets.all(AppSpace.sm),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  height: 120,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: c.subtle,
                    borderRadius: BorderRadius.circular(AppRadius.md),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: item.photoUrl == null
                      ? AppSvg(item.category.name, illustration: true)
                      : Image.network(
                          item.photoUrl!,
                          fit: BoxFit.cover,
                          width: double.infinity,
                          errorBuilder: (_, _, _) =>
                              AppSvg(item.category.name, illustration: true),
                        ),
                ),
                const SizedBox(height: AppSpace.sm),
                Text(
                  item.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: text.labelMedium,
                ),
                const SizedBox(height: AppSpace.xxs),
                Text(
                  item.colorName,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: text.bodySmall?.copyWith(color: c.secondary),
                ),
                Text(
                  '${item.category.label} · ${item.formality.label}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: text.labelSmall?.copyWith(color: c.secondary),
                ),
                const SizedBox(height: AppSpace.sm),
                Wrap(
                  spacing: AppSpace.xs,
                  runSpacing: AppSpace.xs,
                  children: [
                    LaundryBadge(status: item.laundryStatus),
                    if (savedFor != null) SavedForTag(date: savedFor!),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class LaundryBadge extends StatelessWidget {
  const LaundryBadge({super.key, required this.status});
  final LaundryStatus status;
  @override
  Widget build(BuildContext context) {
    final c = FitCheckColors.of(context);
    final (color, background, icon) = switch (status) {
      LaundryStatus.clean => (
        c.success,
        c.successSubtle,
        Icons.check_circle_outline,
      ),
      LaundryStatus.worn => (c.secondary, c.subtle, Icons.history),
      LaundryStatus.toWash => (
        c.warning,
        c.warningSubtle,
        Icons.local_laundry_service_outlined,
      ),
    };
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpace.sm,
        vertical: AppSpace.xs,
      ),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(AppRadius.full),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: AppSize.iconSmall, color: color),
          const SizedBox(width: AppSpace.xs),
          Flexible(
            child: Text(
              status.label,
              style: Theme.of(context).textTheme.labelSmall
                  ?.copyWith(color: color),
            ),
          ),
        ],
      ),
    );
  }
}

class _ItemSheet extends StatefulWidget {
  const _ItemSheet({
    required this.item,
    required this.repository,
    this.savedFor,
  });
  final ClothingItem item;
  final WardrobeRepository repository;
  final DateTime? savedFor;
  @override
  State<_ItemSheet> createState() => _ItemSheetState();
}

class _ItemSheetState extends State<_ItemSheet> {
  bool _saving = false;
  String? _error;
  Future<void> _wash() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.repository.markWashed(widget.item.id);
      if (mounted) {
        showSaved(context, '${widget.item.name} marked clean.');
        Navigator.pop(context);
      }
    } on WardrobeFailure catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item, text = Theme.of(context).textTheme;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpace.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(child: Text(item.name, style: text.titleLarge)),
                IconButton(
                  tooltip: 'Close item',
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            const SizedBox(height: AppSpace.lg),
            Text('Color: ${item.colorName}'),
            Text('${item.category.label} · ${item.formality.label}'),
            const SizedBox(height: AppSpace.sm),
            Wrap(
              spacing: AppSpace.xs,
              runSpacing: AppSpace.xs,
              children: [
                LaundryBadge(status: item.laundryStatus),
                if (widget.savedFor != null)
                  SavedForTag(date: widget.savedFor!),
              ],
            ),
            if (_error != null) InlineMessage(_error!, isError: true),
            if (item.tracksLaundry) ...[
              const SizedBox(height: AppSpace.lg),
              Text('${item.wearsSinceWash} wears since washing'),
              const SizedBox(height: AppSpace.lg),
              FilledButton(
                onPressed: _saving ? null : _wash,
                child: Text(_saving ? 'Saving…' : 'Mark washed'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Returns the chosen sort and filter, or null when dismissed. The list
/// changes only when the user taps Show.
class _SortFilterSheet extends StatefulWidget {
  const _SortFilterSheet({
    required this.scents,
    required this.sort,
    required this.filter,
    required this.occasions,
    required this.count,
  });
  final bool scents;
  final WardrobeSort sort;
  final WardrobeFilter filter;
  final List<Occasion> occasions;

  /// The number of items the list would show with this filter.
  final int Function(WardrobeFilter filter) count;

  @override
  State<_SortFilterSheet> createState() => _SortFilterSheetState();
}

class _SortFilterSheetState extends State<_SortFilterSheet> {
  late WardrobeSort _sort = widget.sort;
  late WardrobeFilter _filter = widget.filter;

  static Set<T> _toggle<T>(Set<T> values, T value) => values.contains(value)
      ? ({...values}..remove(value))
      : {...values, value};

  Widget _section(String label, List<Widget> children) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const SizedBox(height: AppSpace.lg),
      Semantics(
        header: true,
        child: Text(label, style: Theme.of(context).textTheme.labelLarge),
      ),
      const SizedBox(height: AppSpace.sm),
      ...children,
    ],
  );

  Widget _chips<T>(
    Iterable<T> values,
    String Function(T value) label,
    Set<T> selected,
    WardrobeFilter Function(Set<T> values) update,
  ) => Wrap(
    spacing: AppSpace.sm,
    runSpacing: AppSpace.sm,
    children: [
      for (final value in values)
        AppChoice(
          label: label(value),
          selected: selected.contains(value),
          onPressed: () =>
              setState(() => _filter = update(_toggle(selected, value))),
        ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final c = FitCheckColors.of(context), text = Theme.of(context).textTheme;
    final count = widget.count(_filter);
    final sorts = widget.scents
        ? WardrobeSort.scentOptions
        : WardrobeSort.values;
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * .9,
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpace.lg,
            AppSpace.sm,
            AppSpace.lg,
            AppSpace.lg,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: AppSize.illustration,
                  height: AppSpace.xs,
                  decoration: BoxDecoration(
                    color: c.borderStrong,
                    borderRadius: BorderRadius.circular(AppSpace.xxs),
                  ),
                ),
              ),
              const SizedBox(height: AppSpace.md),
              Row(
                children: [
                  Expanded(
                    child: Semantics(
                      header: true,
                      child: Text('Sort & filter', style: text.titleLarge),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close sort and filter',
                    onPressed: () => Navigator.pop(context),
                    icon: AppSvg('close', color: c.primary),
                  ),
                ],
              ),
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _section('Sort', [
                        for (final sort in sorts) ...[
                          _SortOption(
                            sort: sort,
                            selected: sort == _sort,
                            onPressed: () => setState(() => _sort = sort),
                          ),
                          const SizedBox(height: AppSpace.sm),
                        ],
                      ]),
                      if (!widget.scents) ...[
                        _section('Laundry', [
                          _chips(
                            LaundryStatus.values,
                            (value) => value.label,
                            _filter.laundry,
                            (values) => _filter.copyWith(laundry: values),
                          ),
                        ]),
                        _section('Occasion', [
                          _chips(
                            widget.occasions.map((value) => value.id),
                            (id) => widget.occasions
                                .firstWhere((value) => value.id == id)
                                .name,
                            _filter.occasionIds,
                            (values) => _filter.copyWith(occasionIds: values),
                          ),
                        ]),
                        _section('Formality', [
                          _chips(
                            Formality.values,
                            (value) => value.label,
                            _filter.formality,
                            (values) => _filter.copyWith(formality: values),
                          ),
                        ]),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: AppSpace.lg),
              FilledButton(
                key: const Key('wardrobe-show-results'),
                onPressed: () => Navigator.pop(context, (_sort, _filter)),
                child: Text('Show $count ${count == 1 ? 'item' : 'items'}'),
              ),
              if (!widget.scents) ...[
                const SizedBox(height: AppSpace.xs),
                TextButton(
                  onPressed: _filter.isEmpty
                      ? null
                      : () => setState(() => _filter = const WardrobeFilter()),
                  child: const Text('Clear all'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// A single-choice row: border and check mark when selected.
class _SortOption extends StatelessWidget {
  const _SortOption({
    required this.sort,
    required this.selected,
    required this.onPressed,
  });
  final WardrobeSort sort;
  final bool selected;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final c = FitCheckColors.of(context);
    return Semantics(
      button: true,
      selected: selected,
      inMutuallyExclusiveGroup: true,
      label: 'Sort: ${sort.label}',
      onTap: onPressed,
      excludeSemantics: true,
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
          key: ValueKey('wardrobe-sort-${sort.name}'),
          onTap: onPressed,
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
                    child: Text(
                      sort.label,
                      style: Theme.of(context).textTheme.labelLarge,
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
      ),
    );
  }
}
