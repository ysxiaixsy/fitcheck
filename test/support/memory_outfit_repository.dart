import 'dart:async';

import 'package:fitcheck/outfits/outfit_picker.dart';
import 'package:fitcheck/outfits/outfit_repository.dart';
import 'package:fitcheck/planner/plan.dart';

class MemoryOutfitRepository implements OutfitRepository {
  final _records = <String, SavedOutfit>{};
  final _events = StreamController<SavedOutfit>.broadcast();

  /// Saved records by record ID (`YYYY-MM-DD` or `YYYY-MM-DD_<period>`).
  Map<String, SavedOutfit> get records => Map.unmodifiable(_records);

  @override
  Stream<SavedOutfit?> watchDate(DateTime date, {PlanPeriod? period}) async* {
    final id = outfitRecordId(date, period);
    yield _records[id];
    yield* _events.stream.where((value) => value.recordId == id);
  }

  @override
  Future<void> saveSuggestion(
    OutfitSuggestion outfit, {
    PlanPeriod? period,
  }) async {
    final record = SavedOutfit.fromSuggestion(outfit, period: period);
    if (_records[record.recordId]?.worn == true) {
      throw const OutfitFailure('This day’s outfit is already worn.');
    }
    _records[record.recordId] = record;
    _events.add(record);
  }

  @override
  Future<void> wear(
    OutfitSuggestion outfit, {
    PlanPeriod? period,
    Set<String> planItemIds = const {},
  }) async {
    wearCalls++;
    final plain = SavedOutfit.fromSuggestion(outfit, period: period);
    if (_records[plain.recordId]?.worn == true) return;
    // The same check as the Firestore repository: each piece fits the
    // occasion (untagged pieces and Any always do) or is a plan's choice.
    if (outfit.pieces.any(
      (item) =>
          !item.fitsOccasion(outfit.occasion.id) &&
          !planItemIds.contains(item.id),
    )) {
      throw const OutfitFailure(
        'One of these items changed. Refresh your outfit.',
      );
    }
    final record = SavedOutfit(
      date: plain.date,
      topId: plain.topId,
      bottomId: plain.bottomId,
      shoesId: plain.shoesId,
      occasionId: plain.occasionId,
      reason: plain.reason,
      period: plain.period,
      worn: true,
      wornAt: DateTime.now(),
      undo: {
        for (final item in outfit.pieces)
          item.id: WearUndo(
            lastWorn: item.lastWorn?.toUtc().toIso8601String(),
            wearsSinceWash: item.wearsSinceWash + 1,
          ),
      },
    );
    _records[record.recordId] = record;
    _events.add(record);
  }

  /// Set to make the next [undoWear] fail with this message.
  String? undoFailure;
  int wearCalls = 0, undoCalls = 0;

  @override
  Future<void> undoWear(DateTime date, {PlanPeriod? period}) async {
    undoCalls++;
    final failure = undoFailure;
    if (failure != null) {
      undoFailure = null;
      throw OutfitFailure(failure);
    }
    final worn = _records[outfitRecordId(date, period)];
    if (worn == null || !worn.worn) return;
    final record = SavedOutfit(
      date: worn.date,
      topId: worn.topId,
      bottomId: worn.bottomId,
      shoesId: worn.shoesId,
      occasionId: worn.occasionId,
      reason: worn.reason,
      period: worn.period,
    );
    _records[record.recordId] = record;
    _events.add(record);
  }

  Future<void> dispose() => _events.close();
}
