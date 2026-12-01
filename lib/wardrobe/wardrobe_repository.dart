import 'dart:typed_data';

import 'wardrobe_models.dart';

class WardrobeFailure implements Exception {
  const WardrobeFailure(this.message);
  final String message;
}

/// Shown when someone names a new occasion "Any", which FitCheck reserves.
const reservedOccasionMessage =
    '“Any” is already used for clothes without an occasion. '
    'Choose another name.';

abstract interface class WardrobeRepository {
  Stream<List<ClothingItem>> watchItems();
  Stream<List<Occasion>> watchOccasions();
  Future<void> addItem(
    ClothingDraft draft, {
    Uint8List? photo,
    String? mimeType,
  });

  /// Throws [WardrobeFailure] for an empty, long, or reserved ("Any") name.
  Future<Occasion> addOccasion(String name);
  Future<void> markWashed(String itemId);
}
