import 'package:cloud_firestore/cloud_firestore.dart' show Timestamp;
import 'package:fitcheck/outfits/outfit_picker.dart';
import 'package:fitcheck/outfits/outfit_repository.dart';
import 'package:fitcheck/planner/plan.dart';
import 'package:fitcheck/wardrobe/wardrobe_models.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/memory_outfit_repository.dart';

const occasion = Occasion('school', 'School');

ClothingItem piece(String id, ClothingCategory category, {int wears = 0}) =>
    ClothingItem(
      id: id,
      name: id,
      colorName: 'Navy blue',
      category: category,
      formality: Formality.casual,
      occasionIds: const ['school'],
      washAfterWears: 2,
      wearsSinceWash: wears,
    );

OutfitSuggestion suggestion() => OutfitSuggestion(
  date: DateTime(2026, 11, 2, 18, 30),
  occasion: occasion,
  top: piece('top', ClothingCategory.top),
  bottom: piece('bottom', ClothingCategory.bottom),
  shoes: piece('shoes', ClothingCategory.shoes),
  reason: 'For School with matching casual pieces.',
);

Map<String, dynamic> savedData() => {
  'date': '2026-11-02',
  'topId': 'top',
  'bottomId': 'bottom',
  'shoesId': 'shoes',
  'occasionId': 'school',
  'reason': 'For School with matching casual pieces.',
  'worn': false,
};

void main() {
  test(
    'saved outfit round trip keeps its local calendar day and wear status',
    () {
      final saved = SavedOutfit.fromSuggestion(suggestion(), worn: true);
      final restored = SavedOutfit.fromMap(
        saved.toMap(),
        expectedId: '2026-11-02',
      );

      expect(restored.date, DateTime(2026, 11, 2));
      expect(restored.dateKey, '2026-11-02');
      expect(restored.itemIds, {'top', 'bottom', 'shoes'});
      expect(restored.occasionId, 'school');
      expect(restored.reason, suggestion().reason);
      expect(restored.worn, isTrue);
    },
  );

  test('stored date rejects rollover, timestamp, and noncanonical forms', () {
    for (final date in [
      '2026-02-30',
      '2026-02-29',
      '2026-13-01',
      '2026-11-00',
      '2026-1-02',
      '2026-11-02T00:00:00Z',
      '0000-11-02',
    ]) {
      expect(
        () => SavedOutfit.fromMap({...savedData(), 'date': date}),
        throwsA(isA<OutfitFailure>()),
        reason: date,
      );
    }
    expect(
      SavedOutfit.fromMap({...savedData(), 'date': '2028-02-29'}).dateKey,
      '2028-02-29',
    );
  });

  test('stored date must agree with its document key', () {
    expect(
      () => SavedOutfit.fromMap(savedData(), expectedId: '2026-11-03'),
      throwsA(isA<OutfitFailure>()),
    );
  });

  test(
    'missing or incorrectly typed storage fields have a controlled failure',
    () {
      for (final field in savedData().keys) {
        final missing = savedData()..remove(field);
        final incorrectlyTyped = savedData()..[field] = [1, 2, 3];
        expect(
          () => SavedOutfit.fromMap(missing),
          throwsA(isA<OutfitFailure>()),
          reason: 'Missing $field',
        );
        expect(
          () => SavedOutfit.fromMap(incorrectlyTyped),
          throwsA(isA<OutfitFailure>()),
          reason: 'Incorrect type for $field',
        );
      }
    },
  );

  test('invalid references and duplicate clothing slots are rejected', () {
    for (final change in [
      {'topId': ''},
      {'bottomId': 'top'},
      {'shoesId': 'nested/path'},
      {'occasionId': '..'},
      {'topId': List.filled(501, '中').join()},
    ]) {
      expect(
        () => SavedOutfit.fromMap({...savedData(), ...change}),
        throwsA(isA<OutfitFailure>()),
      );
    }
  });

  test('stored reasoning must be present and fit on one short line', () {
    for (final reason in ['', '   ', 'For School.\nNew line.', 'x' * 501]) {
      expect(
        () => SavedOutfit.fromMap({...savedData(), 'reason': reason}),
        throwsA(isA<OutfitFailure>()),
      );
    }
  });

  test(
    'worn outfits still resolve after their pieces become due for washing',
    () {
      final saved = SavedOutfit.fromSuggestion(suggestion(), worn: true);
      final resolved = saved.resolve(
        items: [
          piece('top', ClothingCategory.top, wears: 2),
          piece('bottom', ClothingCategory.bottom, wears: 2),
          piece('shoes', ClothingCategory.shoes, wears: 2),
        ],
        occasions: const [occasion],
      );

      expect(resolved, isNotNull);
      expect(
        resolved!.pieces.every(
          (item) => item.laundryStatus == LaundryStatus.toWash,
        ),
        isTrue,
      );
      expect(resolved.reason, saved.reason);
      expect(resolved.date, saved.date);
    },
  );

  test('missing, recategorized, or unknown-occasion references do not substitute an outfit', () {
    final saved = SavedOutfit.fromSuggestion(suggestion());
    expect(
      saved.resolve(
        items: [suggestion().bottom, suggestion().shoes],
        occasions: const [occasion],
      ),
      isNull,
    );
    expect(
      saved.resolve(
        items: [
          piece('top', ClothingCategory.bottom),
          suggestion().bottom,
          suggestion().shoes,
        ],
        occasions: const [occasion],
      ),
      isNull,
    );
    expect(
      saved.resolve(
        items: suggestion().pieces,
        occasions: const [Occasion('work', 'Work')],
      ),
      isNull,
    );
  });

  test('an Any outfit resolves without Any in the user’s occasions', () {
    final saved = SavedOutfit.fromMap({...savedData(), 'occasionId': 'any'});
    final resolved = saved.resolve(
      items: suggestion().pieces,
      occasions: Occasion.defaults,
    )!;
    expect(resolved.occasion, same(Occasion.any));
    expect(resolved.occasion.name, 'Any');
  });

  test('capturing a suggestion validates each clothing category', () {
    final original = suggestion();
    expect(
      () => SavedOutfit.fromSuggestion(
        OutfitSuggestion(
          date: original.date,
          occasion: original.occasion,
          top: original.shoes,
          bottom: original.bottom,
          shoes: original.top,
          reason: original.reason,
        ),
      ),
      throwsA(isA<OutfitFailure>()),
    );
  });

  group('period records', () {
    test('a day or All-day plan keeps the date ID; periods add a suffix', () {
      final day = DateTime(2026, 11, 2, 9);
      expect(outfitRecordId(day), '2026-11-02');
      expect(outfitRecordId(day, PlanPeriod.allDay), '2026-11-02');
      expect(outfitRecordId(day, PlanPeriod.morning), '2026-11-02_morning');
      expect(outfitRecordId(day, PlanPeriod.evening), '2026-11-02_evening');
    });

    test('the period is stored only for a period record', () {
      final allDay = SavedOutfit.fromSuggestion(
        suggestion(),
        period: PlanPeriod.allDay,
      );
      expect(allDay.period, isNull);
      expect(allDay.toMap().containsKey('period'), isFalse);

      final evening = SavedOutfit.fromSuggestion(
        suggestion(),
        period: PlanPeriod.evening,
      );
      expect(evening.recordId, '2026-11-02_evening');
      expect(evening.toMap()['period'], 'evening');
      final restored = SavedOutfit.fromMap(
        evening.toMap(),
        expectedId: '2026-11-02_evening',
      );
      expect(restored.period, PlanPeriod.evening);
    });

    test('a record must match the ID it was read from', () {
      final evening = {...savedData(), 'period': 'evening'};
      for (final (data, id) in [
        (evening, '2026-11-02'),
        (evening, '2026-11-02_morning'),
        (savedData(), '2026-11-02_morning'),
      ]) {
        expect(
          () => SavedOutfit.fromMap(data, expectedId: id),
          throwsA(isA<OutfitFailure>()),
        );
      }
      for (final period in ['allDay', 'night', 42]) {
        expect(
          () => SavedOutfit.fromMap({...savedData(), 'period': period}),
          throwsA(isA<OutfitFailure>()),
        );
      }
    });
  });

  group('undo data', () {
    final undo = {
      'top': {'lastWorn': null, 'wearsSinceWash': 1},
      'bottom': {'lastWorn': '2026-10-30T07:00:00.000Z', 'wearsSinceWash': 2},
      'shoes': {'lastWorn': null, 'wearsSinceWash': 1},
    };

    test('a worn record reads its wear time and undo entries', () {
      final wornAt = DateTime(2026, 11, 2, 8);
      final saved = SavedOutfit.fromMap({
        ...savedData(),
        'worn': true,
        'wornAt': Timestamp.fromDate(wornAt),
        'undo': undo,
      });
      expect(saved.wornAt, wornAt);
      expect(saved.canUndo, isTrue);
      expect(saved.undo['bottom']!.lastWorn, '2026-10-30T07:00:00.000Z');
      expect(saved.undo['bottom']!.wearsSinceWash, 2);
      // Undo data is written by the wear itself, never by a plain save.
      expect(saved.toMap().keys, isNot(contains('undo')));
    });

    test('missing or malformed undo data reads, but cannot be undone', () {
      for (final stored in <Object?>[
        null,
        'undo',
        {...undo}..remove('shoes'),
        {
          ...undo,
          'top': {'lastWorn': 5, 'wearsSinceWash': 1},
        },
        {
          ...undo,
          'top': {'lastWorn': null, 'wearsSinceWash': 0},
        },
      ]) {
        final saved = SavedOutfit.fromMap({
          ...savedData(),
          'worn': true,
          'undo': ?stored,
        });
        expect(saved.worn, isTrue);
        expect(saved.canUndo, isFalse, reason: '$stored');
      }
      expect(
        SavedOutfit.fromMap({...savedData(), 'undo': undo}).canUndo,
        isFalse,
        reason: 'an unworn record has nothing to undo',
      );
    });

    test('the memory repository wears and undoes like the real one', () async {
      final repository = MemoryOutfitRepository();
      addTearDown(repository.dispose);
      final outfit = suggestion();
      await repository.wear(outfit, period: PlanPeriod.morning);
      final worn = repository.records['2026-11-02_morning']!;
      expect(worn.canUndo, isTrue);
      expect(worn.undo['top']!.wearsSinceWash, 1);
      await repository.undoWear(outfit.date, period: PlanPeriod.evening);
      expect(repository.records['2026-11-02_morning']!.worn, isTrue);
      await repository.undoWear(outfit.date, period: PlanPeriod.morning);
      expect(repository.records['2026-11-02_morning']!.worn, isFalse);
      expect(repository.records['2026-11-02_morning']!.canUndo, isFalse);
      repository.undoFailure = undoChangedMessage;
      await expectLater(
        repository.undoWear(outfit.date, period: PlanPeriod.morning),
        throwsA(isA<OutfitFailure>()),
      );
    });

    test(
      'the memory repository wears Any outfits whatever their tags',
      () async {
        final repository = MemoryOutfitRepository();
        addTearDown(repository.dispose);
        ClothingItem tagged(String id, ClothingCategory category) =>
            ClothingItem(
              id: id,
              name: id,
              colorName: 'Navy blue',
              category: category,
              formality: Formality.casual,
              occasionIds: const ['church'],
            );
        final pieces = (
          top: tagged('top', ClothingCategory.top),
          bottom: tagged('bottom', ClothingCategory.bottom),
          shoes: tagged('shoes', ClothingCategory.shoes),
        );
        OutfitSuggestion outfitFor(Occasion occasion) => OutfitSuggestion(
          date: DateTime(2026, 11, 2),
          occasion: occasion,
          top: pieces.top,
          bottom: pieces.bottom,
          shoes: pieces.shoes,
          reason: 'Clean pieces that match: all casual.',
        );
        await expectLater(
          repository.wear(outfitFor(occasion)),
          throwsA(isA<OutfitFailure>()),
        );
        await repository.wear(outfitFor(Occasion.any));
        expect(repository.records['2026-11-02']!.worn, isTrue);
        expect(repository.records['2026-11-02']!.occasionId, 'any');
      },
    );
  });
}
