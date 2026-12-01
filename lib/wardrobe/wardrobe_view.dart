import 'package:flutter/foundation.dart';

import 'wardrobe_models.dart';

enum WardrobeSort {
  recentlyAdded('Recently added'),
  name('Name A–Z'),
  leastRecentlyWorn('Least recently worn'),
  color('Color A–Z');

  const WardrobeSort(this.label);
  final String label;

  /// Fragrances have no added date, so Scents offers only these two.
  static const scentOptions = [recentlyAdded, name];

  int compare(ClothingItem a, ClothingItem b) {
    final primary = switch (this) {
      // Newest first; items without an added date follow, by name.
      recentlyAdded => switch ((a.createdAt, b.createdAt)) {
        (final DateTime x, final DateTime y) => y.compareTo(x),
        (DateTime(), null) => -1,
        (null, DateTime()) => 1,
        (null, null) => 0,
      },
      name => 0,
      // Never-worn items first, then the oldest wear.
      leastRecentlyWorn => switch ((a.lastWorn, b.lastWorn)) {
        (final DateTime x, final DateTime y) => x.compareTo(y),
        (DateTime(), null) => 1,
        (null, DateTime()) => -1,
        (null, null) => 0,
      },
      color => a.colorName.toLowerCase().compareTo(b.colorName.toLowerCase()),
    };
    if (primary != 0) return primary;
    final byName = a.name.toLowerCase().compareTo(b.name.toLowerCase());
    return byName != 0 ? byName : a.id.compareTo(b.id);
  }
}

/// The Sort & filter sheet's filters. Within a group any selected value
/// matches; across groups every non-empty group must match. An item without
/// occasions fits any occasion, so it matches every occasion filter.
@immutable
class WardrobeFilter {
  const WardrobeFilter({
    this.laundry = const {},
    this.occasionIds = const {},
    this.formality = const {},
  });

  /// Only items that need washing. Today's laundry notice opens this.
  static const toWash = WardrobeFilter(laundry: {LaundryStatus.toWash});

  final Set<LaundryStatus> laundry;
  final Set<String> occasionIds;
  final Set<Formality> formality;

  int get count => laundry.length + occasionIds.length + formality.length;
  bool get isEmpty => count == 0;

  bool matches(ClothingItem item) =>
      (laundry.isEmpty || laundry.contains(item.laundryStatus)) &&
      (occasionIds.isEmpty || occasionIds.any(item.fitsOccasion)) &&
      (formality.isEmpty || formality.contains(item.formality));

  WardrobeFilter copyWith({
    Set<LaundryStatus>? laundry,
    Set<String>? occasionIds,
    Set<Formality>? formality,
  }) => WardrobeFilter(
    laundry: laundry ?? this.laundry,
    occasionIds: occasionIds ?? this.occasionIds,
    formality: formality ?? this.formality,
  );

  @override
  bool operator ==(Object other) =>
      other is WardrobeFilter &&
      setEquals(other.laundry, laundry) &&
      setEquals(other.occasionIds, occasionIds) &&
      setEquals(other.formality, formality);

  @override
  int get hashCode => Object.hash(
    Object.hashAllUnordered(laundry),
    Object.hashAllUnordered(occasionIds),
    Object.hashAllUnordered(formality),
  );
}

/// What the Wardrobe shows: category, search, and filters. The shell owns it
/// so other screens can open the Wardrobe in a given state. Filters live in
/// memory only and reset when the app restarts; the sort is saved in
/// `AppPreferences`.
class WardrobeView extends ChangeNotifier {
  static const categories = ['All', 'Tops', 'Bottoms', 'Shoes', 'Scents'];

  String _category = 'All', _query = '';
  WardrobeFilter _filter = const WardrobeFilter();

  String get category => _category;
  String get query => _query;
  WardrobeFilter get filter => _filter;
  bool get showsScents => _category == 'Scents';

  /// The filters that apply to the current category (none for Scents).
  int get activeFilterCount => showsScents ? 0 : _filter.count;

  void setCategory(String value) {
    assert(categories.contains(value));
    if (value == _category) return;
    _category = value;
    notifyListeners();
  }

  void setQuery(String value) {
    if (value == _query) return;
    _query = value;
    notifyListeners();
  }

  void setFilter(WardrobeFilter value) {
    if (value == _filter) return;
    _filter = value;
    notifyListeners();
  }

  void clearFilter() => setFilter(const WardrobeFilter());

  bool get toWashOn => _filter.laundry.contains(LaundryStatus.toWash);

  /// The To wash chip: adds or removes To wash in the Laundry filter. On
  /// Scents (which have no laundry) it switches to All with To wash on.
  void toggleToWash() {
    final laundry = {..._filter.laundry};
    if (showsScents) {
      _category = 'All';
      laundry.add(LaundryStatus.toWash);
    } else if (!laundry.remove(LaundryStatus.toWash)) {
      laundry.add(LaundryStatus.toWash);
    }
    _filter = _filter.copyWith(laundry: laundry);
    notifyListeners();
  }

  /// Shows every item that needs washing and nothing else: all categories,
  /// no search, Laundry = To wash.
  void showToWash() {
    _category = 'All';
    _query = '';
    _filter = WardrobeFilter.toWash;
    notifyListeners();
  }

  bool _inCategory(ClothingItem item) =>
      _category == 'All' || _category == item.category.plural;

  bool _matchesQuery(ClothingItem item) => '${item.name} ${item.colorName}'
      .toLowerCase()
      .contains(_query.trim().toLowerCase());

  /// The clothes to show, sorted. Pass [filter] to count a draft selection.
  List<ClothingItem> visibleClothes(
    Iterable<ClothingItem> items,
    WardrobeSort sort, {
    WardrobeFilter? filter,
  }) {
    final active = filter ?? _filter;
    return [
      for (final item in items)
        if (_inCategory(item) && _matchesQuery(item) && active.matches(item))
          item,
    ]..sort(sort.compare);
  }
}
