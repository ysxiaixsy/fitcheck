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
    final record = SavedOutfit.fromSuggestion(
      outfit,
      worn: true,
      period: period,
    );
    if (_records[record.recordId]?.worn == true) return;
    _records[record.recordId] = record;
    _events.add(record);
  }

  Future<void> dispose() => _events.close();
}
