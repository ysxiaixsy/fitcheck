import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart' show Timestamp;

import '../planner/plan.dart';
import '../wardrobe/wardrobe_models.dart';
import 'outfit_picker.dart';

class OutfitFailure implements Exception {
  const OutfitFailure(this.message);
  final String message;

  @override
  String toString() => message;
}

/// The outfit record ID: `YYYY-MM-DD` for a day with no plan or an All-day
/// plan, and `YYYY-MM-DD_<period>` for a Morning, Afternoon, or Evening plan.
String outfitRecordId(DateTime date, [PlanPeriod? period]) {
  final key = outfitDateKey(date);
  final part = outfitRecordPeriod(period);
  return part == null ? key : '${key}_${part.name}';
}

/// The period an outfit record is kept under. All day shares the day's record.
PlanPeriod? outfitRecordPeriod(PlanPeriod? period) =>
    period == PlanPeriod.allDay ? null : period;

/// What one wear changed on one item, kept on the worn record so the wear can
/// be undone: the item's `lastWorn` before the wear and its count after it.
final class WearUndo {
  const WearUndo({required this.lastWorn, required this.wearsSinceWash});

  /// The stored `lastWorn` text before the wear; null if never worn.
  final String? lastWorn;

  /// `wearsSinceWash` right after the wear. Undo requires it unchanged.
  final int wearsSinceWash;

  Map<String, Object?> toMap() => {
    'lastWorn': lastWorn,
    'wearsSinceWash': wearsSinceWash,
  };

  /// Null when [value] is not a valid entry.
  static WearUndo? fromMap(Object? value) {
    if (value is! Map) return null;
    final lastWorn = value['lastWorn'], count = value['wearsSinceWash'];
    if ((lastWorn != null && lastWorn is! String) ||
        count is! int ||
        count < 1) {
      return null;
    }
    return WearUndo(lastWorn: lastWorn as String?, wearsSinceWash: count);
  }
}

final class SavedOutfit {
  SavedOutfit({
    required DateTime date,
    required this.topId,
    required this.bottomId,
    required this.shoesId,
    required this.occasionId,
    required this.reason,
    this.worn = false,
    PlanPeriod? period,
    this.wornAt,
    this.undo = const {},
  }) : date = DateTime(date.year, date.month, date.day),
       period = outfitRecordPeriod(period) {
    if (date.year < 1 || date.year > 9999) {
      throw const OutfitFailure('This outfit has an invalid date.');
    }
    for (final id in [topId, bottomId, shoesId, occasionId]) {
      if (id.isEmpty ||
          id == '.' ||
          id == '..' ||
          id.contains('/') ||
          utf8.encode(id).length > 1500) {
        throw const OutfitFailure(
          'This outfit contains an invalid item or occasion.',
        );
      }
    }
    if (itemIds.length != 3) {
      throw const OutfitFailure(
        'An outfit needs three different clothing items.',
      );
    }
    if (reason.trim().isEmpty ||
        reason.length > 500 ||
        reason.contains(RegExp(r'[\r\n]'))) {
      throw const OutfitFailure('This outfit needs a short, one-line reason.');
    }
  }

  final DateTime date;
  final String topId, bottomId, shoesId, occasionId, reason;
  final bool worn;

  /// Morning, Afternoon, or Evening for a period plan's outfit; otherwise null.
  final PlanPeriod? period;

  /// When the wear was recorded (server time). Null if unworn, for records
  /// worn before undo existed, and while the write is pending.
  final DateTime? wornAt;

  /// By item ID: what the wear changed, for undo. Empty if not undoable.
  final Map<String, WearUndo> undo;

  String get dateKey => outfitDateKey(date);
  String get recordId => outfitRecordId(date, period);
  Set<String> get itemIds => Set.unmodifiable({topId, bottomId, shoesId});

  factory SavedOutfit.fromSuggestion(
    OutfitSuggestion outfit, {
    bool worn = false,
    PlanPeriod? period,
  }) {
    if (outfit.top.category != ClothingCategory.top ||
        outfit.bottom.category != ClothingCategory.bottom ||
        outfit.shoes.category != ClothingCategory.shoes) {
      throw const OutfitFailure(
        'Choose a top, a bottom, and shoes for this outfit.',
      );
    }
    return SavedOutfit(
      date: outfit.date,
      topId: outfit.top.id,
      bottomId: outfit.bottom.id,
      shoesId: outfit.shoes.id,
      occasionId: outfit.occasion.id,
      reason: outfit.reason,
      worn: worn,
      period: period,
    );
  }

  /// Reads a stored record. [expectedId] is the document ID it was read from.
  factory SavedOutfit.fromMap(Map<String, dynamic> data, {String? expectedId}) {
    String stringField(String name) {
      final value = data[name];
      if (value is! String) {
        throw const OutfitFailure(
          'This saved outfit could not be read. Please refresh it.',
        );
      }
      return value;
    }

    final key = stringField('date');
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(key)) {
      throw const OutfitFailure('This saved outfit has an invalid date.');
    }
    final date = DateTime(
      int.parse(key.substring(0, 4)),
      int.parse(key.substring(5, 7)),
      int.parse(key.substring(8, 10)),
    );
    final storedPeriod = data['period'];
    final PlanPeriod? period;
    if (storedPeriod == null) {
      period = null;
    } else if (storedPeriod is String &&
        PlanPeriod.values.any(
          (value) => value.name == storedPeriod && value != PlanPeriod.allDay,
        )) {
      period = PlanPeriod.values.byName(storedPeriod);
    } else {
      throw const OutfitFailure(
        'This saved outfit has an invalid time of day.',
      );
    }
    if (outfitDateKey(date) != key ||
        (expectedId != null && expectedId != outfitRecordId(date, period))) {
      throw const OutfitFailure(
        'This saved outfit belongs to a different or invalid day.',
      );
    }
    final worn = data['worn'];
    if (worn is! bool) {
      throw const OutfitFailure(
        'This saved outfit has an invalid wear status.',
      );
    }
    // Undo data is optional: a record without it (or with a malformed entry)
    // reads normally but can't be undone.
    final storedUndo = data['undo'];
    final undo = <String, WearUndo>{};
    if (storedUndo is Map) {
      for (final MapEntry(:key, :value) in storedUndo.entries) {
        final entry = WearUndo.fromMap(value);
        if (key is String && entry != null) undo[key] = entry;
      }
    }
    return SavedOutfit(
      date: date,
      topId: stringField('topId'),
      bottomId: stringField('bottomId'),
      shoesId: stringField('shoesId'),
      occasionId: stringField('occasionId'),
      reason: stringField('reason'),
      worn: worn,
      period: period,
      wornAt: switch (data['wornAt']) {
        final Timestamp value => value.toDate(),
        final DateTime value => value,
        _ => null,
      },
      undo: Map.unmodifiable(undo),
    );
  }

  /// Whether the record holds what's needed to undo its wear.
  bool get canUndo => worn && itemIds.every(undo.containsKey);

  /// This outfit as it is after an undo: unworn, without wear data.
  SavedOutfit unworn() => SavedOutfit(
    date: date,
    topId: topId,
    bottomId: bottomId,
    shoesId: shoesId,
    occasionId: occasionId,
    reason: reason,
    period: period,
  );

  Map<String, Object?> toMap() => {
    'date': dateKey,
    'topId': topId,
    'bottomId': bottomId,
    'shoesId': shoesId,
    'occasionId': occasionId,
    'reason': reason,
    'worn': worn,
    'period': ?period?.name,
  };

  /// Restores references for display, including a worn outfit's now-dirty items.
  /// Eligibility is checked when selecting or recording another wear.
  OutfitSuggestion? resolve({
    required List<ClothingItem> items,
    required List<Occasion> occasions,
  }) {
    final byId = {for (final item in items) item.id: item};
    final top = byId[topId], bottom = byId[bottomId], shoes = byId[shoesId];
    // "Any" is not one of the user's occasions, but always resolves.
    final occasion = occasionId == Occasion.anyId
        ? Occasion.any
        : occasions.where((value) => value.id == occasionId).firstOrNull;
    if (top == null ||
        bottom == null ||
        shoes == null ||
        occasion == null ||
        top.category != ClothingCategory.top ||
        bottom.category != ClothingCategory.bottom ||
        shoes.category != ClothingCategory.shoes) {
      return null;
    }
    return OutfitSuggestion(
      date: date,
      occasion: occasion,
      top: top,
      bottom: bottom,
      shoes: shoes,
      reason: reason,
    );
  }
}

/// One outfit record per day, or per period of a day with period plans.
/// A null or All-day [period] reads and writes the day's own record.
abstract interface class OutfitRepository {
  Stream<SavedOutfit?> watchDate(DateTime date, {PlanPeriod? period});
  Future<void> saveSuggestion(OutfitSuggestion outfit, {PlanPeriod? period});

  /// [planItemIds] are a plan's chosen clothes; they may lack the occasion.
  /// Also stores what the wear changed, so [undoWear] can reverse it.
  Future<void> wear(
    OutfitSuggestion outfit, {
    PlanPeriod? period,
    Set<String> planItemIds = const {},
  });

  /// Reverses today's recorded wear of this record: each piece gets back its
  /// count and last-worn date, and the outfit is unworn again. Throws
  /// [OutfitFailure] and changes nothing if a piece changed since the wear
  /// (for example it was marked washed). Does nothing if it's not worn.
  Future<void> undoWear(DateTime date, {PlanPeriod? period});
}

const undoChangedMessage =
    'Can’t undo — these clothes changed since you wore them.';
