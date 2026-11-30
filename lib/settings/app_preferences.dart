import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../wardrobe/wardrobe_view.dart';

class AppPreferences extends ChangeNotifier {
  AppPreferences(this._storage) {
    final stored = _storage.getString(_themeKey);
    _themeMode = ThemeMode.values.firstWhere(
      (mode) => mode.name == stored,
      orElse: () => ThemeMode.system,
    );
    final sort = _storage.getString(_wardrobeSortKey);
    _wardrobeSort = WardrobeSort.values.firstWhere(
      (value) => value.name == sort,
      orElse: () => WardrobeSort.recentlyAdded,
    );
  }
  static const _themeKey = 'fitcheck.theme';
  static const _wardrobeSortKey = 'fitcheck.wardrobeSort';
  final SharedPreferences _storage;
  late ThemeMode _themeMode;
  late WardrobeSort _wardrobeSort;
  ThemeMode get themeMode => _themeMode;
  WardrobeSort get wardrobeSort => _wardrobeSort;
  Future<void> setThemeMode(ThemeMode mode) async {
    if (!await _storage.setString(_themeKey, mode.name)) {
      throw StateError('Could not save theme preference');
    }
    _themeMode = mode;
    notifyListeners();
  }

  /// Applies at once. If saving fails, the sort still applies until restart.
  Future<void> setWardrobeSort(WardrobeSort sort) async {
    if (sort == _wardrobeSort) return;
    _wardrobeSort = sort;
    notifyListeners();
    try {
      await _storage.setString(_wardrobeSortKey, sort.name);
    } catch (_) {
      // Not saved: the next launch uses the earlier sort.
    }
  }
}
