import 'package:cloud_firestore/cloud_firestore.dart' show Timestamp;
import 'package:fitcheck/settings/app_preferences.dart';
import 'package:fitcheck/wardrobe/firestore_wardrobe_repository.dart';
import 'package:fitcheck/wardrobe/wardrobe_models.dart';
import 'package:fitcheck/wardrobe/wardrobe_view.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

ClothingItem clothing(
  String id, {
  String? name,
  String color = 'Navy',
  ClothingCategory category = ClothingCategory.top,
  Formality formality = Formality.casual,
  List<String> occasions = const ['school'],
  int wears = 0,
  DateTime? lastWorn,
  DateTime? createdAt,
}) => ClothingItem(
  id: id,
  name: name ?? id,
  colorName: color,
  category: category,
  formality: formality,
  occasionIds: occasions,
  washAfterWears: 2,
  wearsSinceWash: wears,
  lastWorn: lastWorn,
  createdAt: createdAt,
);

List<String> ids(Iterable<ClothingItem> items) => [
  for (final item in items) item.id,
];

void main() {
  group('WardrobeSort', () {
    List<String> sorted(List<ClothingItem> items, WardrobeSort sort) =>
        ids([...items]..sort(sort.compare));

    test('Recently added puts the newest first and undated items last', () {
      final items = [
        clothing('old-b', name: 'Beta'),
        clothing('mid', createdAt: DateTime(2026, 11, 2)),
        clothing('old-a', name: 'alpha'),
        clothing('new', createdAt: DateTime(2026, 11, 30)),
      ];
      expect(sorted(items, WardrobeSort.recentlyAdded), [
        'new',
        'mid',
        'old-a',
        'old-b',
      ]);
    });

    test('Name A–Z ignores case and breaks ties by id', () {
      final items = [
        clothing('2', name: 'polo'),
        clothing('3', name: 'Chinos'),
        clothing('1', name: 'Polo'),
      ];
      expect(sorted(items, WardrobeSort.name), ['3', '1', '2']);
    });

    test('Least recently worn puts never-worn first, then the oldest', () {
      final items = [
        clothing('recent', lastWorn: DateTime(2026, 11, 29)),
        clothing('never-b', name: 'B'),
        clothing('older', lastWorn: DateTime(2026, 10, 1)),
        clothing('never-a', name: 'A'),
      ];
      expect(sorted(items, WardrobeSort.leastRecentlyWorn), [
        'never-a',
        'never-b',
        'older',
        'recent',
      ]);
    });

    test('Color A–Z sorts by color word, then name', () {
      final items = [
        clothing('w', name: 'Shirt', color: 'white'),
        clothing('b2', name: 'Polo', color: 'Black'),
        clothing('b1', name: 'Jeans', color: 'black'),
      ];
      expect(sorted(items, WardrobeSort.color), ['b1', 'b2', 'w']);
    });

    test('Scents offer only Recently added and Name A–Z', () {
      expect(WardrobeSort.scentOptions, [
        WardrobeSort.recentlyAdded,
        WardrobeSort.name,
      ]);
    });
  });

  group('WardrobeFilter', () {
    final dirty = clothing(
      'dirty',
      wears: 2,
      formality: Formality.formal,
      occasions: ['church'],
    );
    final clean = clothing('clean', occasions: ['school', 'work']);

    test('matches any value within a group and every group', () {
      expect(WardrobeFilter.toWash.matches(dirty), isTrue);
      expect(WardrobeFilter.toWash.matches(clean), isFalse);
      const work = WardrobeFilter(occasionIds: {'work', 'church'});
      expect(work.matches(dirty) && work.matches(clean), isTrue);
      final both = work.copyWith(formality: {Formality.casual});
      expect(both.matches(clean), isTrue);
      expect(both.matches(dirty), isFalse);
    });

    test('an item without occasions matches every occasion filter', () {
      final untagged = clothing('untagged', occasions: []);
      expect(
        const WardrobeFilter(occasionIds: {'church'}).matches(untagged),
        isTrue,
      );
      expect(
        const WardrobeFilter(occasionIds: {'work'}).matches(untagged),
        isTrue,
      );
    });

    test('counts selected values and compares by value', () {
      const filter = WardrobeFilter(
        laundry: {LaundryStatus.clean, LaundryStatus.worn},
        formality: {Formality.formal},
      );
      expect(filter.count, 3);
      expect(const WardrobeFilter().isEmpty, isTrue);
      expect(
        filter,
        const WardrobeFilter(
          laundry: {LaundryStatus.worn, LaundryStatus.clean},
          formality: {Formality.formal},
        ),
      );
    });
  });

  group('WardrobeView', () {
    final items = [
      clothing('tee', name: 'Tee', createdAt: DateTime(2026, 11, 1)),
      clothing(
        'shoes',
        name: 'Sneakers',
        color: 'White',
        category: ClothingCategory.shoes,
        wears: 2,
        createdAt: DateTime(2026, 11, 3),
      ),
      clothing(
        'chinos',
        name: 'Chinos',
        color: 'Beige',
        category: ClothingCategory.bottom,
        wears: 2,
        createdAt: DateTime(2026, 11, 2),
      ),
    ];

    test('applies category, search, filter, and sort together', () {
      final view = WardrobeView();
      addTearDown(view.dispose);
      expect(ids(view.visibleClothes(items, WardrobeSort.recentlyAdded)), [
        'shoes',
        'chinos',
        'tee',
      ]);
      view.setCategory('Bottoms');
      expect(ids(view.visibleClothes(items, WardrobeSort.name)), ['chinos']);
      view
        ..setCategory('All')
        ..setQuery(' white ');
      expect(ids(view.visibleClothes(items, WardrobeSort.name)), ['shoes']);
      view
        ..setQuery('')
        ..setFilter(WardrobeFilter.toWash);
      expect(ids(view.visibleClothes(items, WardrobeSort.name)), [
        'chinos',
        'shoes',
      ]);
      expect(
        view.visibleClothes(
          items,
          WardrobeSort.name,
          filter: const WardrobeFilter(),
        ),
        hasLength(3),
      );
    });

    test('showToWash resets category, search, and other filters', () {
      final view = WardrobeView()
        ..setCategory('Scents')
        ..setQuery('navy')
        ..setFilter(const WardrobeFilter(formality: {Formality.formal}));
      addTearDown(view.dispose);
      var notified = 0;
      view
        ..addListener(() => notified++)
        ..showToWash();
      expect(view.category, 'All');
      expect(view.query, '');
      expect(view.filter, WardrobeFilter.toWash);
      expect(view.toWashOn, isTrue);
      expect(notified, 1);
    });

    test('the To wash chip toggles only To wash and leaves Scents', () {
      final view = WardrobeView()
        ..setFilter(const WardrobeFilter(laundry: {LaundryStatus.worn}));
      addTearDown(view.dispose);
      view.toggleToWash();
      expect(view.filter.laundry, {LaundryStatus.worn, LaundryStatus.toWash});
      view.toggleToWash();
      expect(view.filter.laundry, {LaundryStatus.worn});
      view
        ..setCategory('Scents')
        ..toggleToWash();
      expect(view.category, 'All');
      expect(view.toWashOn, isTrue);
    });

    test('clothing filters do not count on Scents', () {
      final view = WardrobeView()..setFilter(WardrobeFilter.toWash);
      addTearDown(view.dispose);
      expect(view.activeFilterCount, 1);
      view.setCategory('Scents');
      expect(view.activeFilterCount, 0);
    });
  });

  group('createdAt', () {
    final data = clothing('x').toMap();

    test('reads a server Timestamp and writes one back', () {
      final added = DateTime(2026, 11, 30, 9);
      final item = ClothingItem.fromMap('x', {
        ...data,
        'createdAt': Timestamp.fromDate(added),
      });
      expect(item.createdAt, added);
      expect(item.toMap()['createdAt'], Timestamp.fromDate(added));
    });

    test('is absent for items saved before it existed', () {
      expect(data.containsKey('createdAt'), isFalse);
      expect(ClothingItem.fromMap('x', data).createdAt, isNull);
      expect(
        () => ClothingItem.fromMap('x', {...data, 'createdAt': 'today'}),
        throwsFormatException,
      );
    });

    test('a pending server time uses the local add time until it lands', () {
      final local = DateTime(2026, 11, 30, 9);
      final server = DateTime(2026, 11, 30, 9, 0, 1);
      expect(readClothing('x', data, local).createdAt, local);
      expect(
        readClothing('x', {
          ...data,
          'createdAt': Timestamp.fromDate(server),
        }, local).createdAt,
        server,
      );
      expect(readClothing('x', data, null).createdAt, isNull);
    });
  });

  group('AppPreferences wardrobe sort', () {
    test('defaults to Recently added and is saved', () async {
      SharedPreferences.setMockInitialValues({});
      final storage = await SharedPreferences.getInstance();
      final preferences = AppPreferences(storage);
      addTearDown(preferences.dispose);
      expect(preferences.wardrobeSort, WardrobeSort.recentlyAdded);
      await preferences.setWardrobeSort(WardrobeSort.color);
      expect(AppPreferences(storage).wardrobeSort, WardrobeSort.color);
    });

    test('an unknown stored value falls back to Recently added', () async {
      SharedPreferences.setMockInitialValues({
        'fitcheck.wardrobeSort': 'removed',
      });
      final preferences = AppPreferences(await SharedPreferences.getInstance());
      addTearDown(preferences.dispose);
      expect(preferences.wardrobeSort, WardrobeSort.recentlyAdded);
    });
  });
}
